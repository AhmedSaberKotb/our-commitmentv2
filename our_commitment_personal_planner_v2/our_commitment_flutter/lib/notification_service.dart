import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'database.dart';
import 'models.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> initialize() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    // The planner's default timezone is Egypt. This is also configurable in a later settings screen.
    tz.setLocalLocation(tz.getLocation('Africa/Cairo'));
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(settings: settings);
    _ready = true;
  }

  Future<bool?> requestPermission() async {
    await initialize();
    return _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  Future<bool?> requestExactAlarmPermission() async {
    await initialize();
    return _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestExactAlarmsPermission();
  }

  Future<void> showTestNotification() async {
    await initialize();
    await _plugin.show(
      id: 900001,
      title: 'Our Commitment',
      body: 'التنبيهات المحلية تعمل على جهازك.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'planner_reminders',
          'تذكيرات المهام',
          channelDescription: 'تنبيهات المواعيد والمهام والأهداف',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }

  Future<void> rebuildSchedule({
    required List<PlannerTask> tasks,
    required PlannerDatabase database,
    int freeReminderIntervalMinutes = 15,
    int freeReminderMaxPerGap = 4,
    bool useExactAlarms = false,
  }) async {
    await initialize();
    await _plugin.cancelAll();
    final now = DateTime.now();
    for (var offset = 0; offset < 8; offset++) {
      final day = DateTime(now.year, now.month, now.day).add(Duration(days: offset));
      final dueTasks = tasks.where((t) => t.isActive && isTaskDue(t, day)).toList();
      final logs = await database.getLogsForDay(dateKey(day));
      await _scheduleDay(
        day: day,
        tasks: dueTasks,
        logs: logs,
        freeInterval: freeReminderIntervalMinutes,
        freeMax: freeReminderMaxPerGap,
        useExactAlarms: useExactAlarms,
      );
    }
  }

  Future<void> _scheduleDay({
    required DateTime day,
    required List<PlannerTask> tasks,
    required Map<int, DailyLog> logs,
    required int freeInterval,
    required int freeMax,
    required bool useExactAlarms,
  }) async {
    final blocks = tasks.where((t) => t.scheduleType == 'block' && t.startTime != null && t.endTime != null).toList()
      ..sort((a, b) => _minutes(a.startTime!).compareTo(_minutes(b.startTime!)));

    for (final task in tasks) {
      final id = task.id;
      if (id == null || logs[id]?.isDone == true) continue;
      final start = task.startTime == null ? null : _atTime(day, task.startTime!);
      final end = task.scheduleType == 'block' && task.endTime != null ? _atTime(day, task.endTime!) : null;
      if (start != null && task.remindStart && logs[id]?.isStarted != true && start.isAfter(DateTime.now())) {
        await _schedule(
          id: _id('task_${id}_${dateKey(day)}_start'),
          at: start,
          title: 'حان وقت المهمة',
          body: 'ابدأ الآن: ${task.title}',
          payload: 'task:$id',
          useExactAlarms: useExactAlarms,
        );
      }
      if (start != null && task.remindStart && task.repeatIntervalMinutes > 0 && task.repeatCount > 0 && logs[id]?.isStarted != true) {
        for (var i = 1; i <= task.repeatCount; i++) {
          final reminderAt = start.add(Duration(minutes: task.repeatIntervalMinutes * i));
          if (end != null && !reminderAt.isBefore(end)) break;
          if (reminderAt.isAfter(DateTime.now())) {
            await _schedule(
              id: _id('task_${id}_${dateKey(day)}_repeat_$i'),
              at: reminderAt,
              title: 'لسه ما بدأتش المهمة؟',
              body: 'ابدأ ${task.title} أو أعد جدولة وقتها.',
              payload: 'task:$id',
              useExactAlarms: useExactAlarms,
            );
          }
        }
      }
      if (end != null && task.remindEnd && end.isAfter(DateTime.now())) {
        await _schedule(
          id: _id('task_${id}_${dateKey(day)}_end'),
          at: end,
          title: 'انتهى الوقت المحدد',
          body: 'راجع إنجاز المهمة: ${task.title}',
          payload: 'task:$id',
          useExactAlarms: useExactAlarms,
        );
      }
    }

    // After a fixed block ends, nudge about the next best flexible task during the open gap.
    final flexible = tasks.where((t) =>
      t.scheduleType == 'flexible' &&
      logs[t.id]?.isDone != true &&
      logs[t.id]?.isStarted != true
    ).toList()
      ..sort(_comparePriority);
    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final end = _atTime(day, block.endTime!);
      final now = DateTime.now();
      final nextStart = i + 1 < blocks.length ? _atTime(day, blocks[i + 1].startTime!) : DateTime(day.year, day.month, day.day, 22, 30);
      // If the app is opened after a block ended, continue nudges from now rather than losing the gap.
      final reminderBase = end.isAfter(now) ? end : now;
      if (!reminderBase.isBefore(nextStart)) continue;
      final suggestion = flexible.isEmpty ? 'افتح التطبيق لمراجعة مهامك المرنة.' : 'المهمة المقترحة: ${flexible.first.title}';
      for (var count = 1; count <= freeMax; count++) {
        final at = reminderBase.add(Duration(minutes: freeInterval * count));
        if (!at.isBefore(nextStart) || !at.isAfter(now)) break;
        await _schedule(
          id: _id('free_${dateKey(day)}_${block.id}_$count'),
          at: at,
          title: 'عندك وقت متاح',
          body: suggestion,
          payload: 'today',
          useExactAlarms: useExactAlarms,
        );
      }
    }
  }

  Future<void> _schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required String payload,
    required bool useExactAlarms,
  }) async {
    final details = const NotificationDetails(
      android: AndroidNotificationDetails(
        'planner_reminders',
        'تذكيرات المهام',
        channelDescription: 'تنبيهات المواعيد والمهام والأهداف',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    Future<void> schedule(AndroidScheduleMode mode) => _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: tz.TZDateTime.from(at, tz.local),
          notificationDetails: details,
          androidScheduleMode: mode,
          payload: payload,
        );
    if (useExactAlarms) {
      try {
        await schedule(AndroidScheduleMode.exactAllowWhileIdle);
        return;
      } catch (_) {
        // Fall back safely when exact-alarm access has been revoked by Android.
      }
    }
    await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
  }

  int _minutes(String value) {
    final parts = value.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  DateTime _atTime(DateTime day, String value) {
    final parts = value.split(':');
    return DateTime(day.year, day.month, day.day, int.parse(parts[0]), int.parse(parts[1]));
  }

  int _id(String value) {
    var hash = 17;
    for (final unit in value.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return hash;
  }

  int _comparePriority(PlannerTask a, PlannerTask b) {
    int score(PlannerTask t) => (t.important ? 2 : 0) + (t.urgent ? 1 : 0);
    return score(b).compareTo(score(a));
  }
}
