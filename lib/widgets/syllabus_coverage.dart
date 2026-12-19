import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';

class SyllabusCoverageButton extends StatelessWidget {
  const SyllabusCoverageButton({
    super.key,
    required this.app,
    required this.date,
    required this.slot,
  });
  final AppController app;
  final DateTime date;
  final LectureSlot slot;

  @override
  Widget build(BuildContext context) {
    if (!app.syllabusEnabled) return const SizedBox.shrink();
    final coverage = app.coverageForSlot(date, slot.id);
    final course = coverage == null
        ? app.courseForSubject(slot.subjectId)
        : app.courseByCode(coverage.courseCode);
    if (course == null) return const SizedBox.shrink();
    final count = coverage?.topicIds.length ?? 0;
    final next = app.nextSuggestedTopic(course);
    final hasNotes =
        coverage != null &&
        (coverage.notes.trim().isNotEmpty || coverage.resources.isNotEmpty);
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          visualDensity: VisualDensity.compact,
        ),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: AppColors.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          builder: (sheetContext) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
            ),
            child: _CoverageEditor(
              app: app,
              date: date,
              slot: slot,
              course: course,
              existing: coverage,
            ),
          ),
        ),
        icon: Icon(
          coverage == null ? Icons.menu_book_outlined : Icons.menu_book,
          size: 17,
          color: AppColors.primary,
        ),
        label: Text(
          count > 0
              ? 'Syllabus · $count topic${count == 1 ? '' : 's'}'
              : hasNotes
              ? 'Syllabus · notes'
              : next == null
              ? 'Add syllabus'
              : 'Next: ${next.title}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: AppColors.primary),
        ),
      ),
    );
  }
}

class _CoverageEditor extends StatefulWidget {
  const _CoverageEditor({
    required this.app,
    required this.date,
    required this.slot,
    required this.course,
    this.existing,
  });
  final AppController app;
  final DateTime date;
  final LectureSlot slot;
  final SyllabusCourse course;
  final ClassCoverage? existing;
  @override
  State<_CoverageEditor> createState() => _CoverageEditorState();
}

class _CoverageEditorState extends State<_CoverageEditor> {
  late Set<String> selected;
  late TextEditingController notes;
  final titleController = TextEditingController();
  final urlController = TextEditingController();
  late List<SyllabusResource> resources;
  String search = '';

  @override
  void initState() {
    super.initState();
    selected = {...?widget.existing?.topicIds};
    notes = TextEditingController(text: widget.existing?.notes ?? '');
    resources = [...?widget.existing?.resources];
  }

