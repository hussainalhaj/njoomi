import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'api.dart';
import '../l10n/lang.dart';

/// Reminders shown by the phone itself at fixed times (UAT NJM-026). They need no server and
/// never show children's details on the lock screen.
///  * Parent phone: a daily evening reminder to review approvals, and a weekly summary nudge.
///  * Child device: a daily afternoon reminder to do today's tasks.
/// Not available on the web app.
class Reminders {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static const _parentDaily = 1, _parentWeekly = 2, _childDaily = 3;

  static Future<bool> _init() async {
    if (kIsWeb) return false;
    if (_ready) return true;
    try {
      tzdata.initializeTimeZones();
      await _plugin.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
            requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ));
      _ready = true;
    } catch (_) {
      _ready = false;
    }
    return _ready;
  }

  static Future<void> _askPermission() async {
    try {
      await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (_) {}
  }

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails('njoomi_reminders', 'NJOOMI reminders',
        channelDescription: 'Daily and weekly reminders', importance: Importance.defaultImportance,
        visibility: NotificationVisibility.private),
    iOS: DarwinNotificationDetails(),
  );

  /// Next time the phone's clock shows [hour]:[minute] (optionally on [weekday], 1 = Monday).
  static tz.TZDateTime _next(int hour, int minute, {int? weekday}) {
    final now = DateTime.now();
    var t = DateTime(now.year, now.month, now.day, hour, minute);
    while (!t.isAfter(now) || (weekday != null && t.weekday != weekday)) {
      t = t.add(const Duration(days: 1));
    }
    return tz.TZDateTime.from(t, tz.UTC);
  }

  static Future<void> _schedule(int id, String title, String body, tz.TZDateTime at, DateTimeComponents repeat) =>
      _plugin.zonedSchedule(id, title, body, at, _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: repeat);

  /// Parent phone: follows the family's "daily reminders" and "weekly summary" settings.
  static Future<void> syncParent() async {
    if (!await _init()) return;
    try {
      final rows = await Api.instance.select('family_settings', columns: 'reminders_enabled,weekly_summary');
      final s = rows.isEmpty ? const <String, dynamic>{} : rows.first;
      final daily = s['reminders_enabled'] != false;
      final weekly = s['weekly_summary'] != false;
      await _plugin.cancel(_parentDaily);
      await _plugin.cancel(_parentWeekly);
      if (daily || weekly) await _askPermission();
      if (daily) {
        await _schedule(_parentDaily, tr('نجومي', 'NJOOMI'),
            tr('راجع إنجازات أطفالك وطلبات المكافآت اليوم ⭐', "Review your children's achievements and reward requests ⭐"),
            _next(20, 0), DateTimeComponents.time);
      }
      if (weekly) {
        await _schedule(_parentWeekly, tr('ملخص الأسبوع', 'Weekly summary'),
            tr('افتح التقارير لترى تقدّم أطفالك هذا الأسبوع', "Open Reports to see your children's progress this week"),
            _next(19, 0, weekday: DateTime.friday), DateTimeComponents.dayOfWeekAndTime);
      }
    } catch (_) {/* reminders are best effort */}
  }

  /// Child device: one friendly reminder each afternoon.
  static Future<void> syncChild() async {
    if (!await _init()) return;
    try {
      await _askPermission();
      await _plugin.cancel(_childDaily);
      await _schedule(_childDaily, tr('نجومي', 'NJOOMI'),
          tr('مهامك تنتظرك! كل إنجاز يستاهل نجمة ⭐', 'Your tasks are waiting! Every achievement deserves a star ⭐'),
          _next(16, 0), DateTimeComponents.time);
    } catch (_) {}
  }

  static const _updateDetails = NotificationDetails(
    android: AndroidNotificationDetails('njoomi_updates', 'NJOOMI updates',
        channelDescription: 'New stars, approvals and reward requests', importance: Importance.high,
        priority: Priority.high, visibility: NotificationVisibility.private),
    iOS: DarwinNotificationDetails(),
  );
  static int _nextId = 100;

  /// Shows a family update (new submission, approval, reward request…) right away on this phone.
  static Future<void> showNow(String title, String body) async {
    if (!await _init()) return;
    try {
      _nextId = _nextId >= 999 ? 100 : _nextId + 1;
      await _plugin.show(_nextId, title, body, _updateDetails);
    } catch (_) {}
  }

  static Future<void> cancelAll() async {
    if (!await _init()) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}
