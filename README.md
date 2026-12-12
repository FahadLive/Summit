# Summit — Attendance Tracker

\<p align="center"> \<img src="docs/banner.jpg" width="auto" height="400"> \</p>

<p align="center">
  <img src="docs/screenshot-1.jpg" width="30%" alt="Summit screenshot 1">
  <img src="docs/screenshot-2.jpg" width="30%" alt="Summit screenshot 2">
  <img src="docs/screenshot-3.jpg" width="30%" alt="Summit screenshot 3">
</p>

**A simple, offline-first attendance tracker for students.**

Keep track of lectures, attendance, timetable changes and duty leaves — all in one place. Whether you're attending every class or occasionally taking a break, Summit helps you stay on top of your attendance.

## Features

- **Attendance Tracking** — Mark lectures as Present, Absent, Off or Duty Leave.
- **Timetable Management** — Set up a weekly timetable and customize individual days.
- **Substitutions & Extra Classes** — Edit a particular day's schedule without changing your regular timetable.
- **Calendar View** — Get a clear overview of your attendance history and daily status.
- **Duty Leave Management** — Track duty leaves, organize them with tags and resolve pending records.
- **Attendance Goals** — Set and monitor your attendance targets.
- **Reminders** — Get local notifications for pending attendance and duty-leave records.
- **CSV Export** — Export attendance records with useful filters.
- **Offline First** — Your data stays stored locally on your device.

## Getting Started

### Requirements

- Flutter stable (3.50.3)
- Dart 3.14.3

### Run locally

```bash
git clone <repository-url>
cd <repository-directory>

flutter pub get
flutter run
```

## Project Structure

```text
lib/
  config/       # App configuration and defaults
  models/       # Data models
  data/         # Local persistence
  state/        # App state and business logic
  services/     # Notifications
  widgets/      # Shared UI components
  screens/      # App screens
  main.dart
```

## Configuration

Default subjects, attendance targets, timetable settings, lecture timings and duty-leave tags can be customized in:

`lib/config/app_config.dart`

## Data & Privacy

Summit is currently a local-only application. Your attendance and timetable data are stored on your device.

There is no account or cloud synchronization required.

**Note:** Uninstalling the application or clearing its app data may remove locally stored information. Keep an external backup of important records.

## Built With

- [Flutter](https://flutter.dev/)
- [Dart](https://dart.dev/)
- [Material Design 3](https://m3.material.io/)

---

_Summit — Keep track. Stay on course._
