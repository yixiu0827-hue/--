import 'dart:io';
import 'dart:convert';
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'memo_store.dart';
import 'boss_persona.dart';

const completeNotificationAction = 'complete';
const snoozeNotificationAction = 'snooze';
const focusNotificationAction = 'focus';
const deadlineCategory = 'deadline_actions';

int? notificationMemoId(String? payload) {
  if (payload == null || !payload.startsWith('memo:')) return null;
  return int.tryParse(payload.substring(5));
}

// iOS / Android 可在獨立的 Flutter engine 執行此入口。
@pragma('vm:entry-point')
void notificationActionBackground(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await DeadlineNotificationService.instance.handleBackgroundAction(response);
  } catch (error) {
    print('通知快捷動作失敗：$error');
  }
}

class NotificationNavigation {
  final int memoId;
  final bool focus;
  const NotificationNavigation(this.memoId, {this.focus = false});
}

/// 排程在裝置上的截止提醒；即使 App 關閉，iOS 仍會由系統送出通知。
class DeadlineNotificationService {
  DeadlineNotificationService._();

  static final DeadlineNotificationService instance =
      DeadlineNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  Future<void> _syncQueue = Future<void>.value();
  final _navigationEvents = StreamController<void>.broadcast();
  NotificationNavigation? _pendingNavigation;

  Stream<void> get navigationEvents => _navigationEvents.stream;
  bool get hasPendingNavigation => _pendingNavigation != null;
  NotificationNavigation? takeNavigation() {
    final navigation = _pendingNavigation;
    _pendingNavigation = null;
    return navigation;
  }

  void _queueNavigation(NotificationResponse response) {
    final id = notificationMemoId(response.payload);
    if (id == null) return;
    _pendingNavigation = NotificationNavigation(
      id,
      focus: response.actionId == focusNotificationAction,
    );
    _navigationEvents.add(null);
  }

  void _onResponse(NotificationResponse response) {
    if (response.actionId == completeNotificationAction ||
        response.actionId == snoozeNotificationAction) {
      unawaited(
        handleBackgroundAction(response)
            .then((_) {
              _navigationEvents.add(null);
            })
            .catchError((Object error) => print('通知動作失敗：$error')),
      );
    } else {
      _queueNavigation(response);
    }
  }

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