  @override
  void dispose() {
    notes.dispose();
    titleController.dispose();
    urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final next = widget.app.nextSuggestedTopic(widget.course);
    final currentTopicIds = widget.course.topics
        .map((topic) => topic.id)
        .toSet();
    final archivedTitles = widget.existing == null
        ? <MapEntry<String, String>>[]
        : widget.existing!.topicTitles.entries
              .where(
                (entry) =>
                    selected.contains(entry.key) &&
                    !currentTopicIds.contains(entry.key),
              )
              .toList();
    final filteredModules = widget.course.modules
        .map((module) {
          final topics = module.topics
              .where(
                (topic) =>
                    search.isEmpty ||
                    topic.title.toLowerCase().contains(search.toLowerCase()),
              )
              .toList();
          return (module, topics);
        })
        .where((item) => item.$2.isNotEmpty)
        .toList();

    final media = MediaQuery.of(context);
    final availableHeight = media.size.height - media.viewInsets.bottom;

    return SizedBox(
      height: availableHeight * .92,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.course.title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${widget.course.courseCode} · ${_dateLabel(widget.date)}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          if (next != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Suggested next · ${next.title}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
            child: TextField(
              scrollPadding: const EdgeInsets.only(bottom: 120),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Find a syllabus topic',
                isDense: true,
              ),
              onChanged: (value) => setState(() => search = value),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                if (archivedTitles.isNotEmpty)
                  Card(
                    color: AppColors.duty,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Previously recorded topics',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.dutyText,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 5,
                            runSpacing: 5,
                            children: [
                              for (final entry in archivedTitles)
                                InputChip(
                                  label: Text(
                                    entry.value,
                                    style: const TextStyle(fontSize: 10),
                                  ),
                                  onDeleted: () => setState(
                                    () => selected.remove(entry.key),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                for (final item in filteredModules)
                  Card(
                    color: AppColors.background,
                    child: ExpansionTile(
                      key: ValueKey('${item.$1.id}-$search'),
                      initiallyExpanded: search.isNotEmpty,
                      title: Text(
                        'Module ${item.$1.moduleNo} · ${item.$1.title}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      children: [
                        for (final topic in item.$2)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                            ),
                            controlAffinity: ListTileControlAffinity.leading,
                            value: selected.contains(topic.id),
                            onChanged: (value) => setState(() {
                              if (value == true) {
                                selected.add(topic.id);
                              } else {
                                selected.remove(topic.id);
                              }
                            }),
                            title: Text(
                              topic.title,
                              style: const TextStyle(fontSize: 12),
                            ),
                            subtitle: Text(
                              widget.existing?.topicTitles[topic.id] != null &&
                                      widget.existing!.topicTitles[topic.id] !=
                                          topic.title
                                  ? 'Recorded as: ${widget.existing!.topicTitles[topic.id]}'
                                  : topic.progress.label,
                              style: const TextStyle(
                                fontSize: 10,
                                color: AppColors.muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: notes,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Class notes (optional)',
                    hintText: 'What was explained or assigned?',
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Reference links',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      '${resources.length}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final resource in widget.course.resources.where(
                  (r) => r.url.trim().isNotEmpty,
                ))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.link, size: 17),
                    title: Text(
                      resource.title,
                      style: const TextStyle(fontSize: 12),
                    ),
                    subtitle: Text(
                      resource.type,
                      style: const TextStyle(fontSize: 10),
                    ),
                    trailing: IconButton(
                      tooltip: 'Open reference',
                      icon: const Icon(Icons.open_in_new, size: 17),
                      onPressed: () => _open(resource.url),
                    ),
                  ),
                for (final topic in widget.course.topics.where(
                  (t) => selected.contains(t.id),
                ))
                  for (final resource in topic.resources.where(
                    (r) => r.url.trim().isNotEmpty,
                  ))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.bookmark_outline, size: 17),
                      title: Text(
                        '${topic.title} · ${resource.title}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      subtitle: Text(
                        'Topic reference',
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppColors.muted,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Open reference',
                        icon: const Icon(Icons.open_in_new, size: 17),
                        onPressed: () => _open(resource.url),
                      ),
                    ),
                for (var i = 0; i < resources.length; i++)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.attach_file, size: 17),
                    title: Text(
                      resources[i].title,
                      style: const TextStyle(fontSize: 12),
                    ),
                    subtitle: Text(
                      resources[i].url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, size: 17),
                      onPressed: () => setState(() => resources.removeAt(i)),
                    ),
                    onTap: () => _open(resources[i].url),
                  ),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Link title',
                    hintText: 'e.g. NPTEL lecture 4',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: urlController,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          labelText: 'Google Drive or other URL',
                          hintText: 'https://…',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'Add link',
                      onPressed: _addResource,
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.save_outlined, size: 17),
                    label: const Text('Save class'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _addResource() {
    final title = titleController.text.trim();
    final url = urlController.text.trim();
    final parsed = Uri.tryParse(url);
    if (title.isEmpty ||
        parsed == null ||
        !parsed.hasScheme ||
        parsed.host.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a title and a valid full URL')),
      );
      return;
    }
    setState(() {
      resources.add(
        SyllabusResource(title: title, url: url, type: _resourceType(url)),
      );
      titleController.clear();
      urlController.clear();
    });
  }

  String _resourceType(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host.contains('drive.google.com') || host.contains('docs.google.com'))
      return 'Google Drive';
    if (host.contains('youtube.com') || host.contains('youtu.be'))
      return 'YouTube';
    if (host.contains('nptel')) return 'NPTEL';
    return 'Other';
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _save() async {
    await widget.app.saveClassCoverage(
      date: widget.date,
      courseCode: widget.course.courseCode,
      subjectId: widget.slot.subjectId,
      slotId: widget.slot.id,
      topicIds: selected.toList(),
      notes: notes.text,
      resources: resources,
    );
    if (mounted) Navigator.pop(context);
  }

  String _dateLabel(DateTime date) => '${date.day}/${date.month}/${date.year}';
}
