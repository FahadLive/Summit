import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';

class LocalStore {
  static const _key = 'attend_v2_state';
  Future<Map<String, dynamic>?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return null;
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<void> save(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(data));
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
