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

enum _TimetableCopyMode { currentWeekly, fromDate }

class _TimetableCopyRequest {
  const _TimetableCopyRequest({
    required this.mode,
    required this.start,
    required this.end,
    required this.source,
    required this.destination,
  });

  final _TimetableCopyMode mode;
  final DateTime start;
  final DateTime end;
  final DateTime source;
  final DateTime destination;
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

  Future<void> _showTimetableCopyDialog() async {
    final today = dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));

    final request = await showDialog<_TimetableCopyRequest>(
      context: context,
      builder: (ctx) {
        var mode = _TimetableCopyMode.currentWeekly;
        var start = today.subtract(const Duration(days: 7));
        var end = yesterday;
        var source = yesterday;
        var destination = today.subtract(const Duration(days: 2));

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> pickDate({
              required DateTime initial,
              required DateTime lastDate,
              required ValueChanged<DateTime> onPicked,
            }) async {
              final picked = await showDatePicker(
                context: ctx,
                initialDate: initial.isAfter(lastDate) ? lastDate : initial,
                firstDate: DateTime(1900),
                lastDate: lastDate,
              );

              if (picked != null) {
                setDialogState(() => onPicked(dateOnly(picked)));
              }
            }

            final valid =
                mode == _TimetableCopyMode.currentWeekly ||
                dateKey(source) != dateKey(destination);

            return AlertDialog(
              title: const Text('Copy timetable to past dates'),
              scrollable: true,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RadioListTile<_TimetableCopyMode>(
                    contentPadding: EdgeInsets.zero,
                    value: _TimetableCopyMode.currentWeekly,
                    groupValue: mode,
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => mode = value);
                      }
                    },
                    title: const Text('Current weekly timetable'),
                    subtitle: const Text(
                      'Apply each weekday’s current schedule to a past date range.',
                    ),
                  ),
                  RadioListTile<_TimetableCopyMode>(
                    contentPadding: EdgeInsets.zero,
                    value: _TimetableCopyMode.fromDate,
                    groupValue: mode,
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => mode = value);
                      }
                    },
                    title: const Text('Copy from a specific date'),
                    subtitle: const Text(
                      'Copy that date’s actual schedule, including its customization.',
                    ),
                  ),
                  const Divider(height: 20),
                  if (mode == _TimetableCopyMode.currentWeekly) ...[
                    const Text(
                      'Destination range',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('From'),
                      subtitle: Text(_prettyDate(dateKey(start))),
                      trailing: const Icon(Icons.calendar_month_outlined),
                      onTap: () => pickDate(
                        initial: start,
                        lastDate: yesterday,
                        onPicked: (value) => start = value,
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('To'),
                      subtitle: Text(_prettyDate(dateKey(end))),
                      trailing: const Icon(Icons.calendar_month_outlined),
                      onTap: () => pickDate(
                        initial: end,
                        lastDate: yesterday,
                        onPicked: (value) => end = value,
                      ),
                    ),
                  ] else ...[
                    const Text(
                      'Source date',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Copy schedule from'),
                      subtitle: Text(_prettyDate(dateKey(source))),
                      trailing: const Icon(Icons.calendar_month_outlined),
                      onTap: () => pickDate(
                        initial: source,
                        lastDate: today,
                        onPicked: (value) => source = value,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Destination date',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Apply schedule to'),
                      subtitle: Text(_prettyDate(dateKey(destination))),
                      trailing: const Icon(Icons.calendar_month_outlined),
                      onTap: () => pickDate(
                        initial: destination,
                        lastDate: yesterday,
                        onPicked: (value) => destination = value,
                      ),
                    ),
                    if (!valid)
                      const Text(
                        'Source and destination must be different dates.',
                        style: TextStyle(
                          color: AppColors.absentText,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: valid
                      ? () => Navigator.pop(
                          ctx,
                          _TimetableCopyRequest(
                            mode: mode,
                            start: start,
                            end: end,
                            source: source,
                            destination: destination,
                          ),
                        )
                      : null,
                  child: const Text('Review'),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || request == null) return;

    final isWeekly = request.mode == _TimetableCopyMode.currentWeekly;

    final first = request.start.isBefore(request.end)
        ? request.start
        : request.end;
    final last = request.start.isBefore(request.end)
        ? request.end
        : request.start;

    final impact = isWeekly
        ? app.copyCurrentTimetableImpact(first, last)
        : app.copyTimetableFromDateImpact(request.source, request.destination);

    final overwrittenOverrides = isWeekly
        ? app.dayOverrides.keys.where((key) {
            final date = DateTime.parse(key);
            return !date.isBefore(first) && !date.isAfter(last);
          }).length
        : (app.hasDayOverride(request.destination) ? 1 : 0);

    final confirmed = await _confirmTimetableCopy(
      impact: impact,
      overwrittenOverrides: overwrittenOverrides,
      dayCount: isWeekly ? last.difference(first).inDays + 1 : 1,
    );

    if (!mounted || confirmed != true) return;

    if (isWeekly) {
      await app.copyCurrentTimetableToDates(first, last);
    } else {
      await app.copyTimetableFromDate(request.source, request.destination);
    }

    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            isWeekly
                ? 'Timetable copied to ${last.difference(first).inDays + 1} past dates.'
                : 'Timetable copied to ${_prettyDate(dateKey(request.destination))}.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<bool?> _confirmTimetableCopy({
    required DayScheduleImpact impact,
    required int overwrittenOverrides,
    required int dayCount,
  }) {
    final parts = <String>[
      if (impact.attendance > 0) '${impact.attendance} attendance record(s)',
      if (impact.dutyLeaves > 0) '${impact.dutyLeaves} duty leave(s)',
      if (impact.coverages > 0) '${impact.coverages} syllabus log(s)',
    ];

    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm timetable copy'),
        content: Text(
          'The schedule will be replaced on $dayCount past date(s).'
          '${overwrittenOverrides > 0 ? '\n\n$overwrittenOverrides customized day schedule(s) will be overwritten.' : ''}'
          '${parts.isNotEmpty ? '\n\nThe following records no longer match and will be removed:\n• ${parts.join('\n• ')}' : ''}'
          '\n\nRecords that still match their subject and slot will be preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: impact.isEmpty
                  ? AppColors.primary
                  : AppColors.absentText,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Copy timetable'),
          ),
        ],
      ),
    );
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
        OutlinedButton.icon(
          onPressed: _showTimetableCopyDialog,
          icon: const Icon(Icons.history_outlined),
          label: const Text('Copy timetable to past dates'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primary,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          ),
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
          onPressed: _save,
          icon: const Icon(Icons.save_outlined),
          label: const Text('Save this weekly schedule'),
        ),
      ],
    );
  }
}
