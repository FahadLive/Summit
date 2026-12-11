import 'package:flutter/material.dart';

enum AttendanceStatus { present, absent, off, dutyLeave }

enum DayMark { fullAttendance, partial, fullAbsent, notMarked }

extension AttendanceStatusX on AttendanceStatus {
  String get label => switch (this) {
    AttendanceStatus.present => 'Present',
    AttendanceStatus.absent => 'Absent',
    AttendanceStatus.off => 'Off',
    AttendanceStatus.dutyLeave => 'Duty leave',
  };
  Color get color => switch (this) {
    AttendanceStatus.present => const Color(0xFFDCEBDD),
    AttendanceStatus.absent => const Color(0xFFF6DFDC),
    AttendanceStatus.off => const Color(0xFFE8E8E8),
    AttendanceStatus.dutyLeave => const Color(0xFFE9E1F5),
  };
  Color get foreground => switch (this) {
    AttendanceStatus.present => const Color(0xFF315C46),
    AttendanceStatus.absent => const Color(0xFFA34338),
    AttendanceStatus.off => const Color(0xFF73796F),
    AttendanceStatus.dutyLeave => const Color(0xFF694C8A),
  };
}

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

@immutable
class Subject {
  const Subject({required this.id, required this.name, this.archived = false});
  final String id;
  final String name;
  final bool archived;
  Subject copyWith({String? name, bool? archived}) => Subject(
    id: id,
    name: name ?? this.name,
    archived: archived ?? this.archived,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'archived': archived,
  };
  factory Subject.fromJson(Map<String, dynamic> j) =>
      Subject(id: j['id'], name: j['name'], archived: j['archived'] ?? false);
}

@immutable
class LectureSlot {
  const LectureSlot({
    required this.id,
    required this.subjectId,
    required this.startMinute,
    required this.endMinute,
  });
  final String id;
  final String subjectId;
  final int startMinute;
  final int endMinute;
  Map<String, dynamic> toJson() => {
    'id': id,
    'subjectId': subjectId,
    'start': startMinute,
    'end': endMinute,
  };
  factory LectureSlot.fromJson(Map<String, dynamic> j) => LectureSlot(
    id: j['id'],
    subjectId: j['subjectId'],
    startMinute: j['start'],
    endMinute: j['end'],
  );
}

@immutable
class TimetableVersion {
  const TimetableVersion({
    required this.effectiveFrom,
    required this.weeklySlots,
    this.subjectNames = const {},
  });
  final String effectiveFrom;
  final Map<String, List<LectureSlot>> weeklySlots;
  final Map<String, String> subjectNames;
  Map<String, dynamic> toJson() => {
    'effectiveFrom': effectiveFrom,
    'weeklySlots': weeklySlots.map(
      (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
    ),
    'subjectNames': subjectNames,
  };
  factory TimetableVersion.fromJson(Map<String, dynamic> j) => TimetableVersion(
    effectiveFrom: j['effectiveFrom'],
    weeklySlots: (j['weeklySlots'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(
        k,
        (v as List)
            .map((e) => LectureSlot.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      ),
    ),
    subjectNames: Map<String, String>.from(j['subjectNames'] ?? const {}),
  );
}

@immutable
class AttendanceEntry {
  const AttendanceEntry({
    required this.date,
    required this.slotId,
    required this.subjectId,
    required this.status,
  });
  final String date;
  final String slotId;
  final String subjectId;
  final AttendanceStatus status;
  String get id => '$date|$slotId';
  Map<String, dynamic> toJson() => {
    'date': date,
    'slotId': slotId,
    'subjectId': subjectId,
    'status': status.name,
  };
  factory AttendanceEntry.fromJson(Map<String, dynamic> j) => AttendanceEntry(
    date: j['date'],
    slotId: j['slotId'],
    subjectId: j['subjectId'],
    status: AttendanceStatus.values.firstWhere((e) => e.name == j['status']),
  );
}

@immutable
class DutyLeave {
  const DutyLeave({
    required this.id,
    required this.date,
    required this.subjectId,
    required this.tag,
    required this.entered,
    this.compensatedAttendanceId,
    this.slotId,
    this.resolvedStatus,
  });
  final String id;
  final String date;
  final String subjectId;
  final String tag;
  final bool entered;
  final String? compensatedAttendanceId;
  final String? slotId;
  final AttendanceStatus? resolvedStatus;
  DutyLeave copyWith({
    bool? entered,
    String? compensatedAttendanceId,
    bool clearCompensation = false,
    AttendanceStatus? resolvedStatus,
    bool clearResolution = false,
  }) => DutyLeave(
    id: id,
    date: date,
    subjectId: subjectId,
    tag: tag,
    entered: entered ?? this.entered,
    compensatedAttendanceId: clearCompensation
        ? null
        : compensatedAttendanceId ?? this.compensatedAttendanceId,
    slotId: slotId,
    resolvedStatus: clearResolution
        ? null
        : resolvedStatus ?? this.resolvedStatus,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date,
    'subjectId': subjectId,
    'tag': tag,
    'entered': entered,
    'compensatedAttendanceId': compensatedAttendanceId,
    'slotId': slotId,
    'resolvedStatus': resolvedStatus?.name,
  };
  factory DutyLeave.fromJson(Map<String, dynamic> j) => DutyLeave(
    id: j['id'],
    date: j['date'],
    subjectId: j['subjectId'],
    tag: j['tag'],
    entered: j['entered'] ?? false,
    compensatedAttendanceId: j['compensatedAttendanceId'],
    slotId: j['slotId'],
    resolvedStatus: j['resolvedStatus'] == null
        ? null
        : AttendanceStatus.values.firstWhere(
            (e) => e.name == j['resolvedStatus'],
          ),
  );
}
