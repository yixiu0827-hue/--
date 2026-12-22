import 'package:flutter_test/flutter_test.dart';
import 'package:jiba/boss_persona.dart';
import 'package:jiba/main.dart';
import 'package:jiba/memo_store.dart';

Memo _done(String completedAt, {String type = 'task'}) => Memo(
  title: '測試',
  content: '',
  category: '生活',
  priority: '中',
  dueDate: '',
  isCompleted: 1,
  createdAt: completedAt,
  memoType: type,
  completedAt: completedAt,
);

FocusRecord _focus(String time, int minutes) =>
    FocusRecord(DateTime.parse(time), minutes * 60);

void main() {
  // 2026-12-22 是週二，這週為 12/21（一）到 12/27（日）。
  WeeklyReport report(List<Memo> memos, [List<FocusRecord> focus = const []]) =>
      WeeklyReport.from(
        day: DateTime(2026, 12, 22, 21),
        memos: memos,
        focus: focus,
      );

  String comment(BossPersona persona, WeeklyReport r, {bool current = true}) =>
      weeklyComment(
        persona,
        r,
        isCurrentWeek: current,
      ).map((line) => line.text).join();

  test('只算這週一到週日完成的命令', () {
    final r = report([
      _done('2026-12-20T23:59:59.000'),
      _done('2026-12-21T00:00:00.000'),
      _done('2026-12-27T23:59:59.000'),
      _done('2026-12-28T00:00:00.000'),
      _done('2026-12-22T10:00:00.000', type: 'note'),
    ]);
    expect(r.doneByDay, [1, 0, 0, 0, 0, 0, 1]);
    expect(r.rangeLabel, '12/21 – 12/27');
  });

  test('最有效率的一天先比件數，再比專注時間', () {
    final r = report(
      [_done('2026-12-21T09:00:00.000'), _done('2026-12-23T09:00:00.000')],
      [_focus('2026-12-23T10:00:00.000', 25), _focus('2026-12-24T10:00:00.000', 90)],
    );
    expect(r.bestDay, 2);
    expect(r.activeDays, 3);
    expect(report([]).bestDay, isNull);
  });

  test('專注時間的寫法', () {
    expect(focusLabel(0), '0 分鐘');
    expect(focusLabel(45 * 60), '45 分鐘');
    expect(focusLabel(3600), '1 小時');
    expect(focusLabel(80 * 60 + 30), '1 小時 20 分');
  });

  test('只有一天有紀錄時，不說哪天效率最好', () {
    final oneDay = report([_done('2026-12-22T09:00:00.000')]);
    final twoDays = report([
      _done('2026-12-22T09:00:00.000'),
      _done('2026-12-22T10:00:00.000'),
      _done('2026-12-24T09:00:00.000'),
    ]);
    for (final persona in bossPersonas) {
      expect(comment(persona, oneDay), isNot(contains('週二')));
      expect(comment(persona, twoDays), contains('週二'));
      expect(comment(persona, report([])), isNot(contains('0')));
      expect(comment(persona, report([]), current: false), isNotEmpty);
    }
  });

  test('四組角色的點評都不同', () {
    final r = report([_done('2026-12-22T09:00:00.000')]);
    expect(bossPersonas.map((p) => comment(p, r)).toSet(), hasLength(4));
  });
}
