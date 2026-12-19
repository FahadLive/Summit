import 'dart:math';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import '../config/app_config.dart';
import '../data/backup_service.dart';
import '../data/local_store.dart';
import '../data/state_migrations.dart';
import '../models/app_models.dart';
import '../services/app_version.dart';

enum LoadFailureKind {
  corrupt,
  migrationFailed,
  newerVersion,
  backupsFound,
  unexpected,
}

class LoadFailure {
  const LoadFailure({
    required this.kind,
    required this.message,
    this.raw,
    this.foundSchema,
    this.supportedSchema = currentSchemaVersion,
    this.backupCandidate,
  });
  final LoadFailureKind kind;
  final String message;
  final String? raw;
  final int? foundSchema;
  final int supportedSchema;
  final BackupCandidate? backupCandidate;
}

class UpdateNotice {
  const UpdateNotice({
    required this.fromVersion,
    required this.toVersion,
    required this.createdAt,
    required this.backupSaved,
    this.backupFile,
    this.backupLocation,
  });
  final String fromVersion;
  final String toVersion;
  final String createdAt;
  final bool backupSaved;
  final String? backupFile;
  final String? backupLocation;

  Map<String, dynamic> toJson() => {
    'fromVersion': fromVersion,
    'toVersion': toVersion,
    'createdAt': createdAt,
    'backupSaved': backupSaved,
    'backupFile': backupFile,
    'backupLocation': backupLocation,
  };

  static UpdateNotice? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final from = json['fromVersion']?.toString();
    final to = json['toVersion']?.toString();
    if (from == null || to == null) return null;
    return UpdateNotice(
      fromVersion: from,
      toVersion: to,
      createdAt:
          json['createdAt']?.toString() ??
          DateTime.now().toUtc().toIso8601String(),
      backupSaved: json['backupSaved'] == true,
      backupFile: json['backupFile']?.toString(),
      backupLocation: json['backupLocation']?.toString(),
    );
  }
}

class _ParsedState {
  const _ParsedState({
    required this.goal,
    required this.subjects,
    required this.timetableVersions,
    required this.dayOverrides,
    required this.attendance,
    required this.dutyLeaves,
    required this.dutyTags,
    required this.reminderEnabled,
    required this.syllabusEnabled,
    required this.syllabusCourses,
    required this.classCoverages,
  });
  final double goal;
  final List<Subject> subjects;
  final List<TimetableVersion> timetableVersions;
  final Map<String, List<LectureSlot>> dayOverrides;
  final Map<String, AttendanceEntry> attendance;
  final List<DutyLeave> dutyLeaves;
  final List<String> dutyTags;
  final Map<String, bool> reminderEnabled;
  final bool syllabusEnabled;
  final List<SyllabusCourse> syllabusCourses;
  final List<ClassCoverage> classCoverages;
}

class AppController extends ChangeNotifier {
  AppController(this._store, {AppVersionProvider? versionProvider})
    : _versionProvider = versionProvider ?? readPlatformAppVersion;

  final LocalStore _store;
  final AppVersionProvider _versionProvider;
  bool loading = true;
  LoadFailure? loadFailure;
  UpdateNotice? updateNotice;
  bool _blockWrites = false;
  AppVersionInfo? _cachedVersionInfo;
  bool _versionLoaded = false;
  BackupService? _listenedBackup;
  VoidCallback? _backupListener;

  BackupService? get backupService => _store.backupService;

  double goal = AppConfig.defaultGoal;
  List<Subject> subjects = [];
  List<TimetableVersion> timetableVersions = [];
  // Dates with a hand-edited schedule. A key present with an empty list means
  // "no classes that day"; a missing key means "follow the weekly timetable".
  Map<String, List<LectureSlot>> dayOverrides = {};
  Map<String, AttendanceEntry> attendance = {};
  List<DutyLeave> dutyLeaves = [];
  List<String> dutyTags = List<String>.from(AppConfig.defaultTags);
  Map<String, bool> reminderEnabled = {
    '12:45': true,
    '17:00': true,
    '21:30': true,
  };

  bool syllabusEnabled = true;
  List<SyllabusCourse> syllabusCourses = [];
  List<ClassCoverage> classCoverages = [];

  /// Re-reads saved data, e.g. after the widget changed attendance.
  Future<void> reload() => initialize();

  Future<AppVersionInfo?> _resolveVersionInfo() async {
    if (_versionLoaded) return _cachedVersionInfo;
    _versionLoaded = true;
    try {
      _cachedVersionInfo = await _versionProvider();
    } catch (error) {
      debugPrint('Could not read app version: $error');
      _cachedVersionInfo = null;
    }
    return _cachedVersionInfo;
  }

  void _onBackupChanged() {
    if (!loading && loadFailure == null) notifyListeners();
  }

  void _attachBackupListener(BackupService? backup) {
    if (backup == null || identical(_listenedBackup, backup)) return;
    if (_listenedBackup != null && _backupListener != null) {
      _listenedBackup!.removeListener(_backupListener!);
    }
    _backupListener = _onBackupChanged;
    _listenedBackup = backup;
    backup.addListener(_backupListener!);
  }

  @override
  void dispose() {
    if (_listenedBackup != null && _backupListener != null) {
      _listenedBackup!.removeListener(_backupListener!);
    }
    super.dispose();
  }

  void _blockFailure(
    LoadFailureKind kind,
    String message, {
    String? raw,
    int? foundSchema,
    BackupCandidate? candidate,
  }) {
    _blockWrites = true;
    loadFailure = LoadFailure(
      kind: kind,
      message: message,
      raw: raw,
      foundSchema: foundSchema,
      backupCandidate: candidate,
    );
  }

