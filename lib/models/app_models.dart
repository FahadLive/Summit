import 'package:material_ui/material_ui.dart';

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
    this.eventName = '',
    this.reason = '',
    this.compensatedAttendanceId,
    this.slotId,
    this.resolvedStatus,
  });

  final String id;
  final String date;
  final String subjectId;

  /// Broad category, e.g. "NSS", "Association event", "Other".
  final String tag;

  /// Specific program or event within the category.
  final String eventName;

  /// Optional free-text reason.
  final String reason;

  final String? compensatedAttendanceId;
  final String? slotId;
  final AttendanceStatus? resolvedStatus;

  /// "NSS · Blood donation camp", or just the category if no event name.
  String get displayLabel =>
      eventName.trim().isEmpty ? tag : '$tag · ${eventName.trim()}';

  DutyLeave copyWith({
    String? tag,
    String? eventName,
    String? reason,
    String? compensatedAttendanceId,
    bool clearCompensation = false,
    AttendanceStatus? resolvedStatus,
    bool clearResolution = false,
  }) => DutyLeave(
    id: id,
    date: date,
    subjectId: subjectId,
    tag: tag ?? this.tag,
    eventName: eventName ?? this.eventName,
    reason: reason ?? this.reason,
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
    'eventName': eventName,
    'reason': reason,
    'compensatedAttendanceId': compensatedAttendanceId,
    'slotId': slotId,
    'resolvedStatus': resolvedStatus?.name,
  };

  factory DutyLeave.fromJson(Map<String, dynamic> j) => DutyLeave(
    id: j['id'],
    date: j['date'],
    subjectId: j['subjectId'],
    tag: j['tag'],
    eventName: (j['eventName'] ?? '').toString(),
    reason: (j['reason'] ?? '').toString(),
    compensatedAttendanceId: j['compensatedAttendanceId'],
    slotId: j['slotId'],
    resolvedStatus: j['resolvedStatus'] == null
        ? null
        : AttendanceStatus.values.firstWhere(
            (e) => e.name == j['resolvedStatus'],
          ),
  );
}

// Syllabus tracking models. These are stored alongside the existing attendance
// state so older installations can load them with empty defaults.
enum TopicProgress { notStarted, inProgress, completed }

extension TopicProgressX on TopicProgress {
  String get label => switch (this) {
    TopicProgress.notStarted => 'Not started',
    TopicProgress.inProgress => 'In progress',
    TopicProgress.completed => 'Completed',
  };
}

@immutable
class SyllabusResource {
  const SyllabusResource({
    required this.title,
    required this.url,
    this.type = 'other',
  });
  final String title;
  final String url;
  final String type;
  Map<String, dynamic> toJson() => {'title': title, 'url': url, 'type': type};
  factory SyllabusResource.fromJson(Map<String, dynamic> json) =>
      SyllabusResource(
        title: (json['title'] ?? '').toString(),
        url: (json['url'] ?? json['drive_url'] ?? '').toString(),
        type: (json['type'] ?? 'other').toString(),
      );
}

