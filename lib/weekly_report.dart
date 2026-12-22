part of 'main.dart';

// ============================================================
//  WEEKLY REPORT — 角色週報
//
//  從已完成的命令與專注紀錄算出一週（週一到週日）的成果，
//  再由目前的角色點評。
// ============================================================

const _weekdayNames = ['週一', '週二', '週三', '週四', '週五', '週六', '週日'];

/// 這一天所在那週的週一零點。
DateTime weekStartOf(DateTime day) =>
    DateTime(day.year, day.month, day.day - day.weekday + 1);

DateTime _addDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

String focusLabel(int seconds) {
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '$minutes 分鐘';
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60} 小時' : '${minutes ~/ 60} 小時 $rest 分';
}

class WeeklyReport {
  final DateTime start;

  /// 週一到週日，每天完成的命令數與專注秒數。
  final List<int> doneByDay;
  final List<int> focusByDay;

  const WeeklyReport({
    required this.start,
    required this.doneByDay,
    required this.focusByDay,
  });

  factory WeeklyReport.from({
    required DateTime day,
    required Iterable<Memo> memos,
    required Iterable<FocusRecord> focus,
  }) {
    final start = weekStartOf(day);
    final end = _addDays(start, 7);
    final done = List.filled(7, 0);
    final seconds = List.filled(7, 0);
    bool inWeek(DateTime time) => !time.isBefore(start) && time.isBefore(end);

    for (final memo in memos) {
      if (kindOf(memo) != 'task' || memo.isCompleted != 1) continue;
      final time = DateTime.tryParse(memo.completedAt ?? '');
      if (time != null && inWeek(time)) done[time.weekday - 1]++;
    }
    for (final record in focus) {
      if (inWeek(record.completedAt)) {
        seconds[record.completedAt.weekday - 1] += record.seconds;
      }
    }
    return WeeklyReport(start: start, doneByDay: done, focusByDay: seconds);
  }

  int get done => doneByDay.fold(0, (sum, n) => sum + n);
  int get focusSeconds => focusByDay.fold(0, (sum, n) => sum + n);
  bool get isEmpty => done == 0 && focusSeconds == 0;

  int get activeDays => List.generate(
    7,
    (i) => i,
  ).where((i) => doneByDay[i] > 0 || focusByDay[i] > 0).length;

  /// 完成最多件的那天；件數相同時比專注時間。沒有紀錄時為 null。
  int? get bestDay {
    if (isEmpty) return null;
    var best = 0;
    for (var i = 1; i < 7; i++) {
      final more = doneByDay[i].compareTo(doneByDay[best]);
      if (more > 0 || (more == 0 && focusByDay[i] > focusByDay[best])) best = i;
    }
    return best;
  }

  String get rangeLabel {
    final end = _addDays(start, 6);
    return '${start.month}/${start.day} – ${end.month}/${end.day}';
  }

  String get summary => [
    if (done > 0) '完成 $done 件',
    if (focusSeconds > 0) '專注 ${focusLabel(focusSeconds)}',
  ].join(' · ');
}

/// 點評中的一句話。雙人角色會標出是誰說的。
class ReportLine {
  final String? speaker;
  final String text;

  const ReportLine(this.text, {this.speaker});
}

