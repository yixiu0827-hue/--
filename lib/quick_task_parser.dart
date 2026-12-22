/// 一句話新增任務：用規則把「明天下午三點交資料庫作業」拆成
/// 標題、分類和截止時間。全部在手機上計算，不需要網路或 AI。
class QuickTask {
  final String title;

  /// 分類名稱；句子裡沒有線索時為 null。
  final String? category;

  /// 截止時間；句子裡沒有日期或時間時為 null。
  final DateTime? due;

  /// 句子裡有沒有寫幾點。沒有寫時，[due] 會是當天 23:59。
  final bool hasTime;

  const QuickTask({
    required this.title,
    this.category,
    this.due,
    this.hasTime = false,
  });
}

// 一到三個字的中文數字，或阿拉伯數字。
const _num = r'(?:\d{1,2}|[零一二兩三四五六七八九十]{1,3})';
const _period = '凌晨|清晨|早上|上午|中午|下午|傍晚|晚上|半夜';

int? _toInt(String? text) {
  if (text == null) return null;
  final digits = int.tryParse(text);
  if (digits != null) return digits;
  const values = {
    '零': 0, '一': 1, '二': 2, '兩': 2, '三': 3, '四': 4, //
    '五': 5, '六': 6, '七': 7, '八': 8, '九': 9,
  };
  final ten = text.indexOf('十');
  if (ten < 0) {
    var value = 0;
    for (final char in text.split('')) {
      value = value * 10 + values[char]!;
    }
    return value;
  }
  if (ten > 1 || text.length - ten > 2 || text.lastIndexOf('十') != ten) {
    return null;
  }
  final tens = ten == 0 ? 1 : values[text[0]]!;
  final ones = ten == text.length - 1 ? 0 : values[text[ten + 1]]!;
  return tens * 10 + ones;
}

/// 全形數字與符號換成半形。每個字只換一個字，位置不會改變。
String _normalize(String text) => String.fromCharCodes(
  text.runes.expand((rune) {
    if (rune >= 0xFF10 && rune <= 0xFF19) return [rune - 0xFF10 + 0x30];
    if (rune == 0xFF1A) return [0x3A];
    if (rune == 0xFF0F) return [0x2F];
    return String.fromCharCode(rune).codeUnits;
  }),
);

class _Span {
  final int start;
  final int end;
  const _Span(this.start, this.end);
}

class _DateHit {
  final DateTime day;
  final _Span span;

  /// 「今晚」「明早」這類寫法同時帶有時段。
  final String? period;

  /// 沒有寫明是哪一天（例如只寫「週三」），時間已過就往後推。
  final int rollDays;
  const _DateHit(this.day, this.span, {this.period, this.rollDays = 0});
}

DateTime? _validDate(int year, int month, int day) {
  final date = DateTime(year, month, day);
  return date.month == month && date.day == day ? date : null;
}

