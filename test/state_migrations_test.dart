import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:summit/data/backup_service.dart';
import 'package:summit/data/state_migrations.dart';

void main() {
  group('state migrations', () {
    test('unversioned legacy data is treated as v1 and upgraded in place', () {
      final legacy = <String, dynamic>{
        'goal': 90.0,
        'subjects': [
          {'id': 's1', 'name': 'Math'},
        ],
        'attendance': [
          {
            'date': '2026-01-05',
            'slotId': 'slot_0',
            'subjectId': 's1',
            'status': 'present',
          },
        ],
      };
      final migrated = migrateState(legacy);
      expect(migrated['schemaVersion'], currentSchemaVersion);
      expect(migrated['goal'], 90.0);
      expect(migrated['subjects'], legacy['subjects']);
      expect(migrated['attendance'], legacy['attendance']);
      expect(migrated['dutyLeaves'], isEmpty);
      expect(migrated['classCoverages'], isEmpty);
      // Input must never be mutated.
      expect(legacy.containsKey('schemaVersion'), isFalse);
    });

    test('versioned v1 and unversioned data produce identical output', () {
      final legacy = <String, dynamic>{'goal': 75.0};
      final versioned = <String, dynamic>{'schemaVersion': 1, 'goal': 75.0};
      expect(migrateState(versioned), migrateState(legacy));
    });

    test('invalid JSON and non-object data are rejected', () {
      expect(
        () => decodeAndMigrateState('{not json'),
        throwsA(isA<StateCorruptException>()),
      );
      expect(
        () => decodeAndMigrateState('[1, 2, 3]'),
        throwsA(isA<StateCorruptException>()),
      );
    });

    test('future schema versions are detected, never migrated', () {
      final future = <String, dynamic>{
        'schemaVersion': currentSchemaVersion + 5,
        'goal': 80.0,
      };
      expect(
        () => migrateState(future),
        throwsA(
          isA<SchemaTooNewException>()
              .having((e) => e.found, 'found', currentSchemaVersion + 5)
              .having((e) => e.supported, 'supported', currentSchemaVersion),
        ),
      );
    });

    test('a failing migration leaves the input untouched', () {
      final original = <String, dynamic>{
        'schemaVersion': 1,
        'goal': 90.0,
        'nested': <String, dynamic>{'a': 1},
      };
      final snapshot = jsonEncode(original);
      expect(
        () => migrateState(
          original,
          migrations: {
            1: (_) => throw StateError('boom'),
          },
        ),
        throwsA(
          isA<StateMigrationException>().having((e) => e.fromVersion, 'from', 1),
        ),
      );
      expect(jsonEncode(original), snapshot);
    });

    test('a gap in the migration chain is reported', () {
      final original = <String, dynamic>{'schemaVersion': 1};
      expect(
        () => migrateState(original, migrations: const {}),
        throwsA(isA<StateMigrationException>()),
      );
    });
  });

  group('backup decoding', () {
    Map<String, dynamic> envelope(Map<String, dynamic> data) => {
      'format': backupFormat,
      'backupFormat': backupFormatVersion,
      'schemaVersion': 1,
      'appVersion': '2.0.0+2',
      'createdAt': '2026-12-19T10:00:00.000Z',
      'reason': 'manual',
      'data': data,
    };

    test('upgrades a v1 envelope to the current schema', () {
      final source = jsonEncode(
        envelope({
          'goal': 88.0,
          'subjects': [
            {'id': 's1', 'name': 'Physics'},
          ],
        }),
      );
      final contents = decodeBackupSource(source);
      expect(contents.wasEnvelope, isTrue);
      expect(contents.originalSchemaVersion, 1);
      expect(contents.data['schemaVersion'], currentSchemaVersion);
      expect(contents.data['goal'], 88.0);
      expect(contents.appVersion, '2.0.0+2');
      expect(describeBackup(contents), contains('0 attendance records'));
    });

    test('accepts a plain state JSON export without envelope', () {
      final contents = decodeBackupSource(
        jsonEncode({
          'goal': 70.0,
          'subjects': [
            {'id': 's1', 'name': 'Chemistry'},
          ],
        }),
      );
      expect(contents.wasEnvelope, isFalse);
      expect(contents.data['schemaVersion'], currentSchemaVersion);
    });

    test('rejects unrelated JSON and bad envelopes', () {
      expect(
        () => decodeBackupSource(jsonEncode({'hello': 'world'})),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => decodeBackupSource(
          jsonEncode({
            'format': backupFormat,
            'schemaVersion': 1,
            'data': 'not-an-object',
          }),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => decodeBackupSource('nope'),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects backups from a newer schema', () {
      final source = jsonEncode({
        'format': backupFormat,
        'schemaVersion': currentSchemaVersion + 1,
        'data': {'schemaVersion': currentSchemaVersion + 1},
      });
      expect(
        () => decodeBackupSource(source),
        throwsA(isA<SchemaTooNewException>()),
      );
    });
  });
}
