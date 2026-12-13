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
import '../widgets/common.dart';
import '../widgets/syllabus_management.dart';
import '../services/notification_service.dart';

class ManageScreen extends StatelessWidget {
  const ManageScreen({
    super.key,
    required this.app,
    required this.notifications,
  });
  final AppController app;
  final NotificationService notifications;

  void _message(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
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
              'Export attendance',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'CSV · filter by status, subject, date or duty tag',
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
              'Duty leave tags',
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
              label: const Text('Add tag'),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _dutyLeaveGroups(BuildContext context) {
    if (app.dutyLeaves.isEmpty)
      return const SurfaceCard(
        child: Text(
          'No duty leaves yet.',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    final tags = app.dutyLeaves.map((d) => d.tag).toSet().toList()..sort();
    return Column(
      children: [
        for (final tag in tags) ...[
          Card(
            child: ExpansionTile(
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
                    label:
                        '${app.dutyLeaves.where((d) => d.tag == tag).length}',
                    color: AppColors.duty,
                    foreground: AppColors.dutyText,
                  ),
                ],
              ),
              children: [
                for (final subjectId
                    in (app.dutyLeaves
                        .where((d) => d.tag == tag)
                        .map((d) => d.subjectId)
                        .toSet()
                        .toList()
                      ..sort(
                        (a, b) =>
                            app.subjectName(a).compareTo(app.subjectName(b)),
                      )))
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      app.subjectName(subjectId),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    children: [
                      for (final date
                          in (app.dutyLeaves
                              .where(
                                (d) => d.tag == tag && d.subjectId == subjectId,
                              )
                              .map((d) => d.date)
                              .toSet()
                              .toList()
                            ..sort((a, b) => b.compareTo(a))))
                        Builder(
                          builder: (context) {
                            final records = app.dutyLeaves
                                .where(
                                  (d) =>
                                      d.tag == tag &&
                                      d.subjectId == subjectId &&
                                      d.date == date,
                                )
                                .toList();
                            final resolution = app.dutyResolution(
                              date,
                              subjectId,
                            );
                            final enteredCount = records
                                .where((d) => d.entered)
                                .length;
                            return ListTile(
                              contentPadding: const EdgeInsets.only(left: 8),
                              dense: true,
                              title: Text(_prettyDate(date)),
                              subtitle: Text(
                                '${records.length} ${records.length == 1 ? 'record' : 'records'} · $enteredCount entered',
                              ),
                              trailing: PopupMenuButton<String>(
                                tooltip: 'Resolve duty leave',
                                onSelected: (choice) async {
                                  final status = choice.endsWith('present')
                                      ? AttendanceStatus.present
                                      : AttendanceStatus.absent;
                                  if (choice == 'delete') {
                                    for (final record in records) {
                                      await app.deleteDutyLeave(record.id);
                                    }
                                    _message(
                                      context,
                                      'Duty leave records deleted',
                                    );
                                  } else if (choice.startsWith('date:')) {
                                    await app.resolveDutyLeaves(date, status);
                                    _message(
                                      context,
                                      'All duty leaves on this date marked ${status.label.toLowerCase()}',
                                    );
                                  } else {
                                    await app.resolveDutyLeaves(
                                      date,
                                      status,
                                      subjectId: subjectId,
                                    );
                                    _message(
                                      context,
                                      '${app.subjectName(subjectId)} marked ${status.label.toLowerCase()}',
                                    );
                                  }
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(
                                    value: 'date:present',
                                    child: Text('Resolve whole date · Present'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'date:absent',
                                    child: Text('Resolve whole date · Absent'),
                                  ),
                                  const PopupMenuDivider(),
                                  const PopupMenuItem(
                                    value: 'subject:present',
                                    child: Text('This subject · Present'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'subject:absent',
                                    child: Text('This subject · Absent'),
                                  ),
                                  const PopupMenuDivider(),
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Delete these records'),
                                  ),
                                ],
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    StatusChip(
                                      label: resolution?.label ?? 'Pending',
                                      color:
                                          resolution?.color ?? AppColors.duty,
                                      foreground:
                                          resolution?.foreground ??
                                          AppColors.dutyText,
                                    ),
                                    const Icon(Icons.more_vert, size: 18),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _prettyDate(String value) {
    final d = DateTime.parse(value);
    return '${d.day}/${d.month}/${d.year}';
  }

  Future<void> _exportCsv(BuildContext context) async {
    String kind = 'all';
    String subject = 'all';
    String tag = 'all';
    DateTime? day;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Export CSV'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: kind,
                  decoration: const InputDecoration(labelText: 'Records'),
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All records')),
                    DropdownMenuItem(value: 'present', child: Text('Present')),
                    DropdownMenuItem(value: 'absent', child: Text('Absent')),
                    DropdownMenuItem(value: 'duty', child: Text('Duty leaves')),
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
                      (s) => DropdownMenuItem(value: s.id, child: Text(s.name)),
                    ),
                  ],
                  onChanged: (v) => set(() => subject = v ?? 'all'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: tag,
                  decoration: const InputDecoration(labelText: 'Duty tag'),
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text('All tags'),
                    ),
                    ...app.dutyTags.map(
                      (t) => DropdownMenuItem(value: t, child: Text(t)),
                    ),
                  ],
                  onChanged: (v) => set(() => tag = v ?? 'all'),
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
      ['Date', 'Day', 'Subject', 'Status', 'Duty tag', 'Entered', 'Resolution'],
    ];
    if (kind != 'duty') {
      for (final e in app.attendance.values) {
        if (kind == 'all' && e.status == AttendanceStatus.dutyLeave) continue;
        final status = app.effectiveStatus(e);
        if (status == null ||
            status == AttendanceStatus.dutyLeave ||
            status == AttendanceStatus.off && kind != 'all')
          continue;
        if (kind == 'present' && status != AttendanceStatus.present ||
            kind == 'absent' && status != AttendanceStatus.absent)
          continue;
        if (subject != 'all' && e.subjectId != subject) continue;
        if (day != null && e.date != dateKey(day!)) continue;
        final duty = e.status == AttendanceStatus.dutyLeave
            ? app.dutyLeaves
                  .where((d) => d.date == e.date && d.slotId == e.slotId)
                  .toList()
            : <DutyLeave>[];
        if (tag != 'all' && (duty.isEmpty || duty.first.tag != tag)) continue;
        final date = DateTime.parse(e.date);
        rows.add([
          e.date,
          weekdayName(date.weekday),
          app.subjectNameAt(date, e.subjectId),
          status.label,
          duty.isEmpty ? '' : duty.first.tag,
          duty.isEmpty
              ? ''
              : duty.first.entered
              ? 'Yes'
              : 'No',
          duty.isEmpty ? '' : status.label,
        ]);
      }
    }
    if (kind == 'all' || kind == 'duty') {
      for (final d in app.dutyLeaves) {
        if (subject != 'all' && d.subjectId != subject ||
            tag != 'all' && d.tag != tag ||
            day != null && d.date != dateKey(day!))
          continue;
        final date = DateTime.parse(d.date);
        rows.add([
          d.date,
          weekdayName(date.weekday),
          app.subjectNameAt(date, d.subjectId),
          'Duty leave',
          d.tag,
          d.entered ? 'Yes' : 'No',
          app.dutyResolution(d.date, d.subjectId)?.label ?? 'Pending',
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
      if (context.mounted)
        _message(context, '${rows.length - 1} record(s) exported');
    } catch (error, stack) {
      debugPrint('CSV export failed: $error\n$stack');
      if (context.mounted)
        _message(context, 'Could not create the CSV file: $error');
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
        'Add an active subject and at least one duty-leave tag first',
      );
      return;
    }
    DateTime date = dateOnly(DateTime.now());
    String subjectId = active.first.id;
    String tag = app.dutyTags.first;
    bool entered = false;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Record duty leave'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: subjectId,
                decoration: const InputDecoration(labelText: 'Subject'),
                items: active
                    .map(
                      (s) => DropdownMenuItem(value: s.id, child: Text(s.name)),
                    )
                    .toList(),
                onChanged: (v) => set(() => subjectId = v!),
              ),
              DropdownButtonFormField<String>(
                value: tag,
                decoration: const InputDecoration(labelText: 'Tag'),
                items: app.dutyTags
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) => set(() => tag = v!),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Date'),
                subtitle: Text(shortDate(date)),
                trailing: const Icon(Icons.calendar_month),
                onTap: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) set(() => date = dateOnly(d));
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Entered in official system'),
                value: entered,
                onChanged: (v) => set(() => entered = v),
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
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (result == true) {
      await app.addDutyLeave(
        date: date,
        subjectId: subjectId,
        tag: tag,
        entered: entered,
      );
      if (context.mounted) _message(context, 'Duty leave recorded');
    }
  }

  Future<void> _addTag(BuildContext context) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New duty-leave tag'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Tag name'),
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