      final settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: [
            DarwinNotificationCategory(
              deadlineCategory,
              actions: [
                DarwinNotificationAction.plain(
                  completeNotificationAction,
                  '標記完成',
                ),
                DarwinNotificationAction.plain(
                  snoozeNotificationAction,
                  '延後 1 小時',
                ),
                DarwinNotificationAction.plain(
                  focusNotificationAction,
                  '開始專注 25 分鐘',
                  options: {DarwinNotificationActionOption.foreground},
                ),
              ],
            ),
          ],
        ),
        windows: WindowsInitializationSettings(
          appName: '記吧！',
          appUserModelId: 'Jiba.DeadlineReminder',
          guid: '8b3428d4-f288-4e78-a36b-8f82f5243561',
          groupName: 'JibaReminders',
        ),
      );
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _onResponse,
        onDidReceiveBackgroundNotificationResponse:
            notificationActionBackground,
      );
      _initialized = true;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true &&
          launch?.notificationResponse != null) {
        _onResponse(launch!.notificationResponse!);
      }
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

  static final _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'deadline_reminders',
      '任務截止提醒',
      channelDescription: '作業與任務的截止時間提醒',
      importance: Importance.max,
      priority: Priority.high,
      actions: [
        AndroidNotificationAction(
          completeNotificationAction,
          '標記完成',
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          snoozeNotificationAction,
          '延後 1 小時',
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          focusNotificationAction,
          '開始專注 25 分鐘',
          showsUserInterface: true,
          cancelNotification: true,
        ),
      ],
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      categoryIdentifier: deadlineCategory,
    ),
    windows: WindowsNotificationDetails(),
  );

  Future<void> _schedule(_ScheduledReminder reminder) => _plugin.zonedSchedule(
    id: reminder.id,
    title: reminder.title,
    body: reminder.body,
    scheduledDate: tz.TZDateTime.from(reminder.scheduledAt, tz.local),
    notificationDetails: _details,
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    payload: 'memo:${reminder.memoId}',
  );

  Future<void> handleBackgroundAction(NotificationResponse response) async {
    final id = notificationMemoId(response.payload);
    if (id == null) return;
    final memo = await MemoStore.instance.fetchMemo(id);
    if (memo == null || memo.memoType != 'task' || memo.isCompleted != 0)
      return;
    await initialize();
    if (response.actionId == completeNotificationAction) {
      await MemoStore.instance.completeMemoAndAward(
        id,
        memo.dueDate,
        fromNotification: true,
      );
      await _cancelTaskNotifications(memo);
    } else if (response.actionId == snoozeNotificationAction) {
      final until = DateTime.now().add(const Duration(hours: 1));
      await MemoStore.instance.setNotificationSnooze(id, until);
      await _cancelTaskNotifications(memo);
      final progress = await MemoStore.instance.fetchPersonaProgress();
      if (_initialized) {
        await _schedule(
          _snoozedReminder(memo, until, personaById(progress.selected)),
        );
      }
    }
  }

  Future<void> _cancelTaskNotifications(Memo memo) async {
    if (!_initialized || memo.id == null) return;
    final pending = await _plugin.pendingNotificationRequests();
    for (final request in pending) {
      if (request.payload == 'memo:${memo.id}') {
        await _plugin.cancel(id: request.id);
      }
    }
  }

  Future<void> cancelTask(Memo memo) {
    final operation = _syncQueue.then((_) async {
      await initialize();
      await _cancelTaskNotifications(memo);
    });
    _syncQueue = operation.catchError((Object _) {});
    return operation;
  }

  _ScheduledReminder _snoozedReminder(
    Memo memo,
    DateTime time,
    BossPersona persona,
  ) => _ScheduledReminder(
    id: memo.id! * 100 + 99,
    title: '${persona.name}提醒｜${memo.title}',
    body: _snoozeMessage(persona),
    scheduledAt: time,
    memoId: memo.id!,
  );

  Future<void> syncTasks(
    Iterable<Memo> tasks, {
    BossPersona persona = guPersona,
  }) {
    final snapshot = List<Memo>.unmodifiable(tasks);
    final operation = _syncQueue.then((_) => _replaceTasks(snapshot, persona));
    _syncQueue = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> _replaceTasks(List<Memo> tasks, BossPersona persona) async {
    await initialize();
    if (!_initialized) return;

    await _plugin.cancelAll();
    final now = DateTime.now();
    final reminders = <_ScheduledReminder>[];

    for (final task in tasks) {
      if (task.id == null ||
          task.isCompleted != 0 ||
          task.reminderEnabled == 0) {
        continue;
      }
      final snooze = DateTime.tryParse(task.reminderTime ?? '');
      if (snooze != null && snooze.isAfter(now)) {
        reminders.add(_snoozedReminder(task, snooze, persona));
        continue;
      }
      if (task.dueDate.isEmpty) continue;
      final parsedDue = DateTime.tryParse(task.dueDate);
      if (parsedDue == null) continue;
      final due = task.dueDate.length <= 10
          ? DateTime(parsedDue.year, parsedDue.month, parsedDue.day, 9)
          : parsedDue.toLocal();
      if (!due.isAfter(now)) continue;

      final offsets = <int>{
        ...(() {
          try {
            return (jsonDecode(task.notificationOffsets) as List)
                .whereType<num>()
                .map((value) => value.toInt());
          } catch (_) {
            return <int>[1440, 60];
          }
        })(),
      };
      final orderedOffsets = (offsets.toList()..sort()).take(99).toList();
      for (var index = 0; index < orderedOffsets.length; index++) {
        final offset = orderedOffsets[index];
        final scheduledAt = due.subtract(Duration(minutes: offset));
        if (scheduledAt.isAfter(now)) {
          final label = _notificationMessage(offset, persona);
          reminders.add(
            _ScheduledReminder(
              id: task.id! * 100 + index,
              title: '${persona.name}提醒｜${task.title}',
              body: label,
              scheduledAt: scheduledAt,
              memoId: task.id!,
            ),
          );
        }
      }
    }

    // iOS 對待送出的本機通知有數量上限；保留最近的 60 則提醒。
    reminders.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    for (final reminder in reminders.take(60)) {
      await _schedule(reminder);
    }
  }

  String _timeLabel(int offset) {
    if (offset % 10080 == 0) return '${offset ~/ 10080} 週';
    if (offset % 1440 == 0) return '${offset ~/ 1440} 天';
    if (offset % 60 == 0) return '${offset ~/ 60} 小時';
    return '$offset 分鐘';
  }

  String _notificationMessage(int offset, BossPersona persona) {
    if (persona.id == 'bai') {
      return offset == 0
          ? '時間到了。需要的話，我陪你做最後確認。'
          : '距離期限還有 ${_timeLabel(offset)}，慢慢來，記得留點時間收尾。';
    }
    if (persona.id == 'pearl') {
      return offset == 0
          ? '期限到了，我們一起確認最後的進度吧。'
          : '距離期限還有 ${_timeLabel(offset)}，我們一起把進度安排好。';
    }
    if (persona.id == 'sailor') {
      return offset == 0
          ? '時間到！一起確認任務成果吧。'
          : '還有 ${_timeLabel(offset)}，準備好下一步了嗎？';
    }
    return offset == 0
        ? '期限到了。先告訴我目前進度。'
        : '距離期限剩 ${_timeLabel(offset)}，先確認進度。';
  }

  String _snoozeMessage(BossPersona persona) {
    if (persona.id == 'bai') return '休息了一會兒，準備好再接著做吧。';
    if (persona.id == 'pearl') return '延後的時間到了，我們一起接著完成吧。';
    if (persona.id == 'sailor') return '一小時到了，任務繼續！';
    return '延後一小時了。現在接著處理這件事。';
  }
}

class _ScheduledReminder {
  const _ScheduledReminder({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledAt,
    required this.memoId,
  });

  final int id;
  final String title;
  final String body;
  final DateTime scheduledAt;
  final int memoId;
}
