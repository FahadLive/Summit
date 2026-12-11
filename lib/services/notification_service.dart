import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../state/app_controller.dart';

class NotificationService {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;
  Future<void>? _initializing;

  Future<void> initialize() async {
    if (_ready) return;
    if (_initializing != null) {
      await _initializing!;
      return;
    }
    _initializing = _initializeOnce();
    await _initializing!;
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
    await _plugin.initialize(settings);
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
    for (var i = 0; i < 3; i++) {
      await _plugin.cancel(7400 + i);
    }
    if (!app.hasUnsettledDutyLeaves) return;
    final times = ['12:45', '17:00', '21:30'];
    for (var i = 0; i < times.length; i++) {
      if (app.reminderEnabled[times[i]] != true) continue;
      final parts = times[i].split(':');
      var next = tz.TZDateTime(
        tz.local,
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day,
        int.parse(parts[0]),
        int.parse(parts[1]),
      );
      if (!next.isAfter(tz.TZDateTime.now(tz.local)))
        next = next.add(const Duration(days: 1));
      await _plugin.zonedSchedule(
        7400 + i,
        'Duty leaves to resolve',
        '${app.dutyLeaves.where((d) => app.dutyResolution(d.date, d.subjectId) == null).length} duty leave(s) still need a Present/Absent decision.',
        next,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'duty_leave_reminders',
            'Duty leave reminders',
            channelDescription: 'Reminders for unresolved duty leaves',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    }
  }
}
