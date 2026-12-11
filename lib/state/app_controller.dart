import 'dart:math';

import 'package:flutter/foundation.dart';

import '../config/app_config.dart';
import '../data/local_store.dart';
import '../models/app_models.dart';

class AppController extends ChangeNotifier {
  AppController(this._store);
  final LocalStore _store;
  bool loading = true;
  double goal = AppConfig.defaultGoal;
  List<Subject> subjects = [];
  List<TimetableVersion> timetableVersions = [];
  Map<String, AttendanceEntry> attendance = {};
  List<DutyLeave> dutyLeaves = [];
  List<String> dutyTags = List<String>.from(AppConfig.defaultTags);
  Map<String, bool> reminderEnabled = {
    '12:45': true,
    '17:00': true,
    '21:30': true,
  };
  Map<String, AttendanceStatus> dutyDateResolutions = {};
  Map<String, AttendanceStatus> dutySubjectResolutions = {};

  Future<void> initialize() async {
    final data = await _store.load();
    if (data == null) {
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
    } else {
      goal = (data['goal'] as num?)?.toDouble() ?? AppConfig.defaultGoal;
      subjects = (data['subjects'] as List? ?? [])
          .map((e) => Subject.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      timetableVersions = (data['versions'] as List? ?? [])
          .map((e) => TimetableVersion.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      attendance = {
        for (final e in (data['attendance'] as List? ?? []).map(
          (e) => AttendanceEntry.fromJson(Map<String, dynamic>.from(e)),
        ))
          e.id: e,
      };
      dutyLeaves = (data['dutyLeaves'] as List? ?? [])
          .map((e) => DutyLeave.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      dutyTags = List<String>.from(data['dutyTags'] ?? AppConfig.defaultTags);
      reminderEnabled = Map<String, bool>.from(
        data['reminderEnabled'] ?? reminderEnabled,
      );
      dutyDateResolutions = _readResolutions(data['dutyDateResolutions']);
      dutySubjectResolutions = _readResolutions(data['dutySubjectResolutions']);
      if (subjects.isEmpty)
        subjects = [Subject(id: 'subject_0', name: 'New subject')];
      if (timetableVersions.isEmpty)
        timetableVersions = [
          TimetableVersion(
            effectiveFrom: dateKey(dateOnly(DateTime.now())),
            weeklySlots: createDefaultWeeklySlots(subjects),
            subjectNames: {for (final s in subjects) s.id: s.name},
          ),
        ];
    }
    loading = false;
    await _persist();
    notifyListeners();
  }

  Map<String, dynamic> _toJson() => {
    'goal': goal,
    'subjects': subjects.map((e) => e.toJson()).toList(),
    'versions': timetableVersions.map((e) => e.toJson()).toList(),
    'attendance': attendance.values.map((e) => e.toJson()).toList(),
    'dutyLeaves': dutyLeaves.map((e) => e.toJson()).toList(),
    'dutyTags': dutyTags,
    'reminderEnabled': reminderEnabled,
    'dutyDateResolutions': dutyDateResolutions.map(
      (k, v) => MapEntry(k, v.name),
    ),
    'dutySubjectResolutions': dutySubjectResolutions.map(
      (k, v) => MapEntry(k, v.name),
    ),
  };
  Future<void> _persist() => _store.save(_toJson());
  Map<String, AttendanceStatus> _readResolutions(dynamic raw) {
    if (raw is! Map) return {};
    return raw.map(
      (key, value) => MapEntry(
        key.toString(),
        AttendanceStatus.values.firstWhere((e) => e.name == value),
      ),
    );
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
    final key = dateKey(date);
    final hasVersion = timetableVersions.any(
      (v) => v.effectiveFrom.compareTo(key) <= 0,
    );
    if (!hasVersion) return const [];
    return List.unmodifiable(
      versionFor(date).weeklySlots['${date.weekday}'] ?? const [],
    );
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
    return !usedInTimetable && !usedInAttendance && !usedInDutyLeave;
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
    await _persist();
    notifyListeners();
  }

  Future<void> markAttendance(
    DateTime date,
    LectureSlot slot,
    AttendanceStatus status,
  ) async {
    final entry = AttendanceEntry(
      date: dateKey(date),
      slotId: slot.id,
      subjectId: slot.subjectId,
      status: status,
    );
    attendance[entry.id] = entry;
    if (status != AttendanceStatus.dutyLeave)
      dutyLeaves = dutyLeaves
          .where((d) => !(d.date == entry.date && d.slotId == slot.id))
          .toList();
    if (status == AttendanceStatus.dutyLeave &&
        !dutyLeaves.any((d) => d.date == entry.date && d.slotId == slot.id)) {
      dutyLeaves = [
        ...dutyLeaves,
        DutyLeave(
          id: newId('duty'),
          date: entry.date,
          subjectId: slot.subjectId,
          tag: dutyTags.isEmpty ? 'Other' : dutyTags.first,
          entered: false,
          slotId: slot.id,
          resolvedStatus:
              dutySubjectResolutions['${entry.date}|${slot.subjectId}'] ??
              dutyDateResolutions[entry.date],
        ),
      ];
    }
    await _persist();
    notifyListeners();
  }

  Future<bool> markDutyLeaveForSlot({
    required DateTime date,
    required LectureSlot slot,
    required String tag,
    required bool entered,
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
        entered: entered,
        slotId: slot.id,
        resolvedStatus:
            dutySubjectResolutions['$key|${slot.subjectId}'] ??
            dutyDateResolutions[key],
      ),
    ];
    final entry = AttendanceEntry(
      date: key,
      slotId: slot.id,
      subjectId: slot.subjectId,
      status: AttendanceStatus.dutyLeave,
    );
    attendance[entry.id] = entry;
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
    required bool entered,
  }) async {
    final key = dateKey(date);
    dutyLeaves = [
      ...dutyLeaves,
      DutyLeave(
        id: newId('duty'),
        date: key,
        subjectId: subjectId,
        tag: tag,
        entered: entered,
        resolvedStatus:
            dutySubjectResolutions['$key|$subjectId'] ??
            dutyDateResolutions[key],
      ),
    ];
    await _persist();
    notifyListeners();
  }

  Future<void> updateDutyLeave(
    DutyLeave item, {
    bool? entered,
    String? absentEntryId,
    bool clearSettlement = false,
  }) async {
    dutyLeaves = dutyLeaves
        .map(
          (d) => d.id == item.id
              ? d.copyWith(
                  entered: entered,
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

  Future<void> resolveDutyLeaves(
    String date,
    AttendanceStatus status, {
    String? subjectId,
  }) async {
    if (subjectId == null) {
      dutyDateResolutions[date] = status;
      dutySubjectResolutions.removeWhere(
        (key, value) => key.startsWith('$date|'),
      );
    } else {
      dutySubjectResolutions['$date|$subjectId'] = status;
    }
    dutyLeaves = dutyLeaves
        .map(
          (d) =>
              d.date == date && (subjectId == null || d.subjectId == subjectId)
              ? d.copyWith(resolvedStatus: status)
              : d,
        )
        .toList();
    for (final d in dutyLeaves.where(
      (d) =>
          d.date == date &&
          (subjectId == null || d.subjectId == subjectId) &&
          d.slotId != null,
    )) {
      final id = '${d.date}|${d.slotId}';
      final old = attendance[id];
      if (old != null)
        attendance[id] = AttendanceEntry(
          date: old.date,
          slotId: old.slotId,
          subjectId: old.subjectId,
          status: AttendanceStatus.dutyLeave,
        );
    }
    await _persist();
    notifyListeners();
  }

  AttendanceStatus? dutyResolution(String date, String subjectId) =>
      dutySubjectResolutions['$date|$subjectId'] ?? dutyDateResolutions[date];
  AttendanceStatus? effectiveStatus(AttendanceEntry entry) {
    if (entry.status != AttendanceStatus.dutyLeave) return entry.status;
    final leaves = dutyLeaves
        .where((d) => d.date == entry.date && d.slotId == entry.slotId)
        .toList();
    return leaves.isEmpty
        ? null
        : dutyResolution(entry.date, entry.subjectId) ??
              leaves.first.resolvedStatus;
  }

  bool get hasUnsettledDutyLeaves =>
      dutyLeaves.any((d) => dutyResolution(d.date, d.subjectId) == null);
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

  Future<void> setGoal(double value) async {
    goal = value.clamp(1, 100);
    await _persist();
    notifyListeners();
  }
}