  Future<void> initialize() async {
    loadFailure = null;
    updateNotice = null;
    _blockWrites = false;
    try {
      await _initialize();
    } catch (error, stack) {
      debugPrint('Summit initialize failed: $error\n$stack');
      _blockFailure(
        LoadFailureKind.unexpected,
        'Summit could not load its saved data: $error',
      );
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> _initialize() async {
    final backup = await _store.ensureBackupService();
    if (backup != null) await backup.refresh();

    final versionInfo = await _resolveVersionInfo();
    final currentVersionId = versionInfo?.id;
    final previousVersionId = await _store.getLastSeenVersion();
    final versionChanged =
        currentVersionId != null &&
        previousVersionId != null &&
        previousVersionId != currentVersionId;

    // A notice saved by an earlier run (or by the widget background engine)
    // is shown again until the user dismisses it.
    updateNotice = UpdateNotice.fromJson(
      await _store.getPendingUpdateNotice(),
    );

    final raw = await _store.loadRaw();
    if (raw == null) {
      BackupCandidate? candidate;
      if (backup != null) candidate = await backup.latestCandidate();
      if (candidate != null) {
        _blockFailure(
          LoadFailureKind.backupsFound,
          'No active data was found, but Summit found a backup.',
          candidate: candidate,
        );
        return;
      }
      _seedDefaults();
      await _loadBundledSyllabusIfEmpty();
      _blockWrites = false;
      await _persist();
      if (versionInfo != null) {
        await _store.setLastSeenVersion(versionInfo.id);
      }
      _attachBackupListener(backup);
      return;
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      await _preserveUnreadableRaw(
        raw,
        reason: versionChanged ? 'pre-update' : 'corrupt-data',
      );
      _blockFailure(
        LoadFailureKind.corrupt,
        'Saved data is not valid JSON. Summit has not changed anything.',
        raw: raw,
      );
      return;
    }
    if (decoded is! Map) {
      await _preserveUnreadableRaw(
        raw,
        reason: versionChanged ? 'pre-update' : 'corrupt-data',
      );
      _blockFailure(
        LoadFailureKind.corrupt,
        'Saved data is not a JSON object. Summit has not changed anything.',
        raw: raw,
      );
      return;
    }
    final rawMap = Map<String, dynamic>.from(decoded);
    final int originalSchema;
    try {
      originalSchema = schemaVersionOf(rawMap);
    } on StateCorruptException catch (error) {
      await _preserveUnreadableRaw(raw, reason: 'corrupt-data');
      _blockFailure(
        LoadFailureKind.corrupt,
        '${error.message} Summit has not changed anything.',
        raw: raw,
      );
      return;
    }
    if (originalSchema > currentSchemaVersion) {
      _blockFailure(
        LoadFailureKind.newerVersion,
        SchemaTooNewException(
          originalSchema,
          currentSchemaVersion,
        ).toString(),
        raw: raw,
        foundSchema: originalSchema,
      );
      return;
    }
    if (originalSchema < 1) {
      _blockFailure(
        LoadFailureKind.corrupt,
        'Invalid format version in saved data ($originalSchema). '
        'Summit has not changed anything.',
        raw: raw,
      );
      return;
    }

    final needsMigration = originalSchema < currentSchemaVersion;
    final needsSafetySnapshot = needsMigration || versionChanged;
    if (needsSafetySnapshot) {
      final reason = versionChanged ? 'pre-update' : 'pre-migration';
      // Keep a copy inside SharedPreferences first: this works even when the
      // backup folder channel is unavailable (e.g. widget background engine).
      await _store.saveRecoverySlot(raw: raw, reason: reason);
      BackupWriteResult? snapshot;
      if (backup != null) {
        final fileName = versionChanged
            ? backup.preUpdateFileName(fromVersion: previousVersionId)
            : backup.preMigrationFileName(fromSchema: originalSchema);
        snapshot = await backup.writeSnapshot(
          fileName: fileName,
          data: rawMap,
          schemaVersion: originalSchema,
          reason: reason,
        );
      }
      if (versionChanged) {
        updateNotice = UpdateNotice(
          fromVersion: previousVersionId,
          toVersion: currentVersionId,
          createdAt: DateTime.now().toUtc().toIso8601String(),
          backupSaved: snapshot != null,
          backupFile: snapshot?.fileName,
          backupLocation: snapshot?.location ?? backup?.locationLabel,
        );
        await _store.setPendingUpdateNotice(updateNotice!.toJson());
      }
    }

    final Map<String, dynamic> migrated;
    try {
      migrated = migrateState(rawMap);
    } on SchemaTooNewException catch (error) {
      _blockFailure(
        LoadFailureKind.newerVersion,
        error.toString(),
        raw: raw,
        foundSchema: error.found,
      );
      return;
    } on StateMigrationException catch (error) {
      _blockFailure(
        LoadFailureKind.migrationFailed,
        'Summit could not safely upgrade saved data from format '
        '${error.fromVersion}. Nothing was overwritten.',
        raw: raw,
        foundSchema: originalSchema,
      );
      return;
    } on StateCorruptException catch (error) {
      _blockFailure(
        LoadFailureKind.corrupt,
        '${error.message} Summit has not changed anything.',
        raw: raw,
      );
      return;
    }

    final _ParsedState parsed;
    try {
      parsed = _parseStateData(migrated);
    } catch (error) {
      _blockFailure(
        LoadFailureKind.corrupt,
        'Saved data has an unexpected shape: $error. '
        'Nothing was overwritten.',
        raw: raw,
      );
      return;
    }
    _applyState(parsed);
    _blockWrites = false;
    final seededSyllabus = await _loadBundledSyllabusIfEmpty();
    if (versionInfo != null) {
      await _store.setLastSeenVersion(versionInfo.id);
    }
    if (needsMigration || versionChanged || seededSyllabus) {
      await _persist();
    }
    _attachBackupListener(backup);
  }

  Future<void> _preserveUnreadableRaw(
    String raw, {
    required String reason,
  }) async {
    await _store.saveRecoverySlot(raw: raw, reason: reason);
    final backup = await _store.ensureBackupService();
    if (backup != null) {
      await backup.writeRawRecovery(
        backup.rawRecoveryFileName(reason: reason),
        raw,
      );
    }
  }

  Future<bool> _loadBundledSyllabusIfEmpty() async {
    if (syllabusCourses.isNotEmpty) return false;
    try {
      final bundled = await rootBundle.loadString('assets/s6_syllabus.json');
      _mergeSyllabusJson(jsonDecode(bundled) as Map<String, dynamic>);
      return syllabusCourses.isNotEmpty;
    } catch (_) {
      /* The app remains usable if the optional syllabus seed is unavailable. */
      return false;
    }
  }

  void _seedDefaults() {
    goal = AppConfig.defaultGoal;
    subjects = [
      for (var i = 0; i < AppConfig.defaultSubjects.length; i++)
        Subject(id: 'subject_$i', name: AppConfig.defaultSubjects[i]),
    ];
    timetableVersions = [
      TimetableVersion(
        effectiveFrom: dateKey(dateOnly(DateTime.now())),
        weeklySlots: createDefaultWeeklySlots(subjects),
        subjectNames: {for (final s in subjects) s.id: s.name},
      ),
    ];
    dayOverrides = {};
    attendance = {};
    dutyLeaves = [];
    dutyTags = List<String>.from(AppConfig.defaultTags);
    reminderEnabled = {'12:45': true, '17:00': true, '21:30': true};
    syllabusEnabled = true;
    syllabusCourses = [];
    classCoverages = [];
  }

  _ParsedState _parseStateData(Map<String, dynamic> data) {
    final parsedGoal = (data['goal'] as num?)?.toDouble() ?? AppConfig.defaultGoal;
    var parsedSubjects = (data['subjects'] as List? ?? [])
        .map((e) => Subject.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    var parsedVersions = (data['versions'] as List? ?? [])
        .map((e) => TimetableVersion.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final parsedOverrides = <String, List<LectureSlot>>{};
    final overrides = data['dayOverrides'];
    if (overrides is Map) {
      for (final entry in overrides.entries) {
        parsedOverrides[entry.key.toString()] = [
          for (final raw in (entry.value as List? ?? const []))
            LectureSlot.fromJson(Map<String, dynamic>.from(raw as Map)),
        ];
      }
    }
    final parsedAttendance = {
      for (final e in (data['attendance'] as List? ?? []).map(
        (e) => AttendanceEntry.fromJson(Map<String, dynamic>.from(e as Map)),
      ))
        e.id: e,
    };
    final parsedDutyLeaves = (data['dutyLeaves'] as List? ?? [])
        .map((e) => DutyLeave.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final parsedDutyTags = data['dutyTags'] == null
        ? List<String>.from(AppConfig.defaultTags)
        : List<String>.from(data['dutyTags'] as List);
    final parsedReminder = data['reminderEnabled'] == null
        ? <String, bool>{'12:45': true, '17:00': true, '21:30': true}
        : Map<String, bool>.from(data['reminderEnabled'] as Map);
    final parsedSyllabusEnabled = data['syllabusEnabled'] as bool? ?? true;
    final parsedCourses = (data['syllabusCourses'] as List? ?? const [])
        .map(
          (e) => SyllabusCourse.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
    final parsedCoverages = (data['classCoverages'] as List? ?? const [])
        .map(
          (e) => ClassCoverage.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
    if (parsedSubjects.isEmpty) {
      parsedSubjects = [Subject(id: 'subject_0', name: 'New subject')];
    }
    if (parsedVersions.isEmpty) {
      parsedVersions = [
        TimetableVersion(
          effectiveFrom: dateKey(dateOnly(DateTime.now())),
          weeklySlots: createDefaultWeeklySlots(parsedSubjects),
          subjectNames: {for (final s in parsedSubjects) s.id: s.name},
        ),
      ];
    }
    return _ParsedState(
      goal: parsedGoal,
      subjects: parsedSubjects,
      timetableVersions: parsedVersions,
      dayOverrides: parsedOverrides,
      attendance: parsedAttendance,
      dutyLeaves: parsedDutyLeaves,
      dutyTags: parsedDutyTags,
      reminderEnabled: parsedReminder,
      syllabusEnabled: parsedSyllabusEnabled,
      syllabusCourses: parsedCourses,
      classCoverages: parsedCoverages,
    );
  }

  void _applyState(_ParsedState state) {
    goal = state.goal;
    subjects = state.subjects;
    timetableVersions = state.timetableVersions;
    dayOverrides = state.dayOverrides;
    attendance = state.attendance;
    dutyLeaves = state.dutyLeaves;
    dutyTags = state.dutyTags;
    reminderEnabled = state.reminderEnabled;
    syllabusEnabled = state.syllabusEnabled;
    syllabusCourses = state.syllabusCourses;
    classCoverages = state.classCoverages;
  }

  Map<String, dynamic> _toJson() => {
    'schemaVersion': currentSchemaVersion,
    'goal': goal,
    'subjects': subjects.map((e) => e.toJson()).toList(),
    'versions': timetableVersions.map((e) => e.toJson()).toList(),
    'dayOverrides': {
      for (final entry in dayOverrides.entries)
        entry.key: entry.value.map((e) => e.toJson()).toList(),
    },
    'attendance': attendance.values.map((e) => e.toJson()).toList(),
    'dutyLeaves': dutyLeaves.map((e) => e.toJson()).toList(),
    'dutyTags': dutyTags,
    'reminderEnabled': reminderEnabled,
    'syllabusEnabled': syllabusEnabled,
    'syllabusCourses': syllabusCourses.map((e) => e.toJson()).toList(),
    'classCoverages': classCoverages.map((e) => e.toJson()).toList(),
  };

  Future<void> _persist() async {
    if (_blockWrites) return;
    await _store.save(_toJson());
  }

  // Backup, restore and update safety ---------------------------------------

  /// Encodes the current state in the backup envelope, for sharing manually.
  String exportBackupJson({String reason = 'manual'}) {
    final data = _toJson();
    final version = _cachedVersionInfo?.id ?? 'unknown';
    return const JsonEncoder.withIndent('  ').convert({
      'format': backupFormat,
      'backupFormat': backupFormatVersion,
      'schemaVersion': currentSchemaVersion,
      'appVersion': version,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'reason': reason,
      'data': data,
    });
  }

  Future<BackupWriteResult?> backUpNow() async {
    if (loadFailure != null) return null;
    final backup = await _store.ensureBackupService();
    if (backup == null) return null;
    _attachBackupListener(backup);
    return backup.writeSnapshot(
      fileName: backup.manualFileName(),
      data: _toJson(),
      schemaVersion: currentSchemaVersion,
      reason: 'manual',
    );
  }

  Future<BackupCandidate?> latestBackupCandidate() async {
    final backup = await _store.ensureBackupService();
    if (backup == null) return null;
    return backup.latestCandidate();
  }

  /// Restores the newest readable backup. Returns an error message, or null on
  /// success.
  Future<String?> restoreLatestBackup() async {
    final backup = await _store.ensureBackupService();
    if (backup == null) {
      return 'Automatic file backups are not available on this platform.';
    }
    final candidate = await backup.latestCandidate();
    if (candidate == null) {
      return 'No readable backup was found in '
          '${backup.locationLabel ?? 'the backup folder'}.';
    }
    try {
      await restoreFromSource(candidate.source);
      return null;
    } on SchemaTooNewException catch (error) {
      return error.toString();
    } on StateCorruptException catch (error) {
      return error.message;
    } on StateMigrationException catch (error) {
      return error.toString();
    } on FormatException catch (error) {
      return error.message;
    } catch (error) {
      return 'Restore failed: $error';
    }
  }

  /// Replaces current state with the backup in [source]. Current data is
  /// snapshotted first. Throws on invalid or incompatible backups.
  Future<void> restoreFromSource(String source) async {
    if (loadFailure?.kind == LoadFailureKind.newerVersion) {
      throw SchemaTooNewException(
        loadFailure?.foundSchema ?? currentSchemaVersion + 1,
        currentSchemaVersion,
      );
    }
    final contents = decodeBackupSource(source);
    final parsed = _parseStateData(contents.data);

    final currentRaw = await _store.loadRaw();
    if (currentRaw != null && currentRaw.trim().isNotEmpty) {
      await _store.saveRecoverySlot(raw: currentRaw, reason: 'pre-restore');
      final backup = await _store.ensureBackupService();
      if (backup != null) {
        Map<String, dynamic>? currentMap;
        var currentSchema = currentSchemaVersion;
        try {
          final decoded = jsonDecode(currentRaw);
          if (decoded is Map) {
            currentMap = Map<String, dynamic>.from(decoded);
            currentSchema = schemaVersionOf(currentMap);
          }
        } catch (_) {}
        if (currentMap != null) {
          await backup.writeSnapshot(
            fileName: backup.preRestoreFileName(),
            data: currentMap,
            schemaVersion: currentSchema,
            reason: 'pre-restore',
          );
        } else {
          await backup.writeRawRecovery(
            backup.rawRecoveryFileName(reason: 'pre-restore'),
            currentRaw,
          );
        }
      }
    }

    _applyState(parsed);
    loadFailure = null;
    _blockWrites = false;
    loading = false;
    final versionInfo = await _resolveVersionInfo();
    if (versionInfo != null) {
      await _store.setLastSeenVersion(versionInfo.id);
    }
    await _persist();
    _attachBackupListener(_store.backupService);
    notifyListeners();
  }

  /// Starts with default data after a load problem. The unreadable or
  /// incompatible data is preserved first. Never allowed when the data comes
  /// from a newer app version.
  Future<void> startFreshAfterFailure() async {
    final failure = loadFailure;
    if (failure?.kind == LoadFailureKind.newerVersion) return;
    final raw = failure?.raw;
    if (raw != null && raw.trim().isNotEmpty) {
      final reason = 'before-fresh-start';
      await _store.saveRecoverySlot(raw: raw, reason: reason);
      final backup = await _store.ensureBackupService();
      if (backup != null) {
        Map<String, dynamic>? rawMap;
        var schema = currentSchemaVersion;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            rawMap = Map<String, dynamic>.from(decoded);
            schema = schemaVersionOf(rawMap);
          }
        } catch (_) {}
        if (rawMap != null &&
            schema >= 1 &&
            schema <= currentSchemaVersion) {
          await backup.writeSnapshot(
            fileName: backup.recoverySnapshotFileName(reason: reason),
            data: rawMap,
            schemaVersion: schema,
            reason: reason,
          );
        } else {
          await backup.writeRawRecovery(
            backup.rawRecoveryFileName(reason: reason),
            raw,
          );
        }
      }
    }
    _seedDefaults();
    await _loadBundledSyllabusIfEmpty();
    loadFailure = null;
    _blockWrites = false;
    loading = false;
    final versionInfo = await _resolveVersionInfo();
    if (versionInfo != null) {
      await _store.setLastSeenVersion(versionInfo.id);
    }
    await _persist();
    _attachBackupListener(_store.backupService);
    notifyListeners();
  }

  Future<void> dismissUpdateNotice() async {
    if (updateNotice == null) return;
    updateNotice = null;
    await _store.clearPendingUpdateNotice();
    notifyListeners();
  }

  String newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(9999)}';

  TimetableVersion versionFor(DateTime date) {
    final key = dateKey(date);
    final eligible =
        timetableVersions
            .where((v) => v.effectiveFrom.compareTo(key) <= 0)
            .toList()
          ..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
    return eligible.isEmpty ? timetableVersions.first : eligible.last;
  }

  List<LectureSlot> slotsFor(DateTime date) {
    final override = dayOverrides[dateKey(date)];
    if (override != null) return List.unmodifiable(override);
    return templateSlotsFor(date);
  }

  /// The weekly schedule for [date], ignoring any single-day override.
  List<LectureSlot> templateSlotsFor(DateTime date) {
    final key = dateKey(date);
    final hasVersion = timetableVersions.any(
      (v) => v.effectiveFrom.compareTo(key) <= 0,
    );
    if (!hasVersion) return const [];
    return List.unmodifiable(
      versionFor(date).weeklySlots['${date.weekday}'] ?? const [],
    );
  }

  bool hasDayOverride(DateTime date) => dayOverrides.containsKey(dateKey(date));

  int _compareSlots(LectureSlot a, LectureSlot b) {
    final byStart = a.startMinute.compareTo(b.startMinute);
    if (byStart != 0) return byStart;
    final byEnd = a.endMinute.compareTo(b.endMinute);
    if (byEnd != 0) return byEnd;
    return a.subjectId.compareTo(b.subjectId);
  }

  /// Content equality only: slot IDs are deliberately ignored so a lecture
  /// that was removed and re-added still matches its weekly counterpart and
  /// keeps its attendance link.
  bool _sameSchedule(List<LectureSlot> a, List<LectureSlot> b) {
    if (a.length != b.length) return false;
    final left = [...a]..sort(_compareSlots);
    final right = [...b]..sort(_compareSlots);
    for (var i = 0; i < left.length; i++) {
      if (left[i].subjectId != right[i].subjectId ||
          left[i].startMinute != right[i].startMinute ||
          left[i].endMinute != right[i].endMinute) {
        return false;
      }
    }
    return true;
  }

  Subject? subjectById(String id) {
    for (final s in subjects) {
      if (s.id == id) return s;
    }
    return null;
  }

  String subjectName(String id) => subjectById(id)?.name ?? 'Archived subject';
  String subjectNameAt(DateTime date, String id) =>
      versionFor(date).subjectNames[id] ?? subjectName(id);
  AttendanceEntry? entryFor(DateTime date, String slotId) =>
      attendance['${dateKey(date)}|$slotId'];

  List<LectureSlot> unmarkedSlotsFor(DateTime date) =>
      slotsFor(date).where((s) => entryFor(date, s.id) == null).toList();

  Future<void> saveSubject({String? id, required String name}) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final index = subjects.indexWhere((s) => s.id == id);
    if (index >= 0) {
      subjects[index] = subjects[index].copyWith(name: clean, archived: false);
    } else {
      subjects = [...subjects, Subject(id: newId('subject'), name: clean)];
    }
    final today = dateKey(dateOnly(DateTime.now()));
    final current = versionFor(DateTime.now());
    final names = Map<String, String>.from(current.subjectNames)
      ..addEntries(subjects.map((s) => MapEntry(s.id, s.name)));
    timetableVersions.removeWhere((v) => v.effectiveFrom == today);
    timetableVersions.add(
      TimetableVersion(
        effectiveFrom: today,
        weeklySlots: current.weeklySlots,
        subjectNames: names,
      ),
    );
    timetableVersions.sort(
      (a, b) => a.effectiveFrom.compareTo(b.effectiveFrom),
    );
    await _persist();
    notifyListeners();
  }

  bool canDeleteSubject(String id) {
    final today = dateKey(dateOnly(DateTime.now()));
    // Past timetable versions keep their own subject-name snapshots, so they do not
    // prevent deleting a subject that is no longer scheduled from today onward.
    final usedInTimetable = timetableVersions
        .where((v) => v.effectiveFrom.compareTo(today) >= 0)
        .any(
          (v) => v.weeklySlots.values
              .expand((e) => e)
              .any((slot) => slot.subjectId == id),
        );
    final usedInAttendance = attendance.values.any(
      (entry) => entry.subjectId == id,
    );
    final usedInDutyLeave = dutyLeaves.any((leave) => leave.subjectId == id);
    final usedInSyllabus =
        syllabusCourses.any((course) => course.subjectId == id) ||
        classCoverages.any((coverage) => coverage.subjectId == id);
    final usedInOverrides = dayOverrides.values
        .expand((slots) => slots)
        .any((slot) => slot.subjectId == id);
    return !usedInTimetable &&
        !usedInAttendance &&
        !usedInDutyLeave &&
        !usedInSyllabus &&
        !usedInOverrides;
  }

  Future<bool> deleteSubject(String id) async {
    if (!canDeleteSubject(id)) return false;
    subjects = subjects.where((s) => s.id != id).toList();
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> archiveSubject(String id) async {
    final used = timetableVersions.any(
      (v) =>
          v.weeklySlots.values.expand((e) => e).any((s) => s.subjectId == id),
    );
    subjects = subjects
        .map((s) => s.id == id ? s.copyWith(archived: true) : s)
        .toList();
    if (used) {
      /* Historical schedules intentionally retain archived subject IDs. */
    }
    await _persist();
    notifyListeners();
  }

  Future<void> saveWeeklySchedule(
    Map<int, List<LectureSlot>> slots,
    DateTime effectiveFrom,
  ) async {
    final map = {
      for (final day in [1, 2, 3, 4, 5, 6, 7])
        '$day': List<LectureSlot>.from(slots[day] ?? const []),
    };
    final key = dateKey(effectiveFrom);
    timetableVersions.removeWhere((v) => v.effectiveFrom == key);
    final names = {for (final s in subjects) s.id: s.name};
    timetableVersions.add(
      TimetableVersion(
        effectiveFrom: key,
        weeklySlots: map,
        subjectNames: names,
      ),
    );
    timetableVersions.sort(
      (a, b) => a.effectiveFrom.compareTo(b.effectiveFrom),
    );
    _pruneTemplateRecords(slots);
    await _persist();
    notifyListeners();
  }

  // Single-day overrides -----------------------------------------------------

  /// What would be removed if [draft] became this day's schedule.
  DayScheduleImpact dayScheduleImpact(DateTime date, List<LectureSlot> draft) =>
      _impactFor(date, _resultingSlots(date, draft));

  List<LectureSlot> _resultingSlots(DateTime date, List<LectureSlot> draft) {
    final ordered = [...draft]..sort(_compareSlots);
    final template = templateSlotsFor(date);
    return _sameSchedule(ordered, template) ? template : ordered;
  }

  /// Stores a hand-edited schedule for one date and removes records that no
  /// longer match it. Returns true when an override was stored, false when the
  /// draft matched the weekly template and the day was returned to normal.
  Future<bool> saveDayOverride(DateTime date, List<LectureSlot> draft) async {
    final key = dateKey(date);
    final ordered = [...draft]..sort(_compareSlots);
    final template = templateSlotsFor(date);
    final matchesTemplate = _sameSchedule(ordered, template);
    if (matchesTemplate) {
      dayOverrides.remove(key);
    } else {
      dayOverrides[key] = List<LectureSlot>.unmodifiable(ordered);
    }
    _pruneDayRecords(key, matchesTemplate ? template : ordered);
    await _persist();
    notifyListeners();
    return !matchesTemplate;
  }

  Future<void> resetDayOverride(DateTime date) async {
    final key = dateKey(date);
    if (!dayOverrides.containsKey(key)) return;
    dayOverrides.remove(key);
    _pruneDayRecords(key, templateSlotsFor(date));
    await _persist();
    notifyListeners();
  }

  /// Copies the latest weekly timetable to a range of previous dates.
  ///
  /// Each destination date receives the schedule for its own weekday.
  /// Existing attendance records are deliberately left untouched.
  Future<int> copyCurrentTimetableToDates(DateTime start, DateTime end) async {
    final today = dateOnly(DateTime.now());
    var first = dateOnly(start);
    var last = dateOnly(end);

    if (first.isAfter(last)) {
      final temp = first;
      first = last;
      last = temp;
    }

    // This operation is specifically for previous dates.
    if (!last.isBefore(today)) {
      throw ArgumentError('Select dates before today.');
    }

    if (timetableVersions.isEmpty) return 0;

    final currentVersion = versionFor(today);
    var copiedDays = 0;

    for (
      var date = first;
      !date.isAfter(last);
      date = date.add(const Duration(days: 1))
    ) {
      final sourceSlots =
          currentVersion.weeklySlots['${date.weekday}'] ?? const [];

      final existingSlots = slotsFor(date);

      final copiedSlots = _copySlotsPreservingMatchingIds(
        sourceSlots,
        existingSlots,
      );

      dayOverrides[dateKey(date)] = copiedSlots;
      _pruneDayRecords(dateKey(date), copiedSlots);
      copiedDays++;
    }

    await _persist();
    notifyListeners();

    return copiedDays;
  }

  /// Copies the actual schedule of [sourceDate] to one previous destination.
  ///
  /// This includes a source date's hand-edited override, if one exists.
  Future<void> copyTimetableFromDate(
    DateTime sourceDate,
    DateTime destinationDate,
  ) async {
    final source = dateOnly(sourceDate);
    final destination = dateOnly(destinationDate);
    final today = dateOnly(DateTime.now());

    if (!destination.isBefore(today)) {
      throw ArgumentError('Destination must be a previous date.');
    }

    if (dateKey(source) == dateKey(destination)) {
      throw ArgumentError('Source and destination dates must be different.');
    }

    final sourceSlots = slotsFor(source);
    final destinationSlots = slotsFor(destination);

    final copiedSlots = _copySlotsPreservingMatchingIds(
      sourceSlots,
      destinationSlots,
    );

    dayOverrides[dateKey(destination)] = copiedSlots;
    _pruneDayRecords(dateKey(destination), copiedSlots);

    await _persist();
    notifyListeners();
  }

  /// Keeps destination slot IDs when subject and time already match.
  ///
  /// This is important because attendance is linked using date + slot ID.
  /// New slots retain the source slot ID.
  List<LectureSlot> _copySlotsPreservingMatchingIds(
    List<LectureSlot> sourceSlots,
    List<LectureSlot> destinationSlots,
  ) {
    final available = [...destinationSlots];
    final result = <LectureSlot>[];

    for (final source in sourceSlots) {
      final matchIndex = available.indexWhere(
        (existing) =>
            existing.subjectId == source.subjectId &&
            existing.startMinute == source.startMinute &&
            existing.endMinute == source.endMinute,
      );

      if (matchIndex >= 0) {
        final match = available.removeAt(matchIndex);
        result.add(match);
      } else {
        result.add(source);
      }
    }

    result.sort(_compareSlots);
    return List<LectureSlot>.unmodifiable(result);
  }

  DayScheduleImpact copyCurrentTimetableImpact(DateTime start, DateTime end) {
    final today = dateOnly(DateTime.now());
    var first = dateOnly(start);
    var last = dateOnly(end);

    if (first.isAfter(last)) {
      final temp = first;
      first = last;
      last = temp;
    }

    if (!last.isBefore(today)) {
      throw ArgumentError('Select dates before today.');
    }

    if (timetableVersions.isEmpty) {
      return const DayScheduleImpact();
    }

    final currentVersion = versionFor(today);
    var attendanceCount = 0;
    var dutyCount = 0;
    var coverageCount = 0;

    for (
      var date = first;
      !date.isAfter(last);
      date = date.add(const Duration(days: 1))
    ) {
      final sourceSlots =
          currentVersion.weeklySlots['${date.weekday}'] ?? const [];

      final copiedSlots = _copySlotsPreservingMatchingIds(
        sourceSlots,
        slotsFor(date),
      );

      final impact = _impactFor(date, copiedSlots);
      attendanceCount += impact.attendance;
      dutyCount += impact.dutyLeaves;
      coverageCount += impact.coverages;
    }

    return DayScheduleImpact(
      attendance: attendanceCount,
      dutyLeaves: dutyCount,
      coverages: coverageCount,
    );
  }

  DayScheduleImpact copyTimetableFromDateImpact(
    DateTime sourceDate,
    DateTime destinationDate,
  ) {
    final source = dateOnly(sourceDate);
    final destination = dateOnly(destinationDate);
    final today = dateOnly(DateTime.now());

    if (!destination.isBefore(today)) {
      throw ArgumentError('Destination must be a previous date.');
    }

    if (dateKey(source) == dateKey(destination)) {
      throw ArgumentError('Source and destination dates must be different.');
    }

    final copiedSlots = _copySlotsPreservingMatchingIds(
      slotsFor(source),
      slotsFor(destination),
    );

    return _impactFor(destination, copiedSlots);
  }

  DayScheduleImpact _impactFor(DateTime date, List<LectureSlot> resulting) {
    final key = dateKey(date);
    final byId = {for (final slot in resulting) slot.id: slot};
    var attendanceCount = 0;
    for (final entry in attendance.values) {
      if (entry.date != key) continue;
      final slot = byId[entry.slotId];
      if (slot == null || slot.subjectId != entry.subjectId) attendanceCount++;
    }
    var dutyCount = 0;
    for (final leave in dutyLeaves) {
      if (leave.date != key || leave.slotId == null) continue;
      final slot = byId[leave.slotId!];
      if (slot == null || slot.subjectId != leave.subjectId) dutyCount++;
    }
    var coverageCount = 0;
    for (final coverage in classCoverages) {
      if (coverage.date != key || coverage.slotId == null) continue;
      final slot = byId[coverage.slotId!];
      if (slot == null || slot.subjectId != coverage.subjectId) coverageCount++;
    }
    return DayScheduleImpact(
      attendance: attendanceCount,
      dutyLeaves: dutyCount,
      coverages: coverageCount,
    );
  }

  void _pruneDayRecords(String key, List<LectureSlot> resulting) {
    final byId = {for (final slot in resulting) slot.id: slot};
    final staleAttendance = <String>{};
    attendance.removeWhere((id, entry) {
      if (entry.date != key) return false;
      final slot = byId[entry.slotId];
      final stale = slot == null || slot.subjectId != entry.subjectId;
      if (stale) staleAttendance.add(id);
      return stale;
    });
    dutyLeaves = dutyLeaves.where((leave) {
      if (leave.date != key || leave.slotId == null) return true;
      final slot = byId[leave.slotId!];
      return slot != null && slot.subjectId == leave.subjectId;
    }).toList();
    if (staleAttendance.isNotEmpty) {
      dutyLeaves = dutyLeaves
          .map(
            (leave) => staleAttendance.contains(leave.compensatedAttendanceId)
                ? leave.copyWith(clearCompensation: true)
                : leave,
          )
          .toList();
    }
    classCoverages = classCoverages.where((coverage) {
      if (coverage.date != key || coverage.slotId == null) return true;
      final slot = byId[coverage.slotId!];
      return slot != null && slot.subjectId == coverage.subjectId;
    }).toList();
  }

  /// What would be removed from marked days if the weekly template changed.
  DayScheduleImpact weeklyScheduleImpact(Map<int, List<LectureSlot>> slots) {
    final from = dateKey(dateOnly(DateTime.now()));
    final isStale = _staleTemplateChecker(from, slots);
    return DayScheduleImpact(
      attendance: attendance.values
          .where((e) => isStale(e.date, e.slotId, e.subjectId))
          .length,
      dutyLeaves: dutyLeaves
          .where(
            (d) => d.slotId != null && isStale(d.date, d.slotId!, d.subjectId),
          )
          .length,
      coverages: classCoverages
          .where(
            (c) => c.slotId != null && isStale(c.date, c.slotId!, c.subjectId),
          )
          .length,
    );
  }

  void _pruneTemplateRecords(Map<int, List<LectureSlot>> slots) {
    final from = dateKey(dateOnly(DateTime.now()));
    final isStale = _staleTemplateChecker(from, slots);
    final staleAttendance = <String>{};
    attendance.removeWhere((id, entry) {
      final stale = isStale(entry.date, entry.slotId, entry.subjectId);
      if (stale) staleAttendance.add(id);
      return stale;
    });
    dutyLeaves = dutyLeaves.where((leave) {
      if (leave.slotId == null) return true;
      return !isStale(leave.date, leave.slotId!, leave.subjectId);
    }).toList();
    if (staleAttendance.isNotEmpty) {
      dutyLeaves = dutyLeaves
          .map(
            (leave) => staleAttendance.contains(leave.compensatedAttendanceId)
                ? leave.copyWith(clearCompensation: true)
                : leave,
          )
          .toList();
    }
    classCoverages = classCoverages.where((coverage) {
      if (coverage.slotId == null) return true;
      return !isStale(coverage.date, coverage.slotId!, coverage.subjectId);
    }).toList();
  }

  bool Function(String, String, String) _staleTemplateChecker(
    String from,
    Map<int, List<LectureSlot>> slots,
  ) {
    final byWeekday = {
      for (var day = 1; day <= 7; day++)
        day: {for (final slot in slots[day] ?? const []) slot.id: slot},
    };
    return (date, slotId, subjectId) {
      if (date.compareTo(from) < 0) return false;
      if (dayOverrides.containsKey(date)) return false;
      final slot = byWeekday[DateTime.parse(date).weekday]?[slotId];
      return slot == null || slot.subjectId != subjectId;
    };
  }

  Future<void> markAttendance(
    DateTime date,
    LectureSlot slot,
    AttendanceStatus status,
  ) async {
    // Duty leave needs a category and event, so it is recorded via
    // markDutyLeaveForSlot, never here.
    if (status == AttendanceStatus.dutyLeave) return;
    final entry = AttendanceEntry(
      date: dateKey(date),
      slotId: slot.id,
      subjectId: slot.subjectId,
      status: status,
    );
    attendance[entry.id] = entry;
    dutyLeaves = dutyLeaves
        .where((d) => !(d.date == entry.date && d.slotId == slot.id))
        .toList();
    await _persist();
    notifyListeners();
  }

  /// The Present/Absent decision already recorded for this event under this
  /// subject, if any. New or renamed records inherit it.
  AttendanceStatus? resolutionFor(String eventName, String subjectId) {
    final name = eventName.trim().toLowerCase();
    for (final d in dutyLeaves) {
      if (d.subjectId == subjectId &&
          d.eventName.trim().toLowerCase() == name &&
          d.resolvedStatus != null) {
        return d.resolvedStatus;
      }
    }
    return null;
  }

  /// Sets the decision for one program under one subject. It applies to every
  /// date recorded for that program. Pass null to mark it pending again.
  Future<void> resolveDutyEvent(
    String eventName,
    String subjectId,
    AttendanceStatus? status,
  ) async {
    final name = eventName.trim().toLowerCase();
    dutyLeaves = dutyLeaves
        .map(
          (d) =>
              d.subjectId == subjectId &&
                  d.eventName.trim().toLowerCase() == name
              ? d.copyWith(
                  resolvedStatus: status,
                  clearResolution: status == null,
                )
              : d,
        )
        .toList();
    await _persist();
    notifyListeners();
  }

  Future<bool> markDutyLeaveForSlot({
    required DateTime date,
    required LectureSlot slot,
    required String tag,
    required String eventName,
    String reason = '',
  }) async {
    final key = dateKey(date);
    final alreadyRecorded = dutyLeaves.any(
      (d) => d.date == key && d.slotId == slot.id,
    );
    if (alreadyRecorded) return false;
    dutyLeaves = [
      ...dutyLeaves,
      DutyLeave(
        id: newId('duty'),
        date: key,
        subjectId: slot.subjectId,
        tag: tag,
        eventName: eventName.trim(),
        reason: reason.trim(),
        slotId: slot.id,
        resolvedStatus: resolutionFor(eventName, slot.subjectId),
      ),
    ];
    attendance['$key|${slot.id}'] = AttendanceEntry(
      date: key,
      slotId: slot.id,
      subjectId: slot.subjectId,
      status: AttendanceStatus.dutyLeave,
    );
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> clearAttendance(DateTime date, String slotId) async {
    attendance.remove('${dateKey(date)}|$slotId');
    dutyLeaves = dutyLeaves
        .where((d) => !(d.date == dateKey(date) && d.slotId == slotId))
        .toList();
    dutyLeaves = dutyLeaves
        .map(
          (d) => d.compensatedAttendanceId == '${dateKey(date)}|$slotId'
              ? d.copyWith(clearCompensation: true)
              : d,
        )
        .toList();
    await _persist();
    notifyListeners();
  }

  Future<void> addDutyLeave({
    required DateTime date,
    required String subjectId,
    required String tag,
    required String eventName,
    String reason = '',
  }) async {
    final key = dateKey(date);
    dutyLeaves = [
      ...dutyLeaves,
      DutyLeave(
        id: newId('duty'),
        date: key,
        subjectId: subjectId,
        tag: tag,
        eventName: eventName.trim(),
        reason: reason.trim(),
        resolvedStatus: resolutionFor(eventName, subjectId),
      ),
    ];
    await _persist();
    notifyListeners();
  }

  /// Edits the category, event, reason and entry flag of an existing record.
  Future<void> editDutyLeave(
    String id, {
    String? tag,
    String? eventName,
    String? reason,
  }) async {
    dutyLeaves = dutyLeaves.map((d) {
      if (d.id != id) return d;
      final newEvent = (eventName ?? d.eventName).trim();
      final sameEvent =
          newEvent.toLowerCase() == d.eventName.trim().toLowerCase();
      return DutyLeave(
        id: d.id,
        date: d.date,
        subjectId: d.subjectId,
        tag: tag ?? d.tag,
        eventName: newEvent,
        reason: (reason ?? d.reason).trim(),
        compensatedAttendanceId: d.compensatedAttendanceId,
        slotId: d.slotId,
        resolvedStatus: sameEvent
            ? d.resolvedStatus
            : resolutionFor(newEvent, d.subjectId),
      );
    }).toList();
    await _persist();
    notifyListeners();
  }

  /// Previously used program/event names for a category, most recent first.
  /// Used to offer quick-pick suggestions in the duty-leave dialog.
  List<String> eventNamesFor(String tag) {
    final sorted = [...dutyLeaves]..sort((a, b) => b.date.compareTo(a.date));
    final seen = <String>{};
    final names = <String>[];
    for (final d in sorted) {
      final name = d.eventName.trim();
      if (d.tag == tag && name.isNotEmpty && seen.add(name)) names.add(name);
    }
    return names;
  }

  Future<void> updateDutyLeave(
    DutyLeave item, {
    String? absentEntryId,
    bool clearSettlement = false,
  }) async {
    dutyLeaves = dutyLeaves
        .map(
          (d) => d.id == item.id
              ? d.copyWith(
                  compensatedAttendanceId: absentEntryId,
                  clearCompensation: clearSettlement,
                )
              : d,
        )
        .toList();
    await _persist();
    notifyListeners();
  }

  Future<void> deleteDutyLeave(String id) async {
    final item = dutyLeaves.where((d) => d.id == id).toList();
    if (item.isNotEmpty && item.first.slotId != null) {
      final attendanceId = '${item.first.date}|${item.first.slotId}';
      if (attendance[attendanceId]?.status == AttendanceStatus.dutyLeave)
        attendance.remove(attendanceId);
    }
    dutyLeaves.removeWhere((d) => d.id == id);
    await _persist();
    notifyListeners();
  }

  Future<bool> addDutyTag(String tag) async {
    final clean = tag.trim();
    if (clean.isEmpty ||
        dutyTags.any((t) => t.toLowerCase() == clean.toLowerCase()))
      return false;
    dutyTags = [...dutyTags, clean];
    await _persist();
    notifyListeners();
    return true;
  }

  bool canDeleteDutyTag(String tag) =>
      !dutyLeaves.any((leave) => leave.tag == tag);
  Future<bool> deleteDutyTag(String tag) async {
    if (!canDeleteDutyTag(tag)) return false;
    dutyTags = dutyTags.where((t) => t != tag).toList();
    await _persist();
    notifyListeners();
    return true;
  }

  AttendanceStatus? effectiveStatus(AttendanceEntry entry) {
    if (entry.status != AttendanceStatus.dutyLeave) return entry.status;
    for (final d in dutyLeaves) {
      if (d.date == entry.date && d.slotId == entry.slotId) {
        return d.resolvedStatus;
      }
    }
    return null;
  }

  bool get hasUnsettledDutyLeaves =>
      dutyLeaves.any((d) => d.resolvedStatus == null);

  Future<void> setReminder(String time, bool enabled) async {
    reminderEnabled[time] = enabled;
    await _persist();
    notifyListeners();
  }

  bool isCompensated(String attendanceId) =>
      dutyLeaves.any((d) => d.compensatedAttendanceId == attendanceId);
  bool isWeekend(DateTime date) => AppConfig.weekendDays.contains(date.weekday);
  List<AttendanceEntry> entriesForSubject(String subjectId) =>
      attendance.values.where((e) => e.subjectId == subjectId).toList();
  List<AttendanceEntry> countableForSubject(String subjectId) =>
      entriesForSubject(subjectId).where((e) {
        final status = effectiveStatus(e);
        return status != null &&
            status != AttendanceStatus.off &&
            !isCompensated(e.id);
      }).toList();
  double percentageForSubject(String subjectId) {
    final records = countableForSubject(subjectId);
    if (records.isEmpty) return 0;
    return records
            .where((e) => effectiveStatus(e) == AttendanceStatus.present)
            .length /
        records.length *
        100;
  }

  SubjectProjection projectionFor(String subjectId) {
    var present = 0;
    var absent = 0;
    for (final e in attendance.values) {
      if (e.subjectId != subjectId || e.status == AttendanceStatus.off)
        continue;
      if (isCompensated(e.id)) continue;
      final status = effectiveStatus(e);
      if (status == AttendanceStatus.present) {
        present++;
      } else if (status == AttendanceStatus.absent) {
        absent++;
      }
    }

    var pendingDuty = 0;
    var totalDuty = 0;
    for (final d in dutyLeaves) {
      if (d.subjectId != subjectId) continue;
      totalDuty++;
      if (d.resolvedStatus == null) pendingDuty++;
    }

    return SubjectProjection(
      present: present,
      absent: absent,
      pendingDuty: pendingDuty,
      totalDuty: totalDuty,
    );
  }

  int safeSkipsForSubject(String subjectId) {
    final records = countableForSubject(subjectId);
    if (records.isEmpty) return 0;
    final present = records
        .where((e) => effectiveStatus(e) == AttendanceStatus.present)
        .length;
    return max(0, (present / (goal / 100) - records.length).floor());
  }

  int classesToRecover(String subjectId) {
    final records = countableForSubject(subjectId);
    if (records.isEmpty) return 0;
    final present = records
        .where((e) => effectiveStatus(e) == AttendanceStatus.present)
        .length;
    if (present / records.length * 100 >= goal) return 0;
    return ((records.length * goal / 100 - present) / (1 - goal / 100)).ceil();
  }

  List<AttendanceEntry> get countableOverall => attendance.values.where((e) {
    final status = effectiveStatus(e);
    return status != null &&
        status != AttendanceStatus.off &&
        !isCompensated(e.id);
  }).toList();
  int get presentCount => attendance.values
      .where((e) => effectiveStatus(e) == AttendanceStatus.present)
      .length;
  int get absentCount => attendance.values
      .where(
        (e) =>
            effectiveStatus(e) == AttendanceStatus.absent &&
            !isCompensated(e.id),
      )
      .length;
  int get dutyCount => dutyLeaves.length;
  double get overallPercentage {
    final records = countableOverall;
    if (records.isEmpty) return 0;
    return records
            .where((e) => effectiveStatus(e) == AttendanceStatus.present)
            .length /
        records.length *
        100;
  }

  DayMark dayMark(DateTime date) {
    final hasDutyLeave = dutyLeaves.any((d) => d.date == dateKey(date));
    final slots = slotsFor(date);
    if (slots.isEmpty)
      return hasDutyLeave ? DayMark.partial : DayMark.notMarked;
    final records = slots.map((s) => entryFor(date, s.id)).toList();
    if (records.every((e) => e == null))
      return hasDutyLeave ? DayMark.partial : DayMark.notMarked;
    final statuses = records.whereType<AttendanceEntry>().toList();
    if (statuses.length != slots.length) return DayMark.partial;
    final applicable = statuses
        .where((e) => e.status != AttendanceStatus.off)
        .toList();
    if (applicable.isEmpty)
      return hasDutyLeave ? DayMark.partial : DayMark.notMarked;
    final presentOrSettled = applicable.every(
      (e) =>
          effectiveStatus(e) == AttendanceStatus.present || isCompensated(e.id),
    );
    final allAbsent = applicable.every(
      (e) =>
          effectiveStatus(e) == AttendanceStatus.absent && !isCompensated(e.id),
    );
    if (presentOrSettled) return DayMark.fullAttendance;
    if (allAbsent) return DayMark.fullAbsent;
    return DayMark.partial;
  }

  // Syllabus tracking -------------------------------------------------------
  SyllabusCourse? courseForSubject(String subjectId) {
    for (final course in syllabusCourses) {
      if (course.subjectId == subjectId) return course;
    }
    return null;
  }

  SyllabusCourse? courseByCode(String courseCode) {
    for (final course in syllabusCourses) {
      if (course.courseCode == courseCode) return course;
    }
    return null;
  }

  ClassCoverage? coverageForSlot(DateTime date, String slotId) {
    final key = '${dateKey(date)}|$slotId';
    for (final item in classCoverages) {
      if (item.storageKey == key) return item;
    }
    return null;
  }

  List<ClassCoverage> coveragesForTopic(String courseCode, String topicId) =>
      classCoverages
          .where(
            (item) =>
                item.courseCode == courseCode &&
                item.topicIds.contains(topicId),
          )
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));

  SyllabusTopic? nextSuggestedTopic(SyllabusCourse course) {
    for (final id in course.teachingSequence) {
      final topic = course.topicById(id);
      if (topic != null && topic.progress != TopicProgress.completed)
        return topic;
    }
    return null;
  }

  Future<void> setSyllabusEnabled(bool value) async {
    syllabusEnabled = value;
    await _persist();
    notifyListeners();
  }

  Future<void> importSyllabusJson(String source) async {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> || decoded['courses'] is! List) {
      throw const FormatException(
        'Expected a syllabus JSON object containing a courses array.',
      );
    }
    _validateSyllabusJson(decoded);
    _mergeSyllabusJson(decoded);
    await _persist();
    notifyListeners();
  }

  // Syllabus: manual course editing and CSV import ----------------------------

  bool canDeleteSyllabusCourse(String courseCode) =>
      !classCoverages.any((c) => c.courseCode == courseCode);

  Future<bool> addSyllabusCourse({
    required String code,
    required String title,
    num? credits,
  }) async {
    final cleanCode = code.trim();
    final cleanTitle = title.trim();
    if (cleanCode.isEmpty ||
        cleanTitle.isEmpty ||
        courseByCode(cleanCode) != null) {
      return false;
    }
    syllabusCourses = [
      ...syllabusCourses,
      SyllabusCourse(
        courseCode: cleanCode,
        title: cleanTitle,
        credits: credits,
        subjectId: null,
        modules: const [],
        teachingSequence: const [],
        sequenceRationale: '',
        labLinks: const {},
        resources: const [],
      ),
    ];
    await _persist();
    notifyListeners();
    return true;
  }

  /// The course code is fixed after creation, so class coverage stays linked.
  Future<void> updateSyllabusCourse(
    String courseCode, {
    required String title,
    num? credits,
  }) async {
    syllabusCourses = syllabusCourses.map((c) {
      if (c.courseCode != courseCode) return c;
      return SyllabusCourse(
        courseCode: c.courseCode,
        title: title.trim(),
        credits: credits,
        subjectId: c.subjectId,
        modules: c.modules,
        teachingSequence: c.teachingSequence,
        sequenceRationale: c.sequenceRationale,
        labLinks: c.labLinks,
        resources: c.resources,
      );
    }).toList();
    await _persist();
    notifyListeners();
  }

  Future<bool> deleteSyllabusCourse(String courseCode) async {
    if (!canDeleteSyllabusCourse(courseCode)) return false;
    syllabusCourses = syllabusCourses
        .where((c) => c.courseCode != courseCode)
        .toList();
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> addSyllabusTopics(
    String courseCode,
    String moduleId,
    List<String> titles,
  ) async {
    final clean = titles.map((t) => t.trim()).where((t) => t.isNotEmpty);
    final added = [
      for (final title in clean)
        SyllabusTopic(id: newId('topic'), title: title),
    ];
    if (added.isEmpty) return;
    final index = syllabusCourses.indexWhere((c) => c.courseCode == courseCode);
    if (index < 0) return;
    final course = syllabusCourses[index];
    syllabusCourses[index] = course.copyWith(
      modules: course.modules
          .map(
            (m) => m.id == moduleId
                ? m.copyWith(topics: [...m.topics, ...added])
                : m,
          )
          .toList(),
      teachingSequence: [
        ...course.teachingSequence,
        for (final t in added) t.id,
      ],
    );
    await _persist();
    notifyListeners();
  }

  Future<void> importSyllabusMap(
    Map<String, dynamic> json, {
    bool overwriteText = false,
  }) async {
    _validateSyllabusJson(json);
    _mergeSyllabusJson(json, overwriteText: overwriteText);
    await _persist();
    notifyListeners();
  }

  void _validateSyllabusJson(Map<String, dynamic> json) {
    final incoming = json['courses'];
    if (incoming is! List || incoming.isEmpty)
      throw const FormatException('No courses found in the syllabus JSON.');
    final courseCodes = <String>{};
    for (final value in incoming) {
      if (value is! Map)
        throw const FormatException('Each course must be a JSON object.');
      final course = Map<String, dynamic>.from(value);
      final code = (course['course_code'] ?? '').toString().trim();
      final title = (course['title'] ?? '').toString().trim();
      if (code.isEmpty || title.isEmpty)
        throw const FormatException(
          'Every course needs a course_code and title.',
        );
      if (!courseCodes.add(code))
        throw FormatException('Duplicate course code: $code');
      if (course['modules'] is! List)
        throw FormatException('Course $code must contain a modules array.');
      final topicIds = <String>{};
      for (final moduleValue in course['modules'] as List) {
        if (moduleValue is! Map)
          throw FormatException('A module in $code is not a JSON object.');
        final module = Map<String, dynamic>.from(moduleValue);
        if (module['topics'] is! List)
          throw FormatException(
            'A module in $code must contain a topics array.',
          );
        for (final topicValue in module['topics'] as List) {
          if (topicValue is! Map)
            throw FormatException('A topic in $code is not a JSON object.');
          final topic = Map<String, dynamic>.from(topicValue);
          final id = (topic['id'] ?? '').toString().trim();
          final topicTitle = (topic['title'] ?? '').toString().trim();
          if (id.isEmpty || topicTitle.isEmpty)
            throw FormatException(
              'Every topic in $code needs an id and title.',
            );
          if (!topicIds.add(id))
            throw FormatException('Duplicate topic ID in $code: $id');
        }
      }
    }
  }

  void _mergeSyllabusJson(
    Map<String, dynamic> json, {
    bool overwriteText = false,
  }) {
    final incoming = json['courses'];
    if (incoming is! List || incoming.isEmpty)
      throw const FormatException('No courses found in the syllabus JSON.');
    for (final rawValue in incoming) {
      final raw = Map<String, dynamic>.from(rawValue as Map);
      final code = (raw['course_code'] ?? '').toString().trim();
      final title = (raw['title'] ?? '').toString().trim();
      if (code.isEmpty || title.isEmpty)
        throw const FormatException(
          'Every course needs a course_code and title.',
        );
      final oldIndex = syllabusCourses.indexWhere((c) => c.courseCode == code);
      final old = oldIndex < 0 ? null : syllabusCourses[oldIndex];
      final oldTopics = {
        for (final topic in old?.topics ?? const <SyllabusTopic>[])
          topic.id: topic,
      };
      final modules = <SyllabusModule>[];
      for (final moduleValue in (raw['modules'] as List? ?? const [])) {
        final moduleRaw = Map<String, dynamic>.from(moduleValue as Map);
        final moduleNo = (moduleRaw['module_no'] as num?)?.toInt() ?? 0;
        final topics = <SyllabusTopic>[];
        for (final topicValue in (moduleRaw['topics'] as List? ?? const [])) {
          final topicRaw = Map<String, dynamic>.from(topicValue as Map);
          final topicId = (topicRaw['id'] ?? '').toString();
          final previous = oldTopics[topicId];
          final incomingTitle = (topicRaw['title'] ?? '').toString();
          final incomingLinks = (topicRaw['resources'] as List? ?? const [])
              .map(
                (e) => SyllabusResource.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList();
          topics.add(
            SyllabusTopic(
              id: topicId,
              title: overwriteText
                  ? incomingTitle
                  : (previous?.title ?? incomingTitle),
              progress: previous?.progress ?? TopicProgress.notStarted,
              resources: overwriteText
                  ? incomingLinks
                  : (previous?.resources ?? const []),
            ),
          );
        }
        final oldModule = old?.modules
            .where((m) => m.moduleNo == moduleNo)
            .toList();
        modules.add(
          SyllabusModule(
            id: '$code-M$moduleNo',
            moduleNo: moduleNo,
            title: !overwriteText && oldModule != null && oldModule.isNotEmpty
                ? oldModule.first.title
                : (moduleRaw['title'] ?? 'Module $moduleNo').toString(),
            contactHours: moduleRaw['contact_hours'] as num?,
            topics: topics,
          ),
        );
      }
      final incomingIds = modules
          .expand((m) => m.topics)
          .map((t) => t.id)
          .toSet();
      // Keep user-added topics/modules when re-importing the official JSON.
      for (final oldModule in old?.modules ?? const <SyllabusModule>[]) {
        final customTopics = oldModule.topics
            .where((t) => !incomingIds.contains(t.id))
            .toList();
        if (customTopics.isEmpty) continue;
        final moduleIndex = modules.indexWhere(
          (m) => m.moduleNo == oldModule.moduleNo,
        );
        if (moduleIndex >= 0) {
          modules[moduleIndex] = modules[moduleIndex].copyWith(
            topics: [...modules[moduleIndex].topics, ...customTopics],
          );
        } else {
          modules.add(oldModule);
        }
      }
      final allIds = modules.expand((m) => m.topics).map((t) => t.id).toSet();
      final suppliedSequence = List<String>.from(
        raw['suggested_teaching_sequence'] ?? const [],
      ).where(allIds.contains).toSet().toList();
      final preservedSequence = (old?.teachingSequence ?? const <String>[])
          .where((id) => allIds.contains(id) && !suppliedSequence.contains(id));
      final sequence = <String>[
        ...suppliedSequence,
        ...preservedSequence,
        ...modules.expand(
          (m) => m.topics
              .map((t) => t.id)
              .where(
                (id) =>
                    !suppliedSequence.contains(id) &&
                    !preservedSequence.contains(id),
              ),
        ),
      ];
      String? subjectId = old?.subjectId;
      if (subjectId == null || subjectById(subjectId) == null) {
        final existing = subjects
            .where((s) => s.name.trim().toLowerCase() == title.toLowerCase())
            .toList();
        subjectId = existing.isEmpty ? null : existing.first.id;
      }
      final parsedResources = (raw['resources'] as List? ?? const [])
          .map((e) => SyllabusResource.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final labLinksRaw = raw['lab_links'];
      final labLinks = labLinksRaw is Map
          ? labLinksRaw.map((k, v) => MapEntry(k.toString(), v.toString()))
          : (old?.labLinks ?? <String, String>{});
      final course = SyllabusCourse(
        courseCode: code,
        title: title,
        credits: raw['credits'] as num?,
        subjectId: subjectId,
        modules: modules,
        teachingSequence: sequence,
        sequenceRationale: raw.containsKey('sequence_rationale')
            ? (raw['sequence_rationale'] ?? '').toString()
            : (old?.sequenceRationale ?? ''),
        labLinks: labLinks,
        resources: parsedResources.isNotEmpty
            ? parsedResources
            : old?.resources ?? const [],
      );
      if (oldIndex >= 0) {
        syllabusCourses[oldIndex] = course;
      } else {
        syllabusCourses = [...syllabusCourses, course];
      }
    }
  }

  Future<void> mapSyllabusCourse(String courseCode, String subjectId) async {
    syllabusCourses = syllabusCourses
        .map(
          (c) =>
              c.courseCode == courseCode ? c.copyWith(subjectId: subjectId) : c,
        )
        .toList();
    await _persist();
    notifyListeners();
  }

  Future<void> saveClassCoverage({
    required DateTime date,
    required String courseCode,
    required String subjectId,
    required String? slotId,
    required List<String> topicIds,
    required String notes,
    required List<SyllabusResource> resources,
  }) async {
    final key = slotId == null
        ? '${dateKey(date)}|$subjectId'
        : '${dateKey(date)}|$slotId';
    final existingIndex = classCoverages.indexWhere((c) => c.storageKey == key);
    if (topicIds.isEmpty && notes.trim().isEmpty && resources.isEmpty) {
      if (existingIndex >= 0) {
        final removed = classCoverages.removeAt(existingIndex);
        for (final topicId in removed.topicIds) {
          final stillCovered = classCoverages.any(
            (item) =>
                item.courseCode == removed.courseCode &&
                item.topicIds.contains(topicId),
          );
          if (!stillCovered) {
            final courseIndex = syllabusCourses.indexWhere(
              (c) => c.courseCode == removed.courseCode,
            );
            if (courseIndex >= 0) {
              final course = syllabusCourses[courseIndex];
              final modules = course.modules
                  .map(
                    (m) => m.copyWith(
                      topics: m.topics
                          .map(
                            (t) =>
                                t.id == topicId &&
                                    t.progress == TopicProgress.inProgress
                                ? t.copyWith(progress: TopicProgress.notStarted)
                                : t,
                          )
                          .toList(),
                    ),
                  )
                  .toList();
              syllabusCourses[courseIndex] = course.copyWith(modules: modules);
            }
          }
        }
      }
    } else {
      final now = DateTime.now().toIso8601String();
      SyllabusCourse? course;
      for (final candidate in syllabusCourses) {
        if (candidate.courseCode == courseCode) {
          course = candidate;
          break;
        }
      }
      final titles = <String, String>{
        if (existingIndex >= 0) ...classCoverages[existingIndex].topicTitles,
      };
      for (final id in topicIds) {
        final topic = course?.topicById(id);
        if (topic != null) titles[id] = topic.title;
      }
      final item = ClassCoverage(
        id: existingIndex >= 0
            ? classCoverages[existingIndex].id
            : newId('coverage'),
        date: dateKey(date),
        courseCode: courseCode,
        subjectId: subjectId,
        slotId: slotId,
        topicIds: topicIds.toSet().toList(),
        topicTitles: titles,
        notes: notes.trim(),
        resources: resources,
        createdAt: existingIndex >= 0
            ? classCoverages[existingIndex].createdAt
            : now,
        updatedAt: now,
      );
      if (existingIndex >= 0) {
        classCoverages[existingIndex] = item;
      } else {
        classCoverages = [...classCoverages, item];
      }
      // First coverage moves a topic into progress, never straight to completed.
      final updatedCourses = <SyllabusCourse>[];
      for (final c in syllabusCourses) {
        if (c.courseCode != courseCode) {
          updatedCourses.add(c);
          continue;
        }
        updatedCourses.add(
          c.copyWith(
            modules: c.modules
                .map(
                  (m) => m.copyWith(
                    topics: m.topics
                        .map(
                          (t) =>
                              topicIds.contains(t.id) &&
                                  t.progress == TopicProgress.notStarted
                              ? t.copyWith(progress: TopicProgress.inProgress)
                              : t,
                        )
                        .toList(),
                  ),
                )
                .toList(),
          ),
        );
      }
      syllabusCourses = updatedCourses;
    }
    await _persist();
    notifyListeners();
  }

  Future<bool> setTopicProgress(
    String courseCode,
    String topicId,
    TopicProgress progress,
  ) async {
    final courseIndex = syllabusCourses.indexWhere(
      (c) => c.courseCode == courseCode,
    );
    if (courseIndex < 0) return false;
    final course = syllabusCourses[courseIndex];
    final found = course.topicById(topicId);
    if (found == null) return false;
    final modules = course.modules
        .map(
          (m) => m.copyWith(
            topics: m.topics
                .map(
                  (t) => t.id == topicId ? t.copyWith(progress: progress) : t,
                )
                .toList(),
          ),
        )
        .toList();
    syllabusCourses[courseIndex] = course.copyWith(modules: modules);
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> editSyllabusTopic(
    String courseCode,
    String topicId, {
    String? title,
    List<SyllabusResource>? resources,
  }) async {
    syllabusCourses = syllabusCourses.map((c) {
      if (c.courseCode != courseCode) return c;
      return c.copyWith(
        modules: c.modules
            .map(
              (m) => m.copyWith(
                topics: m.topics
                    .map(
                      (t) => t.id == topicId
                          ? t.copyWith(title: title, resources: resources)
                          : t,
                    )
                    .toList(),
              ),
            )
            .toList(),
      );
    }).toList();
    await _persist();
    notifyListeners();
  }

  Future<void> addSyllabusModule(String courseCode, String title) async {
    final clean = title.trim();
    if (clean.isEmpty) return;
    syllabusCourses = syllabusCourses.map((course) {
      if (course.courseCode != courseCode) return course;
      final nextNo =
          course.modules.fold<int>(
            0,
            (value, module) =>
                module.moduleNo > value ? module.moduleNo : value,
          ) +
          1;
      return course.copyWith(
        modules: [
          ...course.modules,
          SyllabusModule(
            id: '$courseCode-M$nextNo',
            moduleNo: nextNo,
            title: clean,
          ),
        ],
      );
    }).toList();
    await _persist();
    notifyListeners();
  }

  Future<void> editSyllabusModule(
    String courseCode,
    String moduleId,
    String title,
  ) async {
    final clean = title.trim();
    if (clean.isEmpty) return;
    syllabusCourses = syllabusCourses
        .map(
          (course) => course.courseCode != courseCode
              ? course
              : course.copyWith(
                  modules: course.modules
                      .map(
                        (module) => module.id == moduleId
                            ? module.copyWith(title: clean)
                            : module,
                      )
                      .toList(),
                ),
        )
        .toList();
    await _persist();
    notifyListeners();
  }

  bool canDeleteSyllabusModule(String courseCode, String moduleId) {
    SyllabusCourse? course;
    for (final item in syllabusCourses) {
      if (item.courseCode == courseCode) {
        course = item;
        break;
      }
    }
    if (course == null) return false;
    final ids = course.modules
        .where((m) => m.id == moduleId)
        .expand((m) => m.topics)
        .map((t) => t.id)
        .toSet();
    return !classCoverages.any(
      (coverage) =>
          coverage.courseCode == courseCode &&
          coverage.topicIds.any(ids.contains),
    );
  }

  Future<bool> deleteSyllabusModule(String courseCode, String moduleId) async {
    if (!canDeleteSyllabusModule(courseCode, moduleId)) return false;
    final course = syllabusCourses
        .where((c) => c.courseCode == courseCode)
        .toList();
    if (course.isEmpty) return false;
    final ids = course.first.modules
        .where((m) => m.id == moduleId)
        .expand((m) => m.topics)
        .map((t) => t.id)
        .toSet();
    syllabusCourses = syllabusCourses
        .map(
          (c) => c.courseCode != courseCode
              ? c
              : c.copyWith(
                  modules: c.modules.where((m) => m.id != moduleId).toList(),
                  teachingSequence: c.teachingSequence
                      .where((id) => !ids.contains(id))
                      .toList(),
                ),
        )
        .toList();
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> addSyllabusTopic(
    String courseCode,
    String moduleId,
    String title,
  ) async {
    final clean = title.trim();
    if (clean.isEmpty) return;
    final courseIndex = syllabusCourses.indexWhere(
      (c) => c.courseCode == courseCode,
    );
    if (courseIndex < 0) return;
    final course = syllabusCourses[courseIndex];
    final id = newId('topic');
    final modules = course.modules
        .map(
          (m) => m.id == moduleId
              ? m.copyWith(
                  topics: [
                    ...m.topics,
                    SyllabusTopic(id: id, title: clean),
                  ],
                )
              : m,
        )
        .toList();
    syllabusCourses[courseIndex] = course.copyWith(
      modules: modules,
      teachingSequence: [...course.teachingSequence, id],
    );
    await _persist();
    notifyListeners();
  }

  bool canDeleteSyllabusTopic(String courseCode, String topicId) =>
      !classCoverages.any(
        (c) => c.courseCode == courseCode && c.topicIds.contains(topicId),
      );

  Future<bool> deleteSyllabusTopic(String courseCode, String topicId) async {
    if (!canDeleteSyllabusTopic(courseCode, topicId)) return false;
    syllabusCourses = syllabusCourses
        .map(
          (c) => c.courseCode != courseCode
              ? c
              : c.copyWith(
                  modules: c.modules
                      .map(
                        (m) => m.copyWith(
                          topics: m.topics
                              .where((t) => t.id != topicId)
                              .toList(),
                        ),
                      )
                      .toList(),
                  teachingSequence: c.teachingSequence
                      .where((id) => id != topicId)
                      .toList(),
                ),
        )
        .toList();
    await _persist();
    notifyListeners();
    return true;
  }

  Future<void> setGoal(double value) async {
    goal = value.clamp(1, 100);
    await _persist();
    notifyListeners();
  }
}

class TimetableCopyResult {
  final int copiedDays;
  final int copiedSlots;

  const TimetableCopyResult({
    required this.copiedDays,
    required this.copiedSlots,
  });
}

class SubjectProjection {
  const SubjectProjection({
    required this.present,
    required this.absent,
    required this.pendingDuty,
    required this.totalDuty,
  });

  /// Present, including duty leaves resolved as present.
  final int present;

  /// Absent, including duty leaves resolved as absent.
  final int absent;

  /// Duty leaves with no Present/Absent resolution yet.
  final int pendingDuty;

  /// Every duty-leave record for the subject, pending or resolved.
  final int totalDuty;

  /// T + DU, where T = present + absent.
  int get denominator => present + absent + pendingDuty;
  bool get hasRecords => denominator > 0;

  double get current => hasRecords ? present / denominator * 100 : 0;
  double get expected =>
      hasRecords ? (present + pendingDuty) / denominator * 100 : 0;
  double get dutyShare => hasRecords ? totalDuty / denominator * 100 : 0;
}

@immutable
class DayScheduleImpact {
  const DayScheduleImpact({
    this.attendance = 0,
    this.dutyLeaves = 0,
    this.coverages = 0,
  });
  final int attendance;
  final int dutyLeaves;
  final int coverages;
  int get total => attendance + dutyLeaves + coverages;
  bool get isEmpty => total == 0;
}
