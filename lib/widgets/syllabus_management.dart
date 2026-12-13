import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

  void _message(BuildContext context, String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'OK',
            onPressed: () {
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
            },
          ),
          persist: true, // Flutter 3.38+ supports; disable auto-dismiss
          duration: const Duration(seconds: 8), // Fallback for older versions
        ),
      );
  }

  Future<bool> _confirm(BuildContext context, String title, String body) async {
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
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    return yes == true;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Syllabus'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            FilledButton.icon(
              onPressed: () => _courseForm(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add course'),
            ),
            OutlinedButton.icon(
              onPressed: () => _importCsv(context),
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              label: const Text('Import CSV'),
            ),
            OutlinedButton.icon(
              onPressed: () => _shareCsv(
                context,
                SyllabusCsv.build(app.syllabusCourses),
                'syllabus.csv',
              ),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Download CSV'),
            ),
            OutlinedButton.icon(
              onPressed: () => _shareCsv(
                context,
                SyllabusCsv.template(),
                'syllabus_template.csv',
              ),
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('Template'),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Download, edit in Sheets or Excel, then import. Keep the header row and topic_id values.',
            style: TextStyle(fontSize: 11, color: AppColors.muted),
          ),
        ),
        if (app.syllabusCourses.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'No syllabus yet. Add a course or import a CSV.',
                style: TextStyle(color: AppColors.muted),
              ),
            ),
          )
        else
          ...app.syllabusCourses.map((course) => _courseCard(context, course)),
      ],
    );
  }

  Widget _courseCard(BuildContext context, SyllabusCourse course) {
    final topics = course.topics;
    final completed = topics
        .where((t) => t.progress == TopicProgress.completed)
        .length;
    final inProgress = topics
        .where((t) => t.progress == TopicProgress.inProgress)
        .length;
    final mappedSubject = course.subjectId;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        // ⚠️ Key fix: remove custom trailing, let ExpansionTile use default expand arrow
        // Course actions move to title Row's PopupMenuButton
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
              padding: EdgeInsets.zero,
              // Ensure touch target not less than 48dp
              splashRadius: 24,
              onSelected: (choice) {
                if (choice == 'edit') _courseForm(context, course: course);
                if (choice == 'delete') _deleteCourse(context, course);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit course')),
                PopupMenuItem(value: 'delete', child: Text('Delete course')),
              ],
            ),
          ],
        ),
        subtitle: Text(
          '${course.courseCode} · $completed/${topics.length} completed'
          '${inProgress > 0 ? ' · $inProgress in progress' : ''}'
          '${mappedSubject == null ? ' · Not linked' : ''}',
          style: const TextStyle(fontSize: 11, color: AppColors.muted),
        ),
        children: [
          // Progress bar
          if (topics.isNotEmpty) ...[
            LinearProgressIndicator(
              value: completed / topics.length,
              minHeight: 5,
              color: AppColors.primary,
              backgroundColor: AppColors.border,
            ),
            const SizedBox(height: 12),
          ],

          // Subject dropdown: remove hint, keep label only (avoid redundancy)
          DropdownButtonFormField<String>(
            value: app.subjects.any((s) => s.id == mappedSubject)
                ? mappedSubject
                : null,
            isExpanded: true,
            // Remove hint: const Text('Select a subject'),
            decoration: const InputDecoration(
              labelText: 'Linked attendance subject',
              isDense: true,
              border: OutlineInputBorder(),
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
              if (value != null)
                app.mapSyllabusCourse(course.courseCode, value);
            },
          ),
          const SizedBox(height: 8),

          // Resources
          if (course.resources.any((r) => r.url.trim().isNotEmpty))
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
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
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                    ),
                ],
              ),
            ),

          // Modules: flatten and ensure touch targets for action buttons
          const SizedBox(height: 12),
          const Divider(),
          for (final module in course.modules)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 8),
                childrenPadding: const EdgeInsets.only(left: 16, bottom: 8),
                // Keep default shape to ensure semantics correctness (ExpansionTile is platform-adaptive)
                // Remove shape: const Border() and collapsedShape: const Border()
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'M${module.moduleNo} · ${module.title}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Module options',
                      icon: const Icon(Icons.more_horiz, size: 18),
                      padding: EdgeInsets.zero,
                      splashRadius: 24,
                      onSelected: (choice) async {
                        if (choice == 'edit')
                          await _editModule(context, course, module);
                        if (choice == 'delete') {
                          final ok = await app.deleteSyllabusModule(
                            course.courseCode,
                            module.id,
                          );
                          if (context.mounted) {
                            _message(
                              context,
                              ok
                                  ? 'Module deleted'
                                  : 'Module has recorded coverage',
                            );
                          }
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'edit',
                          child: Text('Rename module'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete module'),
                        ),
                      ],
                    ),
                  ],
                ),
                subtitle: Text(
                  '${module.topics.length} topics'
                  '${module.contactHours == null ? '' : ' · ${module.contactHours} hrs'}',
                  style: const TextStyle(fontSize: 10, color: AppColors.muted),
                ),
                children: [
                  for (final topic in module.topics)
                    _topicRow(context, course, topic),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _addTopics(context, course, module),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text(
                        'Add topics',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(
                          0,
                          48,
                        ), // Force 48dp touch height
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Add module button
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _addModule(context, course),
              icon: const Icon(Icons.create_new_folder_outlined, size: 18),
              label: const Text('Add module'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _topicRow(
    BuildContext context,
    SyllabusCourse course,
    SyllabusTopic topic,
  ) {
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
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(icon, size: 18, color: color),
      title: Text(topic.title, style: const TextStyle(fontSize: 11)),
      subtitle: topic.resources.isEmpty
          ? null
          : Text(
              '${topic.resources.length} reference link(s)',
              style: const TextStyle(fontSize: 9, color: AppColors.muted),
            ),
      trailing: PopupMenuButton<String>(
        tooltip: 'Topic options',
        splashRadius: 24,
        onSelected: (choice) async {
          if (choice == 'edit') await _editTopic(context, course, topic);
          if (choice == 'started') {
            await app.setTopicProgress(
              course.courseCode,
              topic.id,
              TopicProgress.inProgress,
            );
          }
          if (choice == 'completed') {
            await app.setTopicProgress(
              course.courseCode,
              topic.id,
              TopicProgress.completed,
            );
          }
          if (choice == 'reset') {
            await app.setTopicProgress(
              course.courseCode,
              topic.id,
              TopicProgress.notStarted,
            );
          }
          if (choice == 'delete') {
            final deleted = await app.deleteSyllabusTopic(
              course.courseCode,
              topic.id,
            );
            if (context.mounted) {
              _message(
                context,
                deleted ? 'Topic deleted' : 'Topic has class history; keep it or edit its title instead',
              );
            }
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'edit', child: Text('Edit topic / links')),
          PopupMenuItem(value: 'started', child: Text('Mark in progress')),
          PopupMenuItem(value: 'completed', child: Text('Mark completed')),
          PopupMenuItem(value: 'reset', child: Text('Reset progress')),
          PopupMenuDivider(),
          PopupMenuItem(value: 'delete', child: Text('Delete topic')),
        ],
      ),
    );
  }

  // ---------- Course form ----------

  Future<void> _courseForm(
    BuildContext context, {
    SyllabusCourse? course,
  }) async {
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
          title: Text(course == null ? 'Add course' : 'Edit course'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: code,
                    enabled: course == null,
                    decoration: InputDecoration(
                      labelText: 'Course code',
                      helperText: course == null
                          ? 'Cannot be changed later'
                          : null,
                    ),
                  ),
                  TextField(
                    controller: title,
                    autofocus: course != null,
                    decoration: const InputDecoration(
                      labelText: 'Course title',
                    ),
                  ),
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
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        error!,
                        style: const TextStyle(
                          color: AppColors.absentText,
                          fontSize: 12,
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
                  isNew: course == null,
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
    if (save == true) {
      final cr = num.tryParse(credits.text.trim());
      if (course == null) {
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
      );
      return;
    }
    final yes = await _confirm(
      context,
      'Delete course?',
      '“${course.title}” and its ${course.topics.length} topics will be removed. Attendance records are kept.',
    );
    if (!yes) return;
    final ok = await app.deleteSyllabusCourse(course.courseCode);
    if (context.mounted) {
      _message(context, ok ? 'Course deleted' : 'Course could not be deleted');
    }
  }

  // ---------- CSV ----------

  Future<void> _importCsv(BuildContext context) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv'],
      withData: true,
    );
    final bytes = picked?.files.first.bytes;
    if (bytes == null || !context.mounted) return;
    try {
      final json = SyllabusCsv.toJson(utf8.decode(bytes));
      final ok = await _confirm(
        context,
        'Import CSV?',
        'Found ${SyllabusCsv.describe(json)}. Course, module and topic names and links will be replaced with the file’s values. Progress is kept. Rows removed from the file are not deleted from the app.',
      );
      if (!ok) return;
      await app.importSyllabusMap(json, overwriteText: true);
      if (context.mounted) _message(context, 'CSV imported');
    } catch (e) {
      if (context.mounted) {
        _message(
          context,
          'Import failed: ${e is FormatException ? e.message : 'Could not read that file'}',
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
      await Share.shareXFiles([file], text: 'Syllabus CSV');
    } catch (e) {
      debugPrint('Syllabus CSV share failed: $e');
      if (context.mounted) _message(context, 'Could not create the CSV file');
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
          decoration: const InputDecoration(labelText: 'Module title'),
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
          decoration: const InputDecoration(labelText: 'Module title'),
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
      builder: (ctx) => AlertDialog(
        title: const Text('Add topics'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            autofocus: true,
            minLines: 3,
            maxLines: 10,
            decoration: const InputDecoration(
              labelText: 'Topic titles',
              helperText: 'One topic per line',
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
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (text != null) {
      final lines = text.split('\n');
      final count = lines.where((l) => l.trim().isNotEmpty).length;
      await app.addSyllabusTopics(course.courseCode, module.id, lines);
      if (context.mounted && count > 0) {
        _message(context, '$count topic(s) added');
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
          title: const Text('Edit syllabus topic'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Topic title'),
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < resources.length; i++)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        resources[i].title,
                        style: const TextStyle(fontSize: 11),
                      ),
                      subtitle: Text(
                        resources[i].url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 9),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () => set(() => resources.removeAt(i)),
                      ),
                    ),
                  TextField(
                    controller: linkTitle,
                    decoration: const InputDecoration(
                      labelText: 'Reference title',
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: linkUrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Google Drive / other URL',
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
                      icon: const Icon(Icons.add, size: 16),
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
        title: const Text('Import syllabus JSON'),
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
