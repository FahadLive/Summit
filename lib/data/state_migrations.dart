import 'dart:convert';

/// Current stored state shape. Bump this whenever the JSON written by
/// [AppController._toJson] changes, and add a new entry to [stateMigrations].
const int currentSchemaVersion = 2;

/// Saved data was written by a newer app version than this one understands.
///
/// Callers must leave the stored data completely untouched when this happens.
class SchemaTooNewException implements Exception {
  const SchemaTooNewException(this.found, this.supported);
  final int found;
  final int supported;

  @override
  String toString() =>
      'This data was saved by a newer version of Summit '
      '(format $found; this version supports $supported).';
}

/// Saved data cannot be decoded or does not look like Summit state.
class StateCorruptException implements Exception {
  const StateCorruptException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A migration step threw. The original data must not be overwritten.
class StateMigrationException implements Exception {
  const StateMigrationException(this.fromVersion, this.cause);
  final int fromVersion;
  final Object cause;

  @override
  String toString() =>
      'Could not upgrade saved data from format $fromVersion: $cause';
}

typedef StateMigration = Map<String, dynamic> Function(
  Map<String, dynamic> data,
);

/// Ordered upgrade steps keyed by the schema version they migrate *from*.
///
/// Never edit a migration once it has shipped; only append new ones.
const Map<int, StateMigration> stateMigrations = {1: _migrateV1ToV2};

/// Version 1 was the unversioned `attend_v2_state` shape. Version 2 adds the
/// `schemaVersion` marker and fills in collections that were introduced over
/// time with safe empty defaults, preserving every existing value.
Map<String, dynamic> _migrateV1ToV2(Map<String, dynamic> data) {
  final result = Map<String, dynamic>.from(data);
  result.putIfAbsent('goal', () => 85.0);
  result.putIfAbsent('subjects', () => <dynamic>[]);
  result.putIfAbsent('versions', () => <dynamic>[]);
  result.putIfAbsent('dayOverrides', () => <String, dynamic>{});
  result.putIfAbsent('attendance', () => <dynamic>[]);
  result.putIfAbsent('dutyLeaves', () => <dynamic>[]);
  result.putIfAbsent(
    'dutyTags',
    () => <dynamic>['NSS', 'Association event', 'Other'],
  );
  result.putIfAbsent(
    'reminderEnabled',
    () => <String, dynamic>{'12:45': true, '17:00': true, '21:30': true},
  );
  result.putIfAbsent('syllabusEnabled', () => true);
  result.putIfAbsent('syllabusCourses', () => <dynamic>[]);
  result.putIfAbsent('classCoverages', () => <dynamic>[]);
  result['schemaVersion'] = 2;
  return result;
}

/// Reads the schema version of [raw]. Unsaved legacy data has no marker and is
/// treated as version 1.
int schemaVersionOf(Map<String, dynamic> raw) {
  final value = raw['schemaVersion'];
  if (value == null) return 1;
  if (value is int) return value;
  if (value is num && value == value.roundToDouble()) return value.toInt();
  throw StateCorruptException('Invalid schema version in saved data: $value');
}

/// Decodes [source] and upgrades it to [currentSchemaVersion].
///
/// Throws [StateCorruptException], [SchemaTooNewException] or
/// [StateMigrationException]. Never mutates the input.
Map<String, dynamic> decodeAndMigrateState(String source) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } catch (_) {
    throw const StateCorruptException('Saved data is not valid JSON.');
  }
  if (decoded is! Map) {
    throw const StateCorruptException('Saved data is not a JSON object.');
  }
  return migrateState(Map<String, dynamic>.from(decoded));
}

/// Runs every migration needed to bring [raw] up to [currentSchemaVersion].
Map<String, dynamic> migrateState(
  Map<String, dynamic> raw, {
  Map<int, StateMigration> migrations = stateMigrations,
}) {
  final fromVersion = schemaVersionOf(raw);
  if (fromVersion > currentSchemaVersion) {
    throw SchemaTooNewException(fromVersion, currentSchemaVersion);
  }
  if (fromVersion < 1) {
    throw StateCorruptException('Invalid schema version: $fromVersion');
  }
  var data = Map<String, dynamic>.from(raw);
  for (var version = fromVersion; version < currentSchemaVersion; version++) {
    final step = migrations[version];
    if (step == null) {
      throw StateMigrationException(
        version,
        StateError('No migration is defined from format $version.'),
      );
    }
    try {
      final next = step(data);
      data = Map<String, dynamic>.from(next);
      data['schemaVersion'] = version + 1;
    } catch (error) {
      throw StateMigrationException(version, error);
    }
  }
  return data;
}
