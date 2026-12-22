import 'package:flutter_test/flutter_test.dart';
import 'package:jiba/main.dart';
import 'package:jiba/memo_store.dart';

void main() {
  final now = DateTime(2026, 12, 22, 21);

  Memo task(
    String title, {
    String due = '',
    String priority = '中',
    String created = '2026-12-01T08:00:00.000',
    bool done = false,
    String? completed,
    bool pinned = false,
  }) => Memo(
    title: title,
    content: '',
    category: '生活',
    priority: priority,
    dueDate: due,
    isCompleted: done ? 1 : 0,
    createdAt: created,
    completedAt: completed,
    memoType: 'task',
    isPinned: pinned ? 1 : 0,
  );

  List<String> sorted(List<Memo> list, TaskSort sort) => ([
    ...list,
  ]..sort((a, b) => compareTasks(a, b, sort))).map((m) => m.title).toList();

  List<String> filtered(List<Memo> list, TaskListOptions options) => list
      .where((m) => options.matches(m, now: now))
      .map((m) => m.title)
      .toList();

  test('三種排序，置頂永遠在前', () {
    final list = [
      task('沒期限', priority: '高', created: '2026-12-05T08:00:00.000'),
      task('明天', due: '2026-12-23T09:00:00.000', priority: '低'),
      task('今天整天', due: '2026-12-22', created: '2026-12-03T08:00:00.000'),
      task(
        '今晚',
        due: '2026-12-22T22:00:00.000',
        created: '2026-12-04T08:00:00.000',
      ),
      task('置頂', due: '2026-12-30', priority: '低', pinned: true),
    ];
    expect(sorted(list, TaskSort.due), ['置頂', '今晚', '今天整天', '明天', '沒期限']);
    expect(sorted(list, TaskSort.priority), ['置頂', '沒期限', '今晚', '今天整天', '明天']);
    expect(sorted(list, TaskSort.newest), ['置頂', '沒期限', '今晚', '今天整天', '明天']);
  });

  test('已完成的命令，最近完成的在前，超過 30 天算舊的', () {
    final list = [
      task('沒有完成時間', done: true, created: '2026-10-01T08:00:00.000'),
      task('31 天前', done: true, completed: '2026-11-21T20:00:00.000'),
      task('剛好 30 天', done: true, completed: '2026-11-22T21:00:00.000'),
      task('昨天', done: true, completed: '2026-12-21T09:00:00.000'),
    ]..sort(compareCompleted);
    expect(list.map((m) => m.title), ['昨天', '剛好 30 天', '31 天前', '沒有完成時間']);
    expect(list.map((m) => isOldCompleted(m, now)), [false, false, true, true]);
  });

  test('截止時間篩選，再選一次就取消', () {
    final list = [
      task('昨天', due: '2026-12-21'),
      task('昨天已完成', due: '2026-12-21', done: true),
      task('今早', due: '2026-12-22T09:00:00.000'),
      task('今天', due: '2026-12-22'),
      task('明天', due: '2026-12-23'),
      task('沒期限'),
    ];
    const options = TaskListOptions(sort: TaskSort.newest);
    final today = options.toggleDue(DueFilter.today);
    final overdue = today.toggleDue(DueFilter.overdue);
    expect(filtered(list, options).length, 6);
    expect(filtered(list, today), ['今早', '今天']);
    expect(filtered(list, overdue), ['昨天', '今早']);
    expect(overdue.toggleDue(DueFilter.overdue).due, DueFilter.any);
    expect(overdue.sort, TaskSort.newest);
  });
}
