import '../models/app_models.dart';

class SyllabusCsv {
  SyllabusCsv._();

  static const headers = [
    'course_code',
    'course_title',
    'credits',
    'module_no',
    'module_title',
    'contact_hours',
    'topic_id',
    'topic_title',
    'links',
  ];

  static const _required = [
    'course_code',
    'course_title',
    'module_no',
    'module_title',
    'topic_title',
  ];

  // ---------- Export ----------

  static String build(List<SyllabusCourse> courses) {
    final rows = <List<String>>[headers];
    for (final course in courses) {
      final base = [course.courseCode, course.title, _num(course.credits)];
      if (course.modules.isEmpty) {
        rows.add([...base, '', '', '', '', '', '', '']);
        continue;
      }
      final byId = <String, (SyllabusModule, SyllabusTopic)>{};
      for (final module in course.modules) {
        for (final topic in module.topics) {
          byId[topic.id] = (module, topic);
        }
      }
      // Teaching sequence first, then any topic missing from it.
      final ordered = <String>{}
        ..addAll(course.teachingSequence.where((id) => byId.containsKey(id)))
        ..addAll(byId.keys);
      for (final id in ordered) {
        final entry = byId[id]!;
        rows.add([
          ...base,
          entry.$1.moduleNo.toString(),
          entry.$1.title,
          _num(entry.$1.contactHours),
          entry.$2.id,
          entry.$2.title,
          entry.$2.resources.map((r) => '${r.title} | ${r.url}').join(' ; '),
        ]);
      }
      // Modules without topics still get a row so they survive a round trip.
      for (final module in course.modules.where((m) => m.topics.isEmpty)) {
        rows.add([
          ...base,
          module.moduleNo.toString(),
          module.title,
          _num(module.contactHours),
          '',
          '',
          '',
        ]);
      }
    }
    return rows.map(_line).join('\r\n');
  }

  static String template() {
    final rows = <List<String>>[
      headers,
      [
        'EX101',
        'Example course',
        '4',
        '1',
        'Module one',
        '6',
        '',
        'First topic',
        'Notes | https://example.com ; Slides | https://example.com/slides',
      ],
      [
        'EX101',
        'Example course',
        '4',
        '1',
        'Module one',
        '6',
        '',
        'Second topic',
        '',
      ],
    ];
    return rows.map(_line).join('\r\n');
  }

  // ---------- Import ----------

  /// Parses the CSV into the same JSON shape the official syllabus uses, so it
  /// can go through the existing validation and merge logic.
  static Map<String, dynamic> toJson(String source) {
    final rows = _parseRows(source);
    if (rows.length < 2) {
      throw const FormatException(
        'The CSV needs a header row and at least one data row.',
      );
    }
    final index = <String, int>{};
    for (var i = 0; i < rows.first.length; i++) {
      index[rows.first[i].trim().toLowerCase()] = i;
    }
    final missing = _required.where((h) => !index.containsKey(h)).toList();
    if (missing.isNotEmpty) {
      throw FormatException(
        'Missing column(s): ${missing.join(', ')}. Keep the header row from the template.',
      );
    }

    String cell(List<String> row, String name) {
      final i = index[name];
      return i == null || i >= row.length ? '' : row[i].trim();
    }

    final courses = <String, _CourseBuild>{};
    for (var n = 1; n < rows.length; n++) {
      final row = rows[n];
      final line = n + 1;
      final code = cell(row, 'course_code');
      final courseTitle = cell(row, 'course_title');
      final creditsText = cell(row, 'credits');
      final moduleNoText = cell(row, 'module_no');
      final moduleTitle = cell(row, 'module_title');
      final hoursText = cell(row, 'contact_hours');
      final topicId = cell(row, 'topic_id');
      final topicTitle = cell(row, 'topic_title');

      if (row.every((c) => c.trim().isEmpty)) continue;
      if (code.isEmpty || courseTitle.isEmpty) {
        throw FormatException(
          'Row $line: course_code and course_title are required.',
        );
      }
      final credits = creditsText.isEmpty ? null : num.tryParse(creditsText);
      if (creditsText.isNotEmpty && credits == null) {
        throw FormatException('Row $line: credits must be a number.');
      }
      final course = courses.putIfAbsent(
        code,
        () => _CourseBuild(code, courseTitle, credits),
      );
      if (course.title != courseTitle) {
        throw FormatException(
          'Row $line: course_title for $code differs from earlier rows.',
        );
      }
      // Course-only row.
      if (moduleNoText.isEmpty && moduleTitle.isEmpty && topicTitle.isEmpty) {
        continue;
      }

      final moduleNo = int.tryParse(moduleNoText);
      if (moduleNo == null) {
        throw FormatException('Row $line: module_no must be a whole number.');
      }
      if (moduleTitle.isEmpty) {
        throw FormatException('Row $line: module_title is required.');
      }
      final hours = hoursText.isEmpty ? null : num.tryParse(hoursText);
      if (hoursText.isNotEmpty && hours == null) {
        throw FormatException('Row $line: contact_hours must be a number.');
      }
      final module = course.modules.putIfAbsent(
        moduleNo,
        () => _ModuleBuild(moduleNo, moduleTitle, hours),
      );
      if (module.title != moduleTitle) {
        throw FormatException(
          'Row $line: module $moduleNo of $code has two different titles.',
        );
      }

      // Module-only row.
      if (topicTitle.isEmpty) {
        if (topicId.isNotEmpty) {
          throw FormatException('Row $line: topic_id needs a topic_title.');
        }
        continue;
      }
      final id = topicId.isEmpty
          ? 'new_${code}_${DateTime.now().microsecondsSinceEpoch}_$line'
          : topicId;
      module.topics.add({
        'id': id,
        'title': topicTitle,
        'resources': _parseLinks(cell(row, 'links'), line),
      });
      course.sequence.add(id);
    }

    if (courses.isEmpty) {
      throw const FormatException('No courses found in the CSV.');
    }
    return {
      'courses': [
        for (final c in courses.values)
          {
            'course_code': c.code,
            'title': c.title,
            'credits': c.credits,
            'modules': [
              for (final m in c.modules.values)
                {
                  'module_no': m.no,
                  'title': m.title,
                  'contact_hours': m.hours,
                  'topics': m.topics,
                },
            ],
            'suggested_teaching_sequence': c.sequence,
          },
      ],
    };
  }