/// 依角色的語氣點評。資料少時不硬比「哪天最有效率」。
List<ReportLine> weeklyComment(
  BossPersona persona,
  WeeklyReport report, {
  required bool isCurrentWeek,
}) {
  final n = report.done;
  final focus = focusLabel(report.focusSeconds);
  final hasFocus = report.focusSeconds > 0;
  final day = report.activeDays >= 2 ? _weekdayNames[report.bestDay!] : null;

  // 依序為：沒有紀錄（本週、過去）、只有專注、1–2 件、3–6 件、7 件以上。
  String pick(List<String> lines) {
    if (report.isEmpty) return lines[isCurrentWeek ? 0 : 1];
    if (n == 0) return lines[2];
    return lines[n <= 2 ? 3 : (n <= 6 ? 4 : 5)];
  }

  switch (persona.id) {
    case 'bai':
      return [
        ReportLine(
          [
            pick([
              '這週還沒有紀錄，沒關係。等你準備好，我們從一件小事開始。',
              '這一週是空白的，也許你正需要休息。這樣也很好。',
              '你專注了 $focus，這些時間都不會白費。',
              '完成了 $n 件，每一件我都看見了，辛苦了。',
              '完成了 $n 件，步調剛剛好，你做得很好。',
              '完成了 $n 件，真的很了不起。記得也對自己好一點。',
            ]),
            if (day != null) '$day的你狀態最好，想做的事可以留給那天。',
            if (n > 0 && hasFocus) '還專注了 $focus，累了就歇一會兒。',
          ].join(),
        ),
      ];
    case 'pearl':
      return [
        ReportLine(
          pick([
            '這週的舞台還空著，就等你登場。',
            '這一週沒有演出，養足精神也是一種準備。',
            '你專注了 $focus，認真的樣子最有魅力。',
            '完成 $n 件，小小的亮相也很漂亮。',
            '完成 $n 件，這樣的表現很體面。',
            '完成 $n 件，全場的目光都該在你身上。',
          ]),
          speaker: '吳凱雯',
        ),
        if (report.isEmpty)
          ReportLine(
            isCurrentWeek ? '先完成一件，開場就有了。' : '下一場，我們再一起想個好點子。',
            speaker: '徐浩軒',
          )
        else if (day != null)
          ReportLine('$day最亮眼，重頭戲就排在那天。', speaker: '徐浩軒')
        else
          const ReportLine('有了第一個亮點，接下來就好發揮了。', speaker: '徐浩軒'),
      ];
    case 'sailor':
      return [
        ReportLine(
          pick([
            '這週還沒有進度，先排一件最簡單的吧。',
            '這一週沒有安排到事情，下次我們一起規劃。',
            '你專注了 $focus，接著把其中一件收尾就更好了。',
            '完成 $n 件，計畫已經動起來了。',
            '完成 $n 件，進度很穩，照計畫走就好。',
            '完成 $n 件，超出預期，可以留點空檔休息。',
          ]),
          speaker: '陳心瑀',
        ),
        if (report.isEmpty)
          ReportLine(
            isCurrentWeek ? '有了第一筆紀錄，我就能幫你分析。' : '沒有數據，我就先不下結論。',
            speaker: '林奕秀',
          )
        else if (day != null)
          ReportLine('數據顯示$day效率最高，難的任務適合放那天。', speaker: '林奕秀')
        else
          const ReportLine('目前只有一天的數據，再多幾天就能看出規律。', speaker: '林奕秀'),
      ];
    default:
      return [
        ReportLine(
          [
            pick([
              '這週還沒有紀錄。先完成一件，我再來點評。',
              '這一週沒有紀錄。過去了就算了，把下一件做好。',
              '專注了 $focus，時間有花下去。下一步，把事情收尾。',
              '完成 $n 件。不多，但做到了就算數。',
              '完成 $n 件，節奏很穩，照這樣繼續。',
              '完成 $n 件，做得不錯。該休息的時候也別硬撐。',
            ]),
            if (day != null) '$day效率最好，重要的事排在那天。',
            if (n > 0)
              hasFocus ? '專注了 $focus，看得出來你是認真的。' : '沒有專注紀錄，下次先給自己 25 分鐘。',
          ].join(),
        ),
      ];
  }
}

/// 首頁的週報入口。剛換週還沒有紀錄時，先帶使用者看上週的成果。
class WeeklyReportEntry extends StatelessWidget {
  final List<Memo> memos;
  final List<FocusRecord> focus;

