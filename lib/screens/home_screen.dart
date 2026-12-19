import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import '../widgets/common.dart';
import '../widgets/day_schedule_editor.dart';
import '../widgets/syllabus_coverage.dart';
import '../widgets/status_segmented_control.dart';
import '../widgets/duty_leave_dialog.dart';

const _projectionColor = Color(0xFF2F6B8A);

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.app});
  final AppController app;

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
        SectionTitle(
          "Today's timetable",
          trailing: app.hasDayOverride(today)
              ? const StatusChip(
                  label: 'Customized',
                  color: AppColors.duty,
                  foreground: AppColors.dutyText,
                )
              : null,
          action: 'Edit',
          onTap: () => showDayScheduleEditor(context, app: app, date: today),
        ),
        if (slots.isEmpty)
          _emptyDay(context, today)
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

  Widget _emptyDay(BuildContext context, DateTime date) => SurfaceCard(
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
            app.hasDayOverride(date)
                ? 'No classes on this day.'
                : 'This day is configured as a leave day.',
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: AppColors.primary),
            onPressed: () =>
                showDayScheduleEditor(context, app: app, date: date),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add classes'),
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
                    StatusSegmentedControl(
                      selected: entry?.status,
                      onChanged: (s) => _setStatus(context, today, slot, s),
                    ),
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
            _progressWithProjection(s.id, p, barColor),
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

  Widget _progressWithProjection(String subjectId, double p, Color barColor) {
    final proj = app.projectionFor(subjectId);
    final showProjection = proj.hasRecords && proj.pendingDuty > 0;
    final expected = showProjection ? proj.expected : p;
    final gain = expected - proj.current;
    final overGuideline = proj.dutyShare > 5;

    final solid = (p / 100).clamp(0.0, 1.0);
    final highlight = (expected / 100).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 6,
            child: Stack(
              children: [
                Container(color: AppColors.border),
                // Projected extension: low-opacity highlight behind the solid bar.
                if (showProjection)
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: highlight,
                    heightFactor: 1,
                    child: Container(
                      color: AppColors.dutyText.withValues(alpha: 0.25),
                    ),
                  ),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: solid,
                  heightFactor: 1,
                  child: Container(color: barColor),
                ),
              ],
            ),
          ),
        ),
        if (showProjection) ...[
          const SizedBox(height: 6),
          Text(
            'If ${proj.pendingDuty} pending duty leave'
            '${proj.pendingDuty == 1 ? '' : 's'} approved: '
            '${proj.expected.toStringAsFixed(1)}% '
            '(+${gain.toStringAsFixed(1)}%)',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.dutyText,
            ),
          ),
        ],
        if (proj.totalDuty > 0) ...[
          const SizedBox(height: 4),
          Text(
            'Share of duty leave: ${proj.dutyShare.toStringAsFixed(1)}%',
            style: TextStyle(
              fontSize: 11,
              fontWeight: overGuideline ? FontWeight.w700 : FontWeight.w400,
              color: overGuideline ? AppColors.dutyText : AppColors.muted,
            ),
          ),
        ],
      ],
    );
  }

  String? _dutyTagFor(DateTime date, LectureSlot slot) {
    for (final leave in app.dutyLeaves) {
      if (leave.date == dateKey(date) && leave.slotId == slot.id) {
        final status = leave.resolvedStatus?.label ?? 'Pending';
        return '${leave.displayLabel} · $status';
      }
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
      _message(context, 'Add a category in Manage first');
      return;
    }
    final result = await showDutyLeaveDialog(
      context,
      app: app,
      subjectName: app.subjectNameAt(date, slot.subjectId),
      initialSubjectId: slot.subjectId,
      initialDate: date,
      initialTag: app.dutyTags.first,
    );
    if (result == null || !context.mounted) return;
    final added = await app.markDutyLeaveForSlot(
      date: date,
      slot: slot,
      tag: result.tag,
      eventName: result.eventName,
      reason: result.reason,
    );
    if (context.mounted) {
      _message(
        context,
        added
            ? 'Duty leave recorded'
            : 'A duty leave is already recorded for this lecture',
      );
    }
  }
}
