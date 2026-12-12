import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import '../widgets/common.dart';
import '../widgets/syllabus_coverage.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.app, required this.openTimetable});
  final AppController app;
  final VoidCallback openTimetable;
  @override
  Widget build(BuildContext context) {
    final today = dateOnly(DateTime.now());
    final slots = app.slotsFor(today);
    final percent = app.overallPercentage;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        PageTitle(
          'Summit',
          subtitle:
              '${weekdayName(today.weekday)}, ${defaultDateString(today)}',
        ),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Overall attendance',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  StatusChip(
                    label: app.countableOverall.isEmpty
                        ? 'No records'
                        : percent >= app.goal
                        ? 'On track'
                        : 'Below goal',
                    color: percent >= app.goal
                        ? AppColors.primarySoft
                        : AppColors.absent,
                    foreground: percent >= app.goal
                        ? AppColors.primary
                        : AppColors.absentText,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${percent.toStringAsFixed(1)}%',
                    style: const TextStyle(
                      fontSize: 42,
                      height: 1,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      '/ ${app.goal.toStringAsFixed(0)}% goal',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: LinearProgressIndicator(
                  value: (percent / 100).clamp(0, 1),
                  minHeight: 9,
                  color: AppColors.primary,
                  backgroundColor: AppColors.border,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${app.presentCount} present  ·  ${app.absentCount} absent  ·  ${app.dutyCount} duty leaves',
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        SectionTitle("Today's timetable", action: 'Edit', onTap: openTimetable),
        if (slots.isEmpty)
          const SurfaceCard(
            child: ListTile(
              leading: Icon(Icons.weekend_outlined),
              title: Text('No classes scheduled'),
              subtitle: Text('This day is configured as a leave day.'),
            ),
          )
        else
          ...slots.map((slot) {
            final entry = app.entryFor(today, slot.id);
            final subject = app.subjectNameAt(today, slot.subjectId);
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: SurfaceCard(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            subject,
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
                    const SizedBox(height: 9),
                    AttendanceStatusPicker(
                      value: entry?.status,
                      onChanged: (status) async {
                        if (status == AttendanceStatus.dutyLeave) {
                          await _markDutyLeave(context, today, slot);
                        } else {
                          await app.markAttendance(today, slot, status);
                          if (context.mounted)
                            _message(context, '${status.label} saved');
                        }
                      },
                      onUnmark: entry == null
                          ? null
                          : () async {
                              await app.clearAttendance(today, slot.id);
                              if (context.mounted)
                                _message(context, 'Status cleared');
                            },
                    ),
                    SyllabusCoverageButton(app: app, date: today, slot: slot),
                    if (_dutyTagFor(today, slot) != null) ...[
                      const SizedBox(height: 6),
                      StatusChip(
                        label: _dutyTagFor(today, slot)!,
                        color: AppColors.duty,
                        foreground: AppColors.dutyText,
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 12),
        SectionTitle('Subject overview'),
        ...app.subjects.where((s) => !s.archived).map((s) {
          final p = app.percentageForSubject(s.id);
          final records = app.countableForSubject(s.id);
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SurfaceCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        records.isEmpty ? '—' : '${p.toStringAsFixed(1)}%',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: (p / 100).clamp(0, 1),
                    color: AppColors.primary,
                    backgroundColor: AppColors.border,
                  ),
                  const SizedBox(height: 7),
                  Text(
                    records.isEmpty
                        ? 'No records yet'
                        : p >= app.goal
                        ? 'Can miss ${app.safeSkipsForSubject(s.id)} more class(es)'
                        : 'Attend ${app.classesToRecover(s.id)} consecutive class(es) to recover',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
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

  String? _dutyTagFor(DateTime date, LectureSlot slot) {
    for (final leave in app.dutyLeaves) {
      if (leave.date == dateKey(date) && leave.slotId == slot.id)
        return '${leave.tag} · ${app.dutyResolution(leave.date, leave.subjectId)?.label ?? 'Pending'}';
    }
    return null;
  }

  void _message(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _markDutyLeave(
    BuildContext context,
    DateTime date,
    LectureSlot slot,
  ) async {
    if (app.dutyTags.isEmpty) {
      _message(context, 'Add a duty-leave tag in Manage first');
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
                app.subjectNameAt(date, slot.subjectId),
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
      final added = await app.markDutyLeaveForSlot(
        date: date,
        slot: slot,
        tag: tag,
        entered: entered,
      );
      if (context.mounted)
        _message(
          context,
          added
              ? 'Duty leave recorded'
              : 'A duty leave is already recorded for this lecture',
        );
    }
  }
}
