import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import '../widgets/common.dart';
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
  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month, 1);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final offset = first.weekday - 1;
    final slots = widget.app.slotsFor(selected);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        const PageTitle(
          'Attendance calendar',
          subtitle: 'A quick view of your attendance by day',
        ),
        SurfaceCard(
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => setState(
                      () => month = DateTime(month.year, month.month - 1),
                    ),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        '${_monthName(month.month)} ${month.year}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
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
                      child: Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            d,
                            style: TextStyle(
                              color: AppColors.muted,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: ((offset + days + 6) ~/ 7) * 7,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 5,
                  crossAxisSpacing: 4,
                ),
                itemBuilder: (context, index) {
                  final day = index - offset + 1;
                  if (day < 1 || day > days) return const SizedBox();
                  final date = DateTime(month.year, month.month, day);
                  final mark = widget.app.dayMark(date);
                  final isSelected = dateKey(date) == dateKey(selected);
                  final color = _markColor(mark);
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => selected = date),
                    child: Container(
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.primarySoft
                            : color.withOpacity(.8),
                        borderRadius: BorderRadius.circular(12),
                        border: isSelected
                            ? Border.all(color: AppColors.primary, width: 1.5)
                            : null,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '$day',
                        style: TextStyle(
                          fontWeight: isSelected
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.text,
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final item in [
                    (DayMark.fullAttendance, 'Full'),
                    (DayMark.partial, 'Partial'),
                    (DayMark.fullAbsent, 'Absent'),
                    (DayMark.notMarked, 'Not marked'),
                  ])
                    _Legend(color: _markColor(item.$1), label: item.$2),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionTitle(
          '${weekdayName(selected.weekday)}, ${shortDate(selected)}',
        ),
        if (slots.isEmpty)
          const SurfaceCard(child: Text('No classes scheduled for this day.'))
        else
          ...slots.map((slot) {
            final record = widget.app.entryFor(selected, slot.id);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SurfaceCard(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.app.subjectNameAt(selected, slot.subjectId),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          '${timeLabel(slot.startMinute)} – ${timeLabel(slot.endMinute)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    AttendanceStatusPicker(
                      value: record?.status,
                      onChanged: (s) async {
                        if (s == AttendanceStatus.dutyLeave) {
                          await _markDutyLeave(slot);
                        } else {
                          await widget.app.markAttendance(selected, slot, s);
                          if (mounted) _showMessage('${s.label} saved');
                        }
                      },
                      onUnmark: record == null
                          ? null
                          : () async {
                              await widget.app.clearAttendance(
                                selected,
                                slot.id,
                              );
                              if (mounted) _showMessage('Status cleared');
                            },
                    ),
                    SyllabusCoverageButton(
                      app: widget.app,
                      date: selected,
                      slot: slot,
                    ),
                    if (_dutyTagFor(slot) != null) ...[
                      const SizedBox(height: 6),
                      StatusChip(
                        label: _dutyTagFor(slot)!,
                        color: AppColors.duty,
                        foreground: AppColors.dutyText,
                      ),
                    ],
                    if (record != null && widget.app.isCompensated(record.id))
                      const Padding(
                        padding: EdgeInsets.only(top: 5),
                        child: Text(
                          'Duty leave settled against this absence',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.dutyText,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  String? _dutyTagFor(LectureSlot slot) {
    for (final leave in widget.app.dutyLeaves) {
      if (leave.date == dateKey(selected) && leave.slotId == slot.id)
        return '${leave.tag} · ${widget.app.dutyResolution(leave.date, leave.subjectId)?.label ?? 'Pending'}';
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
    if (widget.app.dutyTags.isEmpty) {
      _showMessage('Add a duty-leave tag in Manage first');
      return;
    }
    String tag = widget.app.dutyTags.first;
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
                widget.app.subjectNameAt(selected, slot.subjectId),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: tag,
                decoration: const InputDecoration(labelText: 'Duty-leave tag'),
                items: widget.app.dutyTags
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (value) {
                  if (value != null) setDialogState(() => tag = value);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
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
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save duty leave'),
            ),
          ],
        ),
      ),
    );
    if (result == true) {
      final added = await widget.app.markDutyLeaveForSlot(
        date: selected,
        slot: slot,
        tag: tag,
        entered: entered,
      );
      if (mounted)
        _showMessage(
          added
              ? 'Duty leave recorded for ${widget.app.subjectNameAt(selected, slot.subjectId)}'
              : 'A duty leave is already recorded for this lecture',
        );
    }
  }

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
  Color _markColor(DayMark m) => switch (m) {
    DayMark.fullAttendance => AppColors.primarySoft,
    DayMark.partial => AppColors.duty,
    DayMark.fullAbsent => AppColors.absent,
    DayMark.notMarked => AppColors.off,
  };
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
    ],
  );
}
