import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:summit/data/backup_service.dart';
import 'package:summit/data/local_store.dart';
import 'package:summit/data/state_migrations.dart';
import 'package:summit/services/app_version.dart';
import 'package:summit/state/app_controller.dart';

import 'backup_service_test.dart' show FakeVault;

Map<String, dynamic> v1State({double goal = 88, int attendanceCount = 1}) => {
  'goal': goal,
  'subjects': [
    {'id': 's1', 'name': 'Mathematics', 'archived': false},
  ],
  'versions': [
    {
      'effectiveFrom': '2026-01-01',
      'weeklySlots': {
        '1': [
          {
            'id': 'slot_0',
            'subjectId': 's1',
            'start': 540,
            'end': 570,
          },
        ],
      },
      'subjectNames': {'s1': 'Mathematics'},
    },
  ],
  'attendance': [
    for (var i = 0; i < attendanceCount; i++)
      {
        'date': '2026-01-05',
        'slotId': 'slot_$i',
        'subjectId': 's1',
        'status': 'present',
      },
  ],
  'dutyLeaves': <dynamic>[],
  'dutyTags': ['NSS'],
  'reminderEnabled': {'12:45': true},
  'syllabusEnabled': true,
  'syllabusCourses': <dynamic>[],
  'classCoverages': <dynamic>[],
};

