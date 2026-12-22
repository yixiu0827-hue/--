part of 'main.dart';

/// 右下角的角色頭貼，點開後用一句話新增命令。
class QuickChatButton extends StatelessWidget {
  final VoidCallback onTap;
  const QuickChatButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '跟$bossName說一句話新增命令',
      child: Pressable(
        scale: 0.92,
        onTap: onTap,
        child: SizedBox(
          width: 60,
          height: 60,
          child: Stack(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: JC.a(Colors.black, JC.isDark ? 0.5 : 0.2),
                      blurRadius: 14,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: const BossAvatar(size: 58),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 23,
                  height: 23,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: JC.gold,
                    border: Border.all(color: JC.bg, width: 2),
                  ),
                  child: Icon(Icons.chat_rounded, size: 11, color: JC.bg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

typedef AddQuickTask = Future<bool> Function(
  QuickTask task, {
  required String priority,
  required List<int> reminders,
});

/// 從右下角展開對話視窗。
Future<void> showQuickChat(
  BuildContext context, {
  required AddQuickTask onAdd,
  required bool Function() remindersEnabled,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '關閉對話',
    barrierColor: JC.a(Colors.black, 0.45),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, __, ___) =>
        QuickChatPanel(onAdd: onAdd, remindersEnabled: remindersEnabled),
    transitionBuilder: (_, animation, __, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curve,
        child: ScaleTransition(
          scale: Tween(begin: 0.85, end: 1.0).animate(curve),
          alignment: Alignment.bottomRight,
          child: child,
        ),
      );
    },
  );
}

enum _CardState { waiting, editing, saving, added, replaced }

class _ChatEntry {
  final String text;
  final bool fromUser;
  QuickTask? task;
  String priority = '中';

  /// 截止前幾分鐘通知；空的代表不通知。
  Set<int> reminders = {};
  _CardState state = _CardState.waiting;
  _ChatEntry(this.text, {this.fromUser = false, this.task});
}

class QuickChatPanel extends StatefulWidget {
  final AddQuickTask onAdd;

  /// 設定裡的「截止提醒」是否開啟；手機拒絕通知權限時也會變成關閉。
  final bool Function() remindersEnabled;
  const QuickChatPanel({
    super.key,
    required this.onAdd,
    required this.remindersEnabled,
  });

  @override
  State<QuickChatPanel> createState() => _QuickChatPanelState();
}

class _QuickChatPanelState extends State<QuickChatPanel> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  late final List<_ChatEntry> _entries = [
    _ChatEntry(
      _line(
        gu: '說吧，有什麼事要我替你記住？',
        bai: '想到什麼就跟我說，我幫你記下來。',
        duo: '說一句話就好，我們幫你排進去。',
      ),
    ),
  ];

  String _line({
    required String gu,
    required String bai,
    required String duo,
  }) => activePersona.isDuo
      ? duo
      : activePersona.id == 'bai'
      ? bai
      : gu;

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _add(_ChatEntry entry) {
    setState(() => _entries.add(entry));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _send() {
    final text = _input.text.trim();
    _focus.requestFocus();
    if (text.isEmpty) return;
    _input.clear();
    _add(_ChatEntry(text, fromUser: true));

    var task = parseQuickTask(text);
    // 分兩句說也可以：先說「明天三點」，再說「交作業」，順序不拘。
    final last = _entries
        .where((e) => e.task != null && e.state == _CardState.waiting)
        .lastOrNull;
    final old = last?.task;
    if (old != null) {
      final needsTitle = task.title.isEmpty && old.title.isNotEmpty;
      final needsDue =
          old.title.isEmpty && task.due == null && task.title.isNotEmpty;
      if (needsTitle || needsDue) {
        task = QuickTask(
          title: needsTitle ? old.title : task.title,
          category: needsTitle ? old.category : task.category,
          due: task.due ?? old.due,
          hasTime: task.due == null ? old.hasTime : task.hasTime,
        );
        last!.state = _CardState.replaced;
      }
    }

    final String reply;
    if (task.title.isEmpty) {
      reply = _line(
        gu: '時間有了。要做什麼事？',
        bai: '時間我記下了，是要做什麼事呢？',
        duo: '時間收到了，要做什麼事呢？',
      );
    } else if (task.due == null) {
      reply = _line(
        gu: '沒說期限。可以直接新增，或告訴我時間。',
        bai: '還沒有截止時間，可以直接新增，也可以再告訴我。',
        duo: '還沒有截止時間，直接新增或補上時間都可以。',
      );
    } else {
      reply = _line(gu: '整理好了，確認一下。', bai: '我整理好了，這樣對嗎？', duo: '我們整理好了，你看看。');
    }
    final entry = _ChatEntry(reply, task: task);
    if (widget.remindersEnabled()) entry.reminders = defaultReminders(task.due);
    _add(entry);
  }

  Future<void> _confirm(_ChatEntry entry) async {
    setState(() => entry.state = _CardState.saving);
    final saved = await widget.onAdd(
      entry.task!,
      priority: entry.priority,
      reminders: entry.task!.due == null
          ? const []
          : (entry.reminders.toList()..sort()),
    );
    if (!mounted) return;
    final muted =
        saved &&
        entry.task!.due != null &&
        entry.reminders.isNotEmpty &&
        !widget.remindersEnabled();
    setState(() {
      entry.state = saved ? _CardState.added : _CardState.waiting;
      if (muted) entry.reminders = {};
    });
    _add(
      _ChatEntry(
        muted
            ? '已經新增了，但通知目前是關閉的，到時候沒辦法提醒你。可以到設定打開「截止提醒」。'
            : saved
            ? _line(
                gu: '已經替你記下來了。還有別的嗎？',
                bai: '已經幫你新增了。還有想記的嗎？',
                duo: '新增好了！還有要安排的嗎？',
              )
            : '剛剛沒有存好，請再按一次「直接新增」。',
      ),
    );
  }

  // 修改時收起鍵盤和訊息欄，讓整張卡片一次看得到。
  bool get _editing => _entries.any((e) => e.state == _CardState.editing);

  void _edit(_ChatEntry entry) {
    _focus.unfocus();
    setState(() {
      for (final other in _entries) {
        if (other.state == _CardState.editing) {
          other.state = _CardState.waiting;
        }
      }
      entry.state = _CardState.editing;
    });
  }

  Widget _row(IconData icon, String text, {bool strong = false}) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: JC.gold),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: sans(
              strong ? 15 : 13.5,
              h: 1.3,
              c: strong ? JC.ivory : JC.muted,
              w: strong ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _card(_ChatEntry entry) {
    final task = entry.task!;
    if (entry.state == _CardState.editing) {
      return _TaskEditCard(
        entry: entry,
        remindersEnabled: widget.remindersEnabled(),
        onCancel: () => setState(() => entry.state = _CardState.waiting),
        onSubmit: () => _confirm(entry),
      );
    }
    final waiting = entry.state == _CardState.waiting;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 7, 14, 14),
      decoration: cardBox(
        color: JC.a(JC.gold, 0.08),
        radius: 16,
        border: JC.a(JC.gold, 0.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _row(Icons.check_circle_outline_rounded, task.title, strong: true),
          _row(Icons.sell_outlined, task.category ?? '生活'),
          _row(Icons.event_rounded, _chatDueText(task.due)),
          if (entry.priority != '中')
            _row(Icons.flag_outlined, '${entry.priority}優先'),
          if (entry.reminders.isNotEmpty && task.due != null)
            _row(
              Icons.notifications_active_outlined,
              '${(entry.reminders.toList()..sort((a, b) => b - a)).map(_reminderLabel).join('、')}通知',
            ),
          const SizedBox(height: 12),
          if (entry.state == _CardState.added)
            Row(
              children: [
                Icon(Icons.check_rounded, size: 18, color: JC.jade),
                const SizedBox(width: 6),
                Text(
                  '已新增',
                  style: sans(13.5, c: JC.jade, w: FontWeight.w600),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: waiting ? () => _confirm(entry) : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: JC.gold,
                      foregroundColor: JC.bg,
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    child: Text(
                      '直接新增',
                      style: sans(14, c: JC.bg, w: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: waiting ? () => _edit(entry) : null,
                  style: TextButton.styleFrom(minimumSize: const Size(56, 44)),
                  child: Text('修改', style: sans(14, c: JC.gold)),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _bubble(_ChatEntry entry) {
    final mine = entry.fromUser;
    final showCard =
        entry.task != null &&
        entry.task!.title.isNotEmpty &&
        entry.state != _CardState.replaced;
    return Padding(
      padding: EdgeInsets.only(
        top: 12,
        left: mine ? 48 : 0,
        right: mine || entry.state == _CardState.editing ? 0 : 20,
      ),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: mine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: mine ? JC.ivory : JC.surface2,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(mine ? 16 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 16),
                ),
              ),
              child: Text(
                entry.text,
                style: sans(14.5, h: 1.45, c: mine ? JC.bg : JC.ivory),
              ),
            ),
            if (showCard) _card(entry),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.bottomRight,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400, maxHeight: 540),
            child: Material(
              color: JC.sheet,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: JC.a(JC.gold, 0.35)),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
                    child: Row(
                      children: [
                        const BossAvatar(size: 42),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                bossName,
                                style: sans(16, w: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                              Text('說一句話，幫你新增命令', style: sans(12, c: JC.muted)),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '關閉',
                          onPressed: () => Navigator.pop(context),
                          icon: Icon(Icons.close_rounded, color: JC.muted),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: JC.line),
                  Expanded(
                    // 捲出畫面時也要保留修改到一半的內容，所以不用 ListView。
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _entries.map(_bubble).toList(),
                      ),
                    ),
                  ),
                  if (!_editing) ...[
                    Divider(height: 1, color: JC.line),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _input,
                              focusNode: _focus,
                              autofocus: true,
                              style: sans(15, h: 1.4),
                              minLines: 1,
                              maxLines: 3,
                              keyboardType: TextInputType.text,
                              textInputAction: TextInputAction.send,
                              autocorrect: false,
                              enableSuggestions: false,
                              cursorColor: JC.crimson,
                              // 送出後保留鍵盤，方便接著說下一件。
                              onEditingComplete: () {},
                              onSubmitted: (_) => _send(),
                              decoration: InputDecoration(
                                hintText: '例如：明天下午三點交作業',
                                hintStyle: sans(14, c: JC.a(JC.muted, 0.75)),
                                filled: true,
                                fillColor: JC.surface2,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(22),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '送出',
                            onPressed: _send,
                            icon: Icon(Icons.send_rounded, color: JC.gold),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _chatDueText(DateTime? due) {
  if (due == null) return '沒有截止時間';
  const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  final clock =
      '${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}';
  return '${due.month}/${due.day}（${weekdays[due.weekday - 1]}）$clock';
}

/// 預設在前 1 天和前 1 小時通知；來不及的就不選，
/// 一小時內截止改成 10 分鐘前，十分鐘內截止改成截止時。
Set<int> defaultReminders(DateTime? due, {DateTime? now}) {
  if (due == null) return {};
  final left = due.difference(now ?? DateTime.now());
  bool inTime(int minutes) => left > Duration(minutes: minutes);
  final usual = {1440, 60}.where(inTime).toSet();
  if (usual.isNotEmpty) return usual;
  if (inTime(10)) return {10};
  return inTime(0) ? {0} : {};
}

String _reminderLabel(int minutes) {
  if (minutes == 0) return '截止時';
  if (minutes % 10080 == 0) return '${minutes ~/ 10080} 週前';
  if (minutes % 1440 == 0) return '${minutes ~/ 1440} 天前';
  if (minutes % 60 == 0) return '${minutes ~/ 60} 小時前';
  return '$minutes 分鐘前';
}

/// 對話裡的修改卡片：在原地改完，直接新增。
class _TaskEditCard extends StatefulWidget {
  final _ChatEntry entry;
  final bool remindersEnabled;
  final VoidCallback onCancel;
  final VoidCallback onSubmit;
  const _TaskEditCard({
    required this.entry,
    required this.remindersEnabled,
    required this.onCancel,
    required this.onSubmit,
  });

  @override
  State<_TaskEditCard> createState() => _TaskEditCardState();
}

class _TaskEditCardState extends State<_TaskEditCard> {
  late final _title = TextEditingController(text: widget.entry.task!.title);
  late String _category = widget.entry.task!.category ?? '生活';
  late DateTime? _due = widget.entry.task!.due;
  late String _priority = widget.entry.priority;
  late bool _remind = widget.entry.reminders.isNotEmpty;
  late Set<int> _reminders = _remind
      ? {...widget.entry.reminders}
      : defaultReminders(_due);
  bool _remindersTouched = false;
  bool _titleError = false;

  @override
  void initState() {
    super.initState();
    // 等鍵盤收起、卡片展開後，捲到整張看得到的位置。
    Future<void>.delayed(const Duration(milliseconds: 320), () {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    FocusScope.of(context).unfocus();
    final picked = await pickDueDateTime(
      context,
      _due?.toIso8601String() ?? '',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _due = picked;
      // 沒有動過通知時，依新的截止時間重新選。
      if (!_remindersTouched) {
        _reminders = defaultReminders(picked);
        _remind = widget.remindersEnabled && _reminders.isNotEmpty;
      }
    });
  }

  Future<void> _addReminder() async {
    final minutes = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: JC.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _CustomReminderSheet(),
    );
    if (minutes == null || !mounted) return;
    setState(() {
      _remindersTouched = true;
      _reminders.add(minutes);
    });
  }

  void _submit() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _titleError = true);
      return;
    }
    widget.entry
      ..task = QuickTask(
        title: title,
        category: _category,
        due: _due,
        hasTime: _due != null,
      )
      ..priority = _priority
      ..reminders = _remind ? {..._reminders} : {};
    widget.onSubmit();
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 7),
    child: Text(text, style: sans(12, c: JC.muted)),
  );

  Widget _choice(String text, bool selected, VoidCallback onTap) => Pressable(
    scale: 0.95,
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 38, minWidth: 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: selected ? JC.ivory : JC.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? JC.ivory : JC.line),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: sans(
          13,
          h: 1.3,
          c: selected ? JC.bg : JC.muted,
          w: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      decoration: cardBox(
        color: JC.a(JC.gold, 0.08),
        radius: 16,
        border: JC.a(JC.gold, 0.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label('標題'),
          TextField(
            controller: _title,
            style: sans(15, w: FontWeight.w600),
            autocorrect: false,
            enableSuggestions: false,
            cursorColor: JC.crimson,
            decoration: InputDecoration(
              hintText: '要做什麼事？',
              hintStyle: sans(14, c: JC.a(JC.muted, 0.75)),
              errorText: _titleError ? '請先寫標題' : null,
              errorStyle: sans(12, c: JC.crimson),
              filled: true,
              fillColor: JC.surface,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          _label('截止時間'),
          Pressable(
            scale: 0.99,
            onTap: _pickDue,
            child: Container(
              padding: const EdgeInsets.only(left: 12),
              constraints: const BoxConstraints(minHeight: 44),
              decoration: cardBox(color: JC.surface, radius: 12),
              child: Row(
                children: [
                  Icon(Icons.event_rounded, size: 18, color: JC.gold),
                  const SizedBox(width: 9),
                  Expanded(child: Text(_chatDueText(_due), style: sans(14))),
                  if (_due != null)
                    IconButton(
                      tooltip: '清除截止時間',
                      onPressed: () => setState(() => _due = null),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: JC.muted,
                      ),
                    ),
                ],
              ),
            ),
          ),
          _label('分類'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final c in kCategories)
                _choice(c, _category == c, () => setState(() => _category = c)),
            ],
          ),
          _label('優先程度'),
          Wrap(
            spacing: 6,
            children: [
              for (final p in const ['高', '中', '低'])
                _choice(p, _priority == p, () => setState(() => _priority = p)),
            ],
          ),
          if (_due != null) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: Text('發送通知', style: sans(13.5))),
                JSwitch(
                  value: _remind,
                  onChanged: (value) => setState(() {
                    _remindersTouched = true;
                    _remind = value;
                  }),
                ),
              ],
            ),
            if (_remind) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in ({
                    0,
                    10,
                    60,
                    1440,
                    ..._reminders,
                  }.toList()..sort()))
                    _choice(
                      _reminderLabel(m),
                      _reminders.contains(m),
                      () => setState(() {
                        _remindersTouched = true;
                        if (!_reminders.remove(m)) _reminders.add(m);
                      }),
                    ),
                  _choice('自訂…', false, _addReminder),
                ],
              ),
            ],
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: JC.gold,
                    foregroundColor: JC.bg,
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  child: Text(
                    '改好了，新增',
                    style: sans(14, c: JC.bg, w: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: widget.onCancel,
                style: TextButton.styleFrom(minimumSize: const Size(56, 44)),
                child: Text('取消', style: sans(14, c: JC.muted)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
