part of 'main.dart';

/// 命令頁的排序方式。置頂的命令一律排在最前面。
enum TaskSort {
  due('最近截止'),
  priority('優先程度'),
  newest('最新加入');

  final String label;
  const TaskSort(this.label);
}

/// 命令頁的截止時間篩選。
enum DueFilter {
  any('不限'),
  today('今天截止'),
  overdue('已逾期');

  final String label;
  const DueFilter(this.label);
}

/// 命令頁的排序與篩選。
class TaskListOptions {
  final TaskSort sort;
  final DueFilter due;

  const TaskListOptions({this.sort = TaskSort.due, this.due = DueFilter.any});

  TaskListOptions copyWith({TaskSort? sort, DueFilter? due}) =>
      TaskListOptions(sort: sort ?? this.sort, due: due ?? this.due);

  /// 再選一次同一個篩選就取消。
  TaskListOptions toggleDue(DueFilter value) =>
      copyWith(due: due == value ? DueFilter.any : value);

  bool matches(Memo m, {DateTime? now}) {
    final current = now ?? DateTime.now();
    return switch (due) {
      DueFilter.any => true,
      DueFilter.today => dueDayOf(m.dueDate) == ymd(current),
      DueFilter.overdue =>
        m.isCompleted == 0 && isDueOverdue(m.dueDate, now: current),
    };
  }
}

/// 只有日期的期限算到當天結束；沒有期限的排在最後。
String _dueSortKey(Memo m) {
  if (m.dueDate.isEmpty) return '9999-99-99';
  return m.dueDate.length <= 10 ? '${m.dueDate}T23:59:59.999' : m.dueDate;
}

int compareTasks(Memo a, Memo b, [TaskSort sort = TaskSort.due]) {
  if (a.isPinned != b.isPinned) return b.isPinned - a.isPinned;

  final byPriority = priorityRank(a.priority)
      .compareTo(priorityRank(b.priority));
  final byNewest = b.createdAt.compareTo(a.createdAt);
  final byDue = _dueSortKey(a).compareTo(_dueSortKey(b));

  final order = switch (sort) {
    TaskSort.due => [byDue, byPriority, byNewest],
    TaskSort.priority => [byPriority, byDue, byNewest],
    TaskSort.newest => [byNewest],
  };
  return order.firstWhere((c) => c != 0, orElse: () => 0);
}

/// 舊資料可能沒有完成時間，改用建立時間。
DateTime? _completedTime(Memo m) =>
    DateTime.tryParse(m.completedAt ?? '') ?? DateTime.tryParse(m.createdAt);

/// 最近完成的在前。
int compareCompleted(Memo a, Memo b) {
  final oldest = DateTime(0);
  return (_completedTime(b) ?? oldest).compareTo(_completedTime(a) ?? oldest);
}

/// 完成超過 30 天的命令，在「已完成」裡會先收起來，資料不會刪除。
bool isOldCompleted(Memo m, DateTime now) =>
    _completedTime(m)?.isBefore(now.subtract(const Duration(days: 30))) ??
    false;

/// 命令頁右上的小選單。按鈕顯示目前的排序；套用篩選時改顯示篩選名稱。
class TaskOptionsMenu extends StatelessWidget {
  final TaskListOptions options;
  final ValueChanged<TaskListOptions> onChanged;

  const TaskOptionsMenu({
    super.key,
    required this.options,
    required this.onChanged,
  });

  PopupMenuItem<TaskListOptions> _item(
    String label,
    bool selected,
    TaskListOptions value,
  ) => PopupMenuItem(
    value: value,
    height: 44,
    child: Semantics(
      selected: selected,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: sans(14, c: selected ? JC.gold : JC.ivory),
            ),
          ),
          if (selected) Icon(Icons.check_rounded, size: 18, color: JC.gold),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final filtered = options.due != DueFilter.any;
    final color = filtered ? JC.gold : JC.muted;
    return PopupMenuButton<TaskListOptions>(
      tooltip: '排序與篩選',
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 168),
      color: JC.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: JC.line),
      ),
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final sort in TaskSort.values)
          _item(sort.label, options.sort == sort, options.copyWith(sort: sort)),
        const PopupMenuDivider(),
        for (final due in const [DueFilter.today, DueFilter.overdue])
          _item('只看${due.label}', options.due == due, options.toggleDue(due)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              filtered ? options.due.label : options.sort.label,
              style: sans(13, c: color),
            ),
            Icon(Icons.expand_more_rounded, size: 18, color: color),
          ],
        ),
      ),
    );
  }
}
