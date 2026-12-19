import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'state_migrations.dart';

const String backupFormat = 'summit-backup';
const int backupFormatVersion = 1;

class BackupWriteResult {
  const BackupWriteResult({
    required this.fileName,
    required this.location,
    required this.savedAt,
  });
  final String fileName;
  final String location;
  final DateTime savedAt;
}

class BackupCandidate {
  const BackupCandidate({
    required this.fileName,
    required this.source,
    required this.schemaVersion,
    this.createdAt,
    this.appVersion,
    this.reason,
  });
  final String fileName;
  final String source;
  final int schemaVersion;
  final String? createdAt;
  final String? appVersion;
  final String? reason;

  DateTime? get createdAtDate => createdAt == null
      ? null
      : DateTime.tryParse(createdAt!)?.toLocal();
}

class BackupContents {
  const BackupContents({
    required this.data,
    required this.originalSchemaVersion,
    this.createdAt,
    this.appVersion,
    this.reason,
    this.wasEnvelope = true,
  });

  /// Migrated to [currentSchemaVersion] and safe to load.
  final Map<String, dynamic> data;
  final int originalSchemaVersion;
  final String? createdAt;
  final String? appVersion;
  final String? reason;
  final bool wasEnvelope;
}

/// Reads a backup file (Summit envelope or a plain state JSON export) and
/// upgrades it through the same migration pipeline as live data.
///
/// Throws [FormatException], [StateCorruptException], [SchemaTooNewException]
/// or [StateMigrationException].
BackupContents decodeBackupSource(String source) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } catch (_) {
    throw const FormatException('That file is not valid JSON.');
  }
  if (decoded is! Map) {
    throw const FormatException('That file is not a Summit backup.');
  }
  final map = Map<String, dynamic>.from(decoded);
  final Map<String, dynamic> raw;
  final int schemaVersion;
  String? createdAt;
  String? appVersion;
  String? reason;
  final bool wasEnvelope;

  if (map['format'] == backupFormat) {
    final data = map['data'];
    if (data is! Map) {
      throw const FormatException('That backup file contains no data.');
    }
    raw = Map<String, dynamic>.from(data);
    schemaVersion = (map['schemaVersion'] as num?)?.toInt() ?? 1;
    if (raw['schemaVersion'] == null) {
      raw['schemaVersion'] = schemaVersion;
    } else if (schemaVersionOf(raw) != schemaVersion) {
      throw const FormatException(
        'The backup schema version does not match its data.',
      );
    }
    createdAt = map['createdAt']?.toString();
    appVersion = map['appVersion']?.toString();
    reason = map['reason']?.toString();
    wasEnvelope = true;
  } else if (map.containsKey('attendance') ||
      map.containsKey('subjects') ||
      map.containsKey('versions')) {
    raw = map;
    schemaVersion = schemaVersionOf(raw);
    wasEnvelope = false;
  } else {
    throw const FormatException('That file is not a Summit backup.');
  }

  final migrated = migrateState(raw);
  return BackupContents(
    data: migrated,
    originalSchemaVersion: schemaVersion,
    createdAt: createdAt,
    appVersion: appVersion,
    reason: reason,
    wasEnvelope: wasEnvelope,
  );
}

String describeBackup(BackupContents contents) {
  final data = contents.data;
  int count(String key) => data[key] is List ? (data[key] as List).length : 0;
  final attendance = count('attendance');
  final duty = count('dutyLeaves');
  final subjects = count('subjects');
  return '$attendance attendance record${attendance == 1 ? '' : 's'} · '
      '$duty duty leave${duty == 1 ? '' : 's'} · '
      '$subjects subject${subjects == 1 ? '' : 's'}';
}

/// A folder-like place backups are written to. Implementations must never
/// expose partial files: writes replace the destination atomically when the
/// platform allows it.
abstract class BackupVault {
  Future<void> write(String fileName, String contents);
  Future<String?> read(String fileName);
  Future<List<String>> list();
  Future<void> delete(String fileName);
  Future<String> location();
}

