import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter/foundation.dart';

import '../state/app_controller.dart';

class NotificationService {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _ready = false;
  Future<void>? _initializing;

  static const _reminderTimes = ['12:45', '17:00', '21:30'];
  static const _baseId = 7400;
  static const _windowDays = 7;

  Future<void> initialize() async {
    if (_ready) return;

    if (_initializing != null) {
      await _initializing!;
      return;
    }

    _initializing = _initializeOnce();

    try {
      await _initializing!;
    } finally {
      _initializing = null;
    }
  }

  Future<void> _initializeOnce() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));

    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );

    await _plugin.initialize(settings: settings);
    _ready = true;
  }

  Future<bool> requestPermission() async {
    await initialize();

    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    final androidGranted = await android?.requestNotificationsPermission();

    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();

    final iosGranted = await ios?.requestPermissions(
      alert: true,
      badge: true,
      sound: true,
    );

    return androidGranted ?? iosGranted ?? true;
  }

  Future<void> sync(AppController app) async {
    await initialize();

    final slotCount = _reminderTimes.length * _windowDays;

    for (var i = 0; i < slotCount; i++) {
      await _plugin.cancel(id: _baseId + i);
    }

    final now = tz.TZDateTime.now(tz.local);

    for (var offset = 0; offset < _windowDays; offset++) {
      final day = DateTime(now.year, now.month, now.day + offset);
      final unmarked = app.unmarkedSlotsFor(day);

      if (unmarked.isEmpty) continue;

      final subjects = unmarked
          .map((s) => app.subjectNameAt(day, s.subjectId))
          .toSet()
          .toList();

      final body =
          '${unmarked.length} class${unmarked.length == 1 ? '' : 'es'} not marked: '
          '${subjects.join(', ')}';

      for (var i = 0; i < _reminderTimes.length; i++) {
        if (app.reminderEnabled[_reminderTimes[i]] != true) continue;

        final parts = _reminderTimes[i].split(':');

        final when = tz.TZDateTime(
          tz.local,
          day.year,
          day.month,
          day.day,
          int.parse(parts[0]),
          int.parse(parts[1]),
        );

        if (!when.isAfter(now)) continue;

        if (!kIsWeb) {
          await _plugin.zonedSchedule(
            id: _baseId + offset * _reminderTimes.length + i,
            title: 'Mark attendance',
            body: body,
            scheduledDate: when,
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails(
                'attendance_reminders',
                'Attendance reminders',
                channelDescription:
                    'Reminders for classes whose attendance is not marked',
                importance: Importance.defaultImportance,
                priority: Priority.defaultPriority,
              ),
              iOS: DarwinNotificationDetails(),
            ),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          );
        }
      }
    }
  }
}