_DateHit? _findDate(String s, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  DateTime plus(int days) =>
      DateTime(today.year, today.month, today.day + days);
  _Span span(RegExpMatch m) => _Span(m.start, m.end);

  // 2026/12/25、2026-12-25、2026年12月25日
  var m = RegExp(r'(\d{4})\s*[/\-.年]\s*(\d{1,2})\s*[/\-.月]\s*(\d{1,2})\s*[日號]?')
      .firstMatch(s);
  if (m != null) {
    final date = _validDate(
      int.parse(m[1]!),
      int.parse(m[2]!),
      int.parse(m[3]!),
    );
    if (date != null) return _DateHit(date, span(m));
  }

  // 下個月5號、這個月20號
  m = RegExp('(下個?月|這個?月|本月)\\s*($_num)\\s*[日號]').firstMatch(s);
  if (m != null) {
    final offset = m[1]!.startsWith('下') ? 1 : 0;
    final first = DateTime(now.year, now.month + offset);
    final date = _validDate(first.year, first.month, _toInt(m[2]) ?? 0);
    if (date != null) return _DateHit(date, span(m));
  }

  // 12月25日、十二月二十五號
  m = RegExp('($_num)\\s*月\\s*($_num)\\s*[日號]?').firstMatch(s);
  // 12/25；後面接量詞時是分數，例如「讀完1/2本」。
  m ??= RegExp(r'(?<![\d/])(\d{1,2})/(\d{1,2})(?![\d/])(?!\s*[本章份頁的])')
      .firstMatch(s);
  if (m != null) {
    final month = _toInt(m[1]) ?? 0;
    final day = _toInt(m[2]) ?? 0;
    var date = _validDate(now.year, month, day);
    if (date == null || date.isBefore(today)) {
      date = _validDate(now.year + 1, month, day) ?? date;
    }
    if (date != null) return _DateHit(date, span(m));
  }

  // 月底、下個月底
  m = RegExp('(下個?月|這個?月|本月)?月?底(?![下部層片薪])').firstMatch(s);
  if (m != null && m[0]!.contains('月')) {
    final offset = (m[1] ?? '').startsWith('下') ? 1 : 0;
    return _DateHit(DateTime(now.year, now.month + offset + 1, 0), span(m));
  }

  // 3天後、兩週後、一個月後
  m = RegExp('($_num)\\s*(天|日|週|周|個?星期|個?禮拜|個月)\\s*(?:之後|以後|後)').firstMatch(s);
  if (m != null) {
    final count = _toInt(m[1]);
    if (count != null) {
      final unit = m[2]!;
      if (unit == '個月') {
        final last = DateTime(now.year, now.month + count + 1, 0).day;
        final day = now.day > last ? last : now.day;
        return _DateHit(DateTime(now.year, now.month + count, day), span(m));
      }
      final days = unit == '天' || unit == '日' ? count : count * 7;
      return _DateHit(plus(days), span(m));
    }
  }

  // 下週三、這星期五、禮拜天、週末
  m = RegExp(r'(每個?)?(下下個?|下個?|這個?|本)?(?:週|周|星期|禮拜)([一二三四五六日天末])')
      .firstMatch(s);
  if (m != null) {
    final weekday = m[3] == '末'
        ? 6
        : m[3] == '天'
        ? 7
        : '一二三四五六日'.indexOf(m[3]!) + 1;
    final prefix = m[2] ?? '';
    final distance = weekday - now.weekday;
    if (prefix.startsWith('下下')) return _DateHit(plus(distance + 14), span(m));
    if (prefix.startsWith('下')) return _DateHit(plus(distance + 7), span(m));
    if (prefix.isNotEmpty) return _DateHit(plus(distance), span(m));
    // 「每週三」還不能自動重複，所以把文字留在標題，只排最近一次。
    return _DateHit(
      plus(distance < 0 ? distance + 7 : distance),
      m[1] == null ? span(m) : _Span(m.start, m.start),
      rollDays: 7,
    );
  }

  // 今天、明晚、後天；「以後天天」不是日期。
  m = RegExp(r'大後天|(?<!以)後天(?!天)|[今明][天日晚早]').firstMatch(s);
  if (m != null) {
    final word = m[0]!;
    final days = word == '大後天'
        ? 3
        : word == '後天'
        ? 2
        : word.startsWith('明')
        ? 1
        : 0;
    final period = word.endsWith('晚')
        ? '晚上'
        : word.endsWith('早')
        ? '早上'
        : null;
    return _DateHit(plus(days), span(m), period: period);
  }

  // 25號；「3號線」「5號公車」不是日期。
  m = RegExp('(?<![第\\d])($_num)\\s*號(?!線|公車|出口|門|桌|餐|房|教室|球|隊|樓|店|電池)')
      .firstMatch(s);
  if (m != null) {
    final day = _toInt(m[1]) ?? 0;
    for (var offset = 0; offset < 3 && day >= 1 && day <= 31; offset++) {
      final first = DateTime(now.year, now.month + offset);
      final date = _validDate(first.year, first.month, day);
      if (date != null && !date.isBefore(today)) return _DateHit(date, span(m));
    }
  }
  return null;
}

class _TimeHit {
  final int hour;
  final int minute;
  final String? period;
  final _Span span;
  const _TimeHit(this.hour, this.minute, this.period, this.span);
}

