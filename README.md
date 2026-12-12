# Summit — attendance tracker

<p align="center">
  <img src="docs/banner.jpg" width="auto" height="400">
</p>

Offline-first attendance tracking app. Log your lecture hours (or class bunks - which ever you choose)

## Requirements

- Flutter stable (target: Flutter 3.50.3)
- Dart 3.14.3

## Run

```bash
flutter pub get
flutter run
```

## Structure

```text
lib/
  config/app_config.dart       # Defaults, palette, weekly schedule configuration
  models/app_models.dart       # Subjects, timetable versions, attendance and duty leave
  data/local_store.dart        # SharedPreferences persistence and initial timetable
  state/app_controller.dart    # App state, calculations and persistence operations
  widgets/common.dart          # Shared UI components
  widgets/day_schedule_editor.dart # Single-date override editor and lecture row
  services/notification_service.dart # Scheduled local reminders
  screens/
    home_screen.dart
    timetable_screen.dart
    calendar_screen.dart
    manage_screen.dart
  main.dart
test/
  day_override_test.dart       # Override resolution, propagation and pruning
```

## Behaviour

- Subjects are saved independently. Unused subjects can be deleted; subjects still referenced by attendance or duty-leave records are protected. If a subject is still scheduled, archive it or remove it from the current timetable first. Past timetable versions retain subject-name snapshots.
- The weekly timetable is day-specific and repeats weekly.
- Saving a timetable creates a new version effective from today. The effective date is automatic, not a user-facing setting. Historical dates resolve to the latest version effective on that date; dates before the first saved timetable have no classes.
- Any single date can be overridden without touching the weekly pattern: **Home → Edit** for today, or **Calendar → Edit day** for the selected date. An override stores that date's full lecture list, so extra classes, substitutes and cancelled periods are all edits to that one day. Saving an empty list makes it a leave day.
- Weekly timetable edits keep propagating to every future date. Dates with an override are left untouched and are marked as customized on Home, in Calendar and in the Timetable tab.
- Saving a day whose lectures match the weekly pattern, or using **Revert to weekly**, returns that date to the shared schedule. Editing a day, reverting it, or changing the weekly pattern warns before removing attendance, duty-leave or syllabus records that no longer match.
- Saturday and Sunday start with no lectures; add weekend classes when needed.
- Attendance is stored against date + slot ID + subject ID, so later timetable edits do not rename historical attendance.
- Duty leave is the fourth attendance status alongside Present, Absent and Off. A duty leave stays pending until resolved as Present or Absent. Resolution applies to all duty leaves on that date by default; a subject-level override is available. Each record also stores its tag and whether it was entered in the official system.
- Calendar day states: full attendance, partial, full absent and not marked.
- Attendance goal and duty tags are configurable. Unused tags can be deleted; tags referenced by duty-leave records are protected. Additions, deletions and timetable draft changes show SnackBar feedback.

## Defaults

Change the values in `lib/config/app_config.dart` to adjust the target, default subjects, lecture start/duration, break placement, weekday defaults and duty tags.

## Notes

This is a local-only MVP. SharedPreferences is used for straightforward persistence. For larger datasets or multi-device sync, migrate the repository to SQLite (Drift) and optionally add a backup service.

## Duty-leave resolution, reminders and export

- Resolve a whole date by default, or use the subject-level override inside a tag → subject → date group.
- Clear a previously selected attendance status with **Clear status**.
- CSV export supports all records, Present, Absent or duty leaves, with optional subject, duty-tag and date filters.
- Reminder times default to 12:45 PM, 5:00 PM and 9:30 PM. These are scheduled on-device notifications, not remote push messages. They are rescheduled when the app state changes and are intended to run only while unresolved duty leaves exist.

### Platform notification setup

The project uses `flutter_local_notifications`. When generating the Android/iOS platform folders (`flutter create .`), follow the plugin's current platform setup instructions, including Android notification permission and reboot receiver setup where required. The project schedules inexact reminders to avoid requiring exact-alarm access. Notification delivery remains subject to OS permission, battery restrictions and platform scheduling behavior.

For Android with `flutter_local_notifications` 19.x, the generated Android project must also enable Java 17 core-library desugaring and use compile SDK 37 or newer. Add `coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'` to the app module dependencies and enable `coreLibraryDesugaringEnabled true` in `compileOptions`. In `AndroidManifest.xml`, add `android.permission.RECEIVE_BOOT_COMPLETED` under `<manifest>`, plus these receivers inside `<application>`:

```xml
<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
    <intent-filter>
        <action android:name="android.intent.action.BOOT_COMPLETED" />
        <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
        <action android:name="android.intent.action.QUICKBOOT_POWERON" />
        <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
    </intent-filter>
</receiver>
```

Exact-alarm permission is intentionally not requested; reminder delivery uses Android's inexact scheduling mode. See the [official plugin setup](https://pub.dev/packages/flutter_local_notifications#androidmanifestxml-setup) for the current Gradle and platform requirements.
