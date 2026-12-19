import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:summit/data/backup_service.dart';
import 'package:summit/data/state_migrations.dart';

class FakeVault implements BackupVault {
  final Map<String, String> files = {};
  final List<String> writeLog = [];
  bool failWrites = false;

  @override
  Future<void> write(String fileName, String contents) async {
    if (failWrites) throw StateError('disk full');
    files[fileName] = contents;
    writeLog.add(fileName);
  }

  @override
  Future<String?> read(String fileName) async => files[fileName];

  @override
  Future<List<String>> list() async => files.keys.toList();

  @override
  Future<void> delete(String fileName) async {
    files.remove(fileName);
  }

  @override
  Future<String> location() async => 'test-backups';
}

void main() {
  test('automatic backups write latest and daily files with an envelope', () async {
    final vault = FakeVault();
    final now = DateTime.utc(2026, 12, 19, 10, 30);
    final backup = BackupService(
      vault,
      clock: () => now,
      appVersionProvider: () async => '2.2.0+7',
    );

    backup.scheduleAutoBackup({'goal': 80.0});
    backup.scheduleAutoBackup({'goal': 85.0});
    backup.scheduleAutoBackup({'goal': 90.0});
    await backup.flush();

    expect(vault.files.keys, containsAll(['summit-latest.json', 'summit-2026-12-19.json']));
    final latest = jsonDecode(vault.files['summit-latest.json']!) as Map;
    expect(latest['format'], backupFormat);
    expect(latest['backupFormat'], backupFormatVersion);
    expect(latest['schemaVersion'], currentSchemaVersion);
    expect(latest['appVersion'], '2.2.0+7');
    expect(latest['reason'], 'auto');
    expect(latest['createdAt'], now.toIso8601String());
    expect((latest['data'] as Map)['goal'], 90.0);
    expect(backup.lastBackupAt, now);
    expect(backup.lastBackupError, isNull);
  });

  test('daily backups are rotated to the last 30 files', () async {
    final vault = FakeVault();
    for (var i = 1; i <= 30; i++) {
      final day = '2026-11-${i.toString().padLeft(2, '0')}';
      vault.files['summit-$day.json'] = '{}';
    }
    vault.files['summit-pre-update-1.0.0+1-20260101000000.json'] = '{}';
    final now = DateTime.utc(2026, 12, 19, 8);
    final backup = BackupService(
      vault,
      clock: () => now,
      appVersionProvider: () async => '2.2.0+7',
    );

    backup.scheduleAutoBackup({'goal': 80.0});
    await backup.flush();

    final daily = vault.files.keys
        .where((name) => RegExp(r'^summit-\d{4}-\d{2}-\d{2}\.json$').hasMatch(name))
        .toList();
    expect(daily, hasLength(30));
    expect(daily, isNot(contains('summit-2026-11-01.json')));
    expect(daily, contains('summit-2026-12-19.json'));
    // Safety snapshots are never pruned by rotation.
    expect(
      vault.files,
      contains('summit-pre-update-1.0.0+1-20260101000000.json'),
    );
  });

  test('failed automatic backup is recorded but does not throw', () async {
    final vault = FakeVault()..failWrites = true;
    final backup = BackupService(
      vault,
      clock: () => DateTime.utc(2026, 12, 19),
      appVersionProvider: () async => '2.2.0+7',
    );

    backup.scheduleAutoBackup({'goal': 80.0});
    await backup.flush();

    expect(backup.lastBackupError, contains('disk full'));
    expect(backup.lastBackupAt, isNull);
  });

  test('manual and safety snapshots use distinct never-pruned names', () async {
    final vault = FakeVault();
    final now = DateTime.utc(2026, 12, 19, 14, 3, 5);
    final backup = BackupService(
      vault,
      clock: () => now,
      appVersionProvider: () async => '2.2.0+7',
    );

    final result = await backup.writeSnapshot(
      fileName: backup.preUpdateFileName(fromVersion: '2.1.0+3'),
      data: {'goal': 70.0, 'schemaVersion': 1},
      schemaVersion: 1,
      reason: 'pre-update',
    );
    expect(result, isNotNull);
    expect(
      result!.fileName,
      'summit-pre-update-2.1.0_3-20261219-140305.json',
    );
    final written = jsonDecode(vault.files[result.fileName]!) as Map;
    expect(written['schemaVersion'], 1);
    expect((written['data'] as Map)['schemaVersion'], 1);
    expect(written['reason'], 'pre-update');
  });

  test('latestCandidate prefers latest.json then newest daily snapshot', () async {
    final vault = FakeVault();
    final backup = BackupService(
      vault,
      clock: () => DateTime.utc(2026, 12, 19),
      appVersionProvider: () async => '2.2.0+7',
    );
    await vault.write(
      'summit-2026-12-18.json',
      jsonEncode({
        'format': backupFormat,
        'schemaVersion': 2,
        'createdAt': '2026-12-18T10:00:00Z',
        'data': {'goal': 60.0},
      }),
    );
    await vault.write(
      'summit-2026-12-19.json',
      jsonEncode({
        'format': backupFormat,
        'schemaVersion': 2,
        'createdAt': '2026-12-19T10:00:00Z',
        'data': {'goal': 70.0},
      }),
    );
    await vault.write('summit-corrupt.json', 'not json');

    final candidate = await backup.latestCandidate();
    expect(candidate, isNotNull);
    expect(candidate!.fileName, 'summit-2026-12-19.json');
    expect(candidate.schemaVersion, 2);

    await vault.write(
      'summit-latest.json',
      jsonEncode({
        'format': backupFormat,
        'schemaVersion': 2,
        'createdAt': '2026-12-19T11:00:00Z',
        'data': {'goal': 75.0},
      }),
    );
    final latest = await backup.latestCandidate();
    expect(latest!.fileName, 'summit-latest.json');
  });
}
