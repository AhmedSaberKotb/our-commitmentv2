import 'package:flutter/material.dart';
import 'database.dart';
import 'models.dart';
import 'notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = PlannerStore();
  await store.initialize();
  runApp(OurCommitmentApp(store: store));
}

class PlannerStore extends ChangeNotifier {
  final PlannerDatabase db = PlannerDatabase.instance;
  List<PlannerTask> tasks = [];
  List<Category> categories = [];
  List<Goal> goals = [];
  Map<int, DailyLog> todayLogs = {};
  Map<int, bool> subtaskDone = {};
  int freeReminderInterval = 15;
  int freeReminderMax = 4;
  int weekStart = DateTime.saturday;
  bool useExactAlarms = false;
  bool ready = false;

  Future<void> initialize() async {
    await db.initialize();
    await db.ensureSettingsTable();
    freeReminderInterval = int.tryParse(await db.getSetting('free_reminder_interval') ?? '15') ?? 15;
    freeReminderMax = int.tryParse(await db.getSetting('free_reminder_max') ?? '4') ?? 4;
    weekStart = int.tryParse(await db.getSetting('week_start') ?? '6') ?? DateTime.saturday;
    useExactAlarms = (await db.getSetting('use_exact_alarms') ?? '0') == '1';
    await NotificationService.instance.initialize();
    await refresh(rebuildNotifications: true);
    ready = true;
  }

  String get todayKey => dateKey(DateTime.now());

  Future<void> refresh({bool rebuildNotifications = false}) async {
    tasks = await db.getTasks();
    categories = await db.getCategories();
    goals = await db.getGoals();
    todayLogs = await db.getLogsForDay(todayKey);
    subtaskDone = {};
    for (final task in tasks) {
      for (final subtask in task.subtasks) {
        if (subtask.id != null) {
          subtaskDone[subtask.id!] = await db.isSubtaskDone(subtask.id!, todayKey);
        }
      }
    }
    if (rebuildNotifications) await _rebuildNotifications();
    notifyListeners();
  }

  Future<void> _rebuildNotifications() async {
    await NotificationService.instance.rebuildSchedule(
      tasks: tasks,
      database: db,
      freeReminderIntervalMinutes: freeReminderInterval,
      freeReminderMaxPerGap: freeReminderMax,
      useExactAlarms: useExactAlarms,
    );
  }

  bool isDue(PlannerTask task, [DateTime? date]) => isTaskDue(task, date ?? DateTime.now());
  bool isDone(PlannerTask task) => task.id != null && todayLogs[task.id!]?.isDone == true;
  bool isStarted(PlannerTask task) => task.id != null && todayLogs[task.id!]?.isStarted == true;

  int get dueCount => tasks.where((t) => isDue(t)).length;
  int get doneCount => tasks.where((t) => isDue(t) && isDone(t)).length;
  double get todayRate => dueCount == 0 ? 0 : doneCount / dueCount;

  String goalName(int? id) {
    if (id == null) return '';
    for (final goal in goals) { if (goal.id == id) return goal.title; }
    return '';
  }

  String categoryName(int? id) {
    if (id == null) return 'بدون تصنيف';
    for (final category in categories) {
      if (category.id == id) return category.name;
    }
    return 'بدون تصنيف';
  }

  Future<void> saveTask(PlannerTask task) async {
    await db.saveTask(task);
    await refresh(rebuildNotifications: true);
  }

  Future<void> archiveTask(int id) async {
    await db.archiveTask(id);
    await refresh(rebuildNotifications: true);
  }

  Future<void> setDone(PlannerTask task, bool value) async {
    if (task.id == null) return;
    // Completing the parent marks all current subtasks complete; reopening it resets them.
    for (final subtask in task.subtasks) {
      if (subtask.id != null) {
        await db.setSubtaskDone(subtask.id!, todayKey, value);
      }
    }
    await db.setDone(task.id!, todayKey, value);
    await refresh(rebuildNotifications: true);
  }

  Future<void> setStarted(PlannerTask task) async {
    if (task.id == null) return;
    await db.setStarted(task.id!, todayKey);
    await refresh(rebuildNotifications: true);
  }

  Future<void> setSubtask(Subtask subtask, bool value) async {
    if (subtask.id == null) return;
    await db.setSubtaskDone(subtask.id!, todayKey, value);
    final task = tasks.firstWhere((t) => t.subtasks.any((s) => s.id == subtask.id));
    final statuses = <bool>[];
    for (final item in task.subtasks) {
      if (item.id == subtask.id) {
        statuses.add(value);
      } else {
        statuses.add(await db.isSubtaskDone(item.id!, todayKey));
      }
    }
    if (statuses.isNotEmpty) {
      await db.setDone(task.id!, todayKey, statuses.every((v) => v));
    }
    await refresh(rebuildNotifications: true);
  }

  Future<void> saveGoal(Goal goal) async {
    await db.saveGoal(goal);
    await refresh();
  }

  Future<void> addGoalProgress(Goal goal, double delta, String note) async {
    if (goal.id == null) return;
    await db.addGoalProgress(goal.id!, delta, note);
    await refresh();
  }

  Future<void> archiveGoal(Goal goal) async {
    if (goal.id == null) return;
    await db.archiveGoal(goal.id!);
    await refresh();
  }

  Future<void> saveCategory(Category category) async {
    await db.saveCategory(category);
    await refresh();
  }

  Future<void> deleteCategory(Category category) async {
    if (category.id == null) return;
    await db.deleteCategory(category.id!);
    await refresh();
  }

  Future<void> setFreeReminderInterval(int value) async {
    freeReminderInterval = value;
    await db.saveSetting('free_reminder_interval', '$value');
    await _rebuildNotifications();
    notifyListeners();
  }

  Future<void> setFreeReminderMax(int value) async {
    freeReminderMax = value;
    await db.saveSetting('free_reminder_max', '$value');
    await _rebuildNotifications();
    notifyListeners();
  }


