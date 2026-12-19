import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';

import '../data/local_store.dart';
import '../models/app_models.dart';
import '../state/app_controller.dart';
import '../widgets/common.dart';

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

const _androidProvider = 'SummitWidgetProvider';
const _iosProvider = 'SummitWidget';

class HomeWidgetService {
  /// Writes today's classes to the widget's storage and asks Android to redraw.
  static Future<void> sync(AppController app, {DateTime? now}) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final today = dateOnly(now ?? DateTime.now());
    final rows = [
      for (final slot in app.slotsFor(today)) _rowFor(app, today, slot),
    ];
    await HomeWidget.saveWidgetData<String>('today_json', jsonEncode(rows));
    await HomeWidget.saveWidgetData<String>('today_date', dateKey(today));
    await HomeWidget.saveWidgetData<String>(
      'today_label',
      '${weekdayName(today.weekday)}, ${shortDate(today)}',
    );
    await HomeWidget.updateWidget(
      androidName: _androidProvider,
      iOSName: _iosProvider,
    );
  }

  static Map<String, dynamic> _rowFor(
    AppController app,
    DateTime day,
    LectureSlot slot,
  ) {
    final entry = app.entryFor(day, slot.id);
    final resolved = entry == null ? null : app.effectiveStatus(entry);
    final statusText = entry == null
        ? ''
        : entry.status == AttendanceStatus.dutyLeave
        ? 'Duty · ${resolved?.label ?? 'Pending'}'
        : entry.status.label;
    return {
      'slotId': slot.id,
      'date': dateKey(day),
      'title': app.subjectNameAt(day, slot.subjectId),
      'timeText':
          '${timeLabel(slot.startMinute)} – ${timeLabel(slot.endMinute)}',
      'start': slot.startMinute,
      'end': slot.endMinute,
      'marked': entry != null,
      'status': entry?.status.name ?? '',
      'statusText': statusText,
    };
  }
}

/// Runs when a widget button is tapped, even if the app is closed.
/// Must be a top-level function.
@pragma('vm:entry-point')
Future<void> summitWidgetCallback(Uri? uri) async {
  if (uri == null || uri.host != 'mark') return;
  final q = uri.queryParameters;
  final slotId = q['slot'];
  final dateText = q['date'];
  final statusName = q['status'];
  if (slotId == null || dateText == null || statusName == null) return;

  WidgetsFlutterBinding.ensureInitialized();
  final app = AppController(LocalStore());
  await app.initialize();
  // Never modify data that could not be loaded (corrupt or from a newer
  // version); the app's recovery screen handles that when opened normally.
  if (app.loadFailure != null) return;

  final date = DateTime.parse(dateText);
  LectureSlot? slot;
  for (final s in app.slotsFor(date)) {
    if (s.id == slotId) {
      slot = s;
      break;
    }
  }
  final matches = AttendanceStatus.values
      .where((e) => e.name == statusName)
      .toList();
  if (slot == null || matches.isEmpty) return;

  await app.markAttendance(date, slot, matches.first);
  await HomeWidgetService.sync(app);
}
