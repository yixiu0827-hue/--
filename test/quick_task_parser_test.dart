import 'package:flutter_test/flutter_test.dart';
import 'package:jiba/quick_task_parser.dart';

void main() {
  // 2026-12-22 是星期二，晚上 8:30。
  final evening = DateTime(2026, 12, 22, 20, 30);
  final morning = DateTime(2026, 12, 22, 10);

  void check(
    String input,
    String title,
    String? category,
    DateTime? due, {
    DateTime? now,
  }) {
    test(input, () {
      final result = parseQuickTask(input, now: now ?? evening);
      expect(result.title, title);
      expect(result.category, category);
      expect(result.due, due);
    });
  }

  DateTime d(int month, int day, [int hour = 23, int minute = 59]) =>
      DateTime(month < 12 ? 2027 : 2026, month, day, hour, minute);

  group('日期和時間', () {
    check('明天下午三點交資料庫作業', '交資料庫作業', '學業', d(12, 23, 15, 0));
    check('明天下午３：３０交資料庫作業', '交資料庫作業', '學業', d(12, 23, 15, 30));
    check('後天早上九點半跟客戶開會', '跟客戶開會', '工作', d(12, 24, 9, 30));
    check('今晚十點倒垃圾', '倒垃圾', '生活', d(12, 22, 22, 0));
    check('明晚看電影', '看電影', '生活', d(12, 23, 20, 0));
    check('下週三交報告', '交報告', '學業', d(12, 30));
    check('週一要考試', '考試', '學業', d(12, 28));
    check('禮拜天跟媽媽吃飯', '跟媽媽吃飯', '生活', d(12, 27));
    check('12/25 晚上七點聚餐', '聚餐', '生活', d(12, 25, 19, 0));
    check('1月5日期末考試', '期末考試', '學業', d(1, 5));
    check('十二月二十五號買禮物', '買禮物', '生活', d(12, 25));
    check('25號繳房租', '繳房租', '生活', d(12, 25));
    check('5號繳房租', '繳房租', '生活', d(1, 5));
    check('下個月10號回診', '回診', '生活', d(1, 10));
    check('月底前交專題', '交專題', '學業', d(12, 31));
    check('三天後交論文', '交論文', '學業', d(12, 25));
    check('兩週後面試', '面試', '工作', d(1, 5));
    check('半小時後洗衣服', '洗衣服', '生活', d(12, 22, 21, 0));
    check('兩個半小時後回電', '回電', null, d(12, 22, 23, 0));
    check('2027/3/1 選課', '選課', '學業', d(3, 1));
  });

  group('沒寫清楚時的判斷', () {
    check('明天三點開會', '開會', '工作', d(12, 23, 15, 0));
    check('八點開會', '開會', '工作', d(12, 22, 20, 0), now: morning);
    check('八點開會', '開會', '工作', d(12, 23, 8, 0));
    check('今天晚上12點前交作業', '交作業', '學業', d(12, 23, 0, 0));
    check('明天凌晨12點搶票', '搶票', null, d(12, 23, 0, 0));
    check('中午十二點吃飯', '吃飯', '生活', d(12, 23, 12, 0));
    check('週二早上八點上課', '上課', '學業', d(12, 29, 8, 0));
    check('下週一下午兩點到四點開會', '開會', '工作', d(12, 28, 14, 0));
  });

  group('標題', () {
    check('提醒我明天要交作業', '交作業', '學業', d(12, 23));
    check('資料庫作業，明天下午三點截止', '資料庫作業', '學業', d(12, 23, 15, 0));
    check('專題報告截止日是12/25', '專題報告', '學業', d(12, 25));
    check('跟小明三點開會', '跟小明開會', '工作', d(12, 22, 15, 0), now: morning);
    check('每週三交作業', '每週三交作業', '學業', d(12, 23));
    check('明天下午三點', '', null, d(12, 23, 15, 0));
    check('', '', null, null);
  });

  group('不是日期或時間', () {
    check('買一點水果', '買一點水果', '生活', null);
    check('整理三點建議', '整理三點建議', null, null);
    check('以後天天運動', '以後天天運動', '生活', null);
    check('搭3號線去學校', '搭3號線去學校', '學業', null);
    check('讀完1/2本小說', '讀完1/2本小說', null, null);
    check('要求退款', '要求退款', null, null);
  });
}