/// Android public `Documents/Summit/Backups` through MediaStore.
///
/// Works without any storage permission on Android 10+ and survives app
/// uninstalls. On older Android the native side falls back to the app's
/// external files folder.
class AndroidMediaStoreVault implements BackupVault {
  static const MethodChannel _channel = MethodChannel('summit/backup');

  @override
  Future<void> write(String fileName, String contents) async {
    await _channel.invokeMethod<void>('write', {
      'name': fileName,
      'contents': contents,
    });
  }

  @override
  Future<String?> read(String fileName) =>
      _channel.invokeMethod<String>('read', {'name': fileName});

  @override
  Future<List<String>> list() async {
    final result = await _channel.invokeMethod<List<dynamic>>('list');
    return [for (final item in result ?? const <dynamic>[]) item.toString()];
  }

  @override
  Future<void> delete(String fileName) async {
    await _channel.invokeMethod<void>('delete', {'name': fileName});
  }

  @override
  Future<String> location() async {
    final value = await _channel.invokeMethod<String>('location');
    return value ?? 'Documents/Summit/Backups';
  }
}

class FileVault implements BackupVault {
  FileVault(this.directory, {this.locationLabel});
  final Directory directory;
  final String? locationLabel;

  File _file(String fileName) =>
      File('${directory.path}${Platform.pathSeparator}$fileName');

  @override
  Future<void> write(String fileName, String contents) async {
    await directory.create(recursive: true);
    final target = _file(fileName);
    final temp = File(
      '${directory.path}${Platform.pathSeparator}.$fileName.tmp',
    );
    await temp.writeAsString(contents, flush: true);
    try {
      await temp.rename(target.path);
    } catch (_) {
      if (await target.exists()) await target.delete();
      await temp.rename(target.path);
    }
  }

  @override
  Future<String?> read(String fileName) async {
    final file = _file(fileName);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<List<String>> list() async {
    if (!await directory.exists()) return const [];
    final names = <String>[];
    await for (final entity in directory.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.isEmpty
          ? ''
          : entity.uri.pathSegments.last;
      if (name.startsWith('summit-') && name.endsWith('.json')) {
        names.add(name);
      }
    }
    return names;
  }

  @override
  Future<void> delete(String fileName) async {
    final file = _file(fileName);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<String> location() async => locationLabel ?? directory.path;
}

/// Returns the platform's backup vault, or null where no file system backup
/// is possible (web).
Future<BackupVault?> createPlatformBackupVault() async {
  if (kIsWeb) return null;
  if (Platform.isAndroid) return AndroidMediaStoreVault();
  final documents = await getApplicationDocumentsDirectory();
  if (Platform.isIOS) {
    // The app's Documents folder is exposed in the Files app because
    // Info.plist sets UIFileSharingEnabled and LSSupportsOpeningDocumentsInPlace.
    return FileVault(
      Directory('${documents.path}${Platform.pathSeparator}Backups'),
      locationLabel: 'Files app → On My iPhone → Summit → Backups',
    );
  }
  final dir = Directory(
    '${documents.path}${Platform.pathSeparator}Summit'
    '${Platform.pathSeparator}Backups',
  );
  return FileVault(dir, locationLabel: dir.path);
}

class BackupService extends ChangeNotifier {
  BackupService(
    this.vault, {
    DateTime Function()? clock,
    Future<String> Function()? appVersionProvider,
  }) : _clock = clock ?? DateTime.now,
       _appVersionProvider = appVersionProvider ?? _readPlatformAppVersion;

  static const int maxDailyBackups = 30;

  final BackupVault vault;
  final DateTime Function() _clock;
  final Future<String> Function() _appVersionProvider;

  DateTime? lastBackupAt;
  String? lastBackupFile;
  String? lastBackupError;
  String? locationLabel;

  Future<void> _chain = Future.value();
  Map<String, dynamic>? _queuedAutoData;
  int _queuedAutoSchema = currentSchemaVersion;
  bool _autoQueued = false;
  String? _lastPrunedDay;
  String? _cachedAppVersion;

  static Future<String> _readPlatformAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return '${info.version}+${info.buildNumber}';
    } catch (_) {
      return 'unknown';
    }
  }