  Future<bool?> requestExactAlarms() async {
    final result = await NotificationService.instance.requestExactAlarmPermission();
    if (result == true) {
      useExactAlarms = true;
      await db.saveSetting('use_exact_alarms', '1');
      await _rebuildNotifications();
      notifyListeners();
    }
    return result;
  }

  Future<void> setWeekStart(int value) async {
    weekStart = value;
    await db.saveSetting('week_start', '$value');
    notifyListeners();
  }

  List<PlannerTask> get dueToday => tasks.where((t) => isDue(t)).toList()..sort(_compareTasks);
  List<PlannerTask> get fixedToday => dueToday.where((t) => t.scheduleType == 'block').toList();
  List<PlannerTask> get flexibleToday => dueToday.where((t) => t.scheduleType == 'flexible').toList();

  int _compareTasks(PlannerTask a, PlannerTask b) {
    final aMinutes = a.scheduleType == 'block' && a.startTime != null ? _timeToMinutes(a.startTime!) : 24 * 60;
    final bMinutes = b.scheduleType == 'block' && b.startTime != null ? _timeToMinutes(b.startTime!) : 24 * 60;
    if (aMinutes != bMinutes) return aMinutes.compareTo(bMinutes);
    final aScore = (a.important ? 2 : 0) + (a.urgent ? 1 : 0);
    final bScore = (b.important ? 2 : 0) + (b.urgent ? 1 : 0);
    return bScore.compareTo(aScore);
  }

  int _timeToMinutes(String time) {
    final p = time.split(':');
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  DateTime weekStartDate([DateTime? value]) {
    final d = value ?? DateTime.now();
    final diff = (d.weekday - weekStart) % 7;
    return DateTime(d.year, d.month, d.day).subtract(Duration(days: diff));
  }

  Future<List<double>> currentWeekRates() async {
    final first = weekStartDate();
    final rates = <double>[];
    for (var i = 0; i < 7; i++) {
      rates.add(await db.getDayRate(first.add(Duration(days: i)).toIso8601String().substring(0, 10)));
    }
    return rates;
  }
}

class OurCommitmentApp extends StatelessWidget {
  const OurCommitmentApp({super.key, required this.store});
  final PlannerStore store;

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Our Commitment',
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff237A57)),
          useMaterial3: true,
          fontFamily: 'Arial',
          scaffoldBackgroundColor: const Color(0xffF7F8F6),
        ),
        home: Directionality(textDirection: TextDirection.rtl, child: AppShell(store: store)),
      );
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.store});
  final PlannerStore store;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int tab = 0;
  @override
  void initState() {
    super.initState();
    widget.store.addListener(_refresh);
  }
  @override
  void dispose() {
    widget.store.removeListener(_refresh);
    super.dispose();
  }
  void _refresh() { if (mounted) setState(() {}); }

  @override
  Widget build(BuildContext context) {
    final pages = [
      TodayPage(store: widget.store),
      TasksPage(store: widget.store),
      GoalsPage(store: widget.store),
      AnalyticsPage(store: widget.store),
      SettingsPage(store: widget.store),
    ];
    final titles = ['يومي', 'المهام', 'الأهداف', 'التحليلات', 'الإعدادات'];
    return Scaffold(
      appBar: AppBar(title: Text('Our Commitment · ${titles[tab]}'), centerTitle: true),
      body: IndexedStack(index: tab, children: pages),
      floatingActionButton: tab == 1
          ? FloatingActionButton.extended(
              onPressed: () => showDialog(context: context, builder: (_) => TaskEditor(store: widget.store)),
              icon: const Icon(Icons.add), label: const Text('إضافة مهمة'))
          : tab == 2
              ? FloatingActionButton.extended(
                  onPressed: () => showDialog(context: context, builder: (_) => GoalEditor(store: widget.store)),
                  icon: const Icon(Icons.add), label: const Text('إضافة هدف'))
              : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (value) => setState(() => tab = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today), label: 'يومي'),
          NavigationDestination(icon: Icon(Icons.checklist_outlined), selectedIcon: Icon(Icons.checklist), label: 'المهام'),
          NavigationDestination(icon: Icon(Icons.flag_outlined), selectedIcon: Icon(Icons.flag), label: 'الأهداف'),
          NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: 'التحليلات'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'إعدادات'),
        ],
      ),
    );
  }
}

class TodayPage extends StatelessWidget {
  const TodayPage({super.key, required this.store});
  final PlannerStore store;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final date = '${_weekdayName(now.weekday)}، ${now.day}/${now.month}/${now.year}';
    final fixed = store.fixedToday;
    final flexible = store.flexibleToday;
    return RefreshIndicator(
      onRefresh: () => store.refresh(rebuildNotifications: true),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text('أهلاً بيك 👋', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(date, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.black54)),
        const SizedBox(height: 16),
        _ProgressCard(rate: store.todayRate, done: store.doneCount, total: store.dueCount),
        const SizedBox(height: 18),
        _SectionTitle(title: 'الجدول الزمني', trailing: '${fixed.length} مهام بوقت محدد'),
        if (fixed.isEmpty)
          const _EmptyHint(text: 'مفيش مهام بوقت ثابت النهارده. تقدر تضيف مهمة لها وقت بداية ونهاية من إدارة المهام.'),
        ...fixed.map((task) => TaskCard(task: task, store: store)),
        const SizedBox(height: 14),
        _SectionTitle(title: 'مهام مرنة', trailing: 'مرتبة حسب الأولوية'),
        if (flexible.isEmpty)
          const _EmptyHint(text: 'مفيش مهام مرنة مستحقة النهارده.'),
        ...flexible.map((task) => TaskCard(task: task, store: store)),
        const SizedBox(height: 14),
        _SectionTitle(title: 'أهداف نشطة', trailing: '${store.goals.length} أهداف'),
        ...store.goals.take(3).map((goal) => _GoalMiniCard(goal: goal)),
        const SizedBox(height: 24),
      ]),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.rate, required this.done, required this.total});
  final double rate;
  final int done;
  final int total;
  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        color: const Color(0xffEAF3ED),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('إنجاز اليوم', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Row(children: [
              Text('${(rate * 100).round()}%', style: Theme.of(context).textTheme.displaySmall?.copyWith(color: const Color(0xff237A57), fontWeight: FontWeight.bold)),
              const Spacer(),
              Text('$done من $total مهام'),
            ]),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: rate, minHeight: 9, borderRadius: BorderRadius.circular(20)),
          ]),
        ),
      );
}

