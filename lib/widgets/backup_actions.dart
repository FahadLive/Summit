import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../config/app_config.dart';
import '../data/backup_service.dart';
import '../data/state_migrations.dart';
import '../state/app_controller.dart';

void showBackupMessage(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? AppColors.absentText : null,
      ),
    );
}

String formatBackupTime(DateTime? time) {
  if (time == null) return 'Not yet';
  final local = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)} · '
      '${local.day}/${local.month}/${local.year}';
}

String restoreErrorMessage(Object error) {
  if (error is SchemaTooNewException) return error.toString();
  if (error is StateCorruptException) return error.message;
  if (error is StateMigrationException) return error.toString();
  if (error is FormatException) return error.message;
  return 'Restore failed: $error';
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return result == true;
}

/// Lets the user pick a backup JSON file, previews it, confirms, and restores.
Future<void> pickAndRestoreBackup(
  BuildContext context,
  AppController app,
) async {
  try {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null || !context.mounted) return;
    final source = utf8.decode(await picked.readAsBytes());
    if (!context.mounted) return;

    final BackupContents contents;
    try {
      contents = decodeBackupSource(source);
    } catch (error) {
      showBackupMessage(context, restoreErrorMessage(error), error: true);
      return;
    }
    final created = contents.createdAt == null
        ? null
        : DateTime.tryParse(contents.createdAt!);
    final details = StringBuffer(describeBackup(contents));
    if (created != null) {
      details.write('\nSaved: ${formatBackupTime(created.toLocal())}');
    }
    if (contents.appVersion != null) {
      details.write('\nApp version: ${contents.appVersion}');
    }
    final ok = await _confirm(
      context,
      title: 'Restore from backup?',
      body:
          '$details\n\nThis replaces the data currently in Summit. '
          'A backup of your current data is saved first.',
      action: 'Restore',
    );
    if (!ok || !context.mounted) return;
    await app.restoreFromSource(source);
    if (context.mounted) showBackupMessage(context, 'Backup restored');
  } catch (error) {
    if (context.mounted) {
      showBackupMessage(context, restoreErrorMessage(error), error: true);
    }
  }
}

/// Shares JSON text through the system share sheet as a file.
Future<void> shareJsonText(
  BuildContext context,
  String text, {
  required String name,
  String subject = 'Summit backup',
}) async {
  try {
    final bytes = Uint8List.fromList(utf8.encode(text));
    final XFile file;
    if (kIsWeb) {
      file = XFile.fromData(bytes, mimeType: 'application/json', name: name);
    } else {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}$name');
      await f.writeAsBytes(bytes, flush: true);
      file = XFile(f.path, mimeType: 'application/json', name: name);
    }
    await SharePlus.instance.share(
      ShareParams(files: [file], text: subject),
    );
  } catch (error) {
    debugPrint('Backup share failed: $error');
    if (context.mounted) {
      showBackupMessage(context, 'Could not export the file', error: true);
    }
  }
}
