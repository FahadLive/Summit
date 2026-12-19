import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../config/app_config.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import '../widgets/backup_actions.dart';
import '../widgets/common.dart';
import '../widgets/syllabus_management.dart';
import '../services/notification_service.dart';
import '../widgets/duty_leave_dialog.dart';

class ManageScreen extends StatelessWidget {
  const ManageScreen({
    super.key,
    required this.app,
    required this.notifications,
  });
  final AppController app;
  final NotificationService notifications;

  void _message(BuildContext context, String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          backgroundColor: error ? AppColors.absentText : null,
        ),
      );
  }

  Future<void> _backUpNow(BuildContext context) async {
    final result = await app.backUpNow();
    if (!context.mounted) return;
    final backup = app.backupService;
    if (result != null) {
      _message(
        context,
        'Backup saved to ${backup?.locationLabel ?? result.location}',
      );
    } else {
      final error = backup?.lastBackupError;
      _message(
        context,
        error == null
            ? 'File backups are not available on this platform. Use Share a copy.'
            : 'Backup failed: $error',
        error: true,
      );
    }
  }

  Future<void> _shareBackupCopy(BuildContext context) async {
    final name = app.backupService?.manualFileName() ?? 'summit-backup.json';
    await shareJsonText(
      context,
      app.exportBackupJson(),
      name: name,
      subject: 'Summit backup',
    );
  }

  String _todayStatus() {
    final today = dateOnly(DateTime.now());
    final total = app.slotsFor(today).length;
    if (total == 0) return 'No classes scheduled today';
    final missing = app.unmarkedSlotsFor(today).length;
    return missing == 0
        ? 'Today is fully marked'
        : '$missing of $total class${total == 1 ? '' : 'es'} not marked today';
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
    children: [
      const PageTitle('Manage'),
      SectionTitle(
        'Subjects',
        action: 'Add subject',
        onTap: () => _editSubject(context),
      ),
      ...app.subjects.map(
        (subject) => Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    subject.name,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: subject.archived
                          ? AppColors.muted
                          : AppColors.text,
                    ),
                  ),
                ),
                if (subject.archived)
                  const StatusChip(
                    label: 'Archived',
                    color: AppColors.off,
                    foreground: AppColors.muted,
                  ),
                IconButton(
                  tooltip: 'Edit subject',
                  onPressed: () => _editSubject(context, subject: subject),
                  icon: const Icon(Icons.edit_outlined),
                ),
                if (app.canDeleteSubject(subject.id) || !subject.archived)
                  IconButton(
                    tooltip: app.canDeleteSubject(subject.id)
                        ? 'Delete subject'
                        : 'Archive subject',
                    onPressed: () => _removeSubject(context, subject),
                    icon: Icon(
                      app.canDeleteSubject(subject.id)
                          ? Icons.delete_outline
                          : Icons.archive_outlined,
                      color: AppColors.absentText,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      if (app.syllabusEnabled) ...[
        const SizedBox(height: 14),
        SyllabusManagementSection(app: app),
      ],
      const SizedBox(height: 14),
      SectionTitle(
        'Duty leaves',
        action: 'Add',
        onTap: () => _addDuty(context),
      ),
      _dutyLeaveGroups(context),
      const SizedBox(height: 14),
      const SectionTitle('Preferences'),
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Attendance goal · ${app.goal.toStringAsFixed(0)}%',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Slider(
              value: app.goal,
              min: 50,
              max: 100,
              divisions: 50,
              label: '${app.goal.toStringAsFixed(0)}%',
              onChanged: app.setGoal,
            ),
            const Text(
              'Used in attendance targets.',
              style: TextStyle(fontSize: 11, color: AppColors.muted),
            ),
            const Divider(height: 18),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Syllabus tracking'),
              subtitle: const Text(
                'Record topics, notes and links for each class.',
                style: TextStyle(fontSize: 11),
              ),
              value: app.syllabusEnabled,
              onChanged: (value) async {
                await app.setSyllabusEnabled(value);
                if (context.mounted)
                  _message(
                    context,
                    value
                        ? 'Syllabus tracking enabled'
                        : 'Syllabus tracking hidden; data preserved',
                  );
              },
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Attendance reminders',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 3),
            Text(
              _todayStatus(),
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
            for (final item in [
              ('12:45', '12:45 PM'),
              ('17:00', '5:00 PM'),
              ('21:30', '9:30 PM'),
            ])
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(item.$2),
                value: app.reminderEnabled[item.$1] ?? false,
                onChanged: (value) async {
                  if (value) {
                    final granted = await notifications.requestPermission();
                    if (!granted) {
                      if (context.mounted) {
                        _message(
                          context,
                          'Allow notifications in system settings to use reminders',
                        );
                      }
                      return;
                    }
                  }
                  await app.setReminder(item.$1, value);
                  if (context.mounted) {
                    _message(
                      context,
                      value ? 'Reminder enabled' : 'Reminder disabled',
                    );
                  }
                },
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final granted = await notifications.requestPermission();
                  await notifications.sync(app);
                  if (context.mounted) {
                    _message(
                      context,
                      granted
                          ? 'Notifications allowed'
                          : 'Enable notifications in system settings',
                    );
                  }
                },
                icon: const Icon(Icons.notifications_active_outlined, size: 17),
                label: const Text('Allow notifications'),
              ),
            ),
            const Text(
              'Sent only when a class day still has unmarked attendance.',
              style: TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Backup & restore',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Automatic JSON backups keep your data safe across updates, '
              'resets and reinstalls. A daily copy is kept for the last 30 days.',
              style: TextStyle(fontSize: 11, color: AppColors.muted),
            ),
            const SizedBox(height: 10),
            if (app.backupService == null)
              const Text(
                'File backups are not available here. Share a copy to save one '
                'somewhere else.',
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              )
            else ...[
              Text(
                'Folder: ${app.backupService!.locationLabel ?? 'Documents/Summit/Backups'}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Last backup: ${formatBackupTime(app.backupService!.lastBackupAt)}',
                style: const TextStyle(fontSize: 11, color: AppColors.muted),
              ),
              if (app.backupService!.lastBackupError != null) ...[
                const SizedBox(height: 3),
                Text(
                  'Last backup failed: ${app.backupService!.lastBackupError}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.absentText,
                  ),
                ),
              ],
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (app.backupService != null)
                  FilledButton.tonalIcon(
                    onPressed: () => _backUpNow(context),
                    icon: const Icon(Icons.backup_outlined, size: 18),
                    label: const Text('Back up now'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _shareBackupCopy(context),
                  icon: const Icon(Icons.ios_share, size: 18),
                  label: const Text('Share a copy'),
                ),
                TextButton.icon(
                  onPressed: () => pickAndRestoreBackup(context, app),
                  icon: const Icon(Icons.restore, size: 18),
                  label: const Text('Restore from backup'),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Export attendance',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'CSV · filter by status, subject, date, category or program',
              style: TextStyle(fontSize: 11, color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: () => _exportCsv(context),
              icon: const Icon(Icons.download_outlined),
              label: const Text('Export CSV'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Categories',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: app.dutyTags
                  .map(
                    (tag) => InputChip(
                      label: Text(tag),
                      onDeleted: () => _deleteTag(context, tag),
                    ),
                  )
                  .toList(),
            ),
            TextButton.icon(
              onPressed: () => _addTag(context),
              icon: const Icon(Icons.add),
              label: const Text('Add category'),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _dutyLeaveGroups(BuildContext context) {
    if (app.dutyLeaves.isEmpty) {
      return const SurfaceCard(
        child: Text(
          'No duty leaves yet.',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    }
    final tags = app.dutyLeaves.map((d) => d.tag).toSet().toList()..sort();
    return Column(
      children: [
        for (final tag in tags) Card(child: _categoryTile(context, tag)),
      ],
    );
  }

  Widget _categoryTile(BuildContext context, String tag) {
    final records = app.dutyLeaves.where((d) => d.tag == tag).toList();
    final events = records.map((d) => d.eventName.trim()).toSet().toList()
      ..sort((a, b) {
        if (a.isEmpty) return 1;
        if (b.isEmpty) return -1;
        return a.compareTo(b);
      });
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 14),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      title: Row(
        children: [
          Expanded(
            child: Text(
              tag,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          StatusChip(
            label: '${records.length}',
            color: AppColors.duty,
            foreground: AppColors.dutyText,
          ),
        ],
      ),
      children: [for (final event in events) _eventTile(context, tag, event)],
    );
  }

  Widget _eventTile(BuildContext context, String tag, String event) {
    final records = app.dutyLeaves
        .where((d) => d.tag == tag && d.eventName.trim() == event)
        .toList();
    final subjectIds = records.map((d) => d.subjectId).toSet().toList()
      ..sort((a, b) => app.subjectName(a).compareTo(app.subjectName(b)));

    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 6),
      title: Text(
        event.isEmpty ? 'No program named' : event,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: event.isEmpty ? AppColors.muted : AppColors.text,
        ),
      ),
      subtitle: Text(
        '${records.length} record${records.length == 1 ? '' : 's'} · '
        '${subjectIds.length} subject${subjectIds.length == 1 ? '' : 's'}',
        style: const TextStyle(fontSize: 11, color: AppColors.muted),
      ),
      children: [
        for (final id in subjectIds)
          _subjectRow(
            context,
            event,
            id,
            records.where((d) => d.subjectId == id).toList(),
          ),
      ],
    );
  }

  /// One decision per event and subject. Its dates are listed underneath.
  Widget _subjectRow(
    BuildContext context,
    String event,
    String subjectId,
    List<DutyLeave> records,
  ) {
    records.sort((a, b) => b.date.compareTo(a.date));
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 4),
      childrenPadding: const EdgeInsets.only(left: 4, bottom: 4),
      title: Text(
        app.subjectName(subjectId),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        records.map((r) => _prettyDate(r.date)).join(', '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 11, color: AppColors.muted),
      ),
      trailing: _resolutionMenu(
        context,
        event,
        subjectId,
        records.first.resolvedStatus,
      ),
      children: [for (final r in records) _recordTile(context, r)],
    );
  }

  Widget _recordTile(BuildContext context, DutyLeave record) => ListTile(
    dense: true,
    contentPadding: const EdgeInsets.only(left: 8, right: 4),
    onTap: () => _editRecord(context, record),
    title: Text(_prettyDate(record.date)),
    subtitle: record.reason.trim().isEmpty
        ? null
        : Text(
            record.reason.trim(),
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
    trailing: IconButton(
      tooltip: 'Remove this date',
      icon: const Icon(
        Icons.delete_outline,
        size: 18,
        color: AppColors.absentText,
      ),
      onPressed: () async {
        await app.deleteDutyLeave(record.id);
        if (context.mounted) _message(context, 'Duty leave date removed');
      },
    ),
  );

  Widget _resolutionMenu(
    BuildContext context,
    String event,
    String subjectId,
    AttendanceStatus? resolution,
  ) => PopupMenuButton<String>(
    tooltip: 'Decision for this event',
    onSelected: (choice) async {
      final status = switch (choice) {
        'present' => AttendanceStatus.present,
        'absent' => AttendanceStatus.absent,
        _ => null,
      };
      await app.resolveDutyEvent(event, subjectId, status);
      if (context.mounted) {
        _message(
          context,
          status == null
              ? 'Marked pending'
              : '${app.subjectName(subjectId)} · $event marked '
                    '${status.label.toLowerCase()}',
        );
      }
    },
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'present', child: Text('Set as Present')),
      PopupMenuItem(value: 'absent', child: Text('Set as Absent')),
      PopupMenuDivider(),
      PopupMenuItem(value: 'pending', child: Text('Mark pending')),
    ],
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        StatusChip(
          label: resolution?.label ?? 'Pending',
          color: resolution?.color ?? AppColors.duty,
          foreground: resolution?.foreground ?? AppColors.dutyText,
        ),
        const Icon(Icons.more_vert, size: 18),
      ],
    ),
  );

  Future<void> _editRecord(BuildContext context, DutyLeave record) async {
    final result = await showDutyLeaveDialog(
      context,
      app: app,
      subjectName: app.subjectName(record.subjectId),
      initialSubjectId: record.subjectId,
      initialDate: DateTime.parse(record.date),
      initialTag: record.tag,
      initialEventName: record.eventName,
      initialReason: record.reason,
      title: 'Edit duty leave',
      confirmLabel: 'Save changes',
    );
    if (result == null || !context.mounted) return;
    await app.editDutyLeave(
      record.id,
      tag: result.tag,
      eventName: result.eventName,
      reason: result.reason,
    );
    if (context.mounted) _message(context, 'Duty leave updated');
  }

  String _prettyDate(String value) {
    final d = DateTime.parse(value);
    return '${d.day}/${d.month}/${d.year}';
  }

  Future<void> _exportCsv(BuildContext context) async {
    String kind = 'all';
    String subject = 'all';
    String tag = 'all';
    String event = 'all';
    DateTime? day;
    final events =
        app.dutyLeaves
            .map((d) => d.eventName.trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Export CSV'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: kind,
                    decoration: const InputDecoration(labelText: 'Records'),
                    items: const [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text('All records'),
                      ),
                      DropdownMenuItem(
                        value: 'present',
                        child: Text('Present'),
                      ),
                      DropdownMenuItem(value: 'absent', child: Text('Absent')),
                      DropdownMenuItem(
                        value: 'duty',
                        child: Text('Duty leaves'),
                      ),
                    ],
                    onChanged: (v) => set(() => kind = v ?? 'all'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: subject,
                    decoration: const InputDecoration(labelText: 'Subject'),
                    items: [
                      const DropdownMenuItem(
                        value: 'all',
                        child: Text('All subjects'),
                      ),
                      ...app.subjects.map(
                        (s) =>
                            DropdownMenuItem(value: s.id, child: Text(s.name)),
                      ),
                    ],
                    onChanged: (v) => set(() => subject = v ?? 'all'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: tag,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: [
                      const DropdownMenuItem(
                        value: 'all',
                        child: Text('All categories'),
                      ),
                      ...app.dutyTags.map(
                        (t) => DropdownMenuItem(value: t, child: Text(t)),
                      ),
                    ],
                    onChanged: (v) => set(() => tag = v ?? 'all'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: event,
                    decoration: const InputDecoration(
                      labelText: 'Program / event',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 'all',
                        child: Text('All programs'),
                      ),
                      ...events.map(
                        (e) => DropdownMenuItem(value: e, child: Text(e)),
                      ),
                    ],
                    onChanged: (v) => set(() => event = v ?? 'all'),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Date'),
                    subtitle: Text(
                      day == null ? 'Any date' : _prettyDate(dateKey(day!)),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.calendar_month),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: day ?? DateTime.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (d != null) set(() => day = dateOnly(d));
                      },
                    ),
                  ),
                  if (day != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => set(() => day = null),
                        child: const Text('Clear date'),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Export'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    final rows = <List<String>>[
      [
        'Date',
        'Day',
        'Subject',
        'Status',
        'Category',
        'Program / event',
        'Reason',
        'Resolution',
      ],
    ];

    bool matchesDuty(DutyLeave d) =>
        (tag == 'all' || d.tag == tag) &&
        (event == 'all' || d.eventName.trim() == event);

    if (kind != 'duty') {
      for (final e in app.attendance.values) {
        if (kind == 'all' && e.status == AttendanceStatus.dutyLeave) continue;
        final status = app.effectiveStatus(e);
        if (status == null ||
            status == AttendanceStatus.dutyLeave ||
            status == AttendanceStatus.off && kind != 'all') {
          continue;
        }
        if (kind == 'present' && status != AttendanceStatus.present ||
            kind == 'absent' && status != AttendanceStatus.absent) {
          continue;
        }
        if (subject != 'all' && e.subjectId != subject) continue;
        if (day != null && e.date != dateKey(day!)) continue;
        final duty = e.status == AttendanceStatus.dutyLeave
            ? app.dutyLeaves
                  .where((d) => d.date == e.date && d.slotId == e.slotId)
                  .toList()
            : <DutyLeave>[];
        final leave = duty.isEmpty ? null : duty.first;
        if ((tag != 'all' || event != 'all') &&
            (leave == null || !matchesDuty(leave))) {
          continue;
        }
        final date = DateTime.parse(e.date);
        rows.add([
          e.date,
          weekdayName(date.weekday),
          app.subjectNameAt(date, e.subjectId),
          status.label,
          leave?.tag ?? '',
          leave?.eventName ?? '',
          leave?.reason ?? '',
          leave == null ? '' : status.label,
        ]);
      }
    }

    if (kind == 'all' || kind == 'duty') {
      for (final d in app.dutyLeaves) {
        if ((subject != 'all' && d.subjectId != subject) ||
            !matchesDuty(d) ||
            (day != null && d.date != dateKey(day!))) {
          continue;
        }
        final date = DateTime.parse(d.date);
        rows.add([
          d.date,
          weekdayName(date.weekday),
          app.subjectNameAt(date, d.subjectId),
          'Duty leave',
          d.tag,
          d.eventName,
          d.reason,
          d.resolvedStatus?.label ?? 'Pending',
        ]);
      }
    }

    String csvCell(String value) => '"${value.replaceAll('"', '""')}"';
    final csv =
        '\uFEFF' + rows.map((row) => row.map(csvCell).join(',')).join('\r\n');
    try {
      final bytes = Uint8List.fromList(utf8.encode(csv));
      final fileName =
          'attendance_${DateTime.now().millisecondsSinceEpoch}.csv';

      final XFile xfile;
      if (kIsWeb) {
        xfile = XFile.fromData(bytes, mimeType: 'text/csv', name: fileName);
      } else {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes, flush: true);
        xfile = XFile(file.path, mimeType: 'text/csv', name: fileName);
      }

      await Share.shareXFiles([xfile], text: 'Attendance export');
      if (context.mounted) {
        _message(context, '${rows.length - 1} record(s) exported');
      }
    } catch (error, stack) {
      debugPrint('CSV export failed: $error\n$stack');
      if (context.mounted) {
        _message(context, 'Could not create the CSV file: $error');
      }
    }
  }

  Future<void> _removeSubject(BuildContext context, Subject subject) async {
    final canDelete = app.canDeleteSubject(subject.id);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(canDelete ? 'Delete subject?' : 'Archive subject?'),
        content: Text(
          canDelete
              ? '“${subject.name}” will be permanently removed.'
              : '“${subject.name}” is used in a timetable or record, so it cannot be deleted safely. Archive it instead? Historical records will be preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(canDelete ? 'Delete' : 'Archive'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (canDelete) {
      final deleted = await app.deleteSubject(subject.id);
      if (context.mounted)
        _message(
          context,
          deleted
              ? 'Subject deleted'
              : 'Subject could not be deleted because it is in use',
        );
    } else {
      await app.archiveSubject(subject.id);
      if (context.mounted)
        _message(
          context,
          'Subject archived. Historical records were preserved.',
        );
    }
  }

  Future<void> _editSubject(BuildContext context, {Subject? subject}) async {
    final controller = TextEditingController(text: subject?.name ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(subject == null ? 'Add subject' : 'Edit subject'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Subject name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) {
      await app.saveSubject(id: subject?.id, name: name);
      if (context.mounted)
        _message(
          context,
          subject == null ? 'Subject added' : 'Subject updated',
        );
    }
    controller.dispose();
  }

  Future<void> _addDuty(BuildContext context) async {
    final active = app.subjects.where((s) => !s.archived).toList();
    if (active.isEmpty || app.dutyTags.isEmpty) {
      _message(
        context,
        'Add an active subject and at least one category first',
      );
      return;
    }
    final result = await showDutyLeaveDialog(
      context,
      app: app,
      subjects: active,
      initialSubjectId: active.first.id,
      initialDate: dateOnly(DateTime.now()),
      initialTag: app.dutyTags.first,
      title: 'Record duty leave',
      confirmLabel: 'Add',
    );
    if (result == null || !context.mounted) return;
    await app.addDutyLeave(
      date: result.date,
      subjectId: result.subjectId,
      tag: result.tag,
      eventName: result.eventName,
      reason: result.reason,
    );
    if (context.mounted) _message(context, 'Duty leave recorded');
  }

  Future<void> _addTag(BuildContext context) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New category'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Category name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (value != null) {
      final added = await app.addDutyTag(value);
      if (context.mounted)
        _message(
          context,
          added ? 'Tag added' : 'Tag is empty or already exists',
        );
    }
    controller.dispose();
  }

  Future<void> _deleteTag(BuildContext context, String tag) async {
    if (!app.canDeleteDutyTag(tag)) {
      _message(
        context,
        'Cannot delete “$tag”: it is used by a duty-leave record',
      );
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete tag?'),
        content: Text('Delete “$tag”?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes == true) {
      final deleted = await app.deleteDutyTag(tag);
      if (context.mounted)
        _message(
          context,
          deleted
              ? 'Tag deleted'
              : 'Tag is currently in use and cannot be deleted',
        );
    }
  }
}