class TasksPage extends StatefulWidget {
  const TasksPage({super.key, required this.store});
  final PlannerStore store;
  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  int? categoryFilter;
  bool matrixExpanded = false;
  @override
  Widget build(BuildContext context) {
    final tasks = widget.store.tasks.where((t) => categoryFilter == null || t.categoryId == categoryFilter).toList();
    final quadrants = [
      ('مهم وعاجل', true, true, 'نفّذه الآن'),
      ('مهم وغير عاجل', true, false, 'خطط له'),
      ('غير مهم وعاجل', false, true, 'قلّل أو فوّض'),
      ('غير مهم وغير عاجل', false, false, 'احذف أو أجّل'),
    ];
    return ListView(padding: const EdgeInsets.all(14), children: [
      Text('إدارة المهام', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 4, children: [
        ChoiceChip(label: const Text('كل التصنيفات'), selected: categoryFilter == null, onSelected: (_) => setState(() => categoryFilter = null)),
        ...widget.store.categories.map((category) => ChoiceChip(
              label: Text(category.name), selected: categoryFilter == category.id,
              onSelected: (_) => setState(() => categoryFilter = category.id),
            )),
      ]),
      const SizedBox(height: 10),
      Card(elevation: 0, child: ExpansionTile(
        initiallyExpanded: matrixExpanded,
        onExpansionChanged: (value) => setState(() => matrixExpanded = value),
        leading: const Icon(Icons.grid_view_rounded),
        title: const Text('مصفوفة أيزنهاور للأولويات', style: TextStyle(fontWeight: FontWeight.w600)),
        subtitle: const Text('رتّب مهامك حسب الأهمية والاستعجال'),
        children: [
          for (final q in quadrants)
            _QuadrantTile(
              title: q.$1, action: q.$4,
              tasks: tasks.where((t) => t.important == q.$2 && t.urgent == q.$3).toList(),
            ),
        ],
      )),
      const SizedBox(height: 8),
      _SectionTitle(title: 'كل المهام', trailing: '${tasks.length} مهمة'),
      if (tasks.isEmpty) const _EmptyHint(text: 'لسه مفيش مهام. اضغط على إضافة مهمة وابدأ تنظيم يومك.'),
      ...tasks.map((task) => TaskCard(
            task: task,
            store: widget.store,
            showEdit: true,
          )),
    ]);
  }
}

class _QuadrantTile extends StatelessWidget {
  const _QuadrantTile({required this.title, required this.action, required this.tasks});
  final String title;
  final String action;
  final List<PlannerTask> tasks;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w600)), const Spacer(), Text(action, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.black54)), const SizedBox(width: 8), Chip(label: Text('${tasks.length}'))]),
          if (tasks.isNotEmpty) Text(tasks.map((t) => t.title).join('، '), style: Theme.of(context).textTheme.bodySmall),
        ]),
      );
}

class TaskCard extends StatelessWidget {
  const TaskCard({super.key, required this.task, required this.store, this.showEdit = false});
  final PlannerTask task;
  final PlannerStore store;
  final bool showEdit;
  @override
  Widget build(BuildContext context) {
    final done = store.isDone(task);
    final started = store.isStarted(task);
    final details = <String>[store.categoryName(task.categoryId), _priorityText(task)];
    if (task.goalId != null && store.goalName(task.goalId).isNotEmpty) details.add('هدف: ${store.goalName(task.goalId)}');
    if (task.scheduleType == 'block') {
      details.add('${task.startTime ?? ''} - ${task.endTime ?? ''}');
    } else if (task.startTime != null) {
      details.add('تذكير: ${task.startTime}');
    }
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
        child: Column(children: [
          Row(children: [
            Checkbox(value: done, onChanged: (value) => store.setDone(task, value ?? false)),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(task.title, style: TextStyle(fontWeight: FontWeight.w600, decoration: done ? TextDecoration.lineThrough : null)),
              const SizedBox(height: 3),
              Text(details.join(' · '), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.black54)),
              if (task.description.isNotEmpty) Text(task.description, style: Theme.of(context).textTheme.bodySmall),
            ])),
            if (showEdit) PopupMenuButton<String>(
              onSelected: (value) async {
                if (value == 'edit') {
                  await showDialog(context: context, builder: (_) => TaskEditor(store: store, existing: task));
                } else if (value == 'archive') {
                  await store.archiveTask(task.id!);
                }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('تعديل')), PopupMenuItem(value: 'archive', child: Text('أرشفة'))],
            ),
          ]),
          if (task.subtasks.isNotEmpty) ...[
            const Divider(height: 10),
            ...task.subtasks.map((subtask) {
              final checked = subtask.id != null && store.subtaskDone[subtask.id!] == true;
              return CheckboxListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(right: 38),
                visualDensity: VisualDensity.compact,
                value: checked,
                title: Text(subtask.title, style: TextStyle(fontSize: 13, decoration: checked ? TextDecoration.lineThrough : null)),
                onChanged: (value) => store.setSubtask(subtask, value ?? false),
              );
            }),
          ],
          if (!done)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: started ? null : () => store.setStarted(task),
                icon: Icon(started ? Icons.play_circle : Icons.play_circle_outline, size: 18),
                label: Text(started ? 'بدأت المهمة' : 'بدأت تنفيذها'),
              ),
            ),
          if (task.deadline != null)
            Align(alignment: Alignment.centerRight, child: Text('الموعد النهائي: ${_formatDate(DateTime.parse(task.deadline!))}', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.black54))),
        ]),
      ),
    );
  }
}

