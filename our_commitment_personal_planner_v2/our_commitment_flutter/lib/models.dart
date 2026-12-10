import 'dart:convert';

class Category {
  const Category({required this.id, required this.name, required this.color, this.active = true});
  final int? id;
  final String name;
  final String color;
  final bool active;

  factory Category.fromMap(Map<String, Object?> map) => Category(
        id: map['id'] as int?,
        name: map['name'] as String,
        color: map['color'] as String? ?? '#23845B',
        active: (map['is_active'] as int? ?? 1) == 1,
      );

  Map<String, Object?> toMap() => {'id': id, 'name': name, 'color': color, 'is_active': active ? 1 : 0};
}

class Subtask {
  const Subtask({required this.id, required this.title, this.sortOrder = 0});
  final int? id;
  final String title;
  final int sortOrder;

  factory Subtask.fromMap(Map<String, Object?> map) => Subtask(
        id: map['id'] as int?,
        title: map['title'] as String,
        sortOrder: map['sort_order'] as int? ?? 0,
      );
}

class PlannerTask {
  const PlannerTask({
    this.id,
    required this.title,
    this.description = '',
    this.categoryId,
    this.goalId,
    this.important = true,
    this.urgent = false,
    this.scheduleType = 'flexible',
    this.recurrence = 'daily',
    this.weekdays = const [],
    required this.startDate,
    this.endDate,
    this.startTime,
    this.endTime,
    this.deadline,
    this.estimatedMinutes = 30,
    this.remindStart = false,
    this.remindEnd = false,
    this.repeatIntervalMinutes = 0,
    this.repeatCount = 0,
    this.isActive = true,
    this.subtasks = const [],
  });

  final int? id;
  final String title;
  final String description;
  final int? categoryId;
  final int? goalId;
  final bool important;
  final bool urgent;
  final String scheduleType; // flexible | block
  final String recurrence; // daily | alternate | weekly | selected_days | once | monthly
  final List<int> weekdays; // DateTime weekday: Mon=1 ... Sun=7
  final String startDate;
  final String? endDate;
  final String? startTime;
  final String? endTime;
  final String? deadline;
  final int estimatedMinutes;
  final bool remindStart;
  final bool remindEnd;
  final int repeatIntervalMinutes;
  final int repeatCount;
  final bool isActive;
  final List<Subtask> subtasks;

  factory PlannerTask.fromMap(Map<String, Object?> map, {List<Subtask> subtasks = const []}) {
    List<int> days = [];
    try {
      days = (jsonDecode(map['weekdays_json'] as String? ?? '[]') as List).map((e) => e as int).toList();
    } catch (_) {}
    return PlannerTask(
      id: map['id'] as int?,
      title: map['title'] as String,
      description: map['description'] as String? ?? '',
      categoryId: map['category_id'] as int?,
      goalId: map['goal_id'] as int?,
      important: (map['important'] as int? ?? 1) == 1,
      urgent: (map['urgent'] as int? ?? 0) == 1,
      scheduleType: map['schedule_type'] as String? ?? 'flexible',
      recurrence: map['recurrence'] as String? ?? 'daily',
      weekdays: days,
      startDate: map['start_date'] as String,
      endDate: map['end_date'] as String?,
      startTime: map['start_time'] as String?,
      endTime: map['end_time'] as String?,
      deadline: map['deadline'] as String?,
      estimatedMinutes: map['estimated_minutes'] as int? ?? 30,
      remindStart: (map['remind_start'] as int? ?? 0) == 1,
      remindEnd: (map['remind_end'] as int? ?? 0) == 1,
      repeatIntervalMinutes: map['repeat_interval_minutes'] as int? ?? 0,
      repeatCount: map['repeat_count'] as int? ?? 0,
      isActive: (map['is_active'] as int? ?? 1) == 1,
      subtasks: subtasks,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'description': description,
        'category_id': categoryId,
        'goal_id': goalId,
        'important': important ? 1 : 0,
        'urgent': urgent ? 1 : 0,
        'schedule_type': scheduleType,
        'recurrence': recurrence,
        'weekdays_json': jsonEncode(weekdays),
        'start_date': startDate,
        'end_date': endDate,
        'start_time': startTime,
        'end_time': endTime,
        'deadline': deadline,
        'estimated_minutes': estimatedMinutes,
        'remind_start': remindStart ? 1 : 0,
        'remind_end': remindEnd ? 1 : 0,
        'repeat_interval_minutes': repeatIntervalMinutes,
        'repeat_count': repeatCount,
        'is_active': isActive ? 1 : 0,
      };
}

class Goal {
  const Goal({
    this.id,
    required this.title,
    this.description = '',
    required this.startDate,
    required this.endDate,
    required this.targetValue,
    this.currentValue = 0,
    this.unit = 'مرة',
    this.isActive = true,
  });

  final int? id;
  final String title;
  final String description;
  final String startDate;
  final String endDate;
  final double targetValue;
  final double currentValue;
  final String unit;
  final bool isActive;

  double get progress => targetValue <= 0 ? 0 : (currentValue / targetValue).clamp(0, 1).toDouble();

  factory Goal.fromMap(Map<String, Object?> map) => Goal(
        id: map['id'] as int?,
        title: map['title'] as String,
        description: map['description'] as String? ?? '',
        startDate: map['start_date'] as String,
        endDate: map['end_date'] as String,
        targetValue: (map['target_value'] as num).toDouble(),
        currentValue: (map['current_value'] as num? ?? 0).toDouble(),
        unit: map['unit'] as String? ?? 'مرة',
        isActive: (map['is_active'] as int? ?? 1) == 1,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'description': description,
        'start_date': startDate,
        'end_date': endDate,
        'target_value': targetValue,
        'current_value': currentValue,
        'unit': unit,
        'is_active': isActive ? 1 : 0,
      };
}

class DailyLog {
  const DailyLog({required this.taskId, required this.dayKey, this.isStarted = false, this.isDone = false});
  final int taskId;
  final String dayKey;
  final bool isStarted;
  final bool isDone;

  factory DailyLog.fromMap(Map<String, Object?> map) => DailyLog(
        taskId: map['task_id'] as int,
        dayKey: map['day_key'] as String,
        isStarted: (map['is_started'] as int? ?? 0) == 1,
        isDone: (map['is_done'] as int? ?? 0) == 1,
      );
}