@immutable
class SyllabusTopic {
  const SyllabusTopic({
    required this.id,
    required this.title,
    this.progress = TopicProgress.notStarted,
    this.resources = const [],
  });
  final String id;
  final String title;
  final TopicProgress progress;
  final List<SyllabusResource> resources;
  SyllabusTopic copyWith({
    String? title,
    TopicProgress? progress,
    List<SyllabusResource>? resources,
  }) => SyllabusTopic(
    id: id,
    title: title ?? this.title,
    progress: progress ?? this.progress,
    resources: resources ?? this.resources,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'progress': progress.name,
    'resources': resources.map((e) => e.toJson()).toList(),
  };
  factory SyllabusTopic.fromJson(Map<String, dynamic> json) => SyllabusTopic(
    id: (json['id'] ?? '').toString(),
    title: (json['title'] ?? '').toString(),
    progress: TopicProgress.values.firstWhere(
      (e) => e.name == json['progress'],
      orElse: () => TopicProgress.notStarted,
    ),
    resources: (json['resources'] as List? ?? const [])
        .map((e) => SyllabusResource.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
  );
}

@immutable
class SyllabusModule {
  const SyllabusModule({
    required this.id,
    required this.moduleNo,
    required this.title,
    this.contactHours,
    this.topics = const [],
  });
  final String id;
  final int moduleNo;
  final String title;
  final num? contactHours;
  final List<SyllabusTopic> topics;
  SyllabusModule copyWith({String? title, List<SyllabusTopic>? topics}) =>
      SyllabusModule(
        id: id,
        moduleNo: moduleNo,
        title: title ?? this.title,
        contactHours: contactHours,
        topics: topics ?? this.topics,
      );
  Map<String, dynamic> toJson() => {
    'id': id,
    'moduleNo': moduleNo,
    'title': title,
    'contactHours': contactHours,
    'topics': topics.map((e) => e.toJson()).toList(),
  };
  factory SyllabusModule.fromJson(Map<String, dynamic> json) => SyllabusModule(
    id: (json['id'] ?? '').toString(),
    moduleNo: (json['moduleNo'] as num?)?.toInt() ?? 0,
    title: (json['title'] ?? '').toString(),
    contactHours: json['contactHours'] as num?,
    topics: (json['topics'] as List? ?? const [])
        .map((e) => SyllabusTopic.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
  );
}

@immutable
class SyllabusCourse {
  const SyllabusCourse({
    required this.courseCode,
    required this.title,
    this.credits,
    this.subjectId,
    this.modules = const [],
    this.teachingSequence = const [],
    this.sequenceRationale = '',
    this.labLinks = const {},
    this.resources = const [],
  });
  final String courseCode;
  final String title;
  final num? credits;
  final String? subjectId;
  final List<SyllabusModule> modules;
  final List<String> teachingSequence;
  final String sequenceRationale;
  final Map<String, String> labLinks;
  final List<SyllabusResource> resources;
  SyllabusCourse copyWith({
    String? title,
    String? subjectId,
    bool clearSubject = false,
    List<SyllabusModule>? modules,
    List<String>? teachingSequence,
    String? sequenceRationale,
    List<SyllabusResource>? resources,
  }) => SyllabusCourse(
    courseCode: courseCode,
    title: title ?? this.title,
    credits: credits,
    subjectId: clearSubject ? null : subjectId ?? this.subjectId,
    modules: modules ?? this.modules,
    teachingSequence: teachingSequence ?? this.teachingSequence,
    sequenceRationale: sequenceRationale ?? this.sequenceRationale,
    labLinks: labLinks,
    resources: resources ?? this.resources,
  );
  List<SyllabusTopic> get topics => modules.expand((m) => m.topics).toList();
  SyllabusTopic? topicById(String id) {
    for (final module in modules) {
      for (final topic in module.topics) {
        if (topic.id == id) return topic;
      }
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'courseCode': courseCode,
    'title': title,
    'credits': credits,
    'subjectId': subjectId,
    'modules': modules.map((e) => e.toJson()).toList(),
    'teachingSequence': teachingSequence,
    'sequenceRationale': sequenceRationale,
    'labLinks': labLinks,
    'resources': resources.map((e) => e.toJson()).toList(),
  };
  factory SyllabusCourse.fromJson(Map<String, dynamic> json) => SyllabusCourse(
    courseCode: (json['courseCode'] ?? '').toString(),
    title: (json['title'] ?? '').toString(),
    credits: json['credits'] as num?,
    subjectId: json['subjectId']?.toString(),
    modules: (json['modules'] as List? ?? const [])
        .map((e) => SyllabusModule.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
    teachingSequence: List<String>.from(json['teachingSequence'] ?? const []),
    sequenceRationale: (json['sequenceRationale'] ?? '').toString(),
    labLinks: Map<String, String>.from(json['labLinks'] ?? const {}),
    resources: (json['resources'] as List? ?? const [])
        .map((e) => SyllabusResource.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
  );
}

@immutable
class ClassCoverage {
  const ClassCoverage({
    required this.id,
    required this.date,
    required this.courseCode,
    required this.subjectId,
    this.slotId,
    this.topicIds = const [],
    this.topicTitles = const {},
    this.notes = '',
    this.resources = const [],
    required this.createdAt,
    required this.updatedAt,
  });
  final String id;
  final String date;
  final String courseCode;
  final String subjectId;
  final String? slotId;
  final List<String> topicIds;
  // Snapshot titles keep historical logs readable after syllabus edits.
  final Map<String, String> topicTitles;
  final String notes;
  final List<SyllabusResource> resources;
  final String createdAt;
  final String updatedAt;
  String get storageKey =>
      slotId == null ? '$date|$subjectId' : '$date|$slotId';
  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date,
    'courseCode': courseCode,
    'subjectId': subjectId,
    'slotId': slotId,
    'topicIds': topicIds,
    'topicTitles': topicTitles,
    'notes': notes,
    'resources': resources.map((e) => e.toJson()).toList(),
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
  factory ClassCoverage.fromJson(Map<String, dynamic> json) => ClassCoverage(
    id: (json['id'] ?? '').toString(),
    date: (json['date'] ?? '').toString(),
    courseCode: (json['courseCode'] ?? '').toString(),
    subjectId: (json['subjectId'] ?? '').toString(),
    slotId: json['slotId']?.toString(),
    topicIds: List<String>.from(json['topicIds'] ?? const []),
    topicTitles: Map<String, String>.from(json['topicTitles'] ?? const {}),
    notes: (json['notes'] ?? '').toString(),
    resources: (json['resources'] as List? ?? const [])
        .map((e) => SyllabusResource.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
    createdAt: (json['createdAt'] ?? '').toString(),
    updatedAt: (json['updatedAt'] ?? '').toString(),
  );
}
