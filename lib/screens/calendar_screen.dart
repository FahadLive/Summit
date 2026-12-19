import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import '../widgets/common.dart';
import '../widgets/day_schedule_editor.dart';
import '../widgets/status_segmented_control.dart';
import '../widgets/syllabus_coverage.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, required this.app});
  final AppController app;
  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime selected = dateOnly(DateTime.now());

  AppController get app => widget.app;

  @override
  Widget build(BuildContext context) {
    final slots = app.slotsFor(selected);
    final markedCount = slots
        .where((slot) => app.entryFor(selected, slot.id) != null)
        .length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        const PageTitle(
          'Attendance calendar',
          subtitle: 'A quick view of your attendance by day',
        ),
        _monthCard(),
        const SizedBox(height: 14),
        _legend(),
        const SizedBox(height: 22),
        _selectedDayHeader(slots.length, markedCount),
        const SizedBox(height: 10),
        if (slots.isEmpty)
          _emptyDay()
        else
          ...slots.map((slot) => _lectureCard(slot)),
      ],
    );
  }

  Future<bool?> _confirmCopyTimetable({
    required DayScheduleImpact impact,
    required bool overwrittenOverride,
  }) {
    final affectedRecords = <String>[
      if (impact.attendance > 0) '${impact.attendance} attendance record(s)',
      if (impact.dutyLeaves > 0) '${impact.dutyLeaves} duty leave(s)',
      if (impact.coverages > 0) '${impact.coverages} syllabus record(s)',
    ];

    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm timetable copy'),
        content: Text(
          'The schedule for ${shortDate(selected)} will be replaced.'
          '${overwrittenOverride ? '\n\nThe existing customized schedule will be overwritten.' : ''}'
          '${affectedRecords.isNotEmpty ? '\n\nThese records will no longer match the copied schedule and will be removed:\n\n• ${affectedRecords.join('\n• ')}' : ''}'
          '\n\nMatching attendance, duty leaves and syllabus records will be preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  Future<void> _showCopyTimetableDialog() async {
    final destination = dateOnly(selected);
    final today = dateOnly(DateTime.now());

    if (!destination.isBefore(today)) return;

    bool copyFromDate = false;
    DateTime sourceDate = today;

    final request = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Copy timetable'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Destination: ${shortDate(destination)}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 16),
              RadioListTile<bool>(
                contentPadding: EdgeInsets.zero,
                value: false,
                groupValue: copyFromDate,
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => copyFromDate = value);
                  }
                },
                title: const Text('Current weekly timetable'),
                subtitle: const Text(
                  'Use the current schedule for this weekday.',
                ),
              ),
              RadioListTile<bool>(
                contentPadding: EdgeInsets.zero,
                value: true,
                groupValue: copyFromDate,
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => copyFromDate = value);
                  }
                },
                title: const Text('Copy from another date'),
                subtitle: const Text(
                  'Copy the actual schedule from a different date.',
                ),
              ),
              if (copyFromDate) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: sourceDate,
                      firstDate: DateTime(1900),
                      lastDate: today,
                    );

                    if (picked != null) {
                      setDialogState(() {
                        sourceDate = dateOnly(picked);
                      });
                    }
                  },
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text('Source: ${shortDate(sourceDate)}'),
                ),
                if (dateKey(sourceDate) == dateKey(destination))
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Choose a different source date.',
                      style: TextStyle(
                        color: AppColors.absentText,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed:
                  copyFromDate && dateKey(sourceDate) == dateKey(destination)
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Review'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || request != true) return;

    final impact = copyFromDate
        ? app.copyTimetableFromDateImpact(sourceDate, destination)
        : app.copyCurrentTimetableImpact(destination, destination);

    final overwrittenOverride = app.hasDayOverride(destination);

    final confirmed = await _confirmCopyTimetable(
      impact: impact,
      overwrittenOverride: overwrittenOverride,
    );

    if (!mounted || confirmed != true) return;

    if (copyFromDate) {
      await app.copyTimetableFromDate(sourceDate, destination);
    } else {
      await app.copyCurrentTimetableToDates(destination, destination);
    }

    if (!mounted) return;

    setState(() {});

    _showMessage('Timetable copied to ${shortDate(destination)}');
  }

  // Month grid ----------------------------------------------------------------

  Widget _monthCard() {
    final first = DateTime(month.year, month.month, 1);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final offset = first.weekday - 1;
    final rows = ((offset + days + 6) ~/ 7);

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: () => setState(
                  () => month = DateTime(month.year, month.month - 1),
                ),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '${_monthName(month.month)} ${month.year}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    color: AppColors.text,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: () => setState(
                  () => month = DateTime(month.year, month.month + 1),
                ),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Row(
            children: [
              for (final d in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      d,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: rows * 7,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              childAspectRatio: 1.05,
            ),
            itemBuilder: (context, index) {
              final day = index - offset + 1;
              if (day < 1 || day > days) return const SizedBox();
              return _dayCell(DateTime(month.year, month.month, day));
            },
          ),
        ],
      ),
    );
  }

  Widget _dayCell(DateTime date) {
    final mark = app.dayMark(date);
    final isSelected = dateKey(date) == dateKey(selected);
    final isToday = dateKey(date) == dateKey(dateOnly(DateTime.now()));
    final customized = app.hasDayOverride(date);

    final fill = isSelected ? AppColors.primary : _markFill(mark);
    final textColor = isSelected ? Colors.white : _markText(mark);

    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => selected = date),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: isToday && !isSelected
                  ? Border.all(color: AppColors.primary, width: 1.5)
                  : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text(
                  '${date.day}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected || isToday
                        ? FontWeight.w800
                        : FontWeight.w600,
                    color: textColor,
                  ),
                ),
                if (customized)
                  Positioned(
                    bottom: 4,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: isSelected ? Colors.white : AppColors.dutyText,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _legend() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: const [
      _LegendChip(
        color: AppColors.primarySoft,
        dot: AppColors.primary,
        label: 'Full',
      ),
      _LegendChip(
        color: AppColors.duty,
        dot: AppColors.dutyText,
        label: 'Partial',
      ),
      _LegendChip(
        color: AppColors.absent,
        dot: AppColors.absentText,
        label: 'Absent',
      ),
      _LegendChip(
        color: AppColors.off,
        dot: AppColors.muted,
        label: 'Not marked',
      ),
    ],
  );

  // Selected day --------------------------------------------------------------

  Widget _selectedDayHeader(int lectureCount, int markedCount) {
    final isToday = dateKey(selected) == dateKey(dateOnly(DateTime.now()));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isToday ? 'Today' : weekdayName(selected.weekday),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  Text(
                    shortDate(selected),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.text,
                    ),
                  ),
                ],
              ),
            ),
            if (lectureCount > 0)
              _pill(
                '$markedCount / $lectureCount marked',
                background: AppColors.primarySoft,
                foreground: AppColors.primary,
              ),
            if (!isToday)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.primary),
                onPressed: () => setState(() {
                  final now = dateOnly(DateTime.now());
                  selected = now;
                  month = DateTime(now.year, now.month);
                }),
                child: const Text('Today'),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            if (app.hasDayOverride(selected))
              const StatusChip(
                label: 'Customized',
                color: AppColors.duty,
                foreground: AppColors.dutyText,
              ),
            const Spacer(),
            if (selected.isBefore(dateOnly(DateTime.now())))
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _showCopyTimetableDialog,
                icon: const Icon(Icons.copy_all_outlined, size: 18),
                label: const Text('Copy timetable'),
              ),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () =>
                  showDayScheduleEditor(context, app: app, date: selected),
              icon: const Icon(Icons.edit_calendar_outlined, size: 18),
              label: const Text('Edit day'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _emptyDay() => SurfaceCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: AppColors.primarySoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.weekend_outlined, color: AppColors.primary),
          ),
          const SizedBox(height: 10),
          const Text(
            'No classes scheduled',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            app.hasDayOverride(selected)
                ? 'No classes are scheduled for this day.'
                : 'Nothing to mark on this day.',
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: AppColors.primary),
            onPressed: () =>
                showDayScheduleEditor(context, app: app, date: selected),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add classes for this day'),
          ),
        ],
      ),
    ),
  );

  Widget _lectureCard(LectureSlot slot) {
    final record = app.entryFor(selected, slot.id);
    final status = record == null ? null : app.effectiveStatus(record);
    final duty = _dutyTagFor(slot);
    final compensated = record != null && app.isCompensated(record.id);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SurfaceCard(
        padding: const EdgeInsets.all(16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 4,
                decoration: BoxDecoration(
                  color: _statusColor(status),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            app.subjectNameAt(selected, slot.subjectId),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _pill(
                          '${timeLabel(slot.startMinute)} – ${timeLabel(slot.endMinute)}',
                          background: AppColors.primarySoft,
                          foreground: AppColors.primary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    StatusSegmentedControl(
                      selected: record?.status,
                      onChanged: (s) => _setStatus(slot, s),
                    ),
                    if (duty != null) ...[
                      const SizedBox(height: 10),
                      StatusChip(
                        label: duty,
                        color: AppColors.duty,
                        foreground: AppColors.dutyText,
                      ),
                    ],
                    if (compensated) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Duty leave settled against this absence',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.dutyText,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (record != null)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.muted,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: () async {
                              await app.clearAttendance(selected, slot.id);
                              if (mounted) _showMessage('Status cleared');
                            },
                            icon: const Icon(Icons.undo, size: 16),
                            label: const Text(
                              'Clear',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                    SyllabusCoverageButton(
                      app: app,
                      date: selected,
                      slot: slot,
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

  Future<void> _setStatus(LectureSlot slot, AttendanceStatus status) async {
    if (status == AttendanceStatus.dutyLeave) {
      await _markDutyLeave(slot);
      return;
    }
    await app.markAttendance(selected, slot, status);
    if (mounted) _showMessage('${status.label} saved');
  }

  // Helpers -------------------------------------------------------------------

  Widget _pill(
    String label, {
    required Color background,
    required Color foreground,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: foreground,
      ),
    ),
  );

  Color _statusColor(AttendanceStatus? status) => switch (status) {
    AttendanceStatus.present => AppColors.primary,
    AttendanceStatus.absent => AppColors.absentText,
    AttendanceStatus.dutyLeave => AppColors.dutyText,
    _ => AppColors.border,
  };

  Color _markFill(DayMark mark) => switch (mark) {
    DayMark.fullAttendance => AppColors.primarySoft,
    DayMark.partial => AppColors.duty,
    DayMark.fullAbsent => AppColors.absent,
    DayMark.notMarked => Colors.transparent,
  };

  Color _markText(DayMark mark) => switch (mark) {
    DayMark.fullAttendance => AppColors.primary,
    DayMark.partial => AppColors.dutyText,
    DayMark.fullAbsent => AppColors.absentText,
    DayMark.notMarked => AppColors.muted,
  };

  String _monthName(int m) => const [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ][m - 1];

  String? _dutyTagFor(LectureSlot slot) {
    for (final leave in app.dutyLeaves) {
      if (leave.date == dateKey(selected) && leave.slotId == slot.id) {
        final resolution =
            app.dutyResolution(leave.date, leave.subjectId)?.label ?? 'Pending';
        return '${leave.tag} · $resolution';
      }
    }
    return null;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _markDutyLeave(LectureSlot slot) async {
    if (app.dutyTags.isEmpty) {
      _showMessage('Add a duty-leave tag in Manage first');
      return;
    }
    String tag = app.dutyTags.first;
    bool entered = false;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Mark duty leave'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                app.subjectNameAt(selected, slot.subjectId),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: tag,
                decoration: const InputDecoration(labelText: 'Duty-leave tag'),
                items: app.dutyTags
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (value) {
                  if (value != null) setDialogState(() => tag = value);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: AppColors.primary,
                title: const Text('Entered in official system'),
                value: entered,
                onChanged: (value) => setDialogState(() => entered = value),
              ),
              const Text(
                'Resolve later as Present or Absent.',
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save duty leave'),
            ),
          ],
        ),
      ),
    );
    if (result == true) {
      final added = await app.markDutyLeaveForSlot(
        date: selected,
        slot: slot,
        tag: tag,
        entered: entered,
      );
      if (mounted) {
        _showMessage(
          added
              ? 'Duty leave recorded for ${app.subjectNameAt(selected, slot.subjectId)}'
              : 'A duty leave is already recorded for this lecture',
        );
      }
    }
  }
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({
    required this.color,
    required this.dot,
    required this.label,
  });

  final Color color;
  final Color dot;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
          ),
        ],
      ),
    );
  }
}
