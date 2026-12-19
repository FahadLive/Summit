import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import 'backup_service.dart';
import 'state_migrations.dart';

class LocalStore {
  LocalStore({BackupService? backupService}) : _backup = backupService;

  static const _key = 'attend_v2_state';
  static const _recoveryKey = 'attend_v2_state_recovery';
  static const _lastSeenVersionKey = 'summit_last_seen_version';
  static const _pendingNoticeKey = 'summit_update_notice';

  BackupService? _backup;
  bool _backupResolved = false;

  BackupService? get backupService => _backup;

  /// Resolves the platform backup folder once. Returns null on platforms
  /// without file backups (web) or when the platform channel is unavailable.
  Future<BackupService?> ensureBackupService() async {
    if (_backup != null) return _backup;
    if (_backupResolved) return null;
    _backupResolved = true;
    try {
      final vault = await createPlatformBackupVault();
      if (vault == null) return null;
      _backup = BackupService(vault);
      return _backup;
    } catch (error) {
      debugPrint('Automatic backups unavailable: $error');
      return null;
    }
  }

  Future<String?> loadRaw() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_key);
  }

  Future<Map<String, dynamic>?> load() async {
    final raw = await loadRaw();
    if (raw == null) return null;
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<void> save(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(data));
    final backup = await ensureBackupService();
    backup?.scheduleAutoBackup(data, schemaVersion: currentSchemaVersion);
  }

  /// Mirrors raw saved data into SharedPreferences before a risky change
  /// (migration, restore or fresh start). This works even when the backup
  /// folder channel is unavailable, such as in a widget background engine.
  Future<void> saveRecoverySlot({
    required String raw,
    required String reason,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _recoveryKey,
      jsonEncode({
        'savedAt': DateTime.now().toUtc().toIso8601String(),
        'reason': reason,
        'raw': raw,
      }),
    );
  }

  Future<Map<String, dynamic>?> loadRecoverySlot() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_recoveryKey);
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<String?> getLastSeenVersion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastSeenVersionKey);
  }

  Future<void> setLastSeenVersion(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastSeenVersionKey, value);
  }

  Future<Map<String, dynamic>?> getPendingUpdateNotice() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingNoticeKey);
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> setPendingUpdateNotice(Map<String, dynamic> notice) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingNoticeKey, jsonEncode(notice));
  }

  Future<void> clearPendingUpdateNotice() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingNoticeKey);
  }
}

Map<String, List<LectureSlot>> createDefaultWeeklySlots(
  List<Subject> subjects,
) {
  final result = <String, List<LectureSlot>>{};
  for (final day in AppConfig.weekdays) {
    final slots = <LectureSlot>[];
    var start = AppConfig.firstLectureMinutes;
    for (var i = 0; i < AppConfig.defaultLectureCount; i++) {
      if (i == AppConfig.breakAfterLecture) {
        start += AppConfig.breakDurationMinutes;
      }
      final subject = subjects[i % subjects.length];
      slots.add(
        LectureSlot(
          id: 'slot_$i',
          subjectId: subject.id,
          startMinute: start,
          endMinute: start + AppConfig.lectureDurationMinutes,
        ),
      );
      start += AppConfig.lectureDurationMinutes;
    }
    result['$day'] = slots;
  }
  for (final day in AppConfig.weekendDays) {
    result['$day'] = <LectureSlot>[];
  }
  return result;
}
