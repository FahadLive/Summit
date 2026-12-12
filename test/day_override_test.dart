import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:summit/data/local_store.dart';
import 'package:summit/models/app_models.dart';
import 'package:summit/state/app_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final today = dateOnly(DateTime.now());
  final tomorrow = today.add(const Duration(days: 1));
  final later = today.add(const Duration(days: 3));

  Future<AppController> freshApp() async {
    SharedPreferences.setMockInitialValues({});
    final app = AppController(LocalStore());
    await app.initialize();
    return app;
  }

  /// Every weekday and weekend has the same two lectures, so tests do not
  /// depend on which day of the week they run.
  Future<AppController> appWithTwoLectures() async {
    final app = await freshApp();
    final first = app.subjects[0].id;
    final second = app.subjects[1].id;
    await app.saveWeeklySchedule({
      for (var day = 1; day <= 7; day++)
        day: [
          LectureSlot(
            id: 'a',
            subjectId: first,
            startMinute: 570,
            endMinute: 630,
          ),
          LectureSlot(
            id: 'b',
            subjectId: second,
            startMinute: 660,
            endMinute: 720,
          ),
        ],
    }, today);
    return app;
  }

  LectureSlot overrideLecture(String subjectId, {String id = 'x'}) =>
      LectureSlot(
        id: id,
        subjectId: subjectId,
        startMinute: 600,
        endMinute: 660,
      );

  test('a day override affects only that date', () async {
    final app = await appWithTwoLectures();
    final stored = await app.saveDayOverride(tomorrow, [
      overrideLecture(app.subjects[0].id),
    ]);

    expect(stored, isTrue);
    expect(app.hasDayOverride(tomorrow), isTrue);
    expect(app.hasDayOverride(today), isFalse);
    expect(app.slotsFor(tomorrow).single.id, 'x');
    expect(app.templateSlotsFor(tomorrow).length, 2);
    expect(app.slotsFor(today).length, 2);
  });

  test(
    'weekly edits propagate to future days but not customized days',
    () async {
      final app = await appWithTwoLectures();
      final second = app.subjects[1].id;
      await app.saveDayOverride(tomorrow, [overrideLecture(second)]);
      expect(app.slotsFor(later).length, 2);

      await app.saveWeeklySchedule({
        for (var day = 1; day <= 7; day++)
          day: [
            LectureSlot(
              id: 'a',
              subjectId: second,
              startMinute: 570,
              endMinute: 630,
            ),
          ],
      }, dateOnly(DateTime.now()));

      expect(app.slotsFor(tomorrow).single.id, 'x');
      expect(app.slotsFor(later).single.id, 'a');
      expect(app.hasDayOverride(tomorrow), isTrue);
    },
  );

  test('a day identical to the weekly pattern stores no override', () async {
    final app = await appWithTwoLectures();
    final stored = await app.saveDayOverride(
      tomorrow,
      app.templateSlotsFor(tomorrow),
    );

    expect(stored, isFalse);
    expect(app.hasDayOverride(tomorrow), isFalse);
    expect(app.slotsFor(tomorrow).length, 2);
  });

  test('an empty day is stored as a leave day', () async {
    final app = await appWithTwoLectures();
    final stored = await app.saveDayOverride(tomorrow, const []);

    expect(stored, isTrue);
    expect(app.hasDayOverride(tomorrow), isTrue);
    expect(app.slotsFor(tomorrow), isEmpty);
  });

  test('changing a lecture subject prunes only that date', () async {
    final app = await appWithTwoLectures();
    final template = app.templateSlotsFor(tomorrow);
    await app.markAttendance(tomorrow, template[0], AttendanceStatus.present);
    await app.markAttendance(later, template[0], AttendanceStatus.present);
    expect(app.entryFor(tomorrow, 'a'), isNotNull);

    final third = app.subjects[2].id;
    final draft = [overrideLecture(third, id: 'a'), template[1]];
    expect(app.dayScheduleImpact(tomorrow, draft).attendance, 1);

    await app.saveDayOverride(tomorrow, draft);
    expect(app.entryFor(tomorrow, 'a'), isNull);
    expect(app.entryFor(later, 'a'), isNotNull);
  });

  test(
    'weekly edits prune records on marked days that no longer match',
    () async {
      final app = await appWithTwoLectures();
      final template = app.templateSlotsFor(later);
      await app.markAttendance(later, template[1], AttendanceStatus.present);

      final newTemplate = {
        for (var day = 1; day <= 7; day++) day: [template[0]],
      };
      expect(app.weeklyScheduleImpact(newTemplate).attendance, 1);

      await app.saveWeeklySchedule(newTemplate, dateOnly(DateTime.now()));
      expect(app.entryFor(later, 'b'), isNull);
      expect(app.slotsFor(later).single.id, 'a');
    },
  );

  test('weekly edits leave customized days and their records alone', () async {
    final app = await appWithTwoLectures();
    await app.saveDayOverride(tomorrow, [overrideLecture(app.subjects[0].id)]);
    final custom = app.slotsFor(tomorrow).single;
    await app.markAttendance(tomorrow, custom, AttendanceStatus.present);

    final newTemplate = {
      for (var day = 1; day <= 7; day++)
        day: [
          LectureSlot(
            id: 'a',
            subjectId: app.subjects[1].id,
            startMinute: 570,
            endMinute: 630,
          ),
        ],
    };
    expect(app.weeklyScheduleImpact(newTemplate).attendance, 0);

    await app.saveWeeklySchedule(newTemplate, dateOnly(DateTime.now()));
    expect(app.slotsFor(tomorrow).single.id, 'x');
    expect(app.entryFor(tomorrow, 'x'), isNotNull);
  });

  test('reverting restores the weekly pattern', () async {
    final app = await appWithTwoLectures();
    await app.saveDayOverride(tomorrow, const []);
    await app.resetDayOverride(tomorrow);

    expect(app.hasDayOverride(tomorrow), isFalse);
    expect(app.slotsFor(tomorrow).length, 2);
  });

  test('day overrides survive a reload', () async {
    final app = await appWithTwoLectures();
    await app.saveDayOverride(tomorrow, [overrideLecture(app.subjects[0].id)]);

    final reloaded = AppController(LocalStore());
    await reloaded.initialize();

    expect(reloaded.hasDayOverride(tomorrow), isTrue);
    expect(reloaded.slotsFor(tomorrow).single.id, 'x');
  });
}
