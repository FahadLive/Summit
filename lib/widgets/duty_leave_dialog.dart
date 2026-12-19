import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import 'common.dart';

class DutyLeaveResult {
  const DutyLeaveResult({
    required this.subjectId,
    required this.date,
    required this.tag,
    required this.eventName,
    required this.reason,
  });
  final String subjectId;
  final DateTime date;
  final String tag;
  final String eventName;
  final String reason;
}

/// Pass [subjects] to let the user choose subject and date (Manage → Add).
/// Otherwise the subject is fixed to [initialSubjectId] and shown as a header
/// (Home and Calendar).
Future<DutyLeaveResult?> showDutyLeaveDialog(
  BuildContext context, {
  required AppController app,
  String? subjectName,
  String? initialSubjectId,
  List<Subject>? subjects,
  DateTime? initialDate,
  String initialTag = '',
  String initialEventName = '',
  String initialReason = '',
  String title = 'Mark duty leave',
  String confirmLabel = 'Save duty leave',
}) {
  return showDialog<DutyLeaveResult>(
    context: context,
    builder: (_) => DutyLeaveDialog(
      app: app,
      subjectName: subjectName,
      initialSubjectId: initialSubjectId,
      subjects: subjects,
      initialDate: initialDate,
      initialTag: initialTag,
      initialEventName: initialEventName,
      initialReason: initialReason,
      title: title,
      confirmLabel: confirmLabel,
    ),
  );
}

class DutyLeaveDialog extends StatefulWidget {
  const DutyLeaveDialog({
    super.key,
    required this.app,
    this.subjectName,
    this.initialSubjectId,
    this.subjects,
    this.initialDate,
    this.initialTag = '',
    this.initialEventName = '',
    this.initialReason = '',
    this.title = 'Mark duty leave',
    this.confirmLabel = 'Save duty leave',
  });

  final AppController app;
  final String? subjectName;
  final String? initialSubjectId;
  final List<Subject>? subjects;
  final DateTime? initialDate;
  final String initialTag;
  final String initialEventName;
  final String initialReason;
  final String title;
  final String confirmLabel;

  @override
  State<DutyLeaveDialog> createState() => _DutyLeaveDialogState();
}

class _DutyLeaveDialogState extends State<DutyLeaveDialog> {
  late String _tag;
  late String _subjectId;
  late DateTime _date;
  late final TextEditingController _eventController;
  late final TextEditingController _reasonController;

  bool get _pickSubjectAndDate => widget.subjects != null;

  @override
  void initState() {
    super.initState();
    final tags = widget.app.dutyTags;
    _tag = tags.contains(widget.initialTag)
        ? widget.initialTag
        : (tags.isEmpty ? '' : tags.first);
    final subjects = widget.subjects ?? const <Subject>[];
    _subjectId =
        widget.initialSubjectId ?? (subjects.isEmpty ? '' : subjects.first.id);
    _date = dateOnly(widget.initialDate ?? DateTime.now());
    _eventController = TextEditingController(text: widget.initialEventName)
      ..addListener(_refresh);
    _reasonController = TextEditingController(text: widget.initialReason);
  }

  @override
  void dispose() {
    _eventController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  bool get _canSave =>
      _tag.isNotEmpty &&
      _subjectId.isNotEmpty &&
      _eventController.text.trim().isNotEmpty;

  void _save() {
    if (!_canSave) return;
    Navigator.pop(
      context,
      DutyLeaveResult(
        subjectId: _subjectId,
        date: _date,
        tag: _tag,
        eventName: _eventController.text.trim(),
        reason: _reasonController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = _tag.isEmpty
        ? const <String>[]
        : widget.app.eventNamesFor(_tag);
    final eventEmpty = _eventController.text.trim().isEmpty;

    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_pickSubjectAndDate) ...[
              DropdownButtonFormField<String>(
                value: _subjectId.isEmpty ? null : _subjectId,
                decoration: const InputDecoration(labelText: 'Subject'),
                items: widget.subjects!
                    .map(
                      (s) => DropdownMenuItem(value: s.id, child: Text(s.name)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _subjectId = v);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Date'),
                subtitle: Text(shortDate(_date)),
                trailing: const Icon(Icons.calendar_month),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) setState(() => _date = dateOnly(d));
                },
              ),
            ] else
              _subjectHeader(),
            const SizedBox(height: 14),
            const _FieldLabel('Category'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in widget.app.dutyTags)
                  ChoiceChip(
                    label: Text(t),
                    selected: t == _tag,
                    selectedColor: AppColors.primarySoft,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: t == _tag ? AppColors.primary : AppColors.text,
                    ),
                    onSelected: (_) => setState(() => _tag = t),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _eventController,
              autofocus: !_pickSubjectAndDate,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'Program / event name',
                hintText: 'e.g. Blood donation camp',
                helperText: eventEmpty ? 'Required' : null,
                helperStyle: const TextStyle(color: AppColors.absentText),
              ),
            ),
            if (suggestions.isNotEmpty) ...[
              const SizedBox(height: 10),
              const _FieldLabel('Recent'),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final name in suggestions.take(6))
                    ActionChip(
                      label: Text(name),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _eventController.text = name,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _reasonController,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              decoration: const InputDecoration(
                labelText: 'Reason (optional)',
                hintText: 'e.g. Represented college at state level',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
          onPressed: _canSave ? _save : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }

  Widget _subjectHeader() => Row(
    children: [
      const Icon(Icons.menu_book_outlined, size: 18, color: AppColors.primary),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          widget.subjectName ?? '',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
      ),
    ],
  );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: AppColors.muted,
    ),
  );
}
