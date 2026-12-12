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
          ...draft.asMap().entries.map((entry) {
            final index = entry.key;
            final slot = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SurfaceCard(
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
                            size: 20,
                            color: AppColors.absentText,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: activeSubjects.any((s) => s.id == slot.subjectId)
                          ? slot.subjectId
                          : null,
                      isExpanded: true,
                      icon: const Icon(
                        Icons.keyboard_arrow_down,
                        color: AppColors.muted,
                      ),
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.text,
                      ),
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
                      items: activeSubjects
                          .map(
                            (s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(
                                s.name,
                                overflow: TextOverflow.ellipsis,
                              ),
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
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _timeField(
                            'Starts',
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
                        const SizedBox(width: 12),
                        Expanded(
                          child: _timeField(
                            'Ends',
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

  Widget _timeField(String label, int minutes, ValueChanged<int> onPicked) {
    return Material(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final t = await showTimePicker(
            context: context,
            initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
          );
          if (t != null) onPicked(t.hour * 60 + t.minute);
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
