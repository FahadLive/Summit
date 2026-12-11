import 'package:flutter/material.dart';

class AppConfig {
  static const appName = 'Attend';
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
    'Mathematics',
    'Artificial Intelligence',
    'Microcontrollers',
    'Computer Networks',
    'Software Engineering',
    'Open Elective',
  ];
  static const defaultSubjectNames = <String>[
    'Mathematics',
    'Artificial Intelligence',
    'Microcontrollers',
    'Computer Networks',
    'Software Engineering',
    'Open Elective',
  ];
  static const defaultTags = <String>[
    'NSS',
    'College event',
    'Competition',
    'Workshop',
    'Sports',
    'Other',
  ];
}

class AppColors {
  static const background = Color(0xFFF7F6F0);
  static const surface = Colors.white;
  static const primary = Color(0xFF315C46);
  static const primarySoft = Color(0xFFDCEBDD);
  static const absent = Color(0xFFF6DFDC);
  static const absentText = Color(0xFFA34338);
  static const off = Color(0xFFE8E8E8);
  static const duty = Color(0xFFF5E9C9);
  static const dutyText = Color(0xFF92702C);
  static const text = Color(0xFF242923);
  static const muted = Color(0xFF73796F);
  static const border = Color(0xFFE7E7DF);
}
