import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../state/app_controller.dart';
import '../widgets/backup_actions.dart';
import '../widgets/common.dart';

/// Shown instead of the app when saved data cannot be loaded safely. Nothing
/// is ever overwritten from here without preserving a copy first.
class StorageRecoveryScreen extends StatefulWidget {
  const StorageRecoveryScreen({super.key, required this.app});
  final AppController app;

  @override
  State<StorageRecoveryScreen> createState() => _StorageRecoveryScreenState();
}

class _StorageRecoveryScreenState extends State<StorageRecoveryScreen> {
  bool busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _restoreLatest() => _run(() async {
    final error = await widget.app.restoreLatestBackup();
    if (error != null && mounted) {
      showBackupMessage(context, error, error: true);
    }
  });

  Future<void> _startFresh() async {
    final failure = widget.app.loadFailure;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Start fresh?'),
        content: Text(
          failure?.raw == null
              ? 'Summit will ignore the old data and begin with fresh defaults. '
                    'Existing backup files are not deleted.'
              : 'Summit will first save a copy of the current saved data in its '
                    'recovery storage and in the backup folder, then begin with '
                    'fresh defaults. Nothing is thrown away.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Start fresh'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      await widget.app.startFreshAfterFailure();
    });
  }

  Future<void> _exportRaw() async {
    final raw = widget.app.loadFailure?.raw;
    if (raw == null) return;
    await shareJsonText(
      context,
      raw,
      name: 'summit-unreadable-data.json',
      subject: 'Summit saved data',
    );
  }

  @override
  Widget build(BuildContext context) {
    final failure = widget.app.loadFailure;
    if (failure == null) return const SizedBox.shrink();
    final backup = widget.app.backupService;
    final candidate = failure.backupCandidate;
    final isNewer = failure.kind == LoadFailureKind.newerVersion;
    final title = switch (failure.kind) {
      LoadFailureKind.newerVersion => 'Update Summit to continue',
      LoadFailureKind.backupsFound => 'Backups found',
      LoadFailureKind.migrationFailed => 'Data upgrade stopped safely',
      LoadFailureKind.corrupt => 'Saved data could not be read',
      LoadFailureKind.unexpected => 'Could not load data',
    };
    final explanation = switch (failure.kind) {
      LoadFailureKind.newerVersion =>
        'This data was saved by a newer version of Summit '
            '(format ${failure.foundSchema ?? '?'}; this version supports '
            '${failure.supportedSchema}). Summit will not modify it. Install '
            'the latest update to open your data.',
      LoadFailureKind.backupsFound =>
        'No active data was found, but a backup is available'
            '${candidate != null ? ': ${candidate.fileName}' : ''}. '
            '${candidate?.createdAt != null ? 'Saved ${formatBackupTime(DateTime.tryParse(candidate!.createdAt!))}.' : ''}',
      LoadFailureKind.migrationFailed =>
        'Summit could not safely upgrade the saved data'
            '${failure.foundSchema != null ? ' from format ${failure.foundSchema}' : ''}. '
            'The original data has not been overwritten, and a copy was kept '
            'before the upgrade was attempted.',
      LoadFailureKind.corrupt =>
        'Your saved data could not be read, so Summit stopped before changing '
            'anything. The original bytes are still on this device and a copy '
            'is kept in recovery storage.',
      LoadFailureKind.unexpected =>
        '${failure.message}\n\nNothing has been overwritten.',
    };

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SurfaceCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.shield_outlined,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: PageTitle(title)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      explanation,
                      style: const TextStyle(height: 1.4),
                    ),
                    if (candidate != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Latest backup: ${candidate.fileName}'
                        '${candidate.appVersion != null ? ' · app ${candidate.appVersion}' : ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                    if (backup?.locationLabel != null && !isNewer) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Backup folder: ${backup!.locationLabel}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                    if (busy) ...[
                      const SizedBox(height: 16),
                      const LinearProgressIndicator(),
                    ],
                    const SizedBox(height: 16),
                    if (!isNewer) ...[
                      if (backup != null) ...[
                        FilledButton.icon(
                          onPressed: busy ? null : _restoreLatest,
                          icon: const Icon(Icons.restore),
                          label: const Text('Restore latest backup'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () => pickAndRestoreBackup(context, widget.app),
                          icon: const Icon(Icons.folder_open_outlined),
                          label: const Text('Choose backup file…'),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                    if (failure.raw != null && failure.raw!.isNotEmpty) ...[
                      OutlinedButton.icon(
                        onPressed: busy ? null : _exportRaw,
                        icon: const Icon(Icons.ios_share),
                        label: const Text('Export raw data'),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (!isNewer) ...[
                      TextButton(
                        onPressed: busy ? null : _startFresh,
                        child: Text(
                          failure.kind == LoadFailureKind.backupsFound
                              ? 'Skip and start fresh'
                              : 'Start fresh (keep a copy first)',
                        ),
                      ),
                    ],
                    if (isNewer) ...[
                      const SizedBox(height: 4),
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => _run(widget.app.initialize),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Check again'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