class GoalsPage extends StatelessWidget {
  const GoalsPage({super.key, required this.store});
  final PlannerStore store;
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(14), children: [
        Text('أهدافي', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('حوّل اللي نفسك تحققه إلى خطة واضحة بمدة ونتيجة قابلة للقياس.'),
        const SizedBox(height: 14),
        if (store.goals.isEmpty) const _EmptyHint(text: 'أضف هدفك الأول، مثل إنهاء Playlist خلال شهر أو حفظ عدد محدد من الصفحات أسبوعيًا.'),
        ...store.goals.map((goal) => _GoalCard(goal: goal, store: store)),
      ]);
}

class _GoalMiniCard extends StatelessWidget {
  const _GoalMiniCard({required this.goal});
  final Goal goal;
  @override
  Widget build(BuildContext context) => Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(goal.title, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: goal.progress),
        const SizedBox(height: 5),
        Text('${goal.currentValue.toStringAsFixed(0)} / ${goal.targetValue.toStringAsFixed(0)} ${goal.unit}', style: Theme.of(context).textTheme.bodySmall),
      ])));
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({required this.goal, required this.store});
  final Goal goal;
  final PlannerStore store;
  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(goal.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))), PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'edit') await showDialog(context: context, builder: (_) => GoalEditor(store: store, existing: goal));
              if (v == 'archive') await store.archiveGoal(goal);
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('تعديل الهدف')), PopupMenuItem(value: 'archive', child: Text('أرشفة'))],
          )]),
          if (goal.description.isNotEmpty) Text(goal.description),
          const SizedBox(height: 10),
          Row(children: [Text('${(goal.progress * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xff237A57), fontSize: 22)), const Spacer(), Text('${goal.currentValue.toStringAsFixed(1)} / ${goal.targetValue.toStringAsFixed(1)} ${goal.unit}')]),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: goal.progress, minHeight: 8, borderRadius: BorderRadius.circular(10)),
          const SizedBox(height: 8),
          Text('من ${goal.startDate} إلى ${goal.endDate}', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.black54)),
          Align(alignment: Alignment.centerLeft, child: FilledButton.tonalIcon(
            onPressed: () => showDialog(context: context, builder: (_) => GoalProgressDialog(store: store, goal: goal)),
            icon: const Icon(Icons.add), label: const Text('تسجيل تقدم'),
          )),
        ])),
      );
}