_TimeHit? _findTime(String s, _DateHit? date) {
  final pattern = RegExp(
    '($_period)?\\s*(?:(\\d{1,2}):(\\d{2})|'
    '($_num)\\s*點(?:鐘|整|(半)|(一刻)|(三刻)|($_num)分?)?)',
  );
  for (final m in pattern.allMatches(s)) {
    final period = m[1];
    final chinese = m[4] != null;
    final hour = _toInt(m[2] ?? m[4]);
    final minute = m[5] != null
        ? 30
        : m[6] != null
        ? 15
        : m[7] != null
        ? 45
        : _toInt(m[3] ?? m[8]) ?? 0;
    if (hour == null || hour > 24 || minute > 59) continue;
    if (chinese && period == null) {
      // 「整理三點建議」「買一點水果」說的是數量，不是時間。
      final rest = s.substring(m.end);
      if (RegExp('^(建議|心得|重點|理由|原因|注意|結論|想法|改進|特色|優點|缺點|意見)').hasMatch(rest)) {
        continue;
      }
      final nextToDate =
          date != null &&
          date.span.end <= m.start &&
          s.substring(date.span.end, m.start).trim().isEmpty;
      final exact = !RegExp(r'點$').hasMatch(m[0]!);
      final deadline = RegExp('^(之前|以前|前|截止)').hasMatch(rest);
      if (m[4] == '一' && !nextToDate && !exact && !deadline) continue;
    }
    return _TimeHit(hour, minute, period, _Span(m.start, m.end));
  }
  // 只寫時段時用常見的時間，之後可以在畫面上改。
  final m = RegExp(_period).firstMatch(s);
  if (m != null) {
    const defaults = {
      '凌晨': 1, '清晨': 6, '早上': 9, '上午': 10, '中午': 12, //
      '下午': 15, '傍晚': 18, '晚上': 20, '半夜': 23,
    };
    return _TimeHit(defaults[m[0]]!, 0, null, _Span(m.start, m.end));
  }
  return null;
}

/// 依時段換成 24 小時制。結果可能是 24 以上，代表隔天凌晨。
int _to24Hour(int hour, String? period) {
  switch (period) {
    case '凌晨':
    case '清晨':
    case '早上':
    case '上午':
      return hour == 12 && period == '凌晨' ? 0 : hour;
    case '中午':
      return hour < 10 ? hour + 12 : hour;
    case '下午':
    case '傍晚':
      return hour < 12 ? hour + 12 : hour;
    case '晚上':
    case '半夜':
      if (hour == 12) return 24;
      if (hour < 5) return hour + 24;
      return hour < 12 ? hour + 12 : hour;
  }
  // 沒寫上午或下午時，1 到 6 點當成下午。
  return hour >= 1 && hour <= 6 ? hour + 12 : hour;
}

const _categoryWords = {
  '學業': [
    '作業', '報告', '考試', '期中', '期末', '小考', '上課', '老師', '教授', //
    '課程', '論文', '專題', '讀書', '複習', '預習', '背單字', '單字', '習題',
    '講義', '實驗', '選課', '學校', '社團', '筆記', '資料庫', '程式',
  ],
  '工作': [
    '會議', '開會', '客戶', '主管', '老闆', '同事', '上班', '面試', '提案', //
    '合約', '專案', '出差', '履歷', '加班', '打工', '排班', '報價', '廠商',
    '薪水', '請假',
  ],
  '生活': [
    '買', '繳', '電費', '水費', '房租', '帳單', '醫生', '牙醫', '看診', '回診', //
    '運動', '健身', '跑步', '洗衣', '打掃', '倒垃圾', '吃飯', '聚餐', '生日',
    '電影', '包裹', '取貨', '剪頭髮', '媽媽', '爸爸', '家人', '朋友', '旅行',
    '訂位', '訂票', '超市', '寄信', '約會', '晚餐', '午餐', '早餐',
  ],
  '靈感': ['靈感', '點子', '構想', '想法', '創意', '發想'],
};

String? _guessCategory(String text) {
  String? best;
  var bestScore = 0;
  _categoryWords.forEach((category, words) {
    final score = words.where(text.contains).length;
    if (score > bestScore) {
      best = category;
      bestScore = score;
    }
  });
  return best;
}