  const WeeklyReportEntry({
    super.key,
    required this.memos,
    required this.focus,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    WeeklyReport reportOf(DateTime day) =>
        WeeklyReport.from(day: day, memos: memos, focus: focus);
    final current = reportOf(now);
    final last = reportOf(_addDays(now, -7));
    final showLast = current.isEmpty && !last.isEmpty;
    final shown = showLast ? last : current;

    return Semantics(
      button: true,
      child: Pressable(
        onTap: () => Navigator.of(context).push(
          fadeRoute<void>(
            WeeklyReportScreen(
              memos: List.of(memos),
              focus: List.of(focus),
              initialDay: shown.start,
            ),
            ms: 350,
          ),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
          decoration: cardBox(radius: 18),
          child: Row(
            children: [
              Icon(Icons.bar_chart_rounded, color: JC.gold, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('角色週報', style: sans(15)),
                    const SizedBox(height: 2),
                    Text(
                      shown.isEmpty
                          ? '這週還沒有紀錄'
                          : '${showLast ? '上週' : '本週'}${shown.summary}',
                      style: sans(12.5, c: JC.muted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: JC.muted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class WeeklyReportScreen extends StatefulWidget {
  final List<Memo> memos;
  final List<FocusRecord> focus;
  final DateTime initialDay;

  const WeeklyReportScreen({
    super.key,
    required this.memos,
    required this.focus,
    required this.initialDay,
  });

  @override
  State<WeeklyReportScreen> createState() => _WeeklyReportScreenState();
}

class _WeeklyReportScreenState extends State<WeeklyReportScreen> {
  late DateTime _start = weekStartOf(widget.initialDay);

  /// 最早有紀錄的那一週，再往前就不用翻了。
  late final DateTime _firstWeek = () {
    var first = weekStartOf(DateTime.now());
    for (final time in [
      for (final memo in widget.memos)
        if (kindOf(memo) == 'task' && memo.isCompleted == 1)
          ?DateTime.tryParse(memo.completedAt ?? ''),
      for (final record in widget.focus) record.completedAt,
    ]) {
      if (time.isBefore(first)) first = weekStartOf(time);
    }
    return first;
  }();

  WeeklyReport _reportOf(DateTime day) =>
      WeeklyReport.from(day: day, memos: widget.memos, focus: widget.focus);

  Widget _weekSwitcher(WeeklyReport report, DateTime thisWeek) {
    final lastWeek = _addDays(thisWeek, -7);
    final name = report.start == thisWeek
        ? '本週'
        : report.start == lastWeek
        ? '上週'
        : null;
    Widget arrow(IconData icon, String tip, bool enabled, int days) =>
        IconButton(
          tooltip: tip,
          onPressed: enabled
              ? () => setState(() => _start = _addDays(_start, days))
              : null,
          color: JC.gold,
          disabledColor: JC.a(JC.muted, 0.3),
          icon: Icon(icon),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        arrow(
          Icons.chevron_left_rounded,
          '前一週',
          _start.isAfter(_firstWeek),
          -7,
        ),
        SizedBox(
          width: 190,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              [?name, report.rangeLabel].join('　'),
              style: sans(14.5),
            ),
          ),
        ),
        arrow(
          Icons.chevron_right_rounded,
          '後一週',
          _start.isBefore(thisWeek),
          7,
        ),
      ],
    );
  }

  Widget _commentCard(WeeklyReport report, bool isCurrentWeek) {
    final lines = weeklyComment(
      activePersona,
      report,
      isCurrentWeek: isCurrentWeek,
    );
    return Container(
      decoration: cardBox(radius: 22),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 230,
            child: Stack(
              fit: StackFit.expand,
              children: [
                bossPicture(
                  asset: activePersona.reportPortrait,
                  alignment: Alignment(0, activePersona.isDuo ? -0.6 : -1),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.6, 1],
                      colors: [JC.a(JC.surface, 0), JC.surface],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$bossName・週報點評', style: sans(12.5, c: JC.gold)),
                for (final line in lines) ...[
                  const SizedBox(height: 8),
                  if (line.speaker != null)
                    Text(line.speaker!, style: sans(12.5, c: JC.muted)),
                  Text(line.text, style: serif(17, h: 1.55)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, String? before) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        decoration: cardBox(radius: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: sans(12.5, c: JC.muted)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: serif(22)),
            ),
            if (before != null) ...[
              const SizedBox(height: 3),
              Text(before, style: sans(12, c: JC.muted)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chartCard(WeeklyReport report) {
    // 一件都沒完成的週，改畫專注時間，圖才不會是空的。
    final showFocus = report.done == 0;
    final values = showFocus ? report.focusByDay : report.doneByDay;
    final peak = values.reduce(math.max);
    final best = report.activeDays >= 2 ? report.bestDay : null;

    Widget day(int i) {
      final value = values[i];
      final highlighted = i == best;
      return Expanded(
        child: Semantics(
          label:
              '${_weekdayNames[i]}，完成 ${report.doneByDay[i]} 件，'
              '專注 ${focusLabel(report.focusByDay[i])}',
          excludeSemantics: true,
          child: Column(
            children: [
              // 上方留白加長條固定是 88，數字才會貼著長條、底線也對齊。
              SizedBox(height: 88.0 * (peak - value) / peak),
              Text(
                value == 0 ? '' : '${showFocus ? value ~/ 60 : value}',
                style: sans(12.5, c: highlighted ? JC.ivory : JC.muted),
              ),
              const SizedBox(height: 4),
              Container(
                width: 20,
                height: 88.0 * value / peak,
                decoration: BoxDecoration(
                  color: highlighted || best == null
                      ? JC.gold
                      : JC.a(JC.gold, 0.42),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(4),
                  ),
                ),
              ),
              Container(height: 1, color: JC.line),
              const SizedBox(height: 7),
              Text(
                _weekdayNames[i].substring(1),
                style: sans(12, c: highlighted ? JC.gold : JC.muted),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
      decoration: cardBox(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(showFocus ? '每天專注幾分鐘' : '每天完成幾件', style: sans(14.5)),
          if (best != null) ...[
            const SizedBox(height: 3),
            Text(
              '${_weekdayNames[best]}最有效率：'
              '${[if (report.doneByDay[best] > 0) '完成 ${report.doneByDay[best]} 件', if (report.focusByDay[best] > 0) '專注 ${focusLabel(report.focusByDay[best])}'].join('、')}',
              style: sans(12.5, c: JC.muted),
            ),
          ],
          const SizedBox(height: 14),
          Row(children: List.generate(7, day)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final thisWeek = weekStartOf(DateTime.now());
    final isCurrentWeek = _start == thisWeek;
    final report = _reportOf(_start);
    final previous = _reportOf(_addDays(_start, -7));
    final before = isCurrentWeek ? '上週' : '前一週';

    return Scaffold(
      backgroundColor: JC.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.arrow_back_rounded, color: JC.ivory),
                  ),
                  Expanded(
                    child: Text(
                      '角色週報',
                      textAlign: TextAlign.center,
                      style: serif(19),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            _weekSwitcher(report, thisWeek),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  _commentCard(report, isCurrentWeek),
                  const SizedBox(height: 12),
                  if (report.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                      child: Text(
                        '完成命令，或專注滿 1 分鐘，就會記進當週的週報。',
                        textAlign: TextAlign.center,
                        style: sans(13, c: JC.muted, h: 1.5),
                      ),
                    )
                  else ...[
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _stat(
                            '完成命令',
                            '${report.done} 件',
                            previous.isEmpty
                                ? null
                                : '$before ${previous.done} 件',
                          ),
                          const SizedBox(width: 12),
                          _stat(
                            '專注時間',
                            focusLabel(report.focusSeconds),
                            previous.isEmpty
                                ? null
                                : '$before ${focusLabel(previous.focusSeconds)}',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _chartCard(report),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