class AnalyticsPage extends StatelessWidget {
  const AnalyticsPage({super.key, required this.store});
  final PlannerStore store;
  @override
  Widget build(BuildContext context) => FutureBuilder<List<double>>(
        future: store.currentWeekRates(),
        builder: (context, snapshot) {
          final rates = snapshot.data ?? List<double>.filled(7, 0);
          final now = DateTime.now();
          final elapsedDays = (now.difference(store.weekStartDate()).inDays + 1).clamp(1, 7);
          final completedWeekDays = rates.take(elapsedDays).toList();
          final average = completedWeekDays.isEmpty ? 0.0 : completedWeekDays.reduce((a, b) => a + b) / completedWeekDays.length;
          final monthFuture = store.db.getPeriodSummary(DateTime(now.year, now.month, 1), now);
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text('تحليلات الالتزام', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('متوسط إنجاز الأسبوع'),
              const SizedBox(height: 6),
              Text('${(average * 100).round()}%', style: Theme.of(context).textTheme.displaySmall?.copyWith(color: const Color(0xff237A57), fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: average, minHeight: 9),
              const SizedBox(height: 14),
              const Text('الإنجاز اليومي'),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: List.generate(7, (i) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: Column(children: [
                Text('${(rates[i] * 100).round()}%', style: Theme.of(context).textTheme.labelSmall),
                const SizedBox(height: 5),
                Container(height: 90.0 * rates[i].clamp(0.04, 1.0).toDouble(), decoration: BoxDecoration(color: const Color(0xff398B66), borderRadius: BorderRadius.circular(6))),
                const SizedBox(height: 5),
                Text(_weekdayName(_weekdayForIndex(store.weekStart, i)), style: Theme.of(context).textTheme.labelSmall),
              ]))))),
            ]))),
            const SizedBox(height: 12),
            FutureBuilder<Map<String, int>>(
              future: monthFuture,
              builder: (context, monthSnapshot) {
                final summary = monthSnapshot.data ?? {'due': 0, 'done': 0, 'remaining': 0};
                final rate = summary['due'] == 0 ? 0.0 : summary['done']! / summary['due']!;
                return Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('ملخص الشهر الحالي', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(children: [Text('${(rate * 100).round()}%', style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: const Color(0xff237A57), fontWeight: FontWeight.bold)), const Spacer(), Text('${summary['done']} / ${summary['due']} مهمة')]),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: rate, minHeight: 8),
                  const SizedBox(height: 8),
                  _MetricRow(label: 'المهام المتبقية', value: '${summary['remaining']}'),
                ])));
              },
            ),
            const SizedBox(height: 12),
            Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('ملخص اليوم', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              _MetricRow(label: 'المهام المستحقة', value: '${store.dueCount}'),
              _MetricRow(label: 'المهام المكتملة', value: '${store.doneCount}'),
              _MetricRow(label: 'المهام المتبقية', value: '${store.dueCount - store.doneCount}'),
              _MetricRow(label: 'الأهداف النشطة', value: '${store.goals.length}'),
            ]))),
            const SizedBox(height: 10),
            const _EmptyHint(text: 'تُحفظ سجلات الإنجاز حسب التاريخ على الجهاز. عند أرشفة مهمة لا يتم حذف سجلاتها القديمة، بينما تُحسب النسب للفترات حسب المهام النشطة حاليًا.'),
          ]);
        },
      );
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [Text(label), const Spacer(), Text(value, style: const TextStyle(fontWeight: FontWeight.bold))]));
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.store});
  final PlannerStore store;
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(14), children: [
        Text('الإعدادات', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Card(elevation: 0, child: Column(children: [
          ListTile(leading: const Icon(Icons.category_outlined), title: const Text('إدارة التصنيفات'), subtitle: const Text('إضافة وتعديل وحذف تصنيفات المهام'), trailing: const Icon(Icons.chevron_left), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Directionality(textDirection: TextDirection.rtl, child: CategoryManager(store: store))))),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.notifications_active_outlined), title: const Text('طلب إذن الإشعارات'), subtitle: const Text('السماح بتذكيرات المهام على الجهاز'), onTap: () async {
            final granted = await NotificationService.instance.requestPermission();
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(granted == true ? 'تم السماح بالإشعارات.' : 'لم يتم تأكيد إذن الإشعارات. راجع إعدادات Android.')));
          }),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.alarm_on_outlined),
            title: const Text('السماح بالتنبيهات الدقيقة'),
            subtitle: Text(store.useExactAlarms ? 'مفعّل – يستخدم التطبيق التنبيه الدقيق عند توفره.' : 'اختياري – قد يحسّن دقة مواعيد التذكير.'),
            trailing: store.useExactAlarms ? const Icon(Icons.check_circle, color: Colors.green) : const Icon(Icons.chevron_left),
            onTap: () async {
              final granted = await store.requestExactAlarms();
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(granted == true ? 'تم تفعيل التنبيهات الدقيقة.' : 'لم يتم منح صلاحية التنبيهات الدقيقة؛ سيستخدم التطبيق التنبيهات التقريبية.')));
            },
          ),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.notifications_outlined), title: const Text('اختبار الإشعارات'), subtitle: const Text('إرسال إشعار تجريبي الآن'), onTap: () async {
            await NotificationService.instance.showTestNotification();
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم طلب إرسال الإشعار التجريبي.')));
          }),
        ])),
        const SizedBox(height: 10),
        Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('التذكيرات الذكية', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('تذكير وقت الفراغ بعد انتهاء مهمة بوقت ثابت.'),
          DropdownButtonFormField<int>(
            value: store.freeReminderInterval,
            decoration: const InputDecoration(labelText: 'الفاصل بين تنبيهات وقت الفراغ'),
            items: const [15, 30, 45, 60].map((v) => DropdownMenuItem(value: v, child: Text('كل $v دقيقة'))).toList(),
            onChanged: (v) { if (v != null) store.setFreeReminderInterval(v); },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<int>(
            value: store.freeReminderMax,
            decoration: const InputDecoration(labelText: 'الحد الأقصى للتنبيهات في فترة الفراغ'),
            items: const [1, 2, 3, 4, 5, 6, 8].map((v) => DropdownMenuItem(value: v, child: Text('$v تنبيه'))).toList(),
            onChanged: (v) { if (v != null) store.setFreeReminderMax(v); },
          ),
          const SizedBox(height: 8),
          const Text('الإعداد الافتراضي: كل 15 دقيقة، بحد أقصى 4 تنبيهات لكل فترة فراغ. وتكرار تنبيه عدم البدء يُضبط داخل كل مهمة فقط. قد يؤخر Android التنبيهات التقريبية عند توفير البطارية؛ يمكنك طلب صلاحية التنبيهات الدقيقة اختياريًا.', style: TextStyle(color: Colors.black54, fontSize: 12)),
        ]))),
        const SizedBox(height: 10),
        Card(elevation: 0, child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('بداية الأسبوع', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            value: store.weekStart,
            items: const [
              DropdownMenuItem(value: DateTime.saturday, child: Text('السبت')),
              DropdownMenuItem(value: DateTime.sunday, child: Text('الأحد')),
              DropdownMenuItem(value: DateTime.monday, child: Text('الاثنين')),
            ],
            onChanged: (v) { if (v != null) store.setWeekStart(v); },
          ),
        ]))),
        const SizedBox(height: 10),
        const _EmptyHint(text: 'التطبيق يعمل دون حسابات أو اتصال بسيرفر. بيانات المهام والإنجازات محفوظة محليًا على جهازك. أضفنا استيرادًا أوليًا للمهام القديمة الشخصية/العامة عند تحديث التطبيق بنفس معرّف Android.'),
      ]);
}

class CategoryManager extends StatefulWidget {
  const CategoryManager({super.key, required this.store});
  final PlannerStore store;
  @override
  State<CategoryManager> createState() => _CategoryManagerState();
}
class _CategoryManagerState extends State<CategoryManager> {
  @override
  void initState() { super.initState(); widget.store.addListener(_refresh); }
  @override
  void dispose() { widget.store.removeListener(_refresh); super.dispose(); }
  void _refresh() { if (mounted) setState(() {}); }
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('إدارة التصنيفات')),
        floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('تصنيف جديد')),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          const Text('التصنيفات قابلة للتخصيص. عند حذف تصنيف، تظل المهام وسجلاتها محفوظة بدون تصنيف.'),
          const SizedBox(height: 12),
          ...widget.store.categories.map((category) => Card(elevation: 0, child: ListTile(
                leading: CircleAvatar(backgroundColor: _parseColor(category.color), radius: 13),
                title: Text(category.name),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) async {
                    if (value == 'edit') await _edit(existing: category);
                    if (value == 'delete') await widget.store.deleteCategory(category);
                  },
                  itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('تعديل')), PopupMenuItem(value: 'delete', child: Text('حذف'))],
                ),
              ))),
        ]),
      );

  Future<void> _edit({Category? existing}) async {
    final controller = TextEditingController(text: existing?.name ?? '');
    final result = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: Text(existing == null ? 'إضافة تصنيف' : 'تعديل التصنيف'),
      content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(labelText: 'اسم التصنيف')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('حفظ'))],
    ));
    if (result != null && result.isNotEmpty) {
      try {
        await widget.store.saveCategory(Category(id: existing?.id, name: result, color: existing?.color ?? '#23845B'));
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اسم التصنيف مستخدم بالفعل.')));
      }
    }
  }
}

