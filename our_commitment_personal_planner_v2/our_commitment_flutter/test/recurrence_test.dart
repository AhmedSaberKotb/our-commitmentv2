import 'package:flutter_test/flutter_test.dart';
import 'package:our_commitment/database.dart';
import 'package:our_commitment/models.dart';

void main() {
  group('task recurrence rules', () {
    final base = PlannerTask(title: 'Test', startDate: '2026-12-05');

    test('daily tasks are due on and after their start date', () {
      expect(isTaskDue(base, DateTime(2026, 12, 4)), isFalse);
      expect(isTaskDue(base, DateTime(2026, 12, 5)), isTrue);
      expect(isTaskDue(base, DateTime(2026, 12, 6)), isTrue);
    });

    test('alternate-day tasks use their start date as the anchor', () {
      final task = PlannerTask(title: 'Alternate', startDate: '2026-12-05', recurrence: 'alternate');
      expect(isTaskDue(task, DateTime(2026, 12, 5)), isTrue);
      expect(isTaskDue(task, DateTime(2026, 12, 6)), isFalse);
      expect(isTaskDue(task, DateTime(2026, 12, 7)), isTrue);
      expect(isTaskDue(task, DateTime(2026, 12, 8)), isFalse);
    });

    test('weekly task appears only on selected weekday', () {
      final task = PlannerTask(title: 'Friday', startDate: '2026-12-01', recurrence: 'weekly', weekdays: [DateTime.friday]);
      expect(isTaskDue(task, DateTime(2026, 12, 4)), isTrue);
      expect(isTaskDue(task, DateTime(2026, 12, 5)), isFalse);
    });

    test('one-time task appears only on the selected date', () {
      final task = PlannerTask(title: 'One time', startDate: '2026-12-15', recurrence: 'once');
      expect(isTaskDue(task, DateTime(2026, 12, 14)), isFalse);
      expect(isTaskDue(task, DateTime(2026, 12, 15)), isTrue);
      expect(isTaskDue(task, DateTime(2026, 12, 16)), isFalse);
    });


    test('monthly task anchored on the 31st uses the last day in shorter months', () {
      final task = PlannerTask(title: 'Monthly', startDate: '2026-01-31', recurrence: 'monthly');
      expect(isTaskDue(task, DateTime(2026, 2, 28)), isTrue);
      expect(isTaskDue(task, DateTime(2026, 2, 27)), isFalse);
      expect(isTaskDue(task, DateTime(2026, 3, 31)), isTrue);
    });

    test('end date excludes the task after the selected period', () {
      final task = PlannerTask(title: 'Limited', startDate: '2026-12-01', endDate: '2026-12-10');
      expect(isTaskDue(task, DateTime(2026, 12, 10)), isTrue);
      expect(isTaskDue(task, DateTime(2026, 12, 11)), isFalse);
    });
  });
}
