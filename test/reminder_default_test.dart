import 'package:flutter_test/flutter_test.dart';
import 'package:jiba/main.dart';

void main() {
  test('依剩餘時間選預設通知', () {
    final now = DateTime(2026, 12, 22, 21);
    Set<int> after(Duration left) =>
        defaultReminders(now.add(left), now: now);
    expect(after(const Duration(days: 2)), {1440, 60});
    expect(after(const Duration(hours: 5)), {60});
    expect(after(const Duration(minutes: 30)), {10});
    expect(after(const Duration(minutes: 5)), {0});
    expect(after(const Duration(minutes: -5)), isEmpty);
    expect(defaultReminders(null, now: now), isEmpty);
  });
}