class TaskEditor extends StatefulWidget {
  const TaskEditor({super.key, required this.store, this.existing});
  final PlannerStore store;
  final PlannerTask? existing;
  @override
  State<TaskEditor> createState() => _TaskEditorState();
}
class _TaskEditorState extends State<TaskEditor> {
  final title = TextEditingController();
  final description = TextEditingController();
  final subtasks = TextEditingController();
  final estimated = TextEditingController();
  final deadlineController = TextEditingController();
  int? categoryId;
  int? goalId;
  bool important = true;
  bool urgent = false;
  String scheduleType = 'flexible';
  String recurrence = 'daily';
  List<int> weekdays = [];
  DateTime startDate = DateTime.now();
  DateTime? endDate;
  DateTime? deadline;
  TimeOfDay? startTime;
  TimeOfDay? endTime;
  bool remindStart = true;
  bool remindEnd = false;
  int repeatInterval = 0;
  int repeatCount = 0;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    final task = widget.existing;
    if (task != null) {
      title.text = task.title;
      description.text = task.description;
      subtasks.text = task.subtasks.map((s) => s.title).join('\n');
      estimated.text = '${task.estimatedMinutes}';
      categoryId = task.categoryId;
      goalId = task.goalId;
      important = task.important;
      urgent = task.urgent;
      scheduleType = task.scheduleType;
      recurrence = task.recurrence;
      weekdays = [...task.weekdays];
      startDate = DateTime.parse(task.startDate);
      endDate = task.endDate == null ? null : DateTime.parse(task.endDate!);
      deadline = task.deadline == null ? null : DateTime.parse(task.deadline!);
      if (deadline != null) deadlineController.text = _formatDate(deadline!);
      startTime = _parseTime(task.startTime);
      endTime = _parseTime(task.endTime);
      remindStart = task.remindStart;
      remindEnd = task.remindEnd;
      repeatInterval = task.repeatIntervalMinutes;
      repeatIntervalController.text = '$repeatInterval';
      repeatCount = task.repeatCount;
    } else {
      estimated.text = '30';
    }
  }

  @override
  void dispose() {
    title.dispose(); description.dispose(); subtasks.dispose(); estimated.dispose(); deadlineController.dispose(); repeatIntervalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.existing == null ? 'إضافة مهمة' : 'تعديل المهمة'),
        content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'اسم المهمة *')),
          TextField(controller: description, decoration: const InputDecoration(labelText: 'وصف أو ملاحظات'), maxLines: 2),
          const SizedBox(height: 8),
          DropdownButtonFormField<int?>(
            value: categoryId,
            decoration: const InputDecoration(labelText: 'التصنيف'),
            items: [const DropdownMenuItem<int?>(value: null, child: Text('بدون تصنيف')), ...widget.store.categories.map((c) => DropdownMenuItem<int?>(value: c.id, child: Text(c.name)))],
            onChanged: (v) => setState(() => categoryId = v),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<int?>(
            value: goalId,
            decoration: const InputDecoration(labelText: 'الهدف المرتبط (اختياري)'),
            items: [const DropdownMenuItem<int?>(value: null, child: Text('بدون هدف')), ...widget.store.goals.map((g) => DropdownMenuItem<int?>(value: g.id, child: Text(g.title)))],
            onChanged: (v) => setState(() => goalId = v),
          ),
          const SizedBox(height: 12),
          const Text('الأولوية حسب مصفوفة أيزنهاور', style: TextStyle(fontWeight: FontWeight.bold)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('مهمة'), subtitle: const Text('تؤثر بشكل مهم على أهدافك أو مسؤولياتك'), value: important, onChanged: (v) => setState(() => important = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('عاجلة'), subtitle: const Text('تحتاج إلى تنفيذ قريب أو لها موعد ضيق'), value: urgent, onChanged: (v) => setState(() => urgent = v)),
          const Divider(),
          DropdownButtonFormField<String>(
            value: scheduleType,
            decoration: const InputDecoration(labelText: 'طريقة الجدولة'),
            items: const [DropdownMenuItem(value: 'flexible', child: Text('مهمة مرنة – بدون فترة محجوزة')), DropdownMenuItem(value: 'block', child: Text('وقت ثابت – بداية ونهاية'))],
            onChanged: (v) => setState(() => scheduleType = v ?? 'flexible'),
          ),
          if (scheduleType == 'block') ...[
            Row(children: [Expanded(child: _TimeButton(label: 'بداية الوقت', value: startTime, onTap: () => _chooseTime(true))), const SizedBox(width: 8), Expanded(child: _TimeButton(label: 'نهاية الوقت', value: endTime, onTap: () => _chooseTime(false)))]),
          ] else ...[
            _TimeButton(label: 'وقت تذكير اختياري', value: startTime, onTap: () => _chooseTime(true)),
          ],
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: recurrence,
            decoration: const InputDecoration(labelText: 'التكرار'),
            items: const [
              DropdownMenuItem(value: 'daily', child: Text('يوميًا')),
              DropdownMenuItem(value: 'alternate', child: Text('يوم ويوم')),
              DropdownMenuItem(value: 'weekly', child: Text('يوم محدد من كل أسبوع')),
              DropdownMenuItem(value: 'selected_days', child: Text('أيام محددة من الأسبوع')),
              DropdownMenuItem(value: 'once', child: Text('مرة واحدة في تاريخ محدد')),
              DropdownMenuItem(value: 'monthly', child: Text('شهريًا في نفس رقم اليوم')),
            ],
            onChanged: (v) => setState(() => recurrence = v ?? 'daily'),
          ),
          if (recurrence == 'weekly' || recurrence == 'selected_days') ...[
            const SizedBox(height: 8),
            const Text('اختر الأيام'),
            Wrap(spacing: 4, children: List.generate(7, (i) {
              final day = i + 1;
              return FilterChip(label: Text(_weekdayName(day)), selected: weekdays.contains(day), onSelected: (v) => setState(() { if (v) { if (recurrence == 'weekly') weekdays = [day]; else weekdays.add(day); } else { weekdays.remove(day); } }));
            })),
          ],
          const SizedBox(height: 8),
          Row(children: [Expanded(child: OutlinedButton.icon(onPressed: () => _chooseDate(false), icon: const Icon(Icons.calendar_today), label: Text('بداية: ${_formatDate(startDate)}'))), const SizedBox(width: 8), Expanded(child: OutlinedButton.icon(onPressed: () => _chooseDate(true), icon: const Icon(Icons.event), label: Text(endDate == null ? 'نهاية اختيارية' : 'نهاية: ${_formatDate(endDate!)}')))]),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _chooseDeadline, icon: const Icon(Icons.flag_outlined), label: Text(deadline == null ? 'تحديد موعد نهائي اختياري' : 'الموعد النهائي: ${_formatDate(deadline!)}')),
          TextField(controller: estimated, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المدة المتوقعة بالدقائق')),
          const Divider(),
          const Text('التنبيهات', style: TextStyle(fontWeight: FontWeight.bold)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('تنبيه عند بداية المهمة'), value: remindStart, onChanged: (v) => setState(() => remindStart = v)),
          if (scheduleType == 'block')
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('تنبيه عند نهاية الوقت'), value: remindEnd, onChanged: (v) => setState(() => remindEnd = v)),
          TextField(
            controller: repeatIntervalController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'إعادة تنبيه عدم البدء بعد (بالدقائق)',
              hintText: 'مثال: 15 — اكتب 0 لإيقاف التكرار',
            ),
            onChanged: (value) => setState(() {
              repeatInterval = int.tryParse(value) ?? 0;
              if (repeatInterval > 0 && repeatCount == 0) repeatCount = 1;
              if (repeatInterval <= 0) repeatCount = 0;
            }),
          ),
          if (repeatInterval > 0) DropdownButtonFormField<int>(
            value: repeatCount == 0 ? 1 : repeatCount,
            decoration: const InputDecoration(labelText: 'عدد مرات إعادة التنبيه'),
            items: const [1, 2, 3, 4, 5].map((v) => DropdownMenuItem(value: v, child: Text('$v مرات'))).toList(),
            onChanged: (v) => setState(() => repeatCount = v ?? 1),
          ),
          const Divider(),
          TextField(controller: subtasks, maxLines: 4, decoration: const InputDecoration(labelText: 'المهام الفرعية – كل سطر خطوة', hintText: 'Retest Bugs\nExecute Test Cases\nCreate Feature File')),
        ]))),
        actions: [
          TextButton(onPressed: saving ? null : () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: saving ? null : _save, child: saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('حفظ المهمة')),
        ],
      );

  Future<void> _chooseDate(bool isEnd) async {
    final initial = isEnd ? (endDate ?? startDate) : startDate;
    final picked = await showDatePicker(context: context, initialDate: initial, firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (picked != null) setState(() { if (isEnd) endDate = picked; else startDate = picked; });
  }

  Future<void> _chooseDeadline() async {
    final picked = await showDatePicker(context: context, initialDate: deadline ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (picked != null) setState(() => deadline = picked);
  }

  Future<void> _chooseTime(bool isStart) async {
    final picked = await showTimePicker(context: context, initialTime: isStart ? (startTime ?? const TimeOfDay(hour: 9, minute: 0)) : (endTime ?? const TimeOfDay(hour: 10, minute: 0)));
    if (picked != null) setState(() { if (isStart) startTime = picked; else endTime = picked; });
  }

  Future<void> _save() async {
    final value = title.text.trim();
    if (value.isEmpty) return;
    if (endDate != null && endDate!.isBefore(DateTime(startDate.year, startDate.month, startDate.day))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تاريخ النهاية لازم يكون بعد تاريخ البداية.')));
      return;
    }
    if (scheduleType == 'block' && (startTime == null || endTime == null)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('حدد وقت البداية والنهاية للمهمة ذات الوقت الثابت.')));
      return;
    }
    if (scheduleType == 'block' && _timeMinutes(endTime!) <= _timeMinutes(startTime!)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('وقت النهاية لازم يكون بعد وقت البداية في نفس اليوم.')));
      return;
    }
    repeatInterval = int.tryParse(repeatIntervalController.text) ?? 0;
    if (repeatInterval < 0 || repeatInterval > 1440) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('فاصل التذكير لازم يكون من 0 إلى 1440 دقيقة.')));
      return;
    }
    if ((recurrence == 'weekly' || recurrence == 'selected_days') && weekdays.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اختار يومًا واحدًا على الأقل.')));
      return;
    }
    setState(() => saving = true);
    final task = PlannerTask(
      id: widget.existing?.id,
      title: value,
      description: description.text.trim(),
      categoryId: categoryId,
      goalId: goalId,
      important: important,
      urgent: urgent,
      scheduleType: scheduleType,
      recurrence: recurrence,
      weekdays: weekdays,
      startDate: dateKey(startDate),
      endDate: endDate == null ? null : dateKey(endDate!),
      startTime: _timeString(startTime),
      endTime: _timeString(endTime),
      deadline: deadline?.toIso8601String(),
      estimatedMinutes: int.tryParse(estimated.text) ?? 30,
      remindStart: remindStart,
      remindEnd: remindEnd,
      repeatIntervalMinutes: repeatInterval,
      repeatCount: repeatInterval == 0 ? 0 : repeatCount,
      subtasks: subtasks.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).map((s) => Subtask(id: null, title: s)).toList(),
    );
    await widget.store.saveTask(task);
    if (mounted) Navigator.pop(context);
  }

  int _timeMinutes(TimeOfDay t) => t.hour * 60 + t.minute;
  String? _timeString(TimeOfDay? t) => t == null ? null : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

