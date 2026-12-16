import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'memo_store.dart';

/// 排程在裝置上的截止提醒；即使 App 關閉，iOS 仍會由系統送出通知。
class DeadlineNotificationService {
  DeadlineNotificationService._();

  static final DeadlineNotificationService instance =
      DeadlineNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  Future<void> _syncQueue = Future<void>.value();

  Future<void> initialize() async {
    if (_initialized || !isSupported) return;

    try {
      tz_data.initializeTimeZones();
      try {
        final zone = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(zone.identifier));
      } catch (_) {
        // 裝置時區讀取失敗時，以台灣時區作為安全預設。
        tz.setLocalLocation(tz.getLocation('Asia/Taipei'));
      }

      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        windows: WindowsInitializationSettings(
          appName: '記吧！',
          appUserModelId: 'Jiba.DeadlineReminder',
          guid: '8b3428d4-f288-4e78-a36b-8f82f5243561',
          groupName: 'JibaReminders',
        ),
      );
      await _plugin.initialize(settings: settings);
      _initialized = true;
    } catch (error) {
      // 通知初始化失敗時不應阻止記事 App 開啟。
      print('截止通知初始化失敗：$error');
    }
  }

  bool get isSupported =>
      Platform.isIOS || Platform.isAndroid || Platform.isWindows;

  Future<bool> requestPermission() async {
    await initialize();
    if (!_initialized) return false;

    if (Platform.isIOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    if (Platform.isAndroid) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    return true;
  }

  Future<void> cancelAll() => syncTasks(const <Memo>[]);

  Future<void> syncTasks(Iterable<Memo> tasks) {
    final snapshot = List<Memo>.unmodifiable(tasks);
    final operation = _syncQueue.then((_) => _replaceTasks(snapshot));
    _syncQueue = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> _replaceTasks(List<Memo> tasks) async {
    await initialize();
    if (!_initialized) return;

    await _plugin.cancelAll();
    final now = DateTime.now();
    final reminders = <_ScheduledReminder>[];

    for (final task in tasks) {
      if (task.id == null || task.isCompleted != 0 || task.dueDate.isEmpty) {
        continue;
      }
      final parsedDue = DateTime.tryParse(task.dueDate);
      if (parsedDue == null) continue;
      final due = task.dueDate.length <= 10
          ? DateTime(parsedDue.year, parsedDue.month, parsedDue.day, 9)
          : parsedDue.toLocal();
      if (!due.isAfter(now)) continue;

      final candidates = <(DateTime, int, String)>[
        (due.subtract(const Duration(days: 1)), 1, '明天到期，先安排好時間。'),
        (due.subtract(const Duration(hours: 1)), 2, '距離期限只剩一小時，進度如何？'),
        (due, 3, '期限到了。先告訴我目前進度。'),
      ];
      for (final (scheduledAt, reminderKind, body) in candidates) {
        if (scheduledAt.isAfter(now)) {
          reminders.add(
            _ScheduledReminder(
              id: task.id! * 10 + reminderKind,
              title: '顧北辰提醒｜${task.title}',
              body: body,
              scheduledAt: scheduledAt,
            ),
          );
        }
      }
    }

    // iOS 對待送出的本機通知有數量上限；保留最近的 60 則提醒。
    reminders.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    for (final reminder in reminders.take(60)) {
      await _plugin.zonedSchedule(
        id: reminder.id,
        title: reminder.title,
        body: reminder.body,
        scheduledDate: tz.TZDateTime.from(reminder.scheduledAt, tz.local),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'deadline_reminders',
            '任務截止提醒',
            channelDescription: '作業與任務的截止時間提醒',
            importance: Importance.max,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
          windows: WindowsNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'memo:${reminder.id ~/ 10}',
      );
    }
  }
}

class _ScheduledReminder {
  const _ScheduledReminder({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledAt,
  });

  final int id;
  final String title;
  final String body;
  final DateTime scheduledAt;
}
