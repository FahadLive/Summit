import 'package:material_ui/material_ui.dart';

class AppConfig {
  static const appName = 'Summit';
  static const defaultGoal = 85.0;
  static const firstLectureMinutes = 9 * 60 + 30;
  static const lectureDurationMinutes = 60;
  static const breakAfterLecture = 3;
  static const breakDurationMinutes = 60;
  static const defaultLectureCount = 6;
  static const weekdays = <int>[
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
  ];
  static const weekendDays = <int>[DateTime.saturday, DateTime.sunday];
  static const defaultSubjects = <String>[
    'Compiler Design',
    'Advanced Computing Systems',
    'Deep Learning',
    'Fundamentals of Cyber Security',
    'Systems Lab',
    'Energy Management',
  ];
  static const defaultSubjectNames = <String>[
    'Compiler Design',
    'Advanced Computing Systems',
    'Deep Learning',
    'Fundamentals of Cyber Security',
    'Systems Lab',
    'Energy Management',
  ];
  static const defaultTags = <String>['NSS', 'Association event', 'Other'];
}

class AppColors {
  AppColors._();

  static const primary = Color(0xFF315E47);
  static const primarySoft = Color(0xFFDCEBCB);
  static const onPrimary = Colors.white;
  static const background = Color(0xFFF3F8F1);
  static const surface = Colors.white;
  static const text = Color(0xFF1E2B22);
  static const muted = Color(0xFF6B7D6F);
  static const border = Color(0xFFDDE8D6);

  // Status chips: pale fill (color) with dark label (foreground)
  static const present = Color(0xFFCDEBD9);
  static const presentText = Color(0xFF1F6B4A);
  static const absent = Color(0xFFF9D3CF);
  static const absentText = Color(0xFFA23B2E);
  static const duty = Color(0xFFF7E6B8);
  static const dutyText = Color(0xFF7A5A00);
  static const off = Color(0xFFE9EEE6);

  // Optional accent for highlights such as "fully marked today"
  static const accentSage = Color(0xFFA9C98A);
}