class _TimeButton extends StatelessWidget {
  const _TimeButton({required this.label, required this.value, required this.onTap});
  final String label;
  final TimeOfDay? value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: OutlinedButton.icon(onPressed: onTap, icon: const Icon(Icons.schedule), label: Text(value == null ? label : '${value!.hour.toString().padLeft(2, '0')}:${value!.minute.toString().padLeft(2, '0')}')));
}

class GoalEditor extends StatefulWidget {
  const GoalEditor({super.key, required this.store, this.existing});
  final PlannerStore store;
  final Goal? existing;
  @override
  State<GoalEditor> createState() => _GoalEditorState();
}
class _GoalEditorState extends State<GoalEditor> {
  late final TextEditingController title;
  late final TextEditingController description;
  late final TextEditingController target;
  late final TextEditingController unit;
  late DateTime start;
  late DateTime end;
  @override
  void initState() {
    super.initState();
    final g = widget.existing;
    title = TextEditingController(text: g?.title ?? '');
    description = TextEditingController(text: g?.description ?? '');
    target = TextEditingController(text: g?.targetValue.toStringAsFixed(0) ?? '30');
    unit = TextEditingController(text: g?.unit ?? 'مرة');
    start = g == null ? DateTime.now() : DateTime.parse(g.startDate);
    end = g == null ? DateTime.now().add(const Duration(days: 30)) : DateTime.parse(g.endDate);
  }
  @override
  void dispose() { title.dispose(); description.dispose(); target.dispose(); unit.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.existing == null ? 'إضافة هدف' : 'تعديل هدف'),
    content: SizedBox(width: 500, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: title, decoration: const InputDecoration(labelText: 'اسم الهدف *')),
      TextField(controller: description, decoration: const InputDecoration(labelText: 'وصف وخطة التنفيذ'), maxLines: 2),
      TextField(controller: target, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'القيمة المستهدفة')),
      TextField(controller: unit, decoration: const InputDecoration(labelText: 'وحدة القياس (فيديو، صفحة، جزء...)')),
      OutlinedButton(onPressed: () => _pick(true), child: Text('تاريخ البداية: ${_formatDate(start)}')),
      OutlinedButton(onPressed: () => _pick(false), child: Text('تاريخ النهاية: ${_formatDate(end)}')),
    ]))),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(onPressed: _save, child: const Text('حفظ'))],
  );
  Future<void> _pick(bool isStart) async {
    final picked = await showDatePicker(context: context, initialDate: isStart ? start : end, firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (picked != null) setState(() { if (isStart) start = picked; else end = picked; });
  }
  Future<void> _save() async {
    if (title.text.trim().isEmpty || (double.tryParse(target.text) ?? 0) <= 0 || end.isBefore(start)) return;
    await widget.store.saveGoal(Goal(id: widget.existing?.id, title: title.text.trim(), description: description.text.trim(), startDate: dateKey(start), endDate: dateKey(end), targetValue: double.parse(target.text), currentValue: widget.existing?.currentValue ?? 0, unit: unit.text.trim().isEmpty ? 'مرة' : unit.text.trim()));
    if (mounted) Navigator.pop(context);
  }
}

