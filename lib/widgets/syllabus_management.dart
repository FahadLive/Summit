import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import './common.dart';

class SyllabusManagementSection extends StatelessWidget {
  const SyllabusManagementSection({super.key, required this.app});
  final AppController app;

  void _message(BuildContext context, String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          'Syllabus',
          action: 'Import JSON',
          onTap: () => _importJson(context),
        ),
        if (app.syllabusCourses.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'No syllabus imported yet.',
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
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        title: Text(
          course.title,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${course.courseCode} · $completed/${topics.length} completed${inProgress > 0 ? ' · $inProgress in progress' : ''}${mappedSubject == null ? ' · Not linked' : ''}',
          style: const TextStyle(fontSize: 11, color: AppColors.muted),
        ),
        children: [
          if (topics.isNotEmpty)
            LinearProgressIndicator(
              value: completed / topics.length,
              minHeight: 5,
              color: AppColors.primary,
              backgroundColor: AppColors.border,
            ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: app.subjects.any((s) => s.id == mappedSubject)
                ? mappedSubject
                : null,
            isExpanded: true,
            hint: const Text('Select a subject'),
            decoration: const InputDecoration(
              labelText: 'Linked attendance subject',
              isDense: true,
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
          if (course.resources.any((r) => r.url.trim().isNotEmpty))
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final resource in course.resources.where(
                    (r) => r.url.trim().isNotEmpty,
                  ))
                    ActionChip(
                      avatar: const Icon(Icons.link, size: 14),
                      label: Text(
                        resource.title,
                        style: const TextStyle(fontSize: 10),
                      ),
                      onPressed: () => _open(resource.url),
                    ),
                ],
              ),
            ),
          for (final module in course.modules)
            Card(
              color: AppColors.background,
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 10),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'M${module.moduleNo} · ${module.title}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      onSelected: (choice) async {
                        if (choice == 'edit')
                          await _editModule(context, course, module);
                        if (choice == 'delete') {
                          final ok = await app.deleteSyllabusModule(
                            course.courseCode,
                            module.id,
                          );
                          if (context.mounted)
                            _message(
                              context,
                              ok ? 'Module deleted' : 'Module has recorded class coverage and cannot be deleted',
                            );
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
                  '${module.topics.length} topics${module.contactHours == null ? '' : ' · ${module.contactHours} hrs'}',
                  style: const TextStyle(fontSize: 10, color: AppColors.muted),
                ),
                children: [
                  for (final topic in module.topics)
                    _topicRow(context, course, topic),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _addTopic(context, course, module),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Add topic'),
                    ),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _addModule(context, course),
              icon: const Icon(Icons.create_new_folder_outlined, size: 16),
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
                      fontSize: 11,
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
        onSelected: (choice) async {
          if (choice == 'edit') await _editTopic(context, course, topic);
          if (choice == 'started')
            await app.setTopicProgress(
              course.courseCode,
              topic.id,
              TopicProgress.inProgress,
            );
          if (choice == 'completed')
            await app.setTopicProgress(
              course.courseCode,
              topic.id,
              TopicProgress.completed,
            );
          if (choice == 'reset')
            await app.setTopicProgress(
              course.courseCode,
              topic.id,
              TopicProgress.notStarted,
            );
          if (choice == 'delete') {
            final deleted = await app.deleteSyllabusTopic(
              course.courseCode,
              topic.id,
            );
            if (context.mounted)
              _message(
                context,
                deleted ? 'Topic deleted' : 'Topic has class history; keep it or edit its title instead',
              );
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
        if (context.mounted)
          _message(
            context,
            'Syllabus imported and merged with existing progress',
          );
      } catch (error) {
        if (context.mounted)
          _message(
            context,
            'Import failed: ${error is FormatException ? error.message : 'Invalid JSON'}',
          );
      }
    }
    controller.dispose();
  }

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

  Future<void> _addTopic(
    BuildContext context,
    SyllabusCourse course,
    SyllabusModule module,
  ) async {
    final controller = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add topic'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Topic title'),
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
      await app.addSyllabusTopic(course.courseCode, module.id, title);
      if (context.mounted) _message(context, 'Topic added');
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
                            uri.host.isEmpty)
                          return;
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

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