String _cleanTitle(String source, List<_Span> spans) {
  final sorted = [...spans]..sort((a, b) => a.start.compareTo(b.start));
  final buffer = StringBuffer();
  var position = 0;
  for (final span in sorted) {
    if (span.end <= position || span.start == span.end) continue;
    var before = source.substring(position, span.start);
    // 「作業截止日是12/25」「作業在明天交」
    before = before.replaceFirst(
      RegExp(r'\s*(?:(?:截止|到期)(?:日期|時間|日)?|期限)\s*(?:是|為|:|：)?\s*$|(?:在|於)\s*$'),
      '',
    );
    buffer.write(before);
    position = span.end;
    // 「三點前」「三點到五點」「明天截止」
    final after = RegExp(
      '^\\s*(?:(?:到|至|~|-)\\s*(?:$_period)?\\s*(?:\\d{1,2}:\\d{2}|$_num\\s*點半?))?'
      '\\s*(?:之前|以前|前(?!往|進|面|輩|端)|截止|到期)?\\s*',
    ).firstMatch(source.substring(position));
    position += after?.end ?? 0;
  }
  buffer.write(source.substring(position));

  const edge = r'[\s,，、。.;；:：!！]+';
  return buffer
      .toString()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp('^$edge'), '')
      .replaceFirst(RegExp(r'^(?:請)?(?:提醒我|幫我記得?|記得|別忘了|不要忘記)\s*'), '')
      .replaceFirst(RegExp(r'^(?:我)?(?:需要|必須|要(?!求|點|害))\s*'), '')
      .replaceFirst(RegExp('$edge\$'), '')
      .trim();
}

QuickTask parseQuickTask(String input, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final source = input.trim();
  final s = _normalize(source);

  // 30分鐘後、兩小時後、半小時後
  final relative = RegExp(
    '(?:(半)個?|($_num|\\d{3})\\s*個?(半)?)\\s*(小時|鐘頭|分鐘)\\s*(?:之後|以後|後)',
  ).firstMatch(s);
  if (relative != null) {
    final count = relative[1] != null
        ? 0
        : int.tryParse(relative[2]!) ?? _toInt(relative[2]);
    if (count != null) {
      final half = relative[1] != null || relative[3] != null;
      final minutes = relative[4] == '分鐘'
          ? count
          : count * 60 + (half ? 30 : 0);
      final due = current.add(Duration(minutes: minutes));
      final title = _cleanTitle(source, [_Span(relative.start, relative.end)]);
      return QuickTask(
        title: title,
        category: _guessCategory(title),
        due: DateTime(due.year, due.month, due.day, due.hour, due.minute),
        hasTime: true,
      );
    }
  }

  final date = _findDate(s, current);
  final time = _findTime(s, date);
  DateTime? due;
  if (date != null || time != null) {
    final day = date?.day ?? DateTime(current.year, current.month, current.day);
    if (time == null) {
      final period = date!.period;
      due = DateTime(
        day.year,
        day.month,
        day.day,
        period == '晚上'
            ? 20
            : period == '早上'
            ? 9
            : 23,
        period == null ? 59 : 0,
      );
    } else {
      final period = time.period ?? date?.period;
      DateTime at(int hour, [int days = 0]) =>
          DateTime(day.year, day.month, day.day + days, hour, time.minute);
      due = at(_to24Hour(time.hour, period));
      // 沒寫上午或下午，而早上已經過了，就當成晚上，例如「今天八點」。
      if (!due.isAfter(current) && period == null && due.hour < 12) {
        final evening = at(due.hour + 12);
        if (evening.isAfter(current)) due = evening;
      }
      if (!due.isAfter(current)) {
        final roll = date == null ? 1 : date.rollDays;
        if (roll > 0) due = at(_to24Hour(time.hour, period), roll);
      }
    }
  }

  final title = _cleanTitle(source, [
    if (date != null) date.span,
    if (time != null) time.span,
  ]);
  return QuickTask(
    title: title,
    category: _guessCategory(title),
    due: due,
    hasTime: time != null || date?.period != null,
  );
}