  Future<String> _appVersion() async =>
      _cachedAppVersion ??= await _appVersionProvider();

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String _stamp(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}${_two(t.month)}${_two(t.day)}'
      '-${_two(t.hour)}${_two(t.minute)}${_two(t.second)}';

  static String _day(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-${_two(t.month)}-${_two(t.day)}';

  static String _safe(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  String manualFileName({DateTime? now}) =>
      'summit-manual-${_stamp(now ?? _clock())}.json';

  String preUpdateFileName({required String fromVersion, DateTime? now}) =>
      'summit-pre-update-${_safe(fromVersion)}-${_stamp(now ?? _clock())}.json';

  String preMigrationFileName({
    required int fromSchema,
    int? toSchema,
    DateTime? now,
  }) =>
      'summit-pre-migration-v$fromSchema-to-v${toSchema ?? currentSchemaVersion}'
      '-${_stamp(now ?? _clock())}.json';

  String preRestoreFileName({DateTime? now}) =>
      'summit-pre-restore-${_stamp(now ?? _clock())}.json';

  String recoverySnapshotFileName({
    String reason = 'recovery',
    DateTime? now,
  }) => 'summit-${_safe(reason)}-${_stamp(now ?? _clock())}.json';

  String rawRecoveryFileName({String reason = 'recovery', DateTime? now}) =>
      'summit-${_safe(reason)}-${_stamp(now ?? _clock())}.txt';

  Future<String> _currentLocation() async {
    try {
      locationLabel = await vault.location();
    } catch (_) {
      // Keep any previously known location.
    }
    return locationLabel ?? '';
  }

  /// Loads the backup status shown in the UI without writing anything.
  Future<void> refresh() async {
    try {
      await _currentLocation();
      final latest = await vault.read('summit-latest.json');
      if (latest != null) {
        final decoded = jsonDecode(latest);
        if (decoded is Map) {
          final created = decoded['createdAt'];
          if (created is String) {
            lastBackupAt = DateTime.tryParse(created)?.toLocal();
          }
          lastBackupFile = 'summit-latest.json';
        }
      }
      lastBackupError = null;
      notifyListeners();
    } catch (error) {
      // No backup channel in a widget background engine, or no folder access
      // yet. This is not a user-visible failure.
      debugPrint('Backup refresh skipped: $error');
    }
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _chain = _chain.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  /// Completes when every queued backup write has finished.
  Future<void> flush() => _chain;

  void _recordFailure(Object error) {
    lastBackupError = error.toString();
    debugPrint('Backup failed: $error');
    notifyListeners();
  }

  Future<String> _encodeEnvelope(
    Map<String, dynamic> data,
    int schemaVersion,
    String reason,
  ) async {
    final envelope = <String, dynamic>{
      'format': backupFormat,
      'backupFormat': backupFormatVersion,
      'schemaVersion': schemaVersion,
      'appVersion': await _appVersion(),
      'createdAt': _clock().toUtc().toIso8601String(),
      'reason': reason,
      'data': data,
    };
    return const JsonEncoder.withIndent('  ').convert(envelope);
  }

  Future<BackupWriteResult> _writeEnvelopeFile({
    required String fileName,
    required Map<String, dynamic> data,
    required int schemaVersion,
    required String reason,
  }) async {
    final encoded = await _encodeEnvelope(data, schemaVersion, reason);
    await vault.write(fileName, encoded);
    final location = await _currentLocation();
    return BackupWriteResult(
      fileName: fileName,
      location: location,
      savedAt: _clock(),
    );
  }

  /// Queues an automatic backup. Calls made while a write is in flight are
  /// coalesced so only the latest state is written next.
  void scheduleAutoBackup(
    Map<String, dynamic> data, {
    int schemaVersion = currentSchemaVersion,
  }) {
    _queuedAutoData = data;
    _queuedAutoSchema = schemaVersion;
    if (_autoQueued) return;
    _autoQueued = true;
    _enqueue<void>(() async {
      while (_autoQueued) {
        _autoQueued = false;
        final pending = _queuedAutoData;
        final schema = _queuedAutoSchema;
        _queuedAutoData = null;
        if (pending == null) continue;
        try {
          await _writeAuto(pending, schema);
        } catch (error) {
          _recordFailure(error);
        }
      }
    });
  }

  Future<void> _writeAuto(Map<String, dynamic> data, int schemaVersion) async {
    final now = _clock();
    final day = _day(now);
    final result = await _writeEnvelopeFile(
      fileName: 'summit-latest.json',
      data: data,
      schemaVersion: schemaVersion,
      reason: 'auto',
    );
    await _writeEnvelopeFile(
      fileName: 'summit-$day.json',
      data: data,
      schemaVersion: schemaVersion,
      reason: 'auto',
    );
    lastBackupAt = result.savedAt;
    lastBackupFile = result.fileName;
    lastBackupError = null;
    try {
      await _pruneDailyIfNeeded(day);
    } catch (error) {
      debugPrint('Backup pruning skipped: $error');
    }
    notifyListeners();
  }

  static final RegExp _dailyPattern = RegExp(
    r'^summit-\d{4}-\d{2}-\d{2}\.json$',
  );

  Future<void> _pruneDailyIfNeeded(String today) async {
    if (_lastPrunedDay == today) return;
    _lastPrunedDay = today;
    final names = await vault.list();
    final daily = names.where(_dailyPattern.hasMatch).toList()..sort();
    final excess = daily.length - maxDailyBackups;
    if (excess <= 0) return;
    for (final name in daily.take(excess)) {
      await vault.delete(name);
    }
  }

  /// Writes a named backup (manual, pre-update, pre-migration, pre-restore).
  /// Returns null when the write failed; [lastBackupError] has the reason.
  Future<BackupWriteResult?> writeSnapshot({
    required String fileName,
    required Map<String, dynamic> data,
    required int schemaVersion,
    required String reason,
  }) async {
    try {
      return await _enqueue(() async {
        final result = await _writeEnvelopeFile(
          fileName: fileName,
          data: data,
          schemaVersion: schemaVersion,
          reason: reason,
        );
        lastBackupAt = result.savedAt;
        lastBackupFile = result.fileName;
        lastBackupError = null;
        notifyListeners();
        return result;
      });
    } catch (error) {
      _recordFailure(error);
      return null;
    }
  }

  /// Stores text exactly as received (e.g. unreadable saved data) so it is
  /// never lost, even when it cannot be parsed as a backup envelope.
  Future<String?> writeRawRecovery(String fileName, String raw) async {
    try {
      return await _enqueue(() async {
        await vault.write(fileName, raw);
        await _currentLocation();
        notifyListeners();
        return fileName;
      });
    } catch (error) {
      _recordFailure(error);
      return null;
    }
  }

  List<String> _candidateOrder(List<String> names) {
    final remaining = names
        .where((n) => n.startsWith('summit-') && n.endsWith('.json'))
        .toSet();
    int newestFirst(String a, String b) => b.compareTo(a);
    final ordered = <String>[];
    if (remaining.remove('summit-latest.json')) {
      ordered.add('summit-latest.json');
    }
    final daily = remaining.where(_dailyPattern.hasMatch).toList()
      ..sort(newestFirst);
    ordered.addAll(daily);
    remaining.removeAll(daily);
    final rest = remaining.toList()..sort(newestFirst);
    ordered.addAll(rest);
    return ordered;
  }

  BackupCandidate? _inspectCandidate(String fileName, String source) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      if (map['format'] != backupFormat) return null;
      if (map['data'] is! Map) return null;
      return BackupCandidate(
        fileName: fileName,
        source: source,
        schemaVersion: (map['schemaVersion'] as num?)?.toInt() ?? 1,
        createdAt: map['createdAt']?.toString(),
        appVersion: map['appVersion']?.toString(),
        reason: map['reason']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Most recent readable backup, preferring latest, then daily snapshots.
  Future<BackupCandidate?> latestCandidate() async {
    try {
      final names = await vault.list();
      for (final name in _candidateOrder(names)) {
        final source = await vault.read(name);
        if (source == null) continue;
        final candidate = _inspectCandidate(name, source);
        if (candidate != null) return candidate;
      }
    } catch (error) {
      debugPrint('Could not read backups: $error');
    }
    return null;
  }
}
