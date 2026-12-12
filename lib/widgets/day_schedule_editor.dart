import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import 'common.dart';

/// Opens the editor for a single date. Everything saved here applies to that
/// date only; the weekly timetable is edited from the Timetable tab.
Future<void> showDayScheduleEditor(
  BuildContext context, {
  required AppController app,
  required DateTime date,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => DayScheduleEditor(app: app, date: date),
  );
}

/// Content comparison ignores slot IDs, matching how the controller decides
/// whether a day still follows the weekly pattern.
bool _sameDayContent(List<LectureSlot> a, List<LectureSlot> b) {
  String signature(LectureSlot slot) =>
      '${slot.subjectId}|${slot.startMinute}|${slot.endMinute}';
  if (a.length != b.length) return false;
  final left = a.map(signature).toList()..sort();
  final right = b.map(signature).toList()..sort();
  for (var i = 0; i < left.length; i++) {
    if (left[i] != right[i]) return false;
  }
  return true;
}

/// Subjects that may be chosen for the given lectures: every active subject,
/// plus archived or deleted subjects that a lecture still references so an
/// existing schedule can never lose its subject while being edited.
List<Subject> subjectOptionsFor(AppController app, List<LectureSlot> slots) {
  final used = slots.map((slot) => slot.subjectId).toSet();
  final options = <Subject>[
    for (final subject in app.subjects)
      if (!subject.archived || used.contains(subject.id)) subject,
  ];
  final known = app.subjects.map((subject) => subject.id).toSet();
  for (final id in used) {
    if (!known.contains(id)) {
      options.add(Subject(id: id, name: 'Archived subject'));
    }
  }
  return options;
}

class DayScheduleEditor extends StatefulWidget {
  const DayScheduleEditor({super.key, required this.app, required this.date});
  final AppController app;
  final DateTime date;
  @override
  State<DayScheduleEditor> createState() => _DayScheduleEditorState();
}

class _DayScheduleEditorState extends State<DayScheduleEditor> {
  late List<LectureSlot> draft;
  AppController get app => widget.app;
  DateTime get date => widget.date;

  @override
  void initState() {
    super.initState();
    draft = List.of(app.slotsFor(date));
  }

  bool get _customized => app.hasDayOverride(date);

  void _addLecture() {
    final active = app.subjects.where((subject) => !subject.archived).toList();
    if (active.isEmpty) {
      _message('Add a subject before scheduling lectures');
      return;
    }
    final start = draft.isEmpty
        ? AppConfig.firstLectureMinutes
        : draft.map((slot) => slot.endMinute).reduce((a, b) => a > b ? a : b);
    setState(() {
      draft = [
        ...draft,
        LectureSlot(
          id: app.newId('slot'),
          subjectId: active.first.id,
          startMinute: start,
          endMinute: start + AppConfig.lectureDurationMinutes,
        ),
      ];
    });
  }