Future<AppVersionInfo?> version(String v) async {
  final parts = v.split('+');
  return AppVersionInfo(version: parts[0], buildNumber: parts[1]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('first run creates defaults, saves v2 and writes automatic backups', () async {
    SharedPreferences.setMockInitialValues({});
    final vault = FakeVault();
    final backup = BackupService(
      vault,
      appVersionProvider: () async => '2.2.0+7',
    );
    final app = AppController(
      LocalStore(backupService: backup),
      versionProvider: () => version('2.2.0+7'),
    );

    await app.initialize();
    expect(app.loading, isFalse);
    expect(app.loadFailure, isNull);
    await backup.flush();

    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('attend_v2_state')!) as Map;
    expect(saved['schemaVersion'], currentSchemaVersion);
    expect(prefs.getString('summit_last_seen_version'), '2.2.0+7');
    expect(vault.files.keys, contains('summit-latest.json'));
    expect(
      vault.files.keys.where(
        (n) => RegExp(r'^summit-\d{4}-\d{2}-\d{2}\.json$').hasMatch(n),
      ),
      hasLength(1),
    );
    final latest = jsonDecode(vault.files['summit-latest.json']!) as Map;
    expect(latest['format'], backupFormat);
    expect((latest['data'] as Map)['schemaVersion'], currentSchemaVersion);
  });

  test('legacy v1 data is snapshotted, migrated to v2 and preserved', () async {
    final legacy = jsonEncode(v1State(goal: 91));
    SharedPreferences.setMockInitialValues({'attend_v2_state': legacy});
    final vault = FakeVault();
    final backup = BackupService(
      vault,
      appVersionProvider: () async => '2.2.0+7',
    );
    final app = AppController(
      LocalStore(backupService: backup),
      versionProvider: () => version('2.2.0+7'),
    );

    await app.initialize();
    await backup.flush();

    expect(app.loadFailure, isNull);
    expect(app.goal, 91);
    expect(app.attendance, hasLength(1));
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('attend_v2_state')!) as Map;
    expect(saved['schemaVersion'], currentSchemaVersion);
    expect(saved['goal'], 91);

    final migrationFiles = vault.files.keys
        .where((n) => n.startsWith('summit-pre-migration-v1-to-v2-'))
        .toList();
    expect(migrationFiles, hasLength(1));
    final snapshot = jsonDecode(vault.files[migrationFiles.first]!) as Map;
    expect(snapshot['schemaVersion'], 1);
    expect(snapshot['reason'], 'pre-migration');
    expect((snapshot['data'] as Map).containsKey('schemaVersion'), isFalse);
    expect((snapshot['data'] as Map)['goal'], 91);

    final recovery = jsonDecode(prefs.getString('attend_v2_state_recovery')!) as Map;
    expect(recovery['reason'], 'pre-migration');
    expect(recovery['raw'], legacy);
  });

  test('corrupt saved data is never overwritten and is preserved verbatim', () async {
    const corrupt = '{this is not json';
    SharedPreferences.setMockInitialValues({'attend_v2_state': corrupt});
    final vault = FakeVault();
    final backup = BackupService(
      vault,
      appVersionProvider: () async => '2.2.0+7',
    );
    final app = AppController(
      LocalStore(backupService: backup),
      versionProvider: () => version('2.2.0+7'),
    );

    await app.initialize();
    expect(app.loadFailure?.kind, LoadFailureKind.corrupt);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('attend_v2_state'), corrupt);

    final recovery = jsonDecode(prefs.getString('attend_v2_state_recovery')!) as Map;
    expect(recovery['raw'], corrupt);
    final rawFiles = vault.files.keys
        .where((n) => n.startsWith('summit-corrupt-data-') && n.endsWith('.txt'))
        .toList();
    expect(rawFiles, hasLength(1));
    expect(vault.files[rawFiles.first], corrupt);

    await app.startFreshAfterFailure();
    expect(app.loadFailure, isNull);
    final fresh = jsonDecode(prefs.getString('attend_v2_state')!) as Map;
    expect(fresh['schemaVersion'], currentSchemaVersion);
    expect(prefs.getString('attend_v2_state_recovery'), isNotNull);
    expect(vault.files[rawFiles.first], corrupt);
  });

  test('data from a newer app version locks all writes', () async {
    final raw = jsonEncode({
      'schemaVersion': currentSchemaVersion + 10,
      'goal': 77.0,
      'subjects': [
        {'id': 's1', 'name': 'Future'},
      ],
    });
    SharedPreferences.setMockInitialValues({'attend_v2_state': raw});
    final vault = FakeVault();
    final backup = BackupService(
      vault,
      appVersionProvider: () async => '2.2.0+7',
    );
    final app = AppController(
      LocalStore(backupService: backup),
      versionProvider: () => version('2.2.0+7'),
    );

    await app.initialize();
    expect(app.loadFailure?.kind, LoadFailureKind.newerVersion);
    expect(app.loadFailure?.foundSchema, currentSchemaVersion + 10);

    await app.setGoal(50);
    await app.dismissUpdateNotice();
    await app.startFreshAfterFailure();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('attend_v2_state'), raw);
    expect(vault.files, isEmpty);

    await expectLater(
      app.restoreFromSource(
        jsonEncode({
          'format': backupFormat,
          'schemaVersion': 1,
          'data': v1State(),
        }),
      ),
      throwsA(isA<SchemaTooNewException>()),
    );
    expect(prefs.getString('attend_v2_state'), raw);
  });

  test('a version change writes a pre-update snapshot and shows a notice', () async {
    final legacy = jsonEncode(v1State(goal: 73));
    SharedPreferences.setMockInitialValues({
      'attend_v2_state': legacy,
      'summit_last_seen_version': '2.1.0+3',
    });
    final vault = FakeVault();
    final backup = BackupService(
      vault,
      appVersionProvider: () async => '2.2.0+7',
    );
    final app = AppController(
      LocalStore(backupService: backup),
      versionProvider: () => version('2.2.0+7'),
    );

    await app.initialize();
    await backup.flush();

    expect(app.loadFailure, isNull);
    final notice = app.updateNotice;
    expect(notice, isNotNull);
    expect(notice!.fromVersion, '2.1.0+3');
    expect(notice.toVersion, '2.2.0+7');
    expect(notice.backupSaved, isTrue);
    expect(notice.backupFile, startsWith('summit-pre-update-2.1.0_3-'));
    expect(notice.backupLocation, 'test-backups');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('summit_last_seen_version'), '2.2.0+7');
    expect(prefs.getString('summit_update_notice'), isNotNull);
    final snapshot = jsonDecode(vault.files[notice.backupFile!]!) as Map;
    expect(snapshot['reason'], 'pre-update');
    expect(snapshot['schemaVersion'], 1);
    expect((snapshot['data'] as Map)['goal'], 73);

    await app.dismissUpdateNotice();
    expect(app.updateNotice, isNull);
    expect(prefs.getString('summit_update_notice'), isNull);
    // The pre-update snapshot is never auto-deleted.
    expect(vault.files.keys, contains(notice.backupFile));
  });

  test('restoring a backup saves current data first and replaces state', () async {
    SharedPreferences.setMockInitialValues({});
    final vault = FakeVault();
    final backup = BackupService(
      vault,
      appVersionProvider: () async => '2.2.0+7',
    );
    final app = AppController(
      LocalStore(backupService: backup),
      versionProvider: () => version('2.2.0+7'),
    );
    await app.initialize();
    await app.setGoal(66);
    await backup.flush();

    final source = jsonEncode({
      'format': backupFormat,
      'backupFormat': 1,
      'schemaVersion': 1,
      'appVersion': '2.0.0+1',
      'createdAt': '2026-12-01T10:00:00.000Z',
      'reason': 'manual',
      'data': v1State(goal: 42, attendanceCount: 2),
    });

    await app.restoreFromSource(source);
    await backup.flush();
    expect(app.goal, 42);
    expect(app.attendance, hasLength(2));

    final preRestore = vault.files.keys
        .where((n) => n.startsWith('summit-pre-restore-'))
        .toList();
    expect(preRestore, hasLength(1));
    final snapshot = jsonDecode(vault.files[preRestore.first]!) as Map;
    expect((snapshot['data'] as Map)['goal'], 66);

    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('attend_v2_state')!) as Map;
    expect(saved['schemaVersion'], currentSchemaVersion);
    expect(saved['goal'], 42);

    await expectLater(
      app.restoreFromSource('{bad'),
      throwsA(isA<FormatException>()),
    );
    expect(app.goal, 42);
  });

  test('missing active data with a backup available offers recovery', () async {
    SharedPreferences.setMockInitialValues({});
    final vault = FakeVault();
    final backup = BackupService(
      vault,
      appVersionProvider: () async => '2.2.0+7',
    );
    final first = AppController(
      LocalStore(backupService: backup),
      versionProvider: () => version('2.2.0+7'),
    );
    await first.initialize();
    await first.setGoal(64);
    await backup.flush();

    // Simulate app data cleared while the user-visible backup folder stays.
    SharedPreferences.setMockInitialValues({});
    final second = AppController(
      LocalStore(backupService: backup),
      versionProvider: () => version('2.2.0+7'),
    );
    await second.initialize();
    expect(second.loadFailure?.kind, LoadFailureKind.backupsFound);
    expect(second.loadFailure?.backupCandidate, isNotNull);
    // The missing-data path must not have written fresh defaults yet.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('attend_v2_state'), isNull);

    final error = await second.restoreLatestBackup();
    expect(error, isNull);
    expect(second.loadFailure, isNull);
    expect(second.goal, 64);

    final restored = jsonDecode(prefs.getString('attend_v2_state')!) as Map;
    expect(restored['goal'], 64);
  });
}
