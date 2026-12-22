import 'package:flutter_test/flutter_test.dart';
import 'package:jiba/main.dart';

void main() {
  final now = DateTime(2026, 12, 22, 21);

  test('距離截止的分鐘數', () {
    expect(minutesUntilDue('2026-12-22T21:10:00.000', now), 10);
    expect(minutesUntilDue('2026-12-22T21:00:30.000', now), 1);
    expect(minutesUntilDue('2026-12-22T20:59:00.000', now), isNull);
    expect(minutesUntilDue('2026-12-22', now), 180);
    expect(minutesUntilDue('', now), isNull);
  });

  test('建議的專注時間', () {
    const cases = {
      1: 5, 5: 5, 10: 5, 14: 5, 15: 15, 24: 15, 25: 25, 50: 25, 600: 25, //
    };
    cases.forEach((left, minutes) {
      expect(suggestedFocusMinutes(left), minutes, reason: '剩 $left 分鐘');
    });
    expect(suggestedFocusMinutes(null), 25);
  });
}