  /// Short summary for the confirmation dialog.
  static String describe(Map<String, dynamic> json) {
    final courses = json['courses'] as List;
    var modules = 0;
    var topics = 0;
    for (final c in courses) {
      final ms = (c as Map)['modules'] as List;
      modules += ms.length;
      for (final m in ms) {
        topics += ((m as Map)['topics'] as List).length;
      }
    }
    return '${courses.length} course(s), $modules module(s) and $topics topic(s)';
  }

  // ---------- Helpers ----------

  static String _num(num? value) => value == null ? '' : value.toString();

  static String _cell(String value) => '"${value.replaceAll('"', '""')}"';

  static String _line(List<String> row) => row.map(_cell).join(',');

  static List<Map<String, dynamic>> _parseLinks(String raw, int line) {
    final links = <Map<String, dynamic>>[];
    for (final part in raw.split(';')) {
      final text = part.trim();
      if (text.isEmpty) continue;
      final bar = text.indexOf('|');
      final title = bar < 0 ? '' : text.substring(0, bar).trim();
      final url = (bar < 0 ? text : text.substring(bar + 1)).trim();
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
        throw FormatException(
          'Row $line: "$url" is not a valid link. Links must start with https://',
        );
      }
      links.add({
        'title': title.isEmpty ? url : title,
        'url': url,
        'type': 'other',
      });
    }
    return links;
  }

  /// RFC 4180-style parser: handles quoted fields, escaped quotes, commas and
  /// line breaks inside quotes, and CRLF/LF line endings.
  static List<List<String>> _parseRows(String source) {
    final text = source.startsWith('\uFEFF') ? source.substring(1) : source;
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(c);
        }
      } else if (c == '"') {
        inQuotes = true;
      } else if (c == ',') {
        row.add(field.toString());
        field.clear();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(field.toString());
        field.clear();
        rows.add(row);
        row = <String>[];
      } else {
        field.write(c);
      }
    }
    if (inQuotes) {
      throw const FormatException('The CSV has an unclosed quote (").');
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows.where((r) => r.any((c) => c.trim().isNotEmpty)).toList();
  }
}

class _CourseBuild {
  _CourseBuild(this.code, this.title, this.credits);
  final String code;
  final String title;
  final num? credits;
  final modules = <int, _ModuleBuild>{};
  final sequence = <String>[];
}

class _ModuleBuild {
  _ModuleBuild(this.no, this.title, this.hours);
  final int no;
  final String title;
  final num? hours;
  final topics = <Map<String, dynamic>>[];
}