  Future<void> _save() async {
    final ordered = [...draft]
      ..sort((a, b) {
        final byStart = a.startMinute.compareTo(b.startMinute);
        if (byStart != 0) return byStart;
        return a.endMinute.compareTo(b.endMinute);
      });
    for (final slot in ordered) {
      if (slot.endMinute <= slot.startMinute) {
        _message('End time must be after start time');
        return;
      }
    }
    final impact = app.dayScheduleImpact(date, ordered);
    if (!impact.isEmpty) {
      final confirmed = await _confirmRemoval(impact);
      if (!mounted || confirmed != true) return;
    }
    if (_sameDayContent(ordered, app.slotsFor(date))) {
      // Nothing was edited: close quietly, but still allow a redundant
      // override that now matches the weekly pattern to be dropped.
      await app.saveDayOverride(date, ordered);
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final stored = await app.saveDayOverride(date, ordered);
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            stored
                ? "This day's schedule updated. Weekly changes won't affect it."
                : 'This day follows the weekly schedule again.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _revert() async {
    final impact = app.dayScheduleImpact(date, app.templateSlotsFor(date));
    if (!impact.isEmpty) {
      final confirmed = await _confirmRemoval(impact, reverting: true);
      if (!mounted || confirmed != true) return;
    }
    final messenger = ScaffoldMessenger.of(context);
    await app.resetDayOverride(date);
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('This day follows the weekly schedule again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<bool?> _confirmRemoval(
    DayScheduleImpact impact, {
    bool reverting = false,
  }) {
    final parts = <String>[
      if (impact.attendance > 0)
        '${impact.attendance} attendance record${impact.attendance == 1 ? '' : 's'}',
      if (impact.dutyLeaves > 0)
        '${impact.dutyLeaves} duty leave${impact.dutyLeaves == 1 ? '' : 's'}',
      if (impact.coverages > 0)
        '${impact.coverages} syllabus log${impact.coverages == 1 ? '' : 's'}',
    ];
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          reverting ? 'Revert to weekly schedule?' : 'Remove lecture records?',
        ),
        content: Text(
          '${reverting ? 'Reverting this day' : 'Saving this day'} will remove '
          '${parts.join(', ')} for lectures that are changed or no longer '
          'scheduled. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.absentText,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(reverting ? 'Revert and remove' : 'Remove and save'),
          ),
        ],
      ),
    );
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    final isPast = dateOnly(date).isBefore(dateOnly(DateTime.now()));
    final subjects = subjectOptionsFor(app, draft);
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.9,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${weekdayName(date.weekday)}, ${defaultDateString(date)}',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _customized
                            ? "Changes apply to this day only. Weekly timetable edits won't affect it."
                            : 'Changes apply to this day only.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
            child: Row(
              children: [
                if (_customized)
                  const StatusChip(
                    label: 'Customized',
                    color: AppColors.duty,
                    foreground: AppColors.dutyText,
                  )
                else if (isPast)
                  const StatusChip(
                    label: 'Past date',
                    color: AppColors.off,
                    foreground: AppColors.muted,
                  ),
                const Spacer(),
                if (_customized)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.absentText,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _revert,
                    icon: const Icon(Icons.restore, size: 16),
                    label: const Text('Revert to weekly'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              children: [
                if (draft.isEmpty)
                  const SurfaceCard(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Column(
                        children: [
                          Icon(
                            Icons.event_busy_outlined,
                            size: 28,
                            color: AppColors.muted,
                          ),
                          SizedBox(height: 8),
                          Text(
                            'No classes on this day',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Add a lecture or save to make this a leave day.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ...draft.asMap().entries.map(
                    (entry) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: LectureSlotEditor(
                        slot: entry.value,
                        index: entry.key,
                        subjects: subjects,
                        onChanged: (updated) =>
                            setState(() => draft[entry.key] = updated),
                        onRemove: () =>
                            setState(() => draft.removeAt(entry.key)),
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.primary,
                      ),
                      onPressed: _addLecture,
                      icon: const Icon(Icons.add),
                      label: const Text('Add lecture'),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.muted,
                      ),
                      onPressed: draft.isEmpty ? null : () => _clearDay(),
                      icon: const Icon(Icons.block, size: 18),
                      label: const Text('No classes'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _save,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Save for this day'),
            ),
          ),
        ],
      ),
    );
  }

  void _clearDay() => setState(() => draft = []);
}

/// Editable lecture row shared by the weekly timetable and the day editor.
class LectureSlotEditor extends StatelessWidget {
  const LectureSlotEditor({
    super.key,
    required this.slot,
    required this.index,
    required this.subjects,
    required this.onChanged,
    required this.onRemove,
  });

  final LectureSlot slot;
  final int index;
  final List<Subject> subjects;
  final ValueChanged<LectureSlot> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                child: Text(
                  'Lecture ${index + 1}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Remove lecture',
                onPressed: onRemove,
                icon: const Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: AppColors.absentText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: subjects.any((subject) => subject.id == slot.subjectId)
                ? slot.subjectId
                : null,
            isExpanded: true,
            icon: const Icon(Icons.keyboard_arrow_down, color: AppColors.muted),
            style: const TextStyle(fontSize: 15, color: AppColors.text),
            decoration: InputDecoration(
              labelText: 'Subject',
              labelStyle: const TextStyle(color: AppColors.muted),
              filled: true,
              fillColor: AppColors.background,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: AppColors.primary,
                  width: 1.5,
                ),
              ),
            ),
            items: subjects
                .map(
                  (subject) => DropdownMenuItem(
                    value: subject.id,
                    child: Text(
                      subject.archived
                          ? '${subject.name} (archived)'
                          : subject.name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value == null) return;
              onChanged(
                LectureSlot(
                  id: slot.id,
                  subjectId: value,
                  startMinute: slot.startMinute,
                  endMinute: slot.endMinute,
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _timeField(
                  context,
                  'Starts',
                  slot.startMinute,
                  (value) => onChanged(
                    LectureSlot(
                      id: slot.id,
                      subjectId: slot.subjectId,
                      startMinute: value,
                      endMinute: slot.endMinute,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _timeField(
                  context,
                  'Ends',
                  slot.endMinute,
                  (value) => onChanged(
                    LectureSlot(
                      id: slot.id,
                      subjectId: slot.subjectId,
                      startMinute: slot.startMinute,
                      endMinute: value,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _timeField(
    BuildContext context,
    String label,
    int minutes,
    ValueChanged<int> onPicked,
  ) {
    return Material(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final time = await showTimePicker(
            context: context,
            initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
          );
          if (time != null) onPicked(time.hour * 60 + time.minute);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              const Icon(Icons.access_time, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                    ),
                    Text(
                      timeLabel(minutes),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
