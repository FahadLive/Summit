import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import '../widgets/common.dart';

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
    effectiveFrom = dateOnly(DateTime.now());
    await app.saveWeeklySchedule(slots, effectiveFrom);
    if (mounted)
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Weekly timetable saved. Earlier dates are unchanged.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final activeSubjects = app.subjects.where((s) => !s.archived).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        const PageTitle(
          'Timetable',
          subtitle: 'A repeating weekly schedule with dated changes',
        ),
        SurfaceCard(
          child: Row(
            children: [
              const Icon(Icons.history_outlined, color: AppColors.primary),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Changes saved today apply to today and future dates. Past timetables stay unchanged.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: List.generate(7, (i) {
              final d = i + 1;
              final selected = day == d;
              return Padding(
                padding: const EdgeInsets.only(right: 7),
                child: ChoiceChip(
                  label: Text(
                    ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i],
                  ),
                  selected: selected,
                  onSelected: (_) => _changeDay(d),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                weekdayName(day),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton.icon(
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
          ...draft.asMap().entries.map((entry) {
            final index = entry.key;
            final slot = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: SurfaceCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(
                          'Lecture ${index + 1}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () {
                            setState(() => draft.removeAt(index));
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
                          icon: const Icon(
                            Icons.delete_outline,
                            color: AppColors.absentText,
                          ),
                        ),
                      ],
                    ),
                    DropdownButtonFormField<String>(
                      value: activeSubjects.any((s) => s.id == slot.subjectId)
                          ? slot.subjectId
                          : null,
                      decoration: const InputDecoration(labelText: 'Subject'),
                      items: activeSubjects
                          .map(
                            (s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(s.name),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null)
                          setState(
                            () => draft[index] = LectureSlot(
                              id: slot.id,
                              subjectId: value,
                              startMinute: slot.startMinute,
                              endMinute: slot.endMinute,
                            ),
                          );
                      },
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _timeButton(
                            'Start',
                            slot.startMinute,
                            (v) => setState(
                              () => draft[index] = LectureSlot(
                                id: slot.id,
                                subjectId: slot.subjectId,
                                startMinute: v,
                                endMinute: slot.endMinute,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _timeButton(
                            'End',
                            slot.endMinute,
                            (v) => setState(
                              () => draft[index] = LectureSlot(
                                id: slot.id,
                                subjectId: slot.subjectId,
                                startMinute: slot.startMinute,
                                endMinute: v,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.save_outlined),
          label: const Text('Save this weekly schedule'),
        ),
        const SizedBox(height: 12),
        const Text(
          'Saturday and Sunday start as leave days. Add lectures to either day only when you have classes.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
      ],
    );
  }

  Widget _timeButton(String label, int minutes, ValueChanged<int> onPicked) =>
      OutlinedButton(
        onPressed: () async {
          final t = await showTimePicker(
            context: context,
            initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
          );
          if (t != null) onPicked(t.hour * 60 + t.minute);
        },
        child: Text('$label · ${timeLabel(minutes)}'),
      );
}
