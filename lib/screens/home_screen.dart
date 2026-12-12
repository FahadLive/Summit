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
    final hasRecords = app.countableOverall.isNotEmpty;
    final onTrack = percent >= app.goal;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        PageTitle(
          'Summit',
          subtitle:
              '${weekdayName(today.weekday)}, ${defaultDateString(today)}',
        ),
        _overallCard(percent, hasRecords, onTrack),
        const SizedBox(height: 24),
        SectionTitle("Today's timetable", action: 'Edit', onTap: openTimetable),
        if (slots.isEmpty)
          _emptyDay()
        else
          ...slots.map((slot) => _slotCard(context, today, slot)),
        const SizedBox(height: 16),
        const SectionTitle('Subject overview'),
        ...app.subjects.where((s) => !s.archived).map((s) => _subjectCard(s)),
      ],
    );
  }

  // Hero card -----------------------------------------------------------------

  Widget _overallCard(double percent, bool hasRecords, bool onTrack) {
    return SurfaceCard(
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
    );
  }

  // Today's classes -----------------------------------------------------------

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
          const Text(
            'This day is configured as a leave day.',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    ),
  );

  Widget _slotCard(BuildContext context, DateTime today, LectureSlot slot) {
    final entry = app.entryFor(today, slot.id);
    final subject = app.subjectNameAt(today, slot.subjectId);
    final status = entry == null ? null : app.effectiveStatus(entry);
    final duty = _dutyTagFor(today, slot);
    final caption = entry == null
        ? 'Not marked yet'
        : (status?.label ?? 'Pending duty resolution');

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
                            subject,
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
                        _timePill(
                          '${timeLabel(slot.startMinute)} – ${timeLabel(slot.endMinute)}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _statusSegments(context, today, slot, entry?.status),
                    if (duty != null) ...[
                      const SizedBox(height: 10),
                      StatusChip(
                        label: duty,
                        color: AppColors.duty,
                        foreground: AppColors.dutyText,
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (entry != null)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.muted,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: () async {
                              await app.clearAttendance(today, slot.id);
                              if (context.mounted) {
                                _message(context, 'Status cleared');
                              }
                            },
                            icon: const Icon(Icons.undo, size: 16),
                            label: const Text(
                              'Clear',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                    SyllabusCoverageButton(app: app, date: today, slot: slot),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _timePill(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: AppColors.primary,
      ),
    ),
  );

  Color _statusColor(AttendanceStatus? status) => switch (status) {
    AttendanceStatus.present => AppColors.primary,
    AttendanceStatus.absent => AppColors.absentText,
    AttendanceStatus.dutyLeave => AppColors.dutyText,
    _ => AppColors.border,
  };

  Widget _statusSegments(
    BuildContext context,
    DateTime today,
    LectureSlot slot,
    AttendanceStatus? selected,
  ) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          _segment(
            context,
            today,
            slot,
            status: AttendanceStatus.present,
            label: 'Present',
            icon: Icons.check_rounded,
            fill: AppColors.primarySoft,
            foreground: AppColors.primary,
            selected: selected == AttendanceStatus.present,
          ),
          _segment(
            context,
            today,
            slot,
            status: AttendanceStatus.absent,
            label: 'Absent',
            icon: Icons.close_rounded,
            fill: AppColors.absent,
            foreground: AppColors.absentText,
            selected: selected == AttendanceStatus.absent,
          ),
          _segment(
            context,
            today,
            slot,
            status: AttendanceStatus.off,
            label: 'Off',
            icon: Icons.remove_rounded,
            fill: AppColors.off,
            foreground: AppColors.text,
            selected: selected == AttendanceStatus.off,
          ),
          _segment(
            context,
            today,
            slot,
            status: AttendanceStatus.dutyLeave,
            label: 'Duty',
            icon: Icons.assignment_turned_in_outlined,
            fill: AppColors.duty,
            foreground: AppColors.dutyText,
            selected: selected == AttendanceStatus.dutyLeave,
          ),
        ],
      ),
    );
  }

  Widget _segment(
    BuildContext context,
    DateTime today,
    LectureSlot slot, {
    required AttendanceStatus status,
    required String label,
    required IconData icon,
    required Color fill,
    required Color foreground,
    required bool selected,
  }) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Material(
          color: selected ? fill : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _setStatus(context, today, slot, status),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: selected ? foreground : AppColors.muted,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: selected ? foreground : AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _setStatus(
    BuildContext context,
    DateTime today,
    LectureSlot slot,
    AttendanceStatus status,
  ) async {
    if (status == AttendanceStatus.dutyLeave) {
      await _markDutyLeave(context, today, slot);
      return;
    }
    await app.markAttendance(today, slot, status);
    if (context.mounted) _message(context, '${status.label} saved');
  }

  // Subject overview ----------------------------------------------------------

  Widget _subjectCard(Subject s) {
    final p = app.percentageForSubject(s.id);
    final records = app.countableForSubject(s.id);
    final hasRecords = records.isNotEmpty;
    final meetsGoal = p >= app.goal;
    final barColor = meetsGoal ? AppColors.primary : AppColors.absentText;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SurfaceCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: !hasRecords
                        ? AppColors.off
                        : meetsGoal
                        ? AppColors.primarySoft
                        : AppColors.absent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    hasRecords ? '${p.toStringAsFixed(1)}%' : '—',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: !hasRecords
                          ? AppColors.muted
                          : meetsGoal
                          ? AppColors.primary
                          : AppColors.absentText,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: (p / 100).clamp(0, 1),
                minHeight: 6,
                color: barColor,
                backgroundColor: AppColors.border,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              !hasRecords
                  ? 'No records yet'
                  : meetsGoal
                  ? 'Can miss ${app.safeSkipsForSubject(s.id)} more class(es)'
                  : 'Attend ${app.classesToRecover(s.id)} consecutive class(es) to recover',
              style: TextStyle(
                fontSize: 11,
                color: !hasRecords || meetsGoal
                    ? AppColors.muted
                    : AppColors.absentText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Helpers -------------------------------------------------------------------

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
