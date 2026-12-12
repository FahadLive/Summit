import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import '../widgets/common.dart';
import '../widgets/day_schedule_editor.dart';

class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key, required this.app});
  final AppController app;
  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  late DateTime effectiveFrom;
  int day = DateTime.monday;
  late Map<int, List<LectureSlot>> drafts;
  List<LectureSlot> get draft => drafts[day] ?? <LectureSlot>[];
  set draft(List<LectureSlot> value) => drafts[day] = value;
  AppController get app => widget.app;

  static const _dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  void initState() {
    super.initState();
    effectiveFrom = dateOnly(DateTime.now());
    _loadDay();
  }

  void _loadDay() {
    final version = app.versionFor(effectiveFrom);
    drafts = {
      for (var d = 1; d <= 7; d++)
        d: List.of(version.weeklySlots['$d'] ?? const []),
    };
  }

  void _changeDay(int value) {
    setState(() {
      day = value;
    });
  }

  Future<void> _save() async {
    final slots = <int, List<LectureSlot>>{
      for (var d = 1; d <= 7; d++) d: List.of(drafts[d] ?? const []),
    };
    final impact = app.weeklyScheduleImpact(slots);
    if (!impact.isEmpty) {
      final confirmed = await _confirmTemplateRemoval(impact);
      if (!mounted || confirmed != true) return;
    }
    effectiveFrom = dateOnly(DateTime.now());
    await app.saveWeeklySchedule(slots, effectiveFrom);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Weekly timetable saved. Future days update; customized days stay unchanged.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<bool?> _confirmTemplateRemoval(DayScheduleImpact impact) {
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
        title: const Text('Update future days?'),
        content: Text(
          'Changing the weekly timetable will remove ${parts.join(', ')} '
          'from marked days that no longer match the new schedule. '
          'Days with a customized schedule are not affected.',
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
            child: const Text('Update and remove'),
          ),
        ],
      ),
    );
  }

  Future<void> _showCustomizedDays() async {
    final dates = app.dayOverrides.keys.toList()..sort();
    if (dates.isEmpty) return;
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.background,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              const Text(
                'Customized days',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text(
                'These days keep their own schedule.',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              for (final key in dates)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.event_note_outlined,
                    color: AppColors.dutyText,
                  ),
                  title: Text(_prettyDate(key)),
                  subtitle: Text(
                    _lectureCountLabel(app.dayOverrides[key]!.length),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(ctx).pop(DateTime.parse(key)),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || picked == null) return;
    await showDayScheduleEditor(context, app: app, date: picked);
  }

  String _prettyDate(String key) {
    final date = DateTime.parse(key);
    return '${weekdayName(date.weekday)}, ${defaultDateString(date)}';
  }

  String _lectureCountLabel(int count) {
    if (count == 0) return 'No classes';
    return '$count lecture${count == 1 ? '' : 's'}';
  }

  @override
  Widget build(BuildContext context) {
    final activeSubjects = app.subjects.where((s) => !s.archived).toList();
    final subjects = subjectOptionsFor(app, draft);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        const PageTitle(
          'Timetable',
          subtitle:
              'The repeating weekly pattern. Changes apply from today onward.',
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: 7,
            separatorBuilder: (context, index) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final d = i + 1;
              final selected = day == d;
              return ChoiceChip(
                label: Text(_dayShort[i]),
                selected: selected,
                onSelected: (_) => _changeDay(d),
                showCheckmark: false,
                shape: const StadiumBorder(),
                backgroundColor: AppColors.surface,
                selectedColor: AppColors.primary,
                side: BorderSide(
                  color: selected ? AppColors.primary : AppColors.border,
                ),
                labelStyle: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : AppColors.muted,
                ),
              );
            },
          ),
        ),
        if (app.dayOverrides.isNotEmpty) ...[
          const SizedBox(height: 12),
          SurfaceCard(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(
              children: [
                const Icon(
                  Icons.event_note_outlined,
                  size: 18,
                  color: AppColors.dutyText,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    app.dayOverrides.length == 1
                        ? '1 customized day. Changes here won\'t affect it.'
                        : '${app.dayOverrides.length} customized days. Changes here won\'t affect them.',
                    style: const TextStyle(fontSize: 12, color: AppColors.text),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _showCustomizedDays,
                  child: const Text('Review'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  weekdayName(day),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.primary),
                onPressed: activeSubjects.isEmpty
                    ? null
                    : () {
                        setState(
                          () => draft = [
                            ...draft,
                            LectureSlot(
                              id: app.newId('slot'),
                              subjectId: activeSubjects.first.id,
                              startMinute: 9 * 60 + 30 + draft.length * 60,
                              endMinute: 10 * 60 + 30 + draft.length * 60,
                            ),
                          ],
                        );
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Lecture added to draft. Save timetable to apply.',
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                      },
                icon: const Icon(Icons.add),
                label: const Text('Add lecture'),
              ),
            ],
          ),
        ),
        if (draft.isEmpty)
          SurfaceCard(
            child: Column(
              children: [
                const Icon(
                  Icons.weekend_outlined,
                  size: 30,
                  color: AppColors.muted,
                ),
                const SizedBox(height: 8),
                const Text('No classes — leave day'),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: activeSubjects.isEmpty
                      ? null
                      : () {
                          setState(() {
                            draft = [
                              for (var i = 0; i < 6; i++)
                                LectureSlot(
                                  id: app.newId('slot'),
                                  subjectId:
                                      activeSubjects[i % activeSubjects.length]
                                          .id,
                                  startMinute: 570 + i * 60 + (i >= 3 ? 60 : 0),
                                  endMinute: 630 + i * 60 + (i >= 3 ? 60 : 0),
                                ),
                            ];
                          });
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Default lectures added to draft. Save timetable to apply.',
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                        },
                  icon: const Icon(Icons.add),
                  label: const Text('Add default lectures'),
                ),
              ],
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
                onRemove: () {
                  setState(() => draft.removeAt(entry.key));
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Lecture removed from draft. Save timetable to apply.',
                        ),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                },
              ),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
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
          label: const Text('Save this weekly schedule'),
        ),
      ],
    );
  }
}
