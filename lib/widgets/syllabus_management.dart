import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../services/syllabus_csv.dart';
import '../state/app_controller.dart';
import './common.dart';

class SyllabusManagementSection extends StatelessWidget {
  const SyllabusManagementSection({super.key, required this.app});
  final AppController app;

  // ---------- Shared helpers ----------

  void _message(BuildContext context, String text, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          backgroundColor: error ? AppColors.absentText : null,
        ),
      );
  }

  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String action,
    bool destructive = false,
  }) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(backgroundColor: AppColors.absentText)
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return yes == true;
  }

  PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label, {
    Color? color,
  }) => PopupMenuItem<String>(
    value: value,
    child: Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: color)),
      ],
    ),
  );

  // ---------- Layout ----------

  @override
  Widget build(BuildContext context) {
    final courses = app.syllabusCourses;
    final totalTopics = courses.fold<int>(0, (n, c) => n + c.topics.length);
    final doneTopics = courses.fold<int>(
      0,
      (n, c) =>
          n +
          c.topics.where((t) => t.progress == TopicProgress.completed).length,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: SectionTitle('Syllabus')),
            PopupMenuButton<String>(
              tooltip: 'More syllabus options',
              icon: const Icon(Icons.more_vert),
              onSelected: (choice) => _onMenu(context, choice),
              itemBuilder: (_) => [
                _menuItem('download', Icons.download_outlined, 'Download CSV'),
                _menuItem(
                  'template',
                  Icons.description_outlined,
                  'Download template',
                ),
                const PopupMenuDivider(),
                _menuItem('json', Icons.data_object, 'Paste JSON'),
              ],
            ),
          ],
        ),
        if (courses.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '${courses.length} course${courses.length == 1 ? '' : 's'} · '
              '$doneTopics of $totalTopics topics done',
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ),
        Row(
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _courseForm(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add course'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => _importCsv(context),
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              label: const Text('Import CSV'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (courses.isEmpty)
          _emptyState(context)
        else
          ...courses.map((course) => _courseCard(context, course)),
      ],
    );
  }

  Widget _emptyState(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: const [
            Icon(Icons.menu_book_outlined, size: 36, color: AppColors.muted),
            SizedBox(height: 10),
            Text(
              'No syllabus yet',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 4),
            Text(
              'Add a course by hand, or download the CSV template, fill it in '
              'Sheets or Excel, and import it here.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  void _onMenu(BuildContext context, String choice) {
    if (choice == 'download') {
      _shareCsv(
        context,
        SyllabusCsv.build(app.syllabusCourses),
        'syllabus.csv',
      );
    } else if (choice == 'template') {
      _shareCsv(context, SyllabusCsv.template(), 'syllabus_template.csv');
    } else if (choice == 'json') {
      _importJson(context);
    }
  }

  // ---------- Course card ----------

  Widget _courseCard(BuildContext context, SyllabusCourse course) {
    final topics = course.topics;
    final done = topics
        .where((t) => t.progress == TopicProgress.completed)
        .length;
    final inProgress = topics
        .where((t) => t.progress == TopicProgress.inProgress)
        .length;
    final linked =
        course.subjectId != null && app.subjectById(course.subjectId!) != null;
    final details = [
      course.courseCode,
      if (course.credits != null) '${course.credits} credits',
      if (!linked) 'not linked',
    ].join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        tilePadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        title: Row(
          children: [
            Expanded(
              child: Text(
                course.title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Course options',
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (choice) {
                if (choice == 'edit') _courseForm(context, course: course);
                if (choice == 'delete') _deleteCourse(context, course);
              },
              itemBuilder: (_) => [
                _menuItem('edit', Icons.edit_outlined, 'Edit course'),
                _menuItem(
                  'delete',
                  Icons.delete_outline,
                  'Delete course',
                  color: AppColors.absentText,
                ),
              ],
            ),
          ],
        ),
        subtitle: Text(
          details,
          style: TextStyle(
            fontSize: 11,
            color: linked ? AppColors.muted : AppColors.absentText,
          ),
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: topics.isEmpty ? 0 : done / topics.length,
                    minHeight: 6,
                    color: AppColors.primary,
                    backgroundColor: AppColors.border,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '$done/${topics.length}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (inProgress > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '$inProgress in progress',
                style: const TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: app.subjects.any((s) => s.id == course.subjectId)
                ? course.subjectId
                : null,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Attendance subject',
              helperText: linked
                  ? null
                  : 'Link this course to track attendance',
              isDense: true,
              border: const OutlineInputBorder(),
            ),
            items: app.subjects
                .where(
                  (s) => !app.syllabusCourses.any(
                    (other) =>
                        other.courseCode != course.courseCode &&
                        other.subjectId == s.id,
                  ),
                )
                .map(
                  (s) => DropdownMenuItem(
                    value: s.id,
                    child: Text(s.name, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) {
                app.mapSyllabusCourse(course.courseCode, value);
              }
            },
          ),
          if (course.resources.any((r) => r.url.trim().isNotEmpty)) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final resource in course.resources.where(
                  (r) => r.url.trim().isNotEmpty,
                ))
                  ActionChip(
                    avatar: const Icon(Icons.link, size: 16),
                    label: Text(
                      resource.title,
                      style: const TextStyle(fontSize: 11),
                    ),
                    onPressed: () => _open(resource.url),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          const Divider(height: 1),
          for (final module in course.modules)
            _moduleTile(context, course, module),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _addModule(context, course),
              icon: const Icon(Icons.create_new_folder_outlined, size: 18),
              label: const Text('Add module'),
            ),
          ),
          if (course.sequenceRationale.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text(
                'Why this teaching order?',
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    course.sequenceRationale,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _moduleTile(
    BuildContext context,
    SyllabusCourse course,
    SyllabusModule module,
  ) {
    final hours = module.contactHours == null
        ? ''
        : ' · ${module.contactHours} hrs';
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 4),
      childrenPadding: const EdgeInsets.only(left: 8, bottom: 8),
      title: Row(
        children: [
          Expanded(
            child: Text(
              'M${module.moduleNo} · ${module.title}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Module options',
            icon: const Icon(Icons.more_horiz, size: 18),
            onSelected: (choice) async {
              if (choice == 'edit') {
                await _editModule(context, course, module);
              }
              if (choice == 'delete') {
                final ok = await app.deleteSyllabusModule(
                  course.courseCode,
                  module.id,
                );
                if (context.mounted) {
                  _message(
                    context,
                    ok ? 'Module deleted' : 'Module has recorded coverage',
                    error: !ok,
                  );
                }
              }
            },
            itemBuilder: (_) => [
              _menuItem('edit', Icons.edit_outlined, 'Rename module'),
              _menuItem(
                'delete',
                Icons.delete_outline,
                'Delete module',
                color: AppColors.absentText,
              ),
            ],
          ),
        ],
      ),
      subtitle: Text(
        '${module.topics.length} topics$hours',
        style: const TextStyle(fontSize: 11, color: AppColors.muted),
      ),
      children: [
        for (final topic in module.topics) _topicRow(context, course, topic),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _addTopics(context, course, module),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add topics'),
          ),
        ),
      ],
    );
  }

  Widget _topicRow(
    BuildContext context,
    SyllabusCourse course,
    SyllabusTopic topic,
  ) {
    final done = topic.progress == TopicProgress.completed;
    final color = switch (topic.progress) {
      TopicProgress.notStarted => AppColors.muted,
      TopicProgress.inProgress => AppColors.dutyText,
      TopicProgress.completed => AppColors.primary,
    };
    final icon = switch (topic.progress) {
      TopicProgress.notStarted => Icons.radio_button_unchecked,
      TopicProgress.inProgress => Icons.timelapse,
      TopicProgress.completed => Icons.check_circle,
    };
    final nextLabel = switch (topic.progress) {
      TopicProgress.notStarted => 'Mark in progress',
      TopicProgress.inProgress => 'Mark completed',
      TopicProgress.completed => 'Reset progress',
    };

    return Row(
      children: [
        // Tapping the status cycles through progress states.
        IconButton(
          tooltip: nextLabel,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: EdgeInsets.zero,
          icon: Icon(icon, size: 20, color: color),
          onPressed: () => _cycleProgress(context, course, topic),
        ),
        Expanded(
          child: Text(
            topic.title,
            style: TextStyle(
              fontSize: 13,
              color: done ? AppColors.muted : AppColors.text,
              decoration: done ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
        if (topic.resources.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.link, size: 14, color: AppColors.muted),
                const SizedBox(width: 2),
                Text(
                  '${topic.resources.length}',
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
        PopupMenuButton<String>(
          tooltip: 'Topic options',
          icon: const Icon(Icons.more_vert, size: 18),
          onSelected: (choice) async {
            if (choice == 'edit') {
              await _editTopic(context, course, topic);
            } else if (choice == 'delete') {
              final deleted = await app.deleteSyllabusTopic(
                course.courseCode,
                topic.id,
              );
              if (context.mounted) {
                _message(
                  context,
                  deleted
                      ? 'Topic deleted'
                      : 'Topic has class history. Edit its title instead.',
                  error: !deleted,
                );
              }
            } else {
              final progress = switch (choice) {
                'started' => TopicProgress.inProgress,
                'completed' => TopicProgress.completed,
                _ => TopicProgress.notStarted,
              };
              await app.setTopicProgress(course.courseCode, topic.id, progress);
            }
          },
          itemBuilder: (_) => [
            _menuItem('edit', Icons.edit_outlined, 'Edit topic and links'),
            _menuItem('started', Icons.timelapse, 'Mark in progress'),
            _menuItem(
              'completed',
              Icons.check_circle_outline,
              'Mark completed',
            ),
            _menuItem('reset', Icons.radio_button_unchecked, 'Reset progress'),
            const PopupMenuDivider(),
            _menuItem(
              'delete',
              Icons.delete_outline,
              'Delete topic',
              color: AppColors.absentText,
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _cycleProgress(
    BuildContext context,
    SyllabusCourse course,
    SyllabusTopic topic,
  ) async {
    final next = switch (topic.progress) {
      TopicProgress.notStarted => TopicProgress.inProgress,
      TopicProgress.inProgress => TopicProgress.completed,
      TopicProgress.completed => TopicProgress.notStarted,
    };
    await app.setTopicProgress(course.courseCode, topic.id, next);
  }

  // ---------- Course form ----------

  Future<void> _courseForm(
    BuildContext context, {
    SyllabusCourse? course,
  }) async {
    final isNew = course == null;
    final code = TextEditingController(text: course?.courseCode ?? '');
    final title = TextEditingController(text: course?.title ?? '');
    final credits = TextEditingController(
      text: course?.credits?.toString() ?? '',
    );
    String? error;

    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(isNew ? 'Add course' : 'Edit course'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: code,
                    enabled: isNew,
                    autofocus: isNew,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: 'Course code',
                      helperText: isNew
                          ? 'Cannot be changed later'
                          : 'Fixed after creation',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: title,
                    autofocus: !isNew,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Course title',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: credits,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Credits (optional)',
                    ),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          error!,
                          style: const TextStyle(
                            color: AppColors.absentText,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final problem = _courseProblem(
                  code.text,
                  title.text,
                  credits.text,
                  isNew: isNew,
                );
                if (problem != null) {
                  set(() => error = problem);
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (save == true && context.mounted) {
      final cr = num.tryParse(credits.text.trim());
      if (isNew) {
        await app.addSyllabusCourse(
          code: code.text,
          title: title.text,
          credits: cr,
        );
        if (context.mounted) _message(context, 'Course added');
      } else {
        await app.updateSyllabusCourse(
          course.courseCode,
          title: title.text,
          credits: cr,
        );
        if (context.mounted) _message(context, 'Course updated');
      }
    }
    code.dispose();
    title.dispose();
    credits.dispose();
  }

  String? _courseProblem(
    String code,
    String title,
    String credits, {
    required bool isNew,
  }) {
    if (code.trim().isEmpty || title.trim().isEmpty) {
      return 'Course code and title are required.';
    }
    if (isNew && app.courseByCode(code.trim()) != null) {
      return 'A course with code ${code.trim()} already exists.';
    }
    if (credits.trim().isNotEmpty && num.tryParse(credits.trim()) == null) {
      return 'Credits must be a number.';
    }
    return null;
  }

  Future<void> _deleteCourse(
    BuildContext context,
    SyllabusCourse course,
  ) async {
    if (!app.canDeleteSyllabusCourse(course.courseCode)) {
      _message(
        context,
        'This course has recorded class coverage. Clear that coverage before deleting it.',
        error: true,
      );
      return;
    }
    final yes = await _confirm(
      context,
      title: 'Delete course?',
      body:
          '“${course.title}” and its ${course.topics.length} topics will be removed. Attendance records are kept.',
      action: 'Delete',
      destructive: true,
    );
    if (!yes || !context.mounted) return;
    final ok = await app.deleteSyllabusCourse(course.courseCode);
    if (context.mounted) {
      _message(
        context,
        ok ? 'Course deleted' : 'Course could not be deleted',
        error: !ok,
      );
    }
  }

  // ---------- CSV ----------

  Future<void> _importCsv(BuildContext context) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import CSV'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Fill in the template, then choose the file. Keep the header '
                  'row and the topic_id values so progress is preserved.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _shareCsv(
                      context,
                      SyllabusCsv.template(),
                      'syllabus_template.csv',
                    ),
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Download template'),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, 'pick'),
            icon: const Icon(Icons.upload_file_outlined, size: 18),
            label: const Text('Choose file'),
          ),
        ],
      ),
    );
    if (choice == 'pick' && context.mounted) {
      await _pickAndImport(context);
    }
  }

  /// Picks a CSV file, shows the summary, and imports it after confirmation.

  Future<void> _pickAndImport(BuildContext context) async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['csv'],
      );

      if (picked == null || !context.mounted) return;

      final bytes = await picked.readAsBytes();

      if (!context.mounted) return;

      final json = SyllabusCsv.toJson(utf8.decode(bytes));

      final ok = await _confirm(
        context,
        title: 'Import CSV?',
        body:
            'Found ${SyllabusCsv.describe(json)}. Titles and links will be replaced with the file’s values. Progress is kept. Rows removed from the file are not deleted from the app.',
        action: 'Import',
      );

      if (!ok || !context.mounted) return;

      await app.importSyllabusMap(json, overwriteText: true);

      if (context.mounted) {
        _message(context, 'CSV imported');
      }
    } catch (e) {
      if (context.mounted) {
        _message(
          context,
          'Import failed: ${e is FormatException ? e.message : 'Could not read that file'}',
          error: true,
        );
      }
    }
  }

  Future<void> _shareCsv(BuildContext context, String csv, String name) async {
    try {
      // BOM so Excel and Sheets detect UTF-8 correctly.
      final bytes = Uint8List.fromList(utf8.encode('\uFEFF$csv'));
      final XFile file;
      if (kIsWeb) {
        file = XFile.fromData(bytes, mimeType: 'text/csv', name: name);
      } else {
        final dir = await getTemporaryDirectory();
        final f = File('${dir.path}/$name');
        await f.writeAsBytes(bytes, flush: true);
        file = XFile(f.path, mimeType: 'text/csv', name: name);
      }
      await SharePlus.instance.share(
        ShareParams(files: [file], text: 'Syllabus CSV'),
      );
    } catch (e) {
      debugPrint('Syllabus CSV share failed: $e');
      if (context.mounted) {
        _message(context, 'Could not create the CSV file', error: true);
      }
    }
  }

  // ---------- Modules and topics ----------

  Future<void> _addModule(BuildContext context, SyllabusCourse course) async {
    final controller = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add module'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Module title'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (title != null && title.trim().isNotEmpty) {
      await app.addSyllabusModule(course.courseCode, title);
      if (context.mounted) _message(context, 'Module added');
    }
    controller.dispose();
  }

  Future<void> _editModule(
    BuildContext context,
    SyllabusCourse course,
    SyllabusModule module,
  ) async {
    final controller = TextEditingController(text: module.title);
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename module'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Module title'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (title != null && title.trim().isNotEmpty) {
      await app.editSyllabusModule(course.courseCode, module.id, title);
      if (context.mounted) _message(context, 'Module updated');
    }
    controller.dispose();
  }

  /// One topic per line, so a whole unit can be entered at once.
  Future<void> _addTopics(
    BuildContext context,
    SyllabusCourse course,
    SyllabusModule module,
  ) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final count = controller.text
              .split('\n')
              .where((l) => l.trim().isNotEmpty)
              .length;
          return AlertDialog(
            title: const Text('Add topics'),
            content: SizedBox(
              width: 420,
              child: TextField(
                controller: controller,
                autofocus: true,
                minLines: 4,
                maxLines: 12,
                onChanged: (_) => set(() {}),
                decoration: InputDecoration(
                  labelText: 'Topic titles',
                  helperText: count == 0
                      ? 'One topic per line'
                      : '$count topic${count == 1 ? '' : 's'} will be added',
                  alignLabelWithHint: true,
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: count == 0
                    ? null
                    : () => Navigator.pop(ctx, controller.text),
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    );
    if (text != null) {
      final lines = text.split('\n');
      final count = lines.where((l) => l.trim().isNotEmpty).length;
      await app.addSyllabusTopics(course.courseCode, module.id, lines);
      if (context.mounted && count > 0) {
        _message(context, '$count topic${count == 1 ? '' : 's'} added');
      }
    }
    controller.dispose();
  }

  Future<void> _editTopic(
    BuildContext context,
    SyllabusCourse course,
    SyllabusTopic topic,
  ) async {
    final title = TextEditingController(text: topic.title);
    final linkTitle = TextEditingController();
    final linkUrl = TextEditingController();
    final resources = [...topic.resources];

    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Edit topic'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Topic title'),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Reference links',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.muted,
                    ),
                  ),
                  if (resources.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        'No links yet',
                        style: TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                    ),
                  for (var i = 0; i < resources.length; i++)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.link, size: 18),
                      title: Text(
                        resources[i].title,
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        resources[i].url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove link',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => set(() => resources.removeAt(i)),
                      ),
                    ),
                  const Divider(height: 20),
                  TextField(
                    controller: linkTitle,
                    decoration: const InputDecoration(labelText: 'Link name'),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: linkUrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'URL',
                      helperText: 'Must start with https://',
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        final uri = Uri.tryParse(linkUrl.text.trim());
                        if (linkTitle.text.trim().isEmpty ||
                            uri == null ||
                            !uri.hasScheme ||
                            uri.host.isEmpty) {
                          return;
                        }
                        set(() {
                          resources.add(
                            SyllabusResource(
                              title: linkTitle.text.trim(),
                              url: linkUrl.text.trim(),
                              type: 'other',
                            ),
                          );
                          linkTitle.clear();
                          linkUrl.clear();
                        });
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add link'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (save == true && title.text.trim().isNotEmpty) {
      await app.editSyllabusTopic(
        course.courseCode,
        topic.id,
        title: title.text.trim(),
        resources: resources,
      );
      if (context.mounted) _message(context, 'Topic updated');
    }
    title.dispose();
    linkTitle.dispose();
    linkUrl.dispose();
  }

  Future<void> _importJson(BuildContext context) async {
    final controller = TextEditingController();
    final source = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste syllabus JSON'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            minLines: 8,
            maxLines: 15,
            decoration: const InputDecoration(
              hintText: 'Paste the syllabus JSON here',
              alignLabelWithHint: true,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (source != null && source.trim().isNotEmpty) {
      try {
        await app.importSyllabusJson(source);
        if (context.mounted) {
          _message(
            context,
            'Syllabus imported and merged with existing progress',
          );
        }
      } catch (error) {
        if (context.mounted) {
          _message(
            context,
            'Import failed: ${error is FormatException ? error.message : 'Invalid JSON'}',
            error: true,
          );
        }
      }
    }
    controller.dispose();
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