class GoalProgressDialog extends StatefulWidget {
  const GoalProgressDialog({super.key, required this.store, required this.goal});
  final PlannerStore store;
  final Goal goal;
  @override
  State<GoalProgressDialog> createState() => _GoalProgressDialogState();
}
class _GoalProgressDialogState extends State<GoalProgressDialog> {
  final amount = TextEditingController(text: '1');
  final note = TextEditingController();
  @override
  void dispose() { amount.dispose(); note.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('تسجيل تقدم'),
    content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'الكمية المنجزة (${widget.goal.unit})')), TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظة اختيارية'))]),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(onPressed: () async {
      final value = double.tryParse(amount.text);
      if (value == null || value <= 0) return;
      await widget.store.addGoalProgress(widget.goal, value, note.text.trim());
      if (context.mounted) Navigator.pop(context);
    }, child: const Text('تسجيل'))],
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.trailing});
  final String title;
  final String? trailing;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 8, top: 4), child: Row(children: [Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)), const Spacer(), if (trailing != null) Text(trailing!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.black54))]));
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Card(elevation: 0, color: Colors.white, child: Padding(padding: const EdgeInsets.all(14), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.lightbulb_outline, color: Color(0xff237A57)), const SizedBox(width: 10), Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.black54)))])));
}

String _weekdayName(int day) => const {1: 'الاثنين', 2: 'الثلاثاء', 3: 'الأربعاء', 4: 'الخميس', 5: 'الجمعة', 6: 'السبت', 7: 'الأحد'}[day] ?? '';
int _weekdayForIndex(int start, int index) => ((start - 1 + index) % 7) + 1;
String _formatDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
TimeOfDay? _parseTime(String? value) {
  if (value == null) return null;
  final parts = value.split(':');
  if (parts.length != 2) return null;
  return TimeOfDay(hour: int.tryParse(parts[0]) ?? 9, minute: int.tryParse(parts[1]) ?? 0);
}
String _priorityText(PlannerTask t) {
  if (t.important && t.urgent) return 'مهم وعاجل';
  if (t.important) return 'مهم وغير عاجل';
  if (t.urgent) return 'غير مهم وعاجل';
  return 'غير مهم وغير عاجل';
}
Color _parseColor(String hex) {
  try { return Color(int.parse(hex.replaceFirst('#', '0xff'))); } catch (_) { return const Color(0xff23845B); }
}
