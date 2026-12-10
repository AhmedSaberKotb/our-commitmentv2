import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'models.dart';

class PlannerDatabase {
  PlannerDatabase._();
  static final PlannerDatabase instance = PlannerDatabase._();
  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    final root = await getDatabasesPath();
    _database = await openDatabase(
      p.join(root, 'our_commitment_personal_v2.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''CREATE TABLE categories (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL UNIQUE,
          color TEXT NOT NULL DEFAULT '#23845B',
          is_active INTEGER NOT NULL DEFAULT 1
        )''');
        await db.execute('''CREATE TABLE tasks (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL,
          description TEXT NOT NULL DEFAULT '',
          category_id INTEGER,
          goal_id INTEGER,
          important INTEGER NOT NULL DEFAULT 1,
          urgent INTEGER NOT NULL DEFAULT 0,
          schedule_type TEXT NOT NULL DEFAULT 'flexible',
          recurrence TEXT NOT NULL DEFAULT 'daily',
          weekdays_json TEXT NOT NULL DEFAULT '[]',
          start_date TEXT NOT NULL,
          end_date TEXT,
          start_time TEXT,
          end_time TEXT,
          deadline TEXT,
          estimated_minutes INTEGER NOT NULL DEFAULT 30,
          remind_start INTEGER NOT NULL DEFAULT 0,
          remind_end INTEGER NOT NULL DEFAULT 0,
          repeat_interval_minutes INTEGER NOT NULL DEFAULT 0,
          repeat_count INTEGER NOT NULL DEFAULT 0,
          is_active INTEGER NOT NULL DEFAULT 1,
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
          FOREIGN KEY(category_id) REFERENCES categories(id) ON DELETE SET NULL
        )''');
        await db.execute('''CREATE TABLE subtasks (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          task_id INTEGER NOT NULL,
          title TEXT NOT NULL,
          sort_order INTEGER NOT NULL DEFAULT 0,
          is_active INTEGER NOT NULL DEFAULT 1,
          FOREIGN KEY(task_id) REFERENCES tasks(id) ON DELETE CASCADE
        )''');
        await db.execute('''CREATE TABLE task_logs (
          task_id INTEGER NOT NULL,
          day_key TEXT NOT NULL,
          is_started INTEGER NOT NULL DEFAULT 0,
          is_done INTEGER NOT NULL DEFAULT 0,
          started_at TEXT,
          completed_at TEXT,
          PRIMARY KEY(task_id, day_key),
          FOREIGN KEY(task_id) REFERENCES tasks(id) ON DELETE CASCADE
        )''');
        await db.execute('''CREATE TABLE subtask_logs (
          subtask_id INTEGER NOT NULL,
          day_key TEXT NOT NULL,
          is_done INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY(subtask_id, day_key),
          FOREIGN KEY(subtask_id) REFERENCES subtasks(id) ON DELETE CASCADE
        )''');
        await db.execute('''CREATE TABLE goals (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL,
          description TEXT NOT NULL DEFAULT '',
          start_date TEXT NOT NULL,
          end_date TEXT NOT NULL,
          target_value REAL NOT NULL DEFAULT 1,
          current_value REAL NOT NULL DEFAULT 0,
          unit TEXT NOT NULL DEFAULT 'مرة',
          is_active INTEGER NOT NULL DEFAULT 1,
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        )''');
        await db.execute('''CREATE TABLE goal_progress_logs (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          goal_id INTEGER NOT NULL,
          day_key TEXT NOT NULL,
          delta REAL NOT NULL,
          note TEXT NOT NULL DEFAULT '',
          created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
          FOREIGN KEY(goal_id) REFERENCES goals(id) ON DELETE CASCADE
        )''');
        await db.execute('''CREATE TABLE app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)''');
        await db.execute('CREATE INDEX idx_tasks_active ON tasks(is_active)');
        await db.execute('CREATE INDEX idx_task_logs_day ON task_logs(day_key)');
        await db.execute('CREATE INDEX idx_goals_active ON goals(is_active)');
      },
    );
    return _database!;
  }

  Future<void> initialize() async {
    final db = await database;
    final existing = await db.query('categories', limit: 1);
    if (existing.isEmpty) {
      const defaults = [
        ('عبادات', '#23845B'),
        ('قرآن', '#2F80C9'),
        ('أذكار', '#8E67C7'),
        ('مذاكرة وتعلم', '#D58B31'),
        ('الشغل', '#427A9F'),
        ('الصحة والرياضة', '#C45F5F'),
        ('القراءة', '#8A7458'),
        ('الحياة الشخصية', '#68717C'),
      ];
      final batch = db.batch();
      for (final item in defaults) {
        batch.insert('categories', {'name': item.$1, 'color': item.$2}, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await batch.commit(noResult: true);
    }
    await _migrateLegacyPreferences(db);
  }

  Future<void> _migrateLegacyPreferences(Database db) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('personal_v2_migration_done') == true) return;
    final rawTasks = prefs.getString('tasks_v1');
    final rawDone = prefs.getString('done_v1');
    if (rawTasks == null) {
      await prefs.setBool('personal_v2_migration_done', true);
      return;
    }
    try {
      final oldTasks = (jsonDecode(rawTasks) as List).cast<Map<String, dynamic>>();
      final done = rawDone == null ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecode(rawDone));
      await db.transaction((txn) async {
        final oldToNew = <String, int>{};
        for (final old in oldTasks) {
          // The new edition is personal-only. Friend-owned records are intentionally not imported.
          if (old['owner'] == 'friend' || old['active'] == false) continue;
          final categoryName = (old['category'] as String?)?.trim().isNotEmpty == true ? old['category'] as String : 'عام';
          final categoryRows = await txn.query('categories', where: 'name = ?', whereArgs: [categoryName], limit: 1);
          int categoryId;
          if (categoryRows.isEmpty) {
            categoryId = await txn.insert('categories', {'name': categoryName, 'color': '#68717C'});
          } else {
            categoryId = categoryRows.first['id'] as int;
          }
          final oldFrequency = old['frequency'] as String? ?? 'daily';
          String recurrence = 'daily';
          List<int> weekdays = [];
          if (oldFrequency == 'alternate') {
            recurrence = 'alternate';
          } else if (oldFrequency == 'saturday') {
            recurrence = 'weekly';
            weekdays = [DateTime.saturday];
          } else if (oldFrequency == 'friday' || oldFrequency == 'weekly') {
            recurrence = 'weekly';
            weekdays = [DateTime.friday];
          }
          final startDate = oldFrequency == 'alternate' ? '2026-11-22' : _todayKey();
          final newId = await txn.insert('tasks', {
            'title': old['title'] ?? 'مهمة مستوردة',
            'description': '',
            'category_id': categoryId,
            'important': 1,
            'urgent': 0,
            'schedule_type': 'flexible',
            'recurrence': recurrence,
            'weekdays_json': jsonEncode(weekdays),
            'start_date': startDate,
            'estimated_minutes': 30,
            'is_active': 1,
          });
          final oldId = old['id']?.toString();
          if (oldId != null) oldToNew[oldId] = newId;
        }
        for (final entry in done.entries) {
          if (entry.value != true) continue;
          final parts = entry.key.split('::');
          if (parts.length != 2) continue;
          final newTaskId = oldToNew[parts[1]];
          if (newTaskId == null) continue;
          await txn.insert('task_logs', {
            'task_id': newTaskId,
            'day_key': parts[0],
            'is_done': 1,
            'is_started': 1,
            'completed_at': DateTime.now().toIso8601String(),
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      });
    } catch (_) {
      // A failed legacy migration must not prevent the new app from opening.
    }
    await prefs.setBool('personal_v2_migration_done', true);
  }

  String _todayKey() {
    final d = DateTime.now();
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  Future<List<Category>> getCategories({bool includeInactive = false}) async {
    final db = await database;
    final rows = await db.query('categories', where: includeInactive ? null : 'is_active = 1', orderBy: 'name COLLATE NOCASE');
    return rows.map(Category.fromMap).toList();
  }

  Future<int> saveCategory(Category category) async {
    final db = await database;
    if (category.id == null) return db.insert('categories', category.toMap());
    await db.update('categories', category.toMap(), where: 'id = ?', whereArgs: [category.id]);
    return category.id!;
  }

  Future<void> deleteCategory(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('tasks', {'category_id': null}, where: 'category_id = ?', whereArgs: [id]);
      await txn.delete('categories', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<List<PlannerTask>> getTasks({bool activeOnly = true}) async {
    final db = await database;
    final rows = await db.query('tasks', where: activeOnly ? 'is_active = 1' : null, orderBy: 'important DESC, urgent DESC, title COLLATE NOCASE');
    final result = <PlannerTask>[];
    for (final row in rows) {
      final subs = await db.query('subtasks', where: 'task_id = ? AND is_active = 1', whereArgs: [row['id']], orderBy: 'sort_order ASC, id ASC');
      result.add(PlannerTask.fromMap(row, subtasks: subs.map(Subtask.fromMap).toList()));
    }
    return result;
  }

  Future<int> saveTask(PlannerTask task) async {
    final db = await database;
    return db.transaction((txn) async {
      final values = task.toMap()..remove('id');
      int id;
      if (task.id == null) {
        id = await txn.insert('tasks', values);
      } else {
        id = task.id!;
        await txn.update('tasks', values, where: 'id = ?', whereArgs: [id]);
        // Deactivate removed subtasks instead of deleting them, preserving old completion history.
        await txn.update('subtasks', {'is_active': 0}, where: 'task_id = ?', whereArgs: [id]);
      }
      for (var i = 0; i < task.subtasks.length; i++) {
        final title = task.subtasks[i].title.trim();
        if (title.isEmpty) continue;
        final existing = await txn.query('subtasks', where: 'task_id = ? AND title = ?', whereArgs: [id, title], limit: 1);
        if (existing.isNotEmpty) {
          await txn.update('subtasks', {'is_active': 1, 'sort_order': i}, where: 'id = ?', whereArgs: [existing.first['id']]);
        } else {
          await txn.insert('subtasks', {'task_id': id, 'title': title, 'sort_order': i, 'is_active': 1});
        }
      }
      return id;
    });
  }

  Future<void> archiveTask(int id) async {
    final db = await database;
    await db.update('tasks', {'is_active': 0}, where: 'id = ?', whereArgs: [id]);
  }

  Future<DailyLog> getLog(int taskId, String dayKey) async {
    final db = await database;
    final rows = await db.query('task_logs', where: 'task_id = ? AND day_key = ?', whereArgs: [taskId, dayKey], limit: 1);
    if (rows.isEmpty) return DailyLog(taskId: taskId, dayKey: dayKey);
    return DailyLog.fromMap(rows.first);
  }

  Future<void> setStarted(int taskId, String dayKey) async {
    final db = await database;
    await db.insert('task_logs', {
      'task_id': taskId,
      'day_key': dayKey,
      'is_started': 1,
      'started_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    await db.update('task_logs', {'is_started': 1, 'started_at': DateTime.now().toIso8601String()}, where: 'task_id = ? AND day_key = ?', whereArgs: [taskId, dayKey]);
  }

  Future<void> setDone(int taskId, String dayKey, bool done) async {
    final db = await database;
    await db.transaction((txn) async {
      final previousRows = await txn.query('task_logs', where: 'task_id = ? AND day_key = ?', whereArgs: [taskId, dayKey], limit: 1);
      final wasDone = previousRows.isNotEmpty && previousRows.first['is_done'] == 1;
      final taskRows = await txn.query('tasks', columns: ['goal_id', 'title'], where: 'id = ?', whereArgs: [taskId], limit: 1);
      await txn.insert('task_logs', {
        'task_id': taskId,
        'day_key': dayKey,
        'is_started': done ? 1 : 0,
        'is_done': done ? 1 : 0,
        'started_at': done ? DateTime.now().toIso8601String() : null,
        'completed_at': done ? DateTime.now().toIso8601String() : null,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.update('task_logs', {
        'is_started': done ? 1 : 0,
        'is_done': done ? 1 : 0,
        'started_at': done ? DateTime.now().toIso8601String() : null,
        'completed_at': done ? DateTime.now().toIso8601String() : null,
      }, where: 'task_id = ? AND day_key = ?', whereArgs: [taskId, dayKey]);
      if (taskRows.isNotEmpty && wasDone != done) {
        final goalId = taskRows.first['goal_id'] as int?;
        if (goalId != null) {
          final goals = await txn.query('goals', columns: ['current_value'], where: 'id = ?', whereArgs: [goalId], limit: 1);
          if (goals.isNotEmpty) {
            final current = (goals.first['current_value'] as num).toDouble();
            final delta = done ? 1.0 : -1.0;
            await txn.update('goals', {'current_value': (current + delta).clamp(0, 100000000)}, where: 'id = ?', whereArgs: [goalId]);
            await txn.insert('goal_progress_logs', {
              'goal_id': goalId,
              'day_key': dayKey,
              'delta': delta,
              'note': 'تحديث تلقائي من المهمة: ${taskRows.first['title']}',
            });
          }
        }
      }
    });
  }

  Future<void> setSubtaskDone(int subtaskId, String dayKey, bool done) async {
    final db = await database;
    await db.insert('subtask_logs', {'subtask_id': subtaskId, 'day_key': dayKey, 'is_done': done ? 1 : 0}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<bool> isSubtaskDone(int subtaskId, String dayKey) async {
    final db = await database;
    final rows = await db.query('subtask_logs', where: 'subtask_id = ? AND day_key = ?', whereArgs: [subtaskId, dayKey], limit: 1);
    return rows.isNotEmpty && rows.first['is_done'] == 1;
  }

  Future<Map<int, DailyLog>> getLogsForDay(String dayKey) async {
    final db = await database;
    final rows = await db.query('task_logs', where: 'day_key = ?', whereArgs: [dayKey]);
    return {for (final row in rows) (row['task_id'] as int): DailyLog.fromMap(row)};
  }

  Future<double> getDayRate(String dayKey) async {
    final db = await database;
    final dueRows = await db.query('tasks', where: 'is_active = 1');
    if (dueRows.isEmpty) return 0;
    var due = 0;
    var done = 0;
    final logs = await getLogsForDay(dayKey);
    final date = DateTime.parse(dayKey);
    for (final row in dueRows) {
      final task = PlannerTask.fromMap(row);
      if (!isTaskDue(task, date)) continue;
      due++;
      if (logs[task.id]?.isDone == true) done++;
    }
    return due == 0 ? 0 : done / due;
  }

  Future<List<Goal>> getGoals({bool activeOnly = true}) async {
    final db = await database;
    final rows = await db.query('goals', where: activeOnly ? 'is_active = 1' : null, orderBy: 'end_date ASC');
    return rows.map(Goal.fromMap).toList();
  }

  Future<int> saveGoal(Goal goal) async {
    final db = await database;
    final data = goal.toMap()..remove('id');
    if (goal.id == null) return db.insert('goals', data);
    await db.update('goals', data, where: 'id = ?', whereArgs: [goal.id]);
    return goal.id!;
  }

  Future<void> addGoalProgress(int goalId, double delta, String note) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query('goals', columns: ['current_value'], where: 'id = ?', whereArgs: [goalId], limit: 1);
      if (rows.isEmpty) return;
      final current = (rows.first['current_value'] as num).toDouble();
      await txn.update('goals', {'current_value': (current + delta).clamp(0, 100000000)}, where: 'id = ?', whereArgs: [goalId]);
      await txn.insert('goal_progress_logs', {'goal_id': goalId, 'day_key': _todayKey(), 'delta': delta, 'note': note});
    });
  }

  Future<void> archiveGoal(int goalId) async {
    final db = await database;
    await db.update('goals', {'is_active': 0}, where: 'id = ?', whereArgs: [goalId]);
  }

  Future<int> countDoneInRange(DateTime from, DateTime to) async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM task_logs WHERE is_done = 1 AND day_key >= ? AND day_key <= ?',
      [_dateKey(from), _dateKey(to)],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<Map<String, int>> getPeriodSummary(DateTime from, DateTime to) async {
    final db = await database;
    final taskRows = await db.query('tasks', where: 'is_active = 1');
    var due = 0;
    var done = 0;
    for (var day = DateTime(from.year, from.month, from.day); !day.isAfter(DateTime(to.year, to.month, to.day)); day = day.add(const Duration(days: 1))) {
      final logs = await getLogsForDay(_dateKey(day));
      for (final row in taskRows) {
        final task = PlannerTask.fromMap(row);
        if (!isTaskDue(task, day)) continue;
        due++;
        if (logs[task.id]?.isDone == true) done++;
      }
    }
    return {'due': due, 'done': done, 'remaining': due - done};
  }

  Future<void> saveSetting(String key, String value) async {
    final db = await database;
    await db.insert('app_settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> getSetting(String key) async {
    final db = await database;
    final rows = await db.query('app_settings', where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> ensureSettingsTable() async {
    final db = await database;
    await db.execute('''CREATE TABLE IF NOT EXISTS app_settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    )''');
  }
}

bool isTaskDue(PlannerTask task, DateTime date) {
  final day = DateTime(date.year, date.month, date.day);
  final start = DateTime.parse(task.startDate);
  final startDay = DateTime(start.year, start.month, start.day);
  if (day.isBefore(startDay)) return false;
  if (task.endDate != null && day.isAfter(DateTime.parse(task.endDate!))) return false;
  switch (task.recurrence) {
    case 'daily':
      return true;
    case 'alternate':
      // Compare calendar dates in UTC so daylight-saving offset changes cannot shift the pattern.
      final dayUtc = DateTime.utc(day.year, day.month, day.day);
      final startUtc = DateTime.utc(startDay.year, startDay.month, startDay.day);
      return dayUtc.difference(startUtc).inDays % 2 == 0;
    case 'weekly':
      return task.weekdays.contains(day.weekday);
    case 'selected_days':
      return task.weekdays.contains(day.weekday);
    case 'once':
      return day == startDay;
    case 'monthly':
      final lastDayOfMonth = DateTime(day.year, day.month + 1, 0).day;
      return day.day == (startDay.day <= lastDayOfMonth ? startDay.day : lastDayOfMonth);
    default:
      return false;
  }
}

String dateKey(DateTime d) => _dateKey(d);
String _dateKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
