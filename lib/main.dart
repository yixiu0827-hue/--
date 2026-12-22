import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';
import 'package:video_player/video_player.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in_dartio/google_sign_in_dartio.dart';

import 'memo_store.dart';
import 'boss_persona.dart';
import 'auth_service.dart';
import 'deadline_notification_service.dart';
import 'quick_task_parser.dart';

part 'quick_chat.dart';
part 'task_list_options.dart';
part 'weekly_report.dart';

// ============================================================
//  記吧！ JIBA — iOS 風格與深淺主題
//
//  設計原則
//  1. 使用 iOS 慣用的淺灰分組底色、圓角卡片與彈性捲動。
//  2. 支援淺色與深色模式，保留暖金色作為品牌點綴。
//  3. 全 APP 使用 Noto Sans TC，透過字級與字重建立層次。
//  4. 角色圖片按原比例顯示，避免變形與拼圖裁切。
//  5. 卡片、月曆、按鈕共用同一套色彩語言。
//
//  資料：使用 memo_store.dart（sqflite）持久化，不再是記憶體假資料。
// ============================================================

/// 第一次開啟、資料庫為空時，是否塞入示範資料（正式使用可改成 false）
const bool kSeedDemoData = true;
const String appName = '記吧！';
BossPersona activePersona = guPersona;
String get bossName => activePersona.name;
String get bossAsset => activePersona.portrait;
String get bossAvatarAsset => activePersona.avatar;

final appTheme = AppThemeController();

class AppThemeController extends ChangeNotifier {
  bool isDark = true;
  File? _settingsFile;

  Future<void> load() async {
    try {
      final directory = await getApplicationSupportDirectory();
      _settingsFile = File('${directory.path}/appearance.txt');
      if (await _settingsFile!.exists()) {
        isDark = (await _settingsFile!.readAsString()).trim() != 'light';
      }
    } catch (_) {
      // 無法讀取偏好時使用預設深色模式。
    }
  }

  Future<void> setDark(bool value) async {
    isDark = value;
    JC.isDark = value;
    notifyListeners();
    updateSystemUiStyle(value);
    try {
      final directory = await getApplicationSupportDirectory();
      _settingsFile ??= File('${directory.path}/appearance.txt');
      await _settingsFile!.writeAsString(value ? 'dark' : 'light');
    } catch (_) {
      // 即使儲存失敗，也立即套用本次選擇。
    }
  }
}

void updateSystemUiStyle(bool isDark) {
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: isDark
          ? const Color(0xFF101114)
          : const Color(0xFFF2F2F7),
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
    ),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows && windowsGoogleOAuthClientId.trim().isNotEmpty) {
    await GoogleSignInDart.register(
      clientId: windowsGoogleOAuthClientId.trim(),
    );
  }
  await appTheme.load();
  JC.isDark = appTheme.isDark;
  await AuthService.instance.initialize();
  await DeadlineNotificationService.instance.initialize();

  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  try {
    final progress = await MemoStore.instance.fetchPersonaProgress();
    activePersona = personaById(progress.selected);
  } catch (error) {
    debugPrint('讀取角色設定失敗：$error');
  }

  updateSystemUiStyle(appTheme.isDark);
  runApp(const JibaApp());
}

// ============================================================
//  DESIGN TOKENS
// ============================================================

class JC {
  static bool isDark = true;

  // 淺色模式採用 iOS 常見的 grouped background、白色卡片與系統灰分隔線。
  static Color get bg =>
      isDark ? const Color(0xFF111214) : const Color(0xFFF2F2F7);
  static Color get surface => isDark ? const Color(0xFF1A1B1D) : Colors.white;
  static Color get surface2 =>
      isDark ? const Color(0xFF252426) : const Color(0xFFF2F2F7);
  static Color get sheet => isDark ? const Color(0xFF151619) : Colors.white;
  static Color get nav => isDark ? const Color(0xFF101114) : Colors.white;
  static Color get line =>
      isDark ? const Color(0xFF393633) : const Color(0xFFD1D1D6);
  static Color get crimson =>
      isDark ? const Color(0xFFB77952) : const Color(0xFF9A633F);
  static Color get darkRed =>
      isDark ? const Color(0xFF30241C) : const Color(0xFFF6EEE7);
  static Color get gold =>
      isDark ? const Color(0xFFD5AE73) : const Color(0xFF8A673A);
  static Color get ivory =>
      isDark ? const Color(0xFFF4EBDD) : const Color(0xFF1C1C1E);
  static Color get muted =>
      isDark ? const Color(0xFFB7B0A5) : const Color(0xFF6D6D72);
  static Color get jade =>
      isDark ? const Color(0xFF9AA389) : const Color(0xFF4F785B);
  static Color get copper =>
      isDark ? const Color(0xFFC28D58) : const Color(0xFF9A633F);

  static Color a(Color c, double o) =>
      c.withAlpha((o.clamp(0.0, 1.0) * 255).round());
}

/// 字體隨 App 打包，離線也能顯示繁體中文。
const String _appFontFamily = 'NotoSansTC';
List<String>? get _appFontFallback => null;

FontWeight _refinedWeight(FontWeight weight) {
  if (weight == FontWeight.w400) return FontWeight.w500;
  if (weight == FontWeight.w500) return FontWeight.w600;
  if (weight == FontWeight.w600) return FontWeight.w700;
  return weight;
}

TextStyle serif(
  double size, {
  FontWeight w = FontWeight.w700,
  Color? c,
  double? ls,
  double? h,
}) {
  return TextStyle(
    fontFamily: _appFontFamily,
    fontFamilyFallback: _appFontFallback,
    fontSize: size,
    fontWeight: _refinedWeight(w),
    fontVariations: [FontVariation('wght', _refinedWeight(w).value.toDouble())],
    color: c ?? JC.ivory,
    letterSpacing: ls,
    height: h,
  );
}

TextStyle sans(
  double size, {
  FontWeight w = FontWeight.w600,
  Color? c,
  double? ls,
  double? h,
}) {
  return TextStyle(
    fontFamily: _appFontFamily,
    fontFamilyFallback: _appFontFallback,
    fontSize: size,
    fontWeight: _refinedWeight(w),
    fontVariations: [FontVariation('wght', _refinedWeight(w).value.toDouble())],
    color: c ?? JC.ivory,
    letterSpacing: ls,
    height: h,
  );
}

BoxDecoration cardBox({Color? color, double radius = 16, Color? border}) {
  return BoxDecoration(
    color: color ?? JC.surface,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: border ?? JC.line),
  );
}

const List<String> kCategories = ['生活', '學業', '工作', '靈感', '其他'];

Color catColor(String c) {
  switch (c) {
    case '學業':
      return JC.gold;
    case '工作':
      return JC.crimson;
    case '生活':
      return JC.jade;
    case '靈感':
      return JC.copper;
    default:
      return JC.muted;
  }
}

Color priorityColor(String p) {
  switch (p) {
    case '高':
      return JC.crimson;
    case '中':
      return JC.gold;
    default:
      return JC.jade;
  }
}

int priorityRank(String p) => p == '高' ? 0 : (p == '中' ? 1 : 2);

String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String dueDayOf(String dueDate) =>
    dueDate.length >= 10 ? dueDate.substring(0, 10) : dueDate;

bool isDueOverdue(String dueDate, {DateTime? now}) {
  if (dueDate.isEmpty) return false;
  final due = DateTime.tryParse(dueDate);
  if (due == null) return false;
  final current = now ?? DateTime.now();
  // Legacy date-only deadlines remain due through the end of that day.
  return dueDate.length <= 10
      ? dueDayOf(dueDate).compareTo(ymd(current)) < 0
      : due.isBefore(current);
}

String _formatDueDateTime(String dueDate) {
  final due = DateTime.tryParse(dueDate);
  if (due == null) return dueDate;
  final hour = due.hour.toString().padLeft(2, '0');
  final minute = due.minute.toString().padLeft(2, '0');
  return '${ymd(due)}　$hour:$minute';
}

/// 備忘錄分類：note（記事）或 task（命令）。
String kindOf(Memo m) {
  return m.memoType == 'task' ? 'task' : 'note';
}

class DueInfo {
  final String text;
  final Color color;
  final bool overdue;
  const DueInfo(this.text, this.color, this.overdue);
}

DueInfo? dueInfoOf(Memo m) {
  if (m.dueDate.isEmpty) return null;
  final d = DateTime.tryParse(m.dueDate);
  if (d == null) return null;

  final now = DateTime.now();
  final today = DateTime.utc(now.year, now.month, now.day);
  final due = DateTime.utc(d.year, d.month, d.day);
  final diff = due.difference(today).inDays;
  final hasTime = m.dueDate.length > 10;
  final clock =
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  if (m.isCompleted == 1)
    return DueInfo('${d.month}/${d.day}', JC.muted, false);
  if (isDueOverdue(m.dueDate)) {
    if (hasTime && diff == 0) return DueInfo('逾期 $clock', JC.crimson, true);
    return DueInfo('逾期 ${-diff} 天', JC.crimson, true);
  }
  if (diff == 0) {
    return DueInfo(hasTime ? '今天 $clock 截止' : '今天截止', JC.gold, false);
  }
  if (diff == 1) {
    return DueInfo(hasTime ? '明天 $clock 截止' : '明天截止', JC.gold, false);
  }
  return DueInfo(
    '${d.month}/${d.day}${hasTime ? ' $clock' : ''} 截止',
    JC.muted,
    false,
  );
}

// ============================================================
//  IMAGE HELPERS
// ============================================================

Widget bossPicture({
  String? asset,
  double? height,
  double? width,
  BoxFit fit = BoxFit.cover,
  Alignment alignment = Alignment.topCenter,
}) {
  return Image.asset(
    asset ?? bossAsset,
    height: height,
    width: width,
    fit: fit,
    alignment: alignment,
    errorBuilder: (_, __, ___) => SizedBox(
      width: width,
      height: height,
      child: Center(
        child: Icon(Icons.person_rounded, color: JC.a(JC.gold, 0.5), size: 48),
      ),
    ),
  );
}

class BossAvatar extends StatelessWidget {
  final double size;
  const BossAvatar({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: JC.surface2,
        border: Border.all(color: JC.a(JC.gold, 0.55), width: 1.2),
      ),
      child: ClipOval(
        child: Transform.scale(
          scale: activePersona.isDuo
              ? 1.0
              : activePersona.id == 'bai'
              ? 2.5
              : 1.55,
          alignment: activePersona.isDuo
              ? Alignment.topCenter
              : activePersona.id == 'bai'
              ? const Alignment(0, -0.6)
              : Alignment.topCenter,
          child: bossPicture(
            asset: bossAvatarAsset,
            width: size,
            height: size,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
          ),
        ),
      ),
    );
  }
}

Route<T> fadeRoute<T>(Widget page, {int ms = 850}) {
  return PageRouteBuilder<T>(
    transitionDuration: Duration(milliseconds: ms),
    pageBuilder: (_, __, ___) => page,
    transitionsBuilder: (_, animation, __, child) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeInOut),
        child: child,
      );
    },
  );
}

// ============================================================
//  SMALL REUSABLE WIDGETS
// ============================================================

/// 按下去會微縮的點擊區（讓每個可點的東西都有手感）
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.97,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 110),
        child: widget.child,
      ),
    );
  }
}

/// 進場淡入 + 上滑
class Reveal extends StatefulWidget {
  final Widget child;
  final int delayMs;

  const Reveal({super.key, required this.child, this.delayMs = 0});

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _show ? 1 : 0,
      duration: const Duration(milliseconds: 480),
      curve: Curves.easeOut,
      child: AnimatedSlide(
        offset: _show ? Offset.zero : const Offset(0, 0.05),
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// 圓形勾選
class RoundCheck extends StatelessWidget {
  final bool checked;

  /// 傳回圓圈中心在畫面上的位置，讓彩紛從這裡撒出。
  final ValueChanged<Offset> onTap;

  const RoundCheck({super.key, required this.checked, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onTap(centerOnScreen(context)),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: checked ? JC.crimson : Colors.transparent,
            border: Border.all(
              color: checked ? JC.crimson : JC.a(JC.muted, 0.7),
              width: 1.6,
            ),
          ),
          child: AnimatedOpacity(
            opacity: checked ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: Icon(Icons.check_rounded, size: 16, color: JC.ivory),
          ),
        ),
      ),
    );
  }
}

/// 數值改變時，每一位數字像里程表一樣滾動。
class RollingNumber extends StatelessWidget {
  static const duration = Duration(milliseconds: 900);

  final int value;
  final TextStyle style;

  const RollingNumber(this.value, {super.key, required this.style});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$value',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value.toDouble()),
        duration: prefersReducedMotion ? Duration.zero : duration,
        curve: Curves.easeInOutCubic,
        builder: (_, shown, __) {
          // 停下來時用一般文字，和原本的排版完全相同。
          if (shown == value) return Text('$value', style: style);
          final places = math.max(1, shown.floor().toString().length);
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var place = places - 1; place >= 0; place--)
                _digit(shown, place),
            ],
          );
        },
      ),
    );
  }

  Widget _digit(double shown, int place) {
    final unit = math.pow(10, place).toInt();
    final whole = shown.floor();
    final current = whole ~/ unit % 10;
    // 個位數持續滾動，較高位只在進位時一起轉過去。
    final carrying = whole % unit == unit - 1;
    final turn = carrying ? shown - whole : 0.0;
    return ClipRect(
      child: Stack(
        children: [
          FractionalTranslation(
            translation: Offset(0, -turn),
            child: Text('$current', style: style),
          ),
          Positioned.fill(
            child: FractionalTranslation(
              translation: Offset(0, 1 - turn),
              child: Text('${(current + 1) % 10}', style: style),
            ),
          ),
        ],
      ),
    );
  }
}

/// 金幣增加時輕輕彈一下的圖示。
class CoinIcon extends StatefulWidget {
  final int coins;
  final double size;

  const CoinIcon({super.key, required this.coins, required this.size});

  @override
  State<CoinIcon> createState() => _CoinIconState();
}

class _CoinIconState extends State<CoinIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.32,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 30,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.32,
        end: 0.92,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 35,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.92,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 35,
    ),
  ]).animate(_controller);

  @override
  void didUpdateWidget(CoinIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.coins > oldWidget.coins && !prefersReducedMotion) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: Icon(
        Icons.monetization_on_rounded,
        color: JC.gold,
        size: widget.size,
      ),
    );
  }
}

/// 專注計時的圓環：平滑減少，專注時外圈有緩慢的柔光。
class FocusRing extends StatefulWidget {
  /// 每一格畫面讀取一次目前的剩餘比例。
  final double Function() progress;
  final bool running;
  final bool started;

  const FocusRing({
    super.key,
    required this.progress,
    required this.running,
    required this.started,
  });

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4800),
  );

  @override
  void initState() {
    super.initState();
    _syncBreath();
  }

  @override
  void didUpdateWidget(FocusRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncBreath();
  }

  void _syncBreath() {
    final animate = widget.running && !prefersReducedMotion;
    if (animate && !_breath.isAnimating) {
      _breath.repeat();
    } else if (!animate && _breath.isAnimating) {
      _breath.stop();
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.running ? 1.0 : (widget.started ? 0.5 : 0.0)),
        duration: prefersReducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 700),
        builder: (_, glow, __) => AnimatedBuilder(
          animation: _breath,
          builder: (_, __) {
            final breath = 0.5 - 0.5 * math.cos(_breath.value * 2 * math.pi);
            return CustomPaint(
              painter: _FocusRingPainter(
                progress: widget.progress().clamp(0.0, 1.0),
                glow: glow * (0.35 + 0.65 * breath),
                color: JC.gold,
                trackColor: JC.line,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FocusRingPainter extends CustomPainter {
  final double progress;
  final double glow;
  final Color color;
  final Color trackColor;

  const _FocusRingPainter({
    required this.progress,
    required this.glow,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    if (glow > 0) {
      final outer = radius + 14 + 12 * glow;
      canvas.drawCircle(
        center,
        outer,
        Paint()
          ..shader = RadialGradient(
            colors: [
              JC.a(color, 0),
              JC.a(color, 0.34 * glow),
              JC.a(color, 0),
            ],
            stops: [(radius - 16) / outer, radius / outer, 1],
          ).createShader(Rect.fromCircle(center: center, radius: outer)),
      );
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, stroke..color = trackColor);
    if (progress > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        progress * 2 * math.pi,
        false,
        stroke..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_FocusRingPainter old) =>
      old.progress != progress ||
      old.glow != glow ||
      old.color != color ||
      old.trackColor != trackColor;
}

// ============================================================
//  COMPLETION FEEDBACK（完成任務的彩紛與人物）
// ============================================================

/// 元件中心在畫面上的位置。
Offset centerOnScreen(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// [done] 是否為今天到期的最後一件（今天到期的都完成了）。
/// [tasks] 必須已包含這次勾選後的狀態。
bool isLastDueToday(Memo done, Iterable<Memo> tasks, {DateTime? now}) {
  final today = ymd(now ?? DateTime.now());
  if (dueDayOf(done.dueDate) != today) return false;
  return tasks
      .where((m) => dueDayOf(m.dueDate) == today)
      .every((m) => m.isCompleted == 1);
}

/// 系統開啟「減少動態效果」時不播放動畫。
bool get prefersReducedMotion {
  final features =
      WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
  return features.disableAnimations || features.reduceMotion;
}

/// 從勾選圓圈撒出的彩紛，播完後呼叫 [onDone]。
class ConfettiBurst extends StatefulWidget {
  final Offset origin;
  final bool big;
  final VoidCallback onDone;

  const ConfettiBurst({
    super.key,
    required this.origin,
    required this.big,
    required this.onDone,
  });

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_ConfettiPiece> _pieces;

  @override
  void initState() {
    super.initState();
    final random = math.Random();
    final colors = [JC.gold, JC.crimson, JC.ivory, JC.jade, JC.copper];
    _pieces = List.generate(widget.big ? 70 : 26, (i) {
      final angle = -math.pi / 2 + (random.nextDouble() - 0.35) * 2.4;
      final speed = (widget.big ? 260 : 170) * (0.5 + random.nextDouble());
      return _ConfettiPiece(
        velocity: Offset(
          math.cos(angle) * speed + (widget.big ? 60 : 30),
          math.sin(angle) * speed,
        ),
        rotation: random.nextDouble() * math.pi * 2,
        spin: (random.nextDouble() - 0.5) * 14,
        size: 4 + random.nextDouble() * 5,
        color: colors[i % colors.length],
      );
    });
    _controller =
        AnimationController(
            vsync: this,
            duration: Duration(milliseconds: widget.big ? 1500 : 1100),
          )
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) widget.onDone();
          })
          ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _ConfettiPainter(_controller, _pieces, widget.origin),
        ),
      ),
    );
  }
}

class _ConfettiPiece {
  final Offset velocity;
  final double rotation;
  final double spin;
  final double size;
  final Color color;

  const _ConfettiPiece({
    required this.velocity,
    required this.rotation,
    required this.spin,
    required this.size,
    required this.color,
  });
}

class _ConfettiPainter extends CustomPainter {
  static const double _gravity = 430;
  static const double _drag = 1.2;

  final AnimationController controller;
  final List<_ConfettiPiece> pieces;
  final Offset origin;

  _ConfettiPainter(this.controller, this.pieces, this.origin)
    : super(repaint: controller);

  @override
  void paint(Canvas canvas, Size size) {
    final total = controller.duration!.inMilliseconds / 1000;
    final t = controller.value * total;
    final fade = ((total - t) * 3).clamp(0.0, 1.0);
    final glide = (1 - math.exp(-_drag * t)) / _drag;
    final paint = Paint();

    for (final piece in pieces) {
      canvas.save();
      canvas.translate(
        origin.dx + piece.velocity.dx * glide,
        origin.dy + piece.velocity.dy * t + _gravity * t * t / 2,
      );
      canvas.rotate(piece.rotation + piece.spin * t);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: piece.size,
          // 厚度隨時間變化，看起來像紙片在翻轉。
          height: piece.size * 0.6 * math.cos(t * 9).abs() + 1,
        ),
        paint..color = JC.a(piece.color, fade),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) => false;
}

/// 人物從右下角出場，約三秒後自動離開。
class PersonaCheer extends StatefulWidget {
  final BossPersona persona;
  final String message;
  final String reward;
  final VoidCallback onDone;

  const PersonaCheer({
    super.key,
    required this.persona,
    required this.message,
    required this.reward,
    required this.onDone,
  });

  @override
  State<PersonaCheer> createState() => _PersonaCheerState();
}

class _PersonaCheerState extends State<PersonaCheer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _enter;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 3000),
          )
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) widget.onDone();
          })
          ..forward();
    _enter = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 0.0,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 13,
      ),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 76),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeInCubic)),
        weight: 11,
      ),
    ]).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 在去背圖後方疊上往外偏移的單色剪影，形成描邊，讓深色西裝不會融入背景。
  Widget _outlinedFigure(double height) {
    const directions = 16;
    Widget layer({Color? color}) => Image.asset(
      'assets/顧北辰完成任務.png',
      height: height,
      fit: BoxFit.fitHeight,
      color: color,
      colorBlendMode: color == null ? null : BlendMode.srcIn,
      excludeFromSemantics: color != null,
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < directions; i++)
          Transform.translate(
            offset: Offset.fromDirection(i * 2 * math.pi / directions, 1.6),
            child: layer(color: JC.gold),
          ),
        layer(),
      ],
    );
  }

  /// 顧北辰有去背圖；其他角色是矩形圖片，改用圓角圖卡。
  Widget _figure(double height) {
    if (widget.persona.id == 'gu') {
      return Transform.translate(
        // 稍微往下移，讓底部的描邊落在畫面外。
        offset: const Offset(0, 2),
        child: RepaintBoundary(child: _outlinedFigure(height)),
      );
    }
    final cardHeight = height * 0.72;
    return Container(
      margin: const EdgeInsets.only(right: 16, bottom: 104),
      height: cardHeight,
      width: cardHeight * widget.persona.portraitAspectRatio,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(22)),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: JC.gold, width: 1.5),
      ),
      child: bossPicture(asset: widget.persona.portrait),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final height = math.min(screen.height * 0.39, 330.0);
    // 顧北辰的對話框貼在臉的左側，右下角朝向嘴邊；圖片原始尺寸為 597 x 1145。
    final besideFace = widget.persona.id == 'gu';
    final faceInset = height * 597 / 1145 * 0.66;

    return IgnorePointer(
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedBuilder(
          animation: _enter,
          builder: (context, _) {
            final v = _enter.value;
            return Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: height * 1.1,
                  child: Opacity(
                    opacity: v,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [JC.a(JC.bg, 0), JC.a(JC.bg, 0.94)],
                          stops: const [0, 0.75],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: FractionalTranslation(
                    translation: Offset(1 - v, 0),
                    child: _figure(height),
                  ),
                ),
                Positioned(
                  left: besideFace ? null : 16,
                  right: besideFace ? faceInset : null,
                  bottom: besideFace ? height * 0.76 : 112,
                  width: besideFace ? null : math.min(screen.width * 0.42, 180),
                  child: Opacity(
                    opacity: v,
                    child: Semantics(
                      liveRegion: true,
                      child: Container(
                        constraints: BoxConstraints(
                          maxWidth: besideFace
                              ? math.min(screen.width - faceInset - 8, 170)
                              : double.infinity,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: JC.sheet,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(18),
                            topRight: Radius.circular(18),
                            bottomLeft: Radius.circular(18),
                            bottomRight: Radius.circular(4),
                          ),
                          border: Border.all(color: JC.a(JC.gold, 0.6)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(widget.message, style: sans(13, h: 1.4)),
                            const SizedBox(height: 2),
                            Text(widget.reward, style: sans(12, c: JC.gold)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 自製開關（避免不同 Flutter 版本 Switch 參數不一致）
class JSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const JSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: 50,
        height: 30,
        padding: const EdgeInsets.all(3),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          color: value ? JC.crimson : JC.surface2,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: value ? JC.crimson : JC.line),
        ),
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(color: JC.ivory, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

/// 分段選擇器（類型 / 優先程度 / 語氣）
class Segmented extends StatelessWidget {
  final List<String> options;
  final int index;
  final ValueChanged<int> onChanged;
  final List<Color>? dots;

  const Segmented({
    super.key,
    required this.options,
    required this.index,
    required this.onChanged,
    this.dots,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: cardBox(color: JC.surface2, radius: 16),
      child: Row(
        children: List.generate(options.length, (i) {
          final sel = i == index;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 11),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: sel ? JC.ivory : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (dots != null) ...[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: dots![i],
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      options[i],
                      style: sans(
                        13.5,
                        w: sel ? FontWeight.w700 : FontWeight.w500,
                        c: sel ? JC.bg : JC.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

Widget pill(String label, bool selected, VoidCallback onTap) {
  return Pressable(
    onTap: onTap,
    scale: 0.95,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: selected ? JC.ivory : JC.surface,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: selected ? JC.ivory : JC.line),
      ),
      child: Text(
        label,
        style: sans(
          13,
          w: selected ? FontWeight.w700 : FontWeight.w500,
          c: selected ? JC.bg : JC.muted,
        ),
      ),
    ),
  );
}

// ============================================================
//  APP
// ============================================================

class JibaApp extends StatelessWidget {
  const JibaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appTheme,
      builder: (context, _) {
        JC.isDark = appTheme.isDark;
        final brightness = appTheme.isDark ? Brightness.dark : Brightness.light;
        final baseTheme = ThemeData(brightness: brightness);
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: appName,
          themeMode: appTheme.isDark ? ThemeMode.dark : ThemeMode.light,
          locale: const Locale('zh', 'TW'),
          supportedLocales: const [Locale('zh', 'TW')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: ThemeData(
            brightness: brightness,
            platform: TargetPlatform.iOS,
            scaffoldBackgroundColor: JC.bg,
            colorScheme:
                ColorScheme.fromSeed(
                  seedColor: JC.crimson,
                  brightness: brightness,
                ).copyWith(
                  primary: JC.crimson,
                  secondary: JC.gold,
                  surface: JC.surface,
                  onSurface: JC.ivory,
                ),
            textTheme: baseTheme.textTheme.apply(
              fontFamily: _appFontFamily,
              fontFamilyFallback: _appFontFallback,
              bodyColor: JC.ivory,
              displayColor: JC.ivory,
            ),
            datePickerTheme: DatePickerThemeData(
              locale: const Locale('zh', 'TW'),
              backgroundColor: JC.sheet,
              surfaceTintColor: Colors.transparent,
              headerBackgroundColor: JC.surface,
              headerForegroundColor: JC.ivory,
              headerHeadlineStyle: sans(30, w: FontWeight.w700),
              headerHelpStyle: sans(12, c: JC.muted),
              weekdayStyle: sans(12, c: JC.gold, w: FontWeight.w600),
              dayStyle: sans(14),
              dayForegroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) return JC.bg;
                if (states.contains(WidgetState.disabled)) return JC.muted;
                return JC.ivory;
              }),
              dayBackgroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) return JC.gold;
                return Colors.transparent;
              }),
              todayForegroundColor: WidgetStatePropertyAll(JC.gold),
              todayBorder: BorderSide(color: JC.gold),
              yearStyle: sans(14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: JC.line),
              ),
              dividerColor: JC.line,
              cancelButtonStyle: TextButton.styleFrom(
                foregroundColor: JC.muted,
              ),
              confirmButtonStyle: TextButton.styleFrom(
                foregroundColor: JC.gold,
              ),
            ),
            useMaterial3: true,
          ),
          home: SplashScreen(
            onEnter: (ctx) {
              Navigator.of(ctx).pushReplacement(
                fadeRoute(
                  DeadlineNotificationService.instance.hasPendingNavigation
                      ? const JibaHome()
                      : const AccountGateScreen(),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

// ============================================================
//  PERSONA — 角色職稱與商店圖片
// ============================================================

/// 雙人角色的姓名與職稱，每人一列，姓名與職稱各自對齊。
class PersonaMemberTitles extends StatelessWidget {
  final List<PersonaMember> members;
  final Color nameColor;
  final Color titleColor;
  const PersonaMemberTitles(
    this.members, {
    super.key,
    required this.nameColor,
    required this.titleColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final member in members)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(member.name, style: sans(12.5, c: nameColor)),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    member.title,
                    style: sans(12.5, c: titleColor, w: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 商店裡的角色圖片；尚未解鎖時轉為灰階、壓暗並加上鎖頭。
class PersonaShopPortrait extends StatelessWidget {
  final BossPersona persona;
  final bool locked;
  const PersonaShopPortrait({
    super.key,
    required this.persona,
    required this.locked,
  });

  static const _grayscale = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final picture = Image.asset(
      persona.portrait,
      width: 88,
      height: 124,
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: !locked
          ? picture
          : Stack(
              // 鎖頭放在下半部，避免遮住人物的臉。
              alignment: const Alignment(0, 0.72),
              children: [
                ColorFiltered(colorFilter: _grayscale, child: picture),
                const Positioned.fill(
                  child: ColoredBox(color: Color(0x66000000)),
                ),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xB3101114),
                    shape: BoxShape.circle,
                    border: Border.all(color: _gateGold, width: 1.2),
                  ),
                  child: const Icon(
                    Icons.lock_rounded,
                    size: 20,
                    color: _gateGold,
                    semanticLabel: '尚未解鎖',
                  ),
                ),
              ],
            ),
    );
  }
}

// ============================================================
//  GOLD FRAME — 開場與登入頁共用的金框版面
// ============================================================

/// 開場與登入頁固定使用深色底，不隨淺色模式改變。
const Color _gateBg = Color(0xFF101114);
const Color _gateGold = Color(0xFFD5AE73);
const Color _gateIvory = Color(0xFFF4EBDD);

/// 只收錄「記吧！」與角色名稱用字的明體，新增角色名稱時需重新製作。
TextStyle _gateSerif(double size, {FontWeight w = FontWeight.w700}) {
  return TextStyle(
    fontFamily: 'JibaSerif',
    fontFamilyFallback: const [_appFontFamily],
    fontSize: size,
    fontWeight: w,
    fontVariations: [FontVariation('wght', w.value.toDouble())],
    color: Colors.white,
    height: 1.35,
  );
}

/// 四角內凹的外框路徑，[inset] 為距離邊緣的距離。
Path _goldFramePath(Size size, double inset) {
  const notch = Radius.circular(16);
  final l = inset, t = inset;
  final r = size.width - inset, b = size.height - inset;
  return Path()
    ..moveTo(l + 16, t)
    ..lineTo(r - 16, t)
    ..arcToPoint(Offset(r, t + 16), radius: notch, clockwise: false)
    ..lineTo(r, b - 16)
    ..arcToPoint(Offset(r - 16, b), radius: notch, clockwise: false)
    ..lineTo(l + 16, b)
    ..arcToPoint(Offset(l, b - 16), radius: notch, clockwise: false)
    ..lineTo(l, t + 16)
    ..arcToPoint(Offset(l + 16, t), radius: notch, clockwise: false)
    ..close();
}

class _GoldFrameClipper extends CustomClipper<Path> {
  const _GoldFrameClipper();

  @override
  Path getClip(Size size) => _goldFramePath(size, 7);

  @override
  bool shouldReclip(_GoldFrameClipper oldClipper) => false;
}

class _GoldFramePainter extends CustomPainter {
  const _GoldFramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFF3DDAE), Color(0xFFB98A50), Color(0xFFEBCB92)],
      ).createShader(Offset.zero & size);
    canvas.drawPath(_goldFramePath(size, 1), paint..strokeWidth = 1.6);
    canvas.drawPath(_goldFramePath(size, 7), paint..strokeWidth = 0.8);
  }

  @override
  bool shouldRepaint(_GoldFramePainter oldDelegate) => false;
}

/// 從中央往左右展開。
class _CenterOpenClipper extends CustomClipper<Rect> {
  final double progress;
  const _CenterOpenClipper(this.progress);

  @override
  Rect getClip(Size size) => Rect.fromCenter(
    center: size.center(Offset.zero),
    width: size.width * progress,
    height: size.height,
  );

  @override
  bool shouldReclip(_CenterOpenClipper oldClipper) =>
      oldClipper.progress != progress;
}

class _GoldFrame extends StatelessWidget {
  final Size size;
  final Widget child;
  const _GoldFrame({required this.size, required this.child});

  /// 開場與登入頁使用同一個算法，換頁時金框會停在原位。
  static Size sizeFor(BoxConstraints constraints) {
    const ratio = 342 / 500;
    const topBar = 48.0;
    const bottomArea = 212.0;
    final maxWidth = math.min(constraints.maxWidth - 48, 432.0);
    final maxHeight = math.max(
      constraints.maxHeight - topBar - bottomArea,
      180.0,
    );
    final height = math.min(maxWidth / ratio, maxHeight);
    return Size(height * ratio, height);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.fromSize(
      size: size,
      child: CustomPaint(
        foregroundPainter: const _GoldFramePainter(),
        child: ClipPath(clipper: const _GoldFrameClipper(), child: child),
      ),
    );
  }
}

class _GateBackground extends StatelessWidget {
  const _GateBackground();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        color: _gateBg,
        gradient: RadialGradient(
          center: Alignment(0, -0.32),
          radius: 1.1,
          colors: [Color(0xFF262019), _gateBg],
          stops: [0, 0.75],
        ),
      ),
    );
  }
}

/// 金色「記吧！」字標。
class _JibaWordmark extends StatelessWidget {
  final double size;
  const _JibaWordmark({required this.size});

  @override
  Widget build(BuildContext context) {
    final style = _gateSerif(size, w: FontWeight.w800);
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (rect) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFF6E3B8), _gateGold, Color(0xFFA97B42)],
        stops: [0.08, 0.52, 0.95],
      ).createShader(rect),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '記',
              style: TextStyle(letterSpacing: size * 0.06),
            ),
            TextSpan(
              text: '吧',
              style: TextStyle(letterSpacing: size * -0.16),
            ),
            TextSpan(
              text: '！',
              style: TextStyle(letterSpacing: size * -0.3),
            ),
          ],
        ),
        maxLines: 1,
        softWrap: false,
        textScaler: TextScaler.noScaling,
        style: style,
      ),
    );
  }
}

// ============================================================
//  SPLASH — 角色登場
// ============================================================

class SplashScreen extends StatefulWidget {
  final void Function(BuildContext context) onEnter;

  const SplashScreen({super.key, required this.onEnter});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const Duration _introDuration = Duration(milliseconds: 900);

  /// 字標登場。
  late final AnimationController _intro;

  /// 影片備妥後，字標淡出、金框展開、文字浮現。
  late final AnimationController _reveal;

  /// 與影片等長的進度線。
  late final AnimationController _progress;

  VideoPlayerController? _videoController;
  Timer? _openingTimeout;
  bool _entered = false;

  @override
  void initState() {
    super.initState();
    updateSystemUiStyle(true);
    _intro = AnimationController(vsync: this, duration: _introDuration);
    _reveal = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _progress = AnimationController(vsync: this);
    _openingTimeout = Timer(const Duration(seconds: 12), _enter);
    unawaited(_initializeOpeningVideo());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 先載入登入頁的人物圖，換頁時不會閃一下空白。
    unawaited(
      precacheImage(AssetImage(bossAsset), context, onError: (_, _) {}),
    );
  }

  void _onOpeningVideoUpdate() {
    if (_videoController?.value.isCompleted == true) _enter();
  }

  Future<void> _initializeOpeningVideo() async {
    final introDone = _intro.forward().orCancel.catchError((_) {});
    VideoPlayerController? player;
    try {
      final persona = activePersona;
      final data = await rootBundle.load(persona.video);
      final tempDir = await getTemporaryDirectory();
      final videoFile = File(
        '${tempDir.path}${Platform.pathSeparator}jiba_opening_${persona.id}.mp4',
      );
      await videoFile.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      if (!mounted || _entered) return;
      player = VideoPlayerController.file(videoFile);
      _videoController = player;
      await player.initialize();
      await player.setLooping(false);
      await player.setVolume(0.9);
      if (mounted && !_entered) await introDone;
      if (!mounted || _entered) {
        // 已離開開場時，由 dispose 統一釋放播放器。
        return;
      }
      _openingTimeout?.cancel();
      _openingTimeout = Timer(
        player.value.duration + const Duration(seconds: 3),
        _enter,
      );
      player.addListener(_onOpeningVideoUpdate);
      await player.play();
      if (!mounted || _entered) return;
      _progress.duration = player.value.duration;
      unawaited(_progress.forward().orCancel.catchError((_) {}));
      setState(() {});
      unawaited(_reveal.forward().orCancel.catchError((_) {}));
    } catch (error) {
      debugPrint('開場影片載入失敗：$error');
      if (!mounted || _entered) return;
      _openingTimeout?.cancel();
      if (player != null) {
        if (identical(_videoController, player)) _videoController = null;
        unawaited(player.dispose());
      }
      // 影片無法播放時，改用人物圖完成開場。
      await introDone;
      if (!mounted || _entered) return;
      const fallback = Duration(seconds: 3);
      _openingTimeout = Timer(fallback, _enter);
      _progress.duration = fallback;
      unawaited(_progress.forward().orCancel.catchError((_) {}));
      setState(() {});
      unawaited(_reveal.forward().orCancel.catchError((_) {}));
    }
  }

  void _enter() {
    if (_entered || !mounted) return;

    _entered = true;
    _openingTimeout?.cancel();
    unawaited(_videoController?.pause());
    updateSystemUiStyle(appTheme.isDark);
    widget.onEnter(context);
  }

  @override
  void dispose() {
    _openingTimeout?.cancel();
    final video = _videoController;
    if (video != null) {
      video.removeListener(_onOpeningVideoUpdate);
      unawaited(video.dispose());
    }
    _intro.dispose();
    _reveal.dispose();
    _progress.dispose();
    super.dispose();
  }

  Widget _openingPicture() {
    final video = _videoController;
    if (video == null || !video.value.isInitialized) {
      return Image.asset(
        bossAsset,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        filterQuality: FilterQuality.medium,
      );
    }
    final size = video.value.size;
    return FittedBox(
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: VideoPlayer(video),
      ),
    );
  }

  Widget _copy() {
    final name = bossName;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (activePersona.members.isEmpty)
          Text(
            activePersona.id == 'bai' ? '溫柔陪伴' : '北辰集團・執行長',
            style: sans(13, c: _gateGold, ls: 1.3),
          )
        else
          PersonaMemberTitles(
            activePersona.members,
            nameColor: Colors.white,
            titleColor: _gateGold,
          ),
        Text(
          name,
          style: _gateSerif(name.length > 3 ? 34 : 40)
              .copyWith(letterSpacing: 3),
        ),
        const SizedBox(height: 2),
        Text(
          activePersona.isDuo
              ? '「一起把今天的安排整理好。」'
              : activePersona.id == 'bai'
              ? '「慢慢來，我會陪你一起完成。」'
              : '「從現在起，進度由我盯著。」',
          textAlign: TextAlign.center,
          style: sans(
            16,
            c: JC.a(Colors.white, 0.92),
            w: FontWeight.w500,
            h: 1.5,
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: 120,
          child: AnimatedBuilder(
            animation: _progress,
            builder: (context, _) => LinearProgressIndicator(
              value: _progress.value,
              minHeight: 2,
              color: _gateGold,
              backgroundColor: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ],
    );
  }

  Widget _logo() {
    final fade = CurvedAnimation(
      parent: _intro,
      curve: const Interval(0, 0.6, curve: Curves.easeOut),
    );
    final line = CurvedAnimation(
      parent: _intro,
      curve: const Interval(0.1, 0.9, curve: Curves.easeOutCubic),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FadeTransition(
          opacity: fade,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.1),
              end: Offset.zero,
            ).animate(fade),
            child: const _JibaWordmark(size: 64),
          ),
        ),
        const SizedBox(height: 10),
        ScaleTransition(
          scale: line,
          child: Container(
            width: 170,
            height: 1.5,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [JC.a(_gateGold, 0), _gateGold, JC.a(_gateGold, 0)],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final logoFade = Tween<double>(
      begin: 1,
      end: 0,
    ).animate(CurvedAnimation(parent: _reveal, curve: const Interval(0, 0.42)));
    final open = CurvedAnimation(
      parent: _reveal,
      curve: const Interval(0, 0.75, curve: Curves.easeOutCubic),
    );
    final copy = CurvedAnimation(
      parent: _reveal,
      curve: const Interval(0.42, 1, curve: Curves.easeOutCubic),
    );
    return Scaffold(
      backgroundColor: _gateBg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const _GateBackground(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                children: [
                  SizedBox(
                    height: 48,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 20),
                        child: OutlinedButton(
                          onPressed: _enter,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(60, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            backgroundColor: Colors.black26,
                            side: const BorderSide(color: Colors.white24),
                            shape: const StadiumBorder(),
                          ),
                          child: Text('跳過', style: sans(13, c: Colors.white)),
                        ),
                      ),
                    ),
                  ),
                  AnimatedBuilder(
                    animation: open,
                    builder: (context, child) => ClipRect(
                      clipper: _CenterOpenClipper(open.value),
                      child: child,
                    ),
                    child: _GoldFrame(
                      size: _GoldFrame.sizeFor(constraints),
                      child: _openingPicture(),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topCenter,
                        child: FadeTransition(
                          opacity: copy,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.1),
                              end: Offset.zero,
                            ).animate(copy),
                            child: _copy(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          IgnorePointer(
            child: FadeTransition(
              opacity: logoFade,
              child: Center(child: _logo()),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
//  ACCOUNT GATE — 訪客或 Google 帳號
// ============================================================

/// 登入 Google；若從訪客換成先前註冊過的帳號，清除訪客尚未上傳的進度，
/// 避免覆蓋該帳號的雲端金幣與角色。
Future<bool> _signInWithGoogle() async {
  final switched = await AuthService.instance.signInWithGoogle();
  if (switched) await MemoStore.instance.clearPendingNotificationProgress();
  return switched;
}

class AccountGateScreen extends StatefulWidget {
  const AccountGateScreen({super.key});

  @override
  State<AccountGateScreen> createState() => _AccountGateScreenState();
}

class _AccountGateScreenState extends State<AccountGateScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // 這一頁固定是深色底，狀態列圖示要用淺色才看得見。
    updateSystemUiStyle(true);
  }

  void _enterApp() {
    if (!mounted) return;
    updateSystemUiStyle(appTheme.isDark);
    Navigator.of(context).pushReplacement(fadeRoute(const JibaHome()));
  }

  Future<void> _continueAsGuest() async {
    setState(() => _busy = true);
    try {
      await AuthService.instance.continueAsGuest();
      _enterApp();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('訪客模式無法建立雲端身分：${AuthService.userMessage(error)}'),
        ),
      );
    }
  }

  Future<void> _continueWithGoogle() async {
    final user = AuthService.instance.currentUser;
    if (user != null && !user.isAnonymous) {
      // 已經登入過，直接進入，不必每次重新驗證。
      _enterApp();
      return;
    }
    setState(() => _busy = true);
    try {
      await _signInWithGoogle();
      _enterApp();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AuthService.userMessage(error))));
    }
  }

  Widget _framedPortrait(Size size) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        _GoldFrame(
          size: size,
          child: Image.asset(
            bossAsset,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            filterQuality: FilterQuality.medium,
          ),
        ),
        // 字標壓在金框下緣，後方加深讓字更清楚。
        Positioned(
          left: 0,
          right: 0,
          bottom: -62,
          height: 124,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 0.5,
                colors: [JC.a(_gateBg, 0.95), JC.a(_gateBg, 0)],
                stops: const [0.3, 1],
                transform: const _FlatRadialTransform(),
              ),
            ),
          ),
        ),
        const Positioned(bottom: -40, child: _JibaWordmark(size: 62)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final hasAccount = user != null && !user.isAnonymous;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    const ink = Color(0xFF1C1C1E);
    const paper = Color(0xFFFBF7EF);

    return Scaffold(
      backgroundColor: _gateBg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const _GateBackground(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 48),
                        child: _framedPortrait(_GoldFrame.sizeFor(constraints)),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 44, 24, 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (hasAccount)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Text(
                                    '歡迎回來',
                                    textAlign: TextAlign.center,
                                    style: sans(
                                      15,
                                      w: FontWeight.w500,
                                      c: JC.a(_gateIvory, 0.85),
                                      ls: 1.8,
                                    ),
                                  ),
                                ),
                              FilledButton.icon(
                                onPressed: _busy ? null : _continueWithGoogle,
                                icon: _busy
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.4,
                                          color: Color(0xFF9A633F),
                                        ),
                                      )
                                    : Image.asset(
                                        'assets/google_g.png',
                                        width: 20,
                                        height: 20,
                                        filterQuality: FilterQuality.medium,
                                      ),
                                label: Text(
                                  hasAccount
                                      ? '繼續使用 Google 帳號'
                                      : '使用 Google 註冊／登入',
                                  style: sans(15, w: FontWeight.w700, c: ink),
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(54),
                                  backgroundColor: paper,
                                  disabledBackgroundColor: JC.a(paper, 0.7),
                                  foregroundColor: ink,
                                  shape: shape,
                                ),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: _busy ? null : _continueAsGuest,
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(54),
                                  foregroundColor: _gateIvory,
                                  backgroundColor: JC.a(_gateBg, 0.35),
                                  side: BorderSide(color: JC.a(_gateGold, 0.5)),
                                  shape: shape,
                                ),
                                child: Text(
                                  hasAccount ? '改用訪客模式' : '以訪客身分繼續',
                                  style: sans(
                                    15,
                                    w: FontWeight.w600,
                                    c: JC.a(_gateIvory, _busy ? 0.5 : 1),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 把圓形漸層壓成與容器同比例的橢圓。
class _FlatRadialTransform extends GradientTransform {
  const _FlatRadialTransform();

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final c = bounds.center;
    return Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..scaleByDouble(bounds.width / bounds.height, 1, 1, 1)
      ..translateByDouble(-c.dx, -c.dy, 0, 1);
  }
}

// ============================================================
//  MAIN HOME
// ============================================================

class JibaHome extends StatefulWidget {
  const JibaHome({super.key});

  @override
  State<JibaHome> createState() => _JibaHomeState();
}

class _JibaHomeState extends State<JibaHome> with WidgetsBindingObserver {
  // 0 首頁 / 1 記事 / 2 命令 / 3 月曆 / 4 設定
  int currentIndex = 0;
  DateTime selectedDay = DateTime.now();
  DateTime visibleMonth = DateTime(DateTime.now().year, DateTime.now().month);

  bool reminderEnabled = true;
  final _chatButtonVisible = ValueNotifier(true);
  String searchText = '';
  int taskFilter = 0; // 0 待辦 / 1 已完成
  bool showOlderDone = false;
  TaskListOptions taskOptions = const TaskListOptions();
  bool _taskSortLoaded = false;

  List<Memo> memos = [];
  List<FocusRecord> focusRecords = [];
  bool loading = true;
  String? loadError;
  bool _seeded = false;
  PersonaProgress personaProgress = const PersonaProgress();
  bool _focusRunning = false;
  bool _focusLeftApp = false;
  bool _reminderPreferenceLoaded = false;
  StreamSubscription<void>? _notificationSubscription;

  final TextEditingController searchController = TextEditingController();
  final math.Random _random = math.Random();
  late final AudioPlayer _taskVoicePlayer;
  bool _startupOverdueVoiceChecked = false;
  final Set<OverlayEntry> _confettiEntries = {};
  OverlayEntry? _cheerEntry;

  // ---------- 語錄 ----------

  final List<String> commandQuotes = const [
    '先處理最急的一件，其他的等一下再看。',
    '先專心二十五分鐘，接著再決定下一步。',
    '我把截止日整理好了，照順序慢慢完成。',
    '不用一次做完，先開始就好。',
  ];

  final List<String> gentleQuotes = const [
    '先做一小步就好，我替你看著時間。',
    '有點累的話，休息一下再回來。',
    '今天的安排我記下來了，不用一直掛心。',
    '先完成手邊這件，之後再慢慢整理。',
  ];

  final List<String> duoQuotes = const [
    '我們一起把今天的待辦整理好吧。',
    '先挑一件開始，我們陪你完成。',
    '忙了一陣子了，記得適時休息。',
    '一步一步來，今天的進度交給我們一起看。',
  ];

  String get randomQuote {
    final list = activePersona.isDuo
        ? duoQuotes
        : activePersona.id == 'bai'
        ? gentleQuotes
        : commandQuotes;
    return list[_random.nextInt(list.length)];
  }

  // ---------- 統計 ----------

  List<Memo> get tasks => memos.where((m) => kindOf(m) == 'task').toList();

  int get totalTasks => tasks.length;

  int get doneTasks => tasks.where((m) => m.isCompleted == 1).length;

  int get unfinishedCount => totalTasks - doneTasks;

  int get overdueCount =>
      tasks.where((m) => dueInfoOf(m)?.overdue ?? false).length;

  String get bossMood {
    if (overdueCount > 0) return '擔心';
    if (totalTasks > 0 && unfinishedCount == 0) return '滿意';
    return '冷峻';
  }

  Color get bossMoodColor {
    if (bossMood == '擔心') return JC.copper;
    if (bossMood == '滿意') return JC.jade;
    return JC.gold;
  }

  String get bossQuote {
    final unfinished = unfinishedCount;

    if (activePersona.isDuo) {
      if (unfinished == 0) return '今天的安排都完成了，一起休息一下吧。';
      if (overdueCount > 0) return '有 $overdueCount 件逾期了，我們一起重新安排。';
      return '先選一件待辦，我們陪你一起完成。';
    }

    if (activePersona.id == 'bai') {
      if (unfinished == 0) return '今天辛苦了，完成的事都值得好好休息。';
      if (overdueCount > 0) return '有 $overdueCount 件逾期了，我們一起重新安排，好嗎？';
      return '先挑一件想做的事，我會陪你慢慢完成。';
    }

    if (totalTasks == 0) {
      return '先把想做的事記下來，我幫你整理。';
    }

    if (unfinished == 0) {
      return '今天的待辦都完成了，留點時間休息吧。';
    }

    if (overdueCount > 0) {
      return '有 $overdueCount 件逾期，先挑一件重新安排。';
    }

    if (unfinished >= 3) {
      return '還有 $unfinished 件待辦，先從最急的一件開始。';
    }

    return '先完成手邊這件，再決定下一步。';
  }

  String get greetingTitle {
    final hour = DateTime.now().hour;
    if (hour < 5) return '夜深了。';
    if (hour < 11) return '早安。';
    if (hour < 14) return '午安。';
    if (hour < 18) return '下午好。';
    return '晚上好。';
  }

  String get dateLabel {
    const wd = ['週一', '週二', '週三', '週四', '週五', '週六', '週日'];
    final n = selectedDay;
    return '${n.month}月${n.day}日 ${wd[n.weekday - 1]}';
  }

  Future<void> choosePlannerDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: selectedDay,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => selectedDay = picked);
  }

  Widget buildWeekPlanner() {
    final start = selectedDay.subtract(Duration(days: selectedDay.weekday - 1));
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    final dayTasks = tasks
        .where(
          (m) => m.isCompleted == 0 && dueDayOf(m.dueDate) == ymd(selectedDay),
        )
        .length;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: cardBox(radius: 22),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${selectedDay.year} 年 ${selectedDay.month} 月',
                      style: serif(17),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      dayTasks == 0
                          ? (ymd(selectedDay) == ymd(DateTime.now())
                                ? '今天留一點空間給自己'
                                : '這天留一點空間給自己')
                          : '這天有 $dayTasks 件待辦',
                      style: sans(11.5, c: JC.muted),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: choosePlannerDate,
                icon: Icon(Icons.calendar_month_rounded, size: 17),
                label: Text('月曆', style: sans(12, c: JC.gold)),
                style: TextButton.styleFrom(foregroundColor: JC.gold),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: List.generate(7, (i) {
              final date = start.add(Duration(days: i));
              final active = ymd(date) == ymd(selectedDay);
              final isToday = ymd(date) == ymd(DateTime.now());
              final hasTask = tasks.any(
                (m) => m.isCompleted == 0 && dueDayOf(m.dueDate) == ymd(date),
              );
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => selectedDay = date),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: active ? JC.gold : Colors.transparent,
                      borderRadius: BorderRadius.circular(15),
                      border: !active && isToday
                          ? Border.all(color: JC.a(JC.gold, .55))
                          : null,
                    ),
                    child: Column(
                      children: [
                        Text(
                          weekdays[i],
                          style: sans(10, c: active ? JC.bg : JC.muted),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          '${date.day}',
                          style: sans(
                            15,
                            w: FontWeight.w700,
                            c: active ? JC.bg : JC.ivory,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: hasTask
                                ? (active ? JC.bg : JC.jade)
                                : Colors.transparent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  // ============================================================
  //  DATA (MemoStore)
  // ============================================================

  @override
  void initState() {
    super.initState();
    _taskVoicePlayer = AudioPlayer();
    WidgetsBinding.instance.addObserver(this);
    _notificationSubscription = DeadlineNotificationService
        .instance
        .navigationEvents
        .listen((_) {
          if (mounted) unawaited(_load());
        });
    _load(checkOverdueOnStartup: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_load());
    }
    if (!_focusRunning) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _focusLeftApp = true;
    } else if (state == AppLifecycleState.resumed && _focusLeftApp) {
      _focusLeftApp = false;
      toast('剛剛去哪了？回來了就繼續專心。');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationSubscription?.cancel();
    searchController.dispose();
    _chatButtonVisible.dispose();
    _hideCheer();
    for (final entry in _confettiEntries) {
      entry.remove();
    }
    _confettiEntries.clear();
    unawaited(_taskVoicePlayer.dispose());
    super.dispose();
  }

  Future<void> _playTaskAddedVoice() async {
    await _playTaskVoice('audio/task_added.mp3', '新增任務');
  }

  Future<void> _playTaskVoice(String asset, String label) async {
    // 目前提供的語音屬於顧北辰，白景川尚未有對應錄音。
    if (activePersona.id != 'gu') return;
    try {
      await _taskVoicePlayer.stop();
      await _taskVoicePlayer.setReleaseMode(ReleaseMode.stop);
      await _taskVoicePlayer.setVolume(0.9);
      if (!mounted) return;
      await _taskVoicePlayer.play(AssetSource(asset));
    } catch (error) {
      debugPrint('$label語音播放失敗：$error');
    }
  }

  void _focusVoice(String asset) {
    if (activePersona.id != 'gu') return;
    final message = switch (asset) {
      'audio/focus_start.mp3' => '開始專注。',
      'audio/focus_pause.mp3' => '已暫停專注。',
      'audio/focus_end.mp3' => '專注已結束。',
      _ => '專注狀態已更新。',
    };
    toast(message);
    unawaited(_playTaskVoice(asset, '專注'));
  }

  Future<void> _load({bool checkOverdueOnStartup = false}) async {
    try {
      await _loadReminderPreference();
      await _loadTaskSort();
      await MemoStore.instance.migrateInboxToNotes();
      var list = await MemoStore.instance.fetchMemos();
      var progress = await MemoStore.instance.fetchPersonaProgress();
      var canReadCloudProgress = true;
      if (await MemoStore.instance.hasPendingNotificationProgress() &&
          AuthService.instance.currentUser != null) {
        try {
          await AuthService.instance.saveCloudPersonaProgress(
            progress,
            throwOnError: true,
          );
          await MemoStore.instance.clearPendingNotificationProgress();
        } catch (error) {
          canReadCloudProgress = false;
          debugPrint('通知進度尚未同步：$error');
        }
      }
      if (checkOverdueOnStartup && canReadCloudProgress) {
        final cloud = await AuthService.instance.fetchCloudAffectionPoints();
        if (cloud != null) {
          if (cloud.points == null) {
            unawaited(AuthService.instance.saveCloudPersonaProgress(progress));
          } else {
            await MemoStore.instance.setPersonaProgress(
              PersonaProgress(
                coins: cloud.points!,
                owned: cloud.owned,
                selected: cloud.selected,
              ),
            );
            progress = await MemoStore.instance.fetchPersonaProgress();
          }
        }
      }

      if (list.isEmpty && kSeedDemoData && !_seeded) {
        _seeded = true;
        await _seed();
        list = await MemoStore.instance.fetchMemos();
      }
      final focus = await MemoStore.instance.fetchFocusRecords();

      if (!mounted) return;
      setState(() {
        memos = list;
        focusRecords = focus;
        personaProgress = progress;
        activePersona = personaById(progress.selected);
        loading = false;
        loadError = null;
      });
      unawaited(_syncDeadlineNotifications(list));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openNotificationDestination();
      });
      if (checkOverdueOnStartup && !_startupOverdueVoiceChecked) {
        _startupOverdueVoiceChecked = true;
        final hasOverdueTask = list.any(
          (memo) =>
              kindOf(memo) == 'task' &&
              memo.isCompleted == 0 &&
              isDueOverdue(memo.dueDate),
        );
        if (hasOverdueTask) {
          if (activePersona.id == 'gu') toast('有命令已逾期，請查看待辦。');
          unawaited(_playTaskVoice('audio/task_overdue.mp3', '任務逾期'));
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        loadError = '$e';
      });
    }
  }

  Future<void> _syncDeadlineNotifications([List<Memo>? source]) async {
    try {
      if (!reminderEnabled) {
        await DeadlineNotificationService.instance.cancelAll();
        return;
      }
      final current = source ?? memos;
      await DeadlineNotificationService.instance.syncTasks(
        current.where((memo) => kindOf(memo) == 'task'),
        persona: activePersona,
      );
    } catch (error) {
      debugPrint('更新任務通知失敗：$error');
    }
  }

  Future<void> _loadReminderPreference() async {
    if (_reminderPreferenceLoaded) return;
    _reminderPreferenceLoaded = true;
    try {
      final directory = await getApplicationSupportDirectory();
      final file = File('${directory.path}/deadline_reminders.txt');
      if (await file.exists()) {
        reminderEnabled = (await file.readAsString()).trim() != 'off';
      }
    } catch (_) {
      // 讀取偏好失敗時，使用預設開啟狀態。
    }
  }

  Future<void> _saveReminderPreference(bool enabled) async {
    try {
      final directory = await getApplicationSupportDirectory();
      await File('${directory.path}/deadline_reminders.txt')
          .writeAsString(enabled ? 'on' : 'off');
    } catch (error) {
      debugPrint('儲存截止提醒偏好失敗：$error');
    }
  }

  Future<void> _loadTaskSort() async {
    if (_taskSortLoaded) return;
    _taskSortLoaded = true;
    try {
      final directory = await getApplicationSupportDirectory();
      final file = File('${directory.path}/task_sort.txt');
      if (await file.exists()) {
        final sort = TaskSort.values.asNameMap()[(await file.readAsString())
            .trim()];
        taskOptions = taskOptions.copyWith(sort: sort);
      }
    } catch (_) {
      // 讀取偏好失敗時，使用預設的最近截止。
    }
  }

  Future<void> _saveTaskSort(TaskSort sort) async {
    try {
      final directory = await getApplicationSupportDirectory();
      await File('${directory.path}/task_sort.txt').writeAsString(sort.name);
    } catch (error) {
      debugPrint('儲存命令排序失敗：$error');
    }
  }

  void _setTaskOptions(TaskListOptions options) {
    if (options.sort != taskOptions.sort) {
      unawaited(_saveTaskSort(options.sort));
    }
    setState(() => taskOptions = options);
  }

  Future<void> _seed() async {
    final now = DateTime.now();
    String due(int days) => ymd(now.add(Duration(days: days)));
    String made(int i) => now.subtract(Duration(minutes: i)).toIso8601String();

    final seeds = <Memo>[
      Memo(
        title: '完成專題報告',
        content: '整理系統架構與功能介紹，確認簡報內容。',
        category: '學業',
        priority: '高',
        dueDate: due(1),
        isCompleted: 0,
        createdAt: made(0),
        memoType: 'task',
      ),
      Memo(
        title: '資料庫作業',
        content: '完成 SQL 語法練習。',
        category: '學業',
        priority: '中',
        dueDate: due(0),
        isCompleted: 0,
        createdAt: made(1),
        memoType: 'task',
      ),
      Memo(
        title: '物件導向期末簡報',
        content: '準備 UML 圖、系統展示與分工說明。',
        category: '學業',
        priority: '高',
        dueDate: due(3),
        isCompleted: 0,
        createdAt: made(2),
        memoType: 'task',
      ),
      Memo(
        title: '設計記吧！新介面',
        content: '黑紅配色、顧北辰立繪、統一的卡片與按鈕風格。',
        category: '工作',
        priority: '高',
        dueDate: '',
        isCompleted: 0,
        createdAt: made(3),
        memoType: 'note',
        isPinned: 1,
      ),
      Memo(
        title: '週末計畫',
        content: '安排休息時間，整理生活。',
        category: '生活',
        priority: '低',
        dueDate: '',
        isCompleted: 0,
        createdAt: made(4),
        memoType: 'note',
      ),
      Memo(
        title: '新的專題靈感',
        content: '想讓備忘錄擁有自己的角色與提醒系統。',
        category: '靈感',
        priority: '中',
        dueDate: '',
        isCompleted: 0,
        createdAt: made(5),
        memoType: 'note',
        isInbox: 0,
      ),
    ];

    for (final m in seeds) {
      await MemoStore.instance.insertMemo(m);
    }
  }

  /// 回傳是否已存進資料庫。[quiet] 為 true 時不顯示成功提示。
  Future<bool> _saveMemo({
    Memo? old,
    required String title,
    required String content,
    required String category,
    required String priority,
    required String due,
    required String kind,
    required bool pinned,
    required bool sendNotifications,
    required List<int> notificationOffsets,
    bool quiet = false,
  }) async {
    final memoType = kind == 'task' ? 'task' : 'note';
    const isInbox = 0;
    final savedDue = kind == 'task' ? due : '';

    try {
      if (old == null) {
        await MemoStore.instance.insertMemo(
          Memo(
            title: title,
            content: content,
            category: category,
            priority: priority,
            dueDate: savedDue,
            isCompleted: 0,
            createdAt: DateTime.now().toIso8601String(),
            memoType: memoType,
            isInbox: isInbox,
            isPinned: pinned ? 1 : 0,
            reminderEnabled: sendNotifications ? 1 : 0,
            notificationOffsets: jsonEncode(notificationOffsets),
          ),
        );
      } else {
        await MemoStore.instance.updateMemo(
          old.copyWith(
            title: title,
            content: content,
            category: category,
            priority: priority,
            dueDate: savedDue,
            memoType: memoType,
            isInbox: isInbox,
            isPinned: pinned ? 1 : 0,
            reminderEnabled: sendNotifications ? 1 : 0,
            notificationOffsets: jsonEncode(notificationOffsets),
          ),
        );
      }
      await _load();
      if (old == null && kind == 'task') {
        unawaited(_playTaskAddedVoice());
      }
      if (kind == 'task' &&
          sendNotifications &&
          due.isNotEmpty &&
          notificationOffsets.isNotEmpty &&
          reminderEnabled) {
        final allowed = await DeadlineNotificationService.instance
            .requestPermission();
        if (!allowed) {
          reminderEnabled = false;
          await _saveReminderPreference(false);
        }
        await _syncDeadlineNotifications();
        if (!allowed && mounted) {
          toast('任務已儲存。允許「記吧！」通知後，才能在鎖定畫面收到期限提醒。');
          return true;
        }
      }
      if (!quiet) {
        toast(old == null ? '已經替你記下來了。別讓我提醒第二次。' : '修改完成。照這個執行。');
      }
      return true;
    } catch (e) {
      toast('寫入失敗：$e');
      return false;
    }
  }

  /// 導覽列中間的「專注」：先選一件待辦，再進入計時畫面。
  Future<void> _openFocusPicker() async {
    final todo = tasks.where((m) => m.isCompleted == 0).toList()
      ..sort(_cmpTask);
    // 回傳 Memo 代表選了任務；回傳 true 代表要先新增一件。
    final choice = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: JC.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => FocusPickerSheet(tasks: todo),
    );
    if (!mounted) return;
    if (choice is Memo) await startFocusSession(choice);
    if (choice == true) _openQuickChat();
  }

  /// 往下看清單時收起右下角的頭貼，往上捲就再出現，才不會擋到命令。
  bool _onPageScroll(Notification notification) {
    if (notification is UserScrollNotification) {
      final metrics = notification.metrics;
      if (metrics.axis != Axis.vertical || metrics.maxScrollExtent <= 0) {
        return false;
      }
      if (notification.direction == ScrollDirection.reverse) {
        _chatButtonVisible.value = false;
      } else if (notification.direction == ScrollDirection.forward) {
        _chatButtonVisible.value = true;
      }
    } else if (notification is ScrollMetricsNotification) {
      // 清單變短、不能再捲動時，不能讓頭貼一直藏著。
      final metrics = notification.metrics;
      if (metrics.axis == Axis.vertical && metrics.maxScrollExtent <= 0) {
        _chatButtonVisible.value = true;
      }
    }
    return false;
  }

  void _openQuickChat() {
    unawaited(
      showQuickChat(
        context,
        remindersEnabled: () => reminderEnabled,
        onAdd: (task, {required priority, required reminders}) => _saveMemo(
          title: task.title,
          content: '',
          category: task.category ?? '生活',
          priority: priority,
          due: task.due?.toIso8601String() ?? '',
          kind: 'task',
          pinned: false,
          sendNotifications: reminders.isNotEmpty,
          notificationOffsets: reminders.isEmpty
              ? const [60, 1440]
              : reminders,
          quiet: true,
        ),
      ),
    );
  }

  Future<void> _applyPersonaProgress(PersonaProgress progress) async {
    final previousPersona = activePersona.id;
    if (mounted) {
      setState(() {
        personaProgress = progress;
        activePersona = personaById(progress.selected);
      });
      if (previousPersona != activePersona.id) {
        unawaited(_syncDeadlineNotifications());
      }
    }
    unawaited(AuthService.instance.saveCloudPersonaProgress(progress));
  }

  Future<void> _refreshPersonaProgress() async {
    await _applyPersonaProgress(
      await MemoStore.instance.fetchPersonaProgress(),
    );
  }

  void _showConfetti(Offset origin, {required bool big}) {
    if (prefersReducedMotion) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => ConfettiBurst(
        origin: origin,
        big: big,
        onDone: () {
          if (_confettiEntries.remove(entry)) entry.remove();
        },
      ),
    );
    _confettiEntries.add(entry);
    Overlay.of(context).insert(entry);
  }

  void _hideCheer() {
    _cheerEntry?.remove();
    _cheerEntry = null;
  }

  void _showCheer({required bool lastToday, required String reward}) {
    _hideCheer();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final persona = activePersona;
    final String message;
    if (persona.isDuo) {
      message = lastToday ? '今天的安排都完成了，一起休息一下吧。' : '完成了，我們一起做到了。';
    } else if (persona.id == 'bai') {
      message = lastToday ? '今天辛苦了，完成的事都值得好好休息。' : '完成了，你做得很好。';
    } else {
      message = lastToday ? '今天的待辦都完成了，留點時間休息吧。' : '已完成。做得不錯。';
    }
    final entry = OverlayEntry(
      builder: (_) => PersonaCheer(
        persona: persona,
        message: message,
        reward: reward,
        onDone: _hideCheer,
      ),
    );
    _cheerEntry = entry;
    Overlay.of(context).insert(entry);
  }

  Future<void> toggleDone(Memo m, Offset origin) async {
    final id = m.id;
    if (id == null) return;

    final done = m.isCompleted == 0;
    final i = memos.indexWhere((x) => x.id == id);
    if (i < 0) return;
    String? completionMessage;

    // 先更新畫面（樂觀更新），再寫資料庫
    setState(() {
      memos[i] = m.copyWith(
        isCompleted: done ? 1 : 0,
        completedAt: done ? DateTime.now().toIso8601String() : null,
        clearCompletedAt: !done,
      );
    });
    // 勾選當下立刻回饋：平常輕震加彩紛，高優先或今天最後一件時人物才出場。
    final completesTask = done && kindOf(m) == 'task';
    final lastToday = completesTask && isLastDueToday(m, tasks);
    final cheer = completesTask && (lastToday || m.priority == '高');
    _hideCheer();
    if (completesTask) {
      unawaited(HapticFeedback.lightImpact());
      _showConfetti(origin, big: cheer);
    }
    if (done && kindOf(m) == 'task') {
      unawaited(
        DeadlineNotificationService.instance.cancelTask(m).catchError((
          Object error,
        ) {
          debugPrint('取消命令通知失敗：$error');
        }),
      );
    }
    try {
      if (done && kindOf(m) == 'task') {
        final gained = await MemoStore.instance.completeMemoAndAward(
          id,
          m.dueDate,
        );
        unawaited(_playTaskVoice('audio/task_done.mp3', '完成任務'));
        if (gained > 0) {
          completionMessage = '任務完成，獲得 $gained 金幣。';
        } else {
          completionMessage = '任務完成。這項任務的金幣已領取過。';
        }
        // 人物的對話框會顯示金幣，取代底部提示。
        final stillDone = memos.any((x) => x.id == id && x.isCompleted == 1);
        if (mounted && cheer && stillDone && !prefersReducedMotion) {
          _showCheer(
            lastToday: lastToday,
            reward: gained > 0 ? '獲得 $gained 金幣' : '金幣已領取過',
          );
          completionMessage = null;
        }
      } else {
        await MemoStore.instance.updateCompletionStatus(id, done);
        toast(done ? '已完成。做得不錯。' : '已恢復待辦狀態，重新安排吧。');
      }
      await _refreshPersonaProgress();
      await _syncDeadlineNotifications();
      if (mounted) {
        if (completionMessage != null) toast(completionMessage);
      }
    } catch (e) {
      toast('寫入失敗：$e');
      await _load();
    }
  }

  Future<void> togglePin(Memo m) async {
    try {
      await MemoStore.instance.updateMemo(
        m.copyWith(isPinned: m.isPinned == 1 ? 0 : 1),
      );
      await _load();
      toast(m.isPinned == 1 ? '已取消置頂。' : '已置頂。最重要的，永遠放在最前面。');
    } catch (e) {
      toast('寫入失敗：$e');
    }
  }

  void _openNotificationDestination() {
    if (!mounted || loading) return;
    final destination = DeadlineNotificationService.instance.takeNavigation();
    if (destination == null) return;
    final matches = memos.where((m) => m.id == destination.memoId);
    if (matches.isEmpty) {
      toast('這則通知對應的命令已不存在。');
      return;
    }
    final memo = matches.first;
    if (destination.focus && kindOf(memo) == 'task' && memo.isCompleted == 0) {
      unawaited(startFocusSession(memo, autoStart: true));
    } else {
      unawaited(_showNotificationDetail(memo));
    }
  }

  Future<void> _showNotificationDetail(Memo memo) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: JC.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      kindOf(memo) == 'task' ? '命令詳情' : '記事詳情',
                      style: sans(14, c: JC.muted),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Text(memo.title, style: serif(24)),
              const SizedBox(height: 12),
              Text('分類  ·  ${memo.category}', style: sans(15, c: JC.gold)),
              if (memo.dueDate.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  '截止  ·  ${memo.dueDate.replaceFirst('T', ' ')}',
                  style: sans(14, c: JC.muted),
                ),
              ],
              if (memo.content.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(memo.content, style: sans(16, h: 1.5)),
              ],
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(context, 'edit'),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('編輯'),
                  ),
                  if (kindOf(memo) == 'task' && memo.isCompleted == 0)
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context, 'focus'),
                      icon: const Icon(Icons.timer_outlined),
                      label: const Text('開始專注'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'edit') openEditor(memo: memo);
    if (action == 'focus') await startFocusSession(memo);
  }

  Future<void> startFocusSession(Memo memo, {bool autoStart = false}) async {
    if (_focusRunning) {
      toast('專注模式已經開始了。先把眼前這件事完成。');
      return;
    }
    _focusRunning = false;
    final elapsed = await Navigator.of(context).push<Duration>(
      fadeRoute(
        FocusSessionScreen(
          memo: memo,
          autoStart: autoStart,
          onRunningChanged: (running) => _focusRunning = running,
          onVoice: _focusVoice,
        ),
        ms: 350,
      ),
    );
    _focusRunning = false;
    _focusLeftApp = false;
    if (elapsed == null || elapsed.inSeconds < 60 || memo.id == null) return;
    try {
      await MemoStore.instance.recordFocusSession(memo.id!, elapsed.inSeconds);
      final focus = await MemoStore.instance.fetchFocusRecords();
      if (mounted) setState(() => focusRecords = focus);
      await _refreshPersonaProgress();
      toast('專注了 ${elapsed.inMinutes} 分鐘，獲得 5 金幣。');
    } catch (e) {
      toast('專注完成，但紀錄沒有存好：$e');
    }
  }

  Future<void> deleteNow(Memo m) async {
    final id = m.id;
    if (id == null) return;

    setState(() => memos.removeWhere((x) => x.id == id));

    try {
      await MemoStore.instance.deleteMemo(id);
      await _syncDeadlineNotifications();
      toast('已刪除。');
    } catch (e) {
      toast('刪除失敗：$e');
      await _load();
    }
  }

  Future<void> requestDelete(Memo memo) async {
    if (await confirmDelete(memo)) await deleteNow(memo);
  }

  // ============================================================
  //  FEEDBACK
  // ============================================================

  void toast(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: JC.surface2,
        elevation: 0,
        margin: EdgeInsets.fromLTRB(20, 0, 20, 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: JC.a(JC.gold, 0.25)),
        ),
        content: Text(message, style: sans(13.5, w: FontWeight.w500)),
        duration: const Duration(milliseconds: 2200),
      ),
    );
  }

  Future<bool> confirmDelete(Memo m) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: JC.sheet,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: JC.line),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('確認刪除？', style: serif(21)),
              const SizedBox(height: 10),
              Text(
                '「${m.title}」刪除後無法復原。',
                style: sans(14, c: JC.muted, h: 1.7),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: JC.ivory,
                        side: BorderSide(color: JC.line),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text('取消', style: sans(14, w: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: JC.crimson,
                        foregroundColor: JC.ivory,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text('照辦', style: sans(14, w: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return result ?? false;
  }

  // ============================================================
  //  NAVIGATION
  // ============================================================

  void changePage(int index) {
    _chatButtonVisible.value = true;
    setState(() {
      currentIndex = index;
      searchText = '';
      searchController.clear();
      taskFilter = 0;
      showOlderDone = false;
    });
  }

  void _setDarkMode(bool value) {
    if (appTheme.isDark == value) return;
    unawaited(appTheme.setDark(value));
    setState(() {});
  }

  void replaySplash() {
    Navigator.of(context).push(
      fadeRoute(
        SplashScreen(onEnter: (ctx) => Navigator.of(ctx).pop()),
        ms: 600,
      ),
    );
  }

  // ============================================================
  //  BOSS MESSAGE (bottom sheet)
  // ============================================================

  void showBossMessage() {
    final extra = randomQuote;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: JC.sheet,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: JC.a(JC.gold, 0.25)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 220,
                  decoration: BoxDecoration(color: JC.surface2),
                  child: Stack(
                    children: [
                      Positioned(
                        right: 16,
                        top: 10,
                        bottom: 0,
                        child: bossPicture(
                          fit: BoxFit.fitHeight,
                          alignment: Alignment.bottomRight,
                        ),
                      ),
                      Positioned(
                        left: 22,
                        bottom: 20,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('總裁親自提醒', style: sans(12, c: JC.gold, ls: 3)),
                            const SizedBox(height: 8),
                            Text(bossName, style: serif(32, ls: 4)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('「$bossQuote」', style: serif(19, h: 1.6)),
                      const SizedBox(height: 12),
                      Text(extra, style: sans(13.5, c: JC.gold, h: 1.7)),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton(
                          onPressed: () => Navigator.pop(sheetContext),
                          style: FilledButton.styleFrom(
                            backgroundColor: JC.crimson,
                            foregroundColor: JC.ivory,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: Text(
                            '遵命，現在就去',
                            style: sans(15, w: FontWeight.w700, ls: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ============================================================
  //  MEMO ACTIONS (long press)
  // ============================================================

  void showMemoActions(Memo m) {
    showModalBottomSheet(
      context: context,
      backgroundColor: JC.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        Widget row(
          IconData icon,
          String label,
          Color color,
          VoidCallback onTap,
        ) {
          return Pressable(
            scale: 0.98,
            onTap: () {
              Navigator.pop(sheetContext);
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Icon(icon, color: color, size: 22),
                  const SizedBox(width: 16),
                  Text(
                    label,
                    style: sans(15.5, w: FontWeight.w500, c: color),
                  ),
                ],
              ),
            ),
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: JC.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  m.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: serif(18),
                ),
                const SizedBox(height: 6),
                row(
                  Icons.edit_outlined,
                  '編輯',
                  JC.ivory,
                  () => openEditor(memo: m),
                ),
                if (kindOf(m) == 'task' && m.isCompleted == 0)
                  row(
                    Icons.timer_outlined,
                    '開始專注',
                    JC.gold,
                    () => startFocusSession(m),
                  ),
                row(
                  m.isPinned == 1
                      ? Icons.push_pin_outlined
                      : Icons.push_pin_rounded,
                  m.isPinned == 1 ? '取消置頂' : '置頂',
                  JC.ivory,
                  () => togglePin(m),
                ),
                row(Icons.delete_outline_rounded, '刪除', JC.crimson, () async {
                  final ok = await confirmDelete(m);
                  if (ok) await deleteNow(m);
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  // ============================================================
  //  EDITOR (bottom sheet)
  // ============================================================

  void openEditor({Memo? memo}) {
    final titleController = TextEditingController(text: memo?.title ?? '');
    final contentController = TextEditingController(text: memo?.content ?? '');

    String category = memo?.category ?? '生活';
    String priority = memo?.priority ?? '中';
    String due = memo?.dueDate ?? '';
    bool pinned = (memo?.isPinned ?? 0) == 1;
    bool sendNotifications = (memo?.reminderEnabled ?? 0) == 1;
    final reminderOffsets = <int>{
      ...(() {
        try {
          return (jsonDecode(memo?.notificationOffsets ?? '[1440,60]') as List)
              .whereType<num>()
              .map((value) => value.toInt());
        } catch (_) {
          return <int>[1440, 60];
        }
      })(),
    };
    bool titleError = false;

    // 新增時只寫記事，命令改由右下角的對話新增。
    String kind = memo != null ? kindOf(memo) : 'note';

    const kindKeys = ['note', 'task'];
    const kindLabels = ['記事', '命令'];
    const priorities = ['高', '中', '低'];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      useSafeArea: true,
      backgroundColor: JC.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setS) {
            Widget label(String text) => Padding(
              padding: const EdgeInsets.only(top: 22, bottom: 10),
              child: Text(text, style: sans(12.5, c: JC.muted, ls: 1.5)),
            );

            Future<void> pickDate() async {
              final picked = await pickDueDateTime(context, due);
              if (picked != null) setS(() => due = picked.toIso8601String());
            }

            Future<void> addCustomReminder() async {
              final result = await showModalBottomSheet<int>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                backgroundColor: JC.surface,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                builder: (_) => const _CustomReminderSheet(),
              );
              if (result != null) setS(() => reminderOffsets.add(result));
            }

            String customReminderLabel(int minutes) {
              if (minutes % 10080 == 0) return '${minutes ~/ 10080} 週前';
              if (minutes % 1440 == 0) return '${minutes ~/ 1440} 天前';
              if (minutes % 60 == 0) return '${minutes ~/ 60} 小時前';
              return '$minutes 分鐘前';
            }

            final standardReminders = <MapEntry<int, String>>[
              const MapEntry(0, '截止時間'),
              const MapEntry(10, '10 分鐘前'),
              const MapEntry(60, '1 小時前'),
              const MapEntry(1440, '1 天前'),
              const MapEntry(7200, '5 天前'),
              const MapEntry(10080, '1 週前'),
            ];
            final reminderOptions = [
              ...standardReminders,
              ...reminderOffsets
                  .where(
                    (minutes) => !standardReminders.any(
                      (option) => option.key == minutes,
                    ),
                  )
                  .map(
                    (minutes) =>
                        MapEntry(minutes, customReminderLabel(minutes)),
                  ),
            ];

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: JC.line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            memo == null
                                ? (kind == 'task' ? '下達新命令' : '新增記事')
                                : (kind == 'task' ? '修改命令' : '修改記事'),
                            style: serif(24),
                          ),
                        ),
                        IconButton(
                          tooltip: '關閉',
                          onPressed: () => Navigator.pop(sheetContext),
                          icon: Icon(Icons.close_rounded, color: JC.muted),
                        ),
                      ],
                    ),
                    if (memo == null) ...[
                      const SizedBox(height: 6),
                      Text(
                        kind == 'task' ? '說吧，這次有什麼事要我替你記住？' : '把想法記下來。',
                        style: sans(13.5, c: JC.muted),
                      ),
                    ],
                    const SizedBox(height: 20),

                    if (memo != null)
                      Segmented(
                        options: kindLabels,
                        index: kindKeys.indexOf(kind),
                        onChanged: (i) => setS(() => kind = kindKeys[i]),
                      ),

                    label('標題'),
                    Container(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: titleError ? JC.crimson : JC.line,
                          ),
                        ),
                      ),
                      child: TextField(
                        controller: titleController,
                        style: serif(22),
                        keyboardType: TextInputType.text,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        enableSuggestions: false,
                        cursorColor: JC.crimson,
                        onChanged: (_) {
                          // Do not rebuild while the IME is composing Zhuyin.
                          if (titleError &&
                              titleController.value.composing.isCollapsed) {
                            setS(() => titleError = false);
                          }
                        },
                        decoration: InputDecoration(
                          hintText: '想記住什麼？',
                          hintStyle: serif(22, c: JC.a(JC.muted, 0.6)),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    if (titleError)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '標題都不寫，是想讓我替你猜嗎？',
                          style: sans(12.5, c: JC.crimson),
                        ),
                      ),

                    label(kind == 'task' ? '備註（選填）' : '內容'),
                    TextField(
                      controller: contentController,
                      minLines: kind == 'task' ? 2 : 3,
                      maxLines: kind == 'task' ? 3 : 6,
                      style: sans(14.5, h: 1.6),
                      keyboardType: TextInputType.multiline,
                      autocorrect: false,
                      enableSuggestions: false,
                      cursorColor: JC.crimson,
                      decoration: InputDecoration(
                        hintText: '寫下細節……',
                        hintStyle: sans(14.5, c: JC.a(JC.muted, 0.6)),
                        filled: true,
                        fillColor: JC.surface2,
                        contentPadding: const EdgeInsets.all(16),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: JC.line),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: JC.line),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: JC.a(JC.gold, 0.7)),
                        ),
                      ),
                    ),

                    label(kind == 'task' ? '分類／標籤' : '分類'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: kCategories
                          .map(
                            (c) => pill(
                              c,
                              category == c,
                              () => setS(() => category = c),
                            ),
                          )
                          .toList(),
                    ),

                    if (kind == 'task') ...[
                      label('優先程度'),
                      Segmented(
                        options: const ['高優先', '中優先', '低優先'],
                        index: priorities.indexOf(priority),
                        dots: priorities.map(priorityColor).toList(),
                        onChanged: (i) => setS(() => priority = priorities[i]),
                      ),

                      label('截止日期與時間'),
                      Pressable(
                        scale: 0.99,
                        onTap: pickDate,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: cardBox(color: JC.surface2, radius: 16),
                          child: Row(
                            children: [
                              Icon(
                                Icons.event_rounded,
                                color: JC.gold,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  due.isEmpty ? '未設定' : _formatDueDateTime(due),
                                  style: sans(
                                    14.5,
                                    c: due.isEmpty ? JC.muted : JC.ivory,
                                    w: due.isEmpty
                                        ? FontWeight.w400
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (due.isNotEmpty)
                                GestureDetector(
                                  onTap: () => setS(() => due = ''),
                                  child: Icon(
                                    Icons.close_rounded,
                                    color: JC.muted,
                                    size: 20,
                                  ),
                                )
                              else
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: JC.muted,
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: cardBox(color: JC.surface2, radius: 16),
                        child: Row(
                          children: [
                            Icon(
                              Icons.notifications_active_outlined,
                              color: sendNotifications ? JC.gold : JC.muted,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Text('發送通知', style: sans(14.5))),
                            JSwitch(
                              value: sendNotifications,
                              onChanged: (value) =>
                                  setS(() => sendNotifications = value),
                            ),
                          ],
                        ),
                      ),
                      if (sendNotifications) ...[
                        label('通知時間'),
                        Text('可複選提醒時間，也能新增自訂時間。', style: sans(12, c: JC.muted)),
                        const SizedBox(height: 8),
                        ...reminderOptions.map(
                          (option) => CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.trailing,
                            activeColor: JC.gold,
                            title: Text(option.value, style: sans(14)),
                            value: reminderOffsets.contains(option.key),
                            onChanged: (selected) => setS(() {
                              if (selected == true) {
                                reminderOffsets.add(option.key);
                              } else {
                                reminderOffsets.remove(option.key);
                              }
                            }),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: addCustomReminder,
                            icon: Icon(Icons.add_rounded, color: JC.gold),
                            label: Text('自訂時間…', style: sans(13, c: JC.gold)),
                          ),
                        ),
                      ],
                    ],

                    if (kind == 'note') ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: cardBox(color: JC.surface2, radius: 16),
                        child: Row(
                          children: [
                            Icon(
                              Icons.push_pin_outlined,
                              color: JC.gold,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Text('置頂', style: sans(14.5))),
                            JSwitch(
                              value: pinned,
                              onChanged: (v) => setS(() => pinned = v),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 26),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton(
                        onPressed: () {
                          final t = titleController.text.trim();
                          if (t.isEmpty) {
                            setS(() => titleError = true);
                            return;
                          }
                          Navigator.pop(sheetContext);
                          _saveMemo(
                            old: memo,
                            title: t,
                            content: contentController.text.trim(),
                            category: category,
                            priority: priority,
                            due: due,
                            kind: kind,
                            pinned: pinned,
                            sendNotifications: sendNotifications,
                            notificationOffsets: reminderOffsets.toList()
                              ..sort(),
                          );
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: JC.crimson,
                          foregroundColor: JC.ivory,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: Text(
                          '就這麼辦',
                          style: sans(16, w: FontWeight.w700),
                        ),
                      ),
                    ),
                    if (memo != null)
                      Center(
                        child: TextButton.icon(
                          onPressed: () async {
                            final confirmed = await confirmDelete(memo);
                            if (!confirmed || !sheetContext.mounted) return;
                            Navigator.pop(sheetContext);
                            await deleteNow(memo);
                          },
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: JC.crimson,
                          ),
                          label: Text(
                            '刪除${kind == 'task' ? '命令' : '記事'}',
                            style: sans(14, c: JC.crimson),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() async {
      // 面板收合動畫期間輸入框還在畫面上，等動畫結束再釋放。
      await Future<void>.delayed(const Duration(milliseconds: 600));
      titleController.dispose();
      contentController.dispose();
    });
  }

  // ============================================================
  //  SHARED UI BLOCKS
  // ============================================================

  Widget buildHeader({
    String? eyebrow,
    required String title,
    String? caption,
    bool back = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (back) ...[
            Pressable(
              onTap: () => changePage(0),
              child: Container(
                width: 42,
                height: 42,
                decoration: cardBox(radius: 14),
                child: Icon(
                  Icons.arrow_back_rounded,
                  color: JC.ivory,
                  size: 22,
                ),
              ),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (eyebrow != null && eyebrow.isNotEmpty) ...[
                  Text(eyebrow, style: sans(12.5, c: JC.muted, ls: 1.5)),
                  const SizedBox(height: 4),
                ],
                Text(title, style: serif(28)),
                if (caption != null) ...[
                  const SizedBox(height: 4),
                  Text(caption, style: sans(13, c: JC.muted)),
                ],
              ],
            ),
          ),
          Tooltip(
            message: '角色商店',
            child: Pressable(
              onTap: openPersonaShop,
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: cardBox(radius: 21),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CoinIcon(coins: personaProgress.coins, size: 19),
                    const SizedBox(width: 5),
                    RollingNumber(
                      personaProgress.coins,
                      style: sans(14, c: JC.gold),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!back) ...[
            const SizedBox(width: 10),
            Pressable(
              onTap: () => changePage(4),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: JC.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: JC.line),
                ),
                child: Icon(Icons.settings_outlined, color: JC.gold, size: 22),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget sectionHeader(String title, {String? action, VoidCallback? onAction}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 30, 0, 14),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 16,
            decoration: BoxDecoration(
              color: JC.crimson,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Text(title, style: serif(18)),
          const Spacer(),
          if (action != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAction,
              child: Row(
                children: [
                  Text(action, style: sans(12.5, c: JC.muted)),
                  Icon(Icons.chevron_right_rounded, size: 18, color: JC.muted),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget buildSearch() {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: c),
    );

    return TextField(
      controller: searchController,
      style: sans(14.5),
      cursorColor: JC.crimson,
      onChanged: (v) => setState(() => searchText = v),
      decoration: InputDecoration(
        hintText: '想找什麼？說，我替你找。',
        hintStyle: sans(14, c: JC.muted),
        prefixIcon: Icon(Icons.search_rounded, color: JC.muted, size: 22),
        suffixIcon: searchText.isEmpty
            ? null
            : GestureDetector(
                onTap: () => setState(() {
                  searchText = '';
                  searchController.clear();
                }),
                child: Icon(Icons.close_rounded, color: JC.muted, size: 20),
              ),
        filled: true,
        fillColor: JC.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: border(JC.line),
        enabledBorder: border(JC.line),
        focusedBorder: border(JC.a(JC.gold, 0.6)),
      ),
    );
  }

  Widget emptyState(
    IconData icon,
    String title,
    String caption, {
    String actionLabel = '現在就新增',
    VoidCallback? onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 20),
      child: Column(
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: JC.line),
              color: JC.surface,
            ),
            child: Icon(icon, color: JC.muted, size: 32),
          ),
          const SizedBox(height: 20),
          Text(title, style: serif(18)),
          const SizedBox(height: 8),
          Text(
            caption,
            textAlign: TextAlign.center,
            style: sans(13.5, c: JC.muted, h: 1.8),
          ),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed:
                onAction ??
                (currentIndex == 1 ? () => openEditor() : _openQuickChat),
            style: OutlinedButton.styleFrom(
              foregroundColor: JC.ivory,
              side: BorderSide(color: JC.a(JC.gold, 0.5)),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
            ),
            child: Text(actionLabel, style: sans(13.5, w: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // ============================================================
  //  MEMO WIDGETS
  // ============================================================

  Widget metaText(String text, {Color? color, IconData? icon}) {
    final textColor = color ?? JC.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: textColor),
          const SizedBox(width: 4),
        ],
        Text(
          text,
          style: sans(12, c: textColor, w: FontWeight.w500),
        ),
      ],
    );
  }

  Widget memoMoreMenu(Memo memo) {
    return Transform.translate(
      offset: const Offset(6, 0),
      child: PopupMenuButton<String>(
        tooltip: '更多選項',
        padding: EdgeInsets.zero,
        color: JC.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: JC.line),
        ),
        child: SizedBox(
          width: 30,
          height: 30,
          child: Icon(Icons.more_horiz_rounded, size: 21, color: JC.muted),
        ),
        onSelected: (action) {
          if (action == 'edit') {
            openEditor(memo: memo);
          } else if (action == 'delete') {
            requestDelete(memo);
          } else if (action == 'focus') {
            startFocusSession(memo);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: 'edit',
            child: Row(
              children: [
                Icon(Icons.edit_outlined, size: 19, color: JC.ivory),
                const SizedBox(width: 12),
                Text('編輯', style: sans(14)),
              ],
            ),
          ),
          if (kindOf(memo) == 'task' && memo.isCompleted == 0)
            PopupMenuItem(
              value: 'focus',
              child: Row(
                children: [
                  Icon(Icons.timer_outlined, size: 19, color: JC.gold),
                  const SizedBox(width: 12),
                  Text('開始專注', style: sans(14)),
                ],
              ),
            ),
          PopupMenuItem(
            value: 'delete',
            child: Row(
              children: [
                Icon(Icons.delete_outline_rounded, size: 19, color: JC.crimson),
                const SizedBox(width: 12),
                Text('刪除', style: sans(14, c: JC.crimson)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 任務列：圓形勾選、標題、分類、截止與優先標籤。
  Widget buildTaskTile(Memo m, int index) {
    final done = m.isCompleted == 1;
    final due = dueInfoOf(m);
    final high = m.priority == '高' && !done;

    final tile = Pressable(
      scale: 0.985,
      onTap: () => openEditor(memo: m),
      onLongPress: () => showMemoActions(m),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.fromLTRB(6, 10, 14, 10),
        decoration: BoxDecoration(
          color: done ? JC.a(JC.surface, 0.55) : JC.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: high ? JC.a(JC.crimson, 0.5) : JC.line),
        ),
        child: Row(
          children: [
            RoundCheck(
              checked: done,
              onTap: (origin) => toggleDone(m, origin),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style:
                        sans(
                          15.5,
                          w: FontWeight.w600,
                          c: done ? JC.muted : JC.ivory,
                        ).copyWith(
                          decoration: done ? TextDecoration.lineThrough : null,
                          decorationColor: JC.muted,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      metaText(
                        m.category,
                        color: done ? JC.muted : catColor(m.category),
                      ),
                      if (due != null)
                        metaText(
                          due.text,
                          color: due.color,
                          icon: due.overdue
                              ? Icons.error_outline_rounded
                              : Icons.schedule_rounded,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (m.isPinned == 1)
                  Padding(
                    padding: EdgeInsets.only(bottom: 4),
                    child: Icon(
                      Icons.push_pin_rounded,
                      size: 14,
                      color: JC.gold,
                    ),
                  ),
                if (!done)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: JC.a(priorityColor(m.priority), 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      m.priority,
                      style: sans(
                        11.5,
                        c: priorityColor(m.priority),
                        w: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            memoMoreMenu(m),
          ],
        ),
      ),
    );

    return Reveal(
      delayMs: 50 * math.min(index, 8),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Dismissible(
          key: ValueKey('task_${m.id}'),
          direction: DismissDirection.endToStart,
          confirmDismiss: (_) => confirmDelete(m),
          onDismissed: (_) => deleteNow(m),
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            decoration: BoxDecoration(
              color: JC.a(JC.crimson, 0.18),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(Icons.delete_outline_rounded, color: JC.crimson),
          ),
          child: tile,
        ),
      ),
    );
  }

  /// 記事卡片（雙欄瀑布流用）
  Widget buildNoteCard(Memo m, {bool compact = false}) {
    final created = DateTime.tryParse(m.createdAt);
    final accent = catColor(m.category);

    return Pressable(
      scale: 0.97,
      onTap: () => openEditor(memo: m),
      onLongPress: () => showMemoActions(m),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 9, 16, 16),
        decoration: cardBox(radius: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  m.category,
                  style: sans(11.5, c: accent, w: FontWeight.w600),
                ),
                const Spacer(),
                if (m.isPinned == 1)
                  Icon(Icons.push_pin_rounded, size: 14, color: JC.gold),
                memoMoreMenu(m),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              m.title,
              maxLines: compact ? 2 : 3,
              overflow: TextOverflow.ellipsis,
              style: serif(16, h: 1.4),
            ),
            if (m.content.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                m.content,
                maxLines: compact ? 2 : 5,
                overflow: TextOverflow.ellipsis,
                style: sans(12.5, c: JC.muted, h: compact ? 1.5 : 1.65),
              ),
            ],
            if (created != null) ...[
              const SizedBox(height: 12),
              Text(
                '${created.month}/${created.day}',
                style: sans(11, c: JC.a(JC.muted, 0.7)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 記事格子的第一格，點了就寫新記事。
  Widget buildWriteNoteCard() {
    return Semantics(
      button: true,
      child: Pressable(
        scale: 0.97,
        onTap: () => openEditor(),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 112),
          decoration: BoxDecoration(
            color: JC.a(JC.gold, 0.08),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: JC.a(JC.gold, 0.55)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_rounded, size: 28, color: JC.gold),
              const SizedBox(height: 6),
              Text('寫記事', style: sans(14, c: JC.gold)),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildNoteGrid(List<Memo> list) {
    final left = <Widget>[];
    final right = <Widget>[];

    // 搜尋結果裡不放「寫記事」。
    final showWrite = searchText.trim().isEmpty;
    if (showWrite) {
      left.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: buildWriteNoteCard(),
        ),
      );
    }

    for (int i = 0; i < list.length; i++) {
      final w = Reveal(
        delayMs: 50 * math.min(i, 8),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: buildNoteCard(list[i]),
        ),
      );
      (i.isEven == showWrite ? right : left).add(w);
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Column(children: left)),
        const SizedBox(width: 12),
        Expanded(child: Column(children: right)),
      ],
    );
  }

  /// 機密檔案：鎖頭 + 標題，內容只露一行
  Widget buildSecretTile(Memo m, int index) {
    final created = DateTime.tryParse(m.createdAt);

    return Reveal(
      delayMs: 50 * math.min(index, 8),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Dismissible(
          key: ValueKey('secret_${m.id}'),
          direction: DismissDirection.endToStart,
          confirmDismiss: (_) => confirmDelete(m),
          onDismissed: (_) => deleteNow(m),
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            decoration: BoxDecoration(
              color: JC.a(JC.crimson, 0.18),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(Icons.delete_outline_rounded, color: JC.crimson),
          ),
          child: Pressable(
            scale: 0.985,
            onTap: () => openEditor(memo: m),
            onLongPress: () => showMemoActions(m),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: cardBox(radius: 18),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: JC.a(JC.crimson, 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.lock_rounded,
                      color: JC.crimson,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(15.5, w: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          m.content.isEmpty ? '（沒有內容）' : m.content,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(12.5, c: JC.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (created != null)
                    Text(
                      '${created.month}/${created.day}',
                      style: sans(11.5, c: JC.a(JC.muted, 0.8)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ============================================================
  //  HOME
  // ============================================================

  Widget buildCoachNudge(Memo? nextTask) {
    final overdue = nextTask != null && (dueInfoOf(nextTask)?.overdue ?? false);
    final message = nextTask == null
        ? '今天先休息一下，或安排下一件事。'
        : activePersona.isDuo
        ? (overdue ? '我們一起重新安排這件事。' : '我們陪你一起完成這件事。')
        : activePersona.id == 'bai'
        ? (overdue ? '我們一起重新安排時間，好嗎？' : '慢慢來，我會陪著你。')
        : (overdue ? '先重新安排期限，接著處理。' : '先完成這件，其他的稍後再說。');

    return Container(
      decoration: cardBox(radius: 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final imageWidth = (constraints.maxWidth * 0.38).clamp(90.0, 190.0);
          return ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 158),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('$bossName・今日提醒', style: sans(12, c: JC.gold)),
                            const SizedBox(height: 7),
                            Text(
                              nextTask?.title ?? '今天沒有待辦',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: serif(19, h: 1.3),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              message,
                              style: sans(13, c: JC.muted, h: 1.45),
                            ),
                            if (nextTask != null) ...[
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: () => startFocusSession(nextTask),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: JC.gold,
                                  backgroundColor: JC.a(JC.gold, 0.1),
                                  side: BorderSide(color: JC.a(JC.gold, 0.35)),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 9,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.timer_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  '開始專注',
                                  style: sans(13, c: JC.gold),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      width: imageWidth,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned.fill(
                            child: Image.asset(
                              bossAsset,
                              fit: BoxFit.cover,
                              alignment: Alignment.topCenter,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget buildCoinCard() {
    final next = bossPersonas.where(
      (p) => !personaProgress.owned.contains(p.id),
    );
    final target = next.isEmpty ? null : next.first;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      decoration: BoxDecoration(
        color: JC.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: JC.a(JC.gold, 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: JC.a(JC.gold, 0.12),
                  shape: BoxShape.circle,
                ),
                child: CoinIcon(coins: personaProgress.coins, size: 21),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('金幣餘額', style: sans(12, c: JC.muted)),
                    const SizedBox(height: 3),
                    Text(
                      '目前角色 · $bossName',
                      style: serif(17, c: JC.ivory, w: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  RollingNumber(
                    personaProgress.coins,
                    style: serif(22, c: JC.gold, w: FontWeight.w700),
                  ),
                  Text('COINS', style: sans(9, c: JC.muted, ls: 1.2)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 13),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: TweenAnimationBuilder<double>(
              tween: Tween(
                begin: 0,
                end: target == null
                    ? 1
                    : (personaProgress.coins / target.cost).clamp(0.0, 1.0),
              ),
              duration: prefersReducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, value, __) => LinearProgressIndicator(
                value: value,
                minHeight: 7,
                backgroundColor: JC.line,
                valueColor: AlwaysStoppedAnimation<Color>(JC.gold),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: openPersonaShop,
              icon: Icon(Icons.people_outline_rounded, color: JC.gold),
              label: Text('角色商店', style: sans(13, c: JC.gold)),
            ),
          ),
        ],
      ),
    );
  }

  void openPersonaShop() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: JC.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        bool busy = false;
        return StatefulBuilder(
          builder: (context, setSheetState) => FractionallySizedBox(
            heightFactor: 0.85,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
              children: [
                Row(
                  children: [
                    Expanded(child: Text('角色商店', style: serif(24))),
                    Text(
                      '${personaProgress.coins} 金幣',
                      style: sans(15, c: JC.gold),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final persona in bossPersonas)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: cardBox(radius: 18),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          PersonaShopPortrait(
                            persona: persona,
                            locked: !personaProgress.owned.contains(
                              persona.id,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  persona.name,
                                  style: serif(
                                    19,
                                    c:
                                        personaProgress.owned.contains(
                                          persona.id,
                                        )
                                        ? null
                                        : JC.muted,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  persona.introduction,
                                  style: sans(13, c: JC.muted, h: 1.4),
                                ),
                                const SizedBox(height: 8),
                                if (personaProgress.selected == persona.id)
                                  Text('使用中', style: sans(13, c: JC.gold))
                                else
                                  FilledButton(
                                    onPressed:
                                        busy ||
                                            (!personaProgress.owned
                                                    .contains(persona.id) &&
                                                personaProgress.coins <
                                                    persona.cost)
                                        ? null
                                        : () async {
                                            setSheetState(
                                              () => busy = true,
                                            );
                                            try {
                                              if (personaProgress.owned
                                                  .contains(persona.id)) {
                                                final progress =
                                                    await MemoStore.instance
                                                        .selectPersona(
                                                          persona.id,
                                                        );
                                                if (progress != null) {
                                                  await _applyPersonaProgress(
                                                    progress,
                                                  );
                                                  if (sheetContext
                                                      .mounted) {
                                                    Navigator.pop(
                                                      sheetContext,
                                                    );
                                                    replaySplash();
                                                  }
                                                  return;
                                                }
                                              } else {
                                                final progress =
                                                    await MemoStore.instance
                                                        .unlockPersona(
                                                          persona,
                                                        );
                                                if (progress != null) {
                                                  await _applyPersonaProgress(
                                                    progress,
                                                  );
                                                  toast(
                                                    '已解鎖${persona.name}，可以切換角色了。',
                                                  );
                                                }
                                              }
                                            } catch (error) {
                                              toast('角色設定失敗：$error');
                                            } finally {
                                              if (sheetContext.mounted) {
                                                setSheetState(
                                                  () => busy = false,
                                                );
                                              }
                                            }
                                          },
                                    child: Text(
                                      personaProgress.owned.contains(
                                            persona.id,
                                          )
                                          ? '切換角色'
                                          : '解鎖 · ${persona.cost} 金幣',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  int _cmpTask(Memo a, Memo b) => compareTasks(a, b);

  Widget buildCalendarPage() {
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    final first = DateTime(visibleMonth.year, visibleMonth.month, 1);
    final offset = first.weekday - 1;
    final dayCount = DateTime(visibleMonth.year, visibleMonth.month + 1, 0).day;
    final weekCount = (offset + dayCount + 6) ~/ 7;
    final selectedTasks =
        tasks
            .where(
              (m) =>
                  m.dueDate.isNotEmpty &&
                  dueDayOf(m.dueDate) == ymd(selectedDay),
            )
            .toList()
          ..sort(_cmpTask);
    final pendingCount = selectedTasks.where((m) => m.isCompleted == 0).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 130),
      children: [
        buildHeader(title: '月曆', caption: '查看期限與每日安排'),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
          decoration: BoxDecoration(
            color: JC.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: JC.line),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  _calendarMonthButton(
                    Icons.chevron_left_rounded,
                    () => setState(() {
                      visibleMonth = DateTime(
                        visibleMonth.year,
                        visibleMonth.month - 1,
                      );
                      selectedDay = visibleMonth;
                    }),
                  ),
                  Expanded(
                    child: Text(
                      '${visibleMonth.year} 年 ${visibleMonth.month} 月',
                      textAlign: TextAlign.center,
                      style: sans(17, w: FontWeight.w600),
                    ),
                  ),
                  _calendarMonthButton(
                    Icons.chevron_right_rounded,
                    () => setState(() {
                      visibleMonth = DateTime(
                        visibleMonth.year,
                        visibleMonth.month + 1,
                      );
                      selectedDay = visibleMonth;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: weekdays
                    .map(
                      (day) => Expanded(
                        child: Center(
                          child: Text(day, style: sans(11, c: JC.muted)),
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 8),
              ...List.generate(
                weekCount,
                (week) => Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(
                    children: List.generate(7, (weekday) {
                      final day = week * 7 + weekday - offset + 1;
                      final inMonth = day >= 1 && day <= dayCount;
                      final date = DateTime(
                        visibleMonth.year,
                        visibleMonth.month,
                        day,
                      );
                      final active = inMonth && ymd(date) == ymd(selectedDay);
                      final today = inMonth && ymd(date) == ymd(DateTime.now());
                      final hasTask =
                          inMonth &&
                          tasks.any(
                            (m) =>
                                m.dueDate.isNotEmpty &&
                                dueDayOf(m.dueDate) == ymd(date),
                          );
                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: inMonth
                              ? () => setState(() => selectedDay = date)
                              : null,
                          child: SizedBox(
                            height: 240 / weekCount - 2,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: active
                                        ? JC.gold
                                        : Colors.transparent,
                                    shape: BoxShape.circle,
                                    border: today && !active
                                        ? Border.all(color: JC.gold, width: 1.2)
                                        : null,
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    inMonth ? '$day' : '',
                                    style: sans(
                                      14,
                                      c: active
                                          ? JC.bg
                                          : inMonth
                                          ? JC.ivory
                                          : JC.muted,
                                      w: active || today
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Container(
                                  width: 4.5,
                                  height: 4.5,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: hasTask
                                        ? (active ? JC.bg : JC.jade)
                                        : Colors.transparent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Text(
                '${selectedDay.month} 月 ${selectedDay.day} 日',
                style: sans(21, w: FontWeight.w700),
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              minimumSize: Size.zero,
              borderRadius: BorderRadius.circular(16),
              onPressed: () => setState(() {
                selectedDay = DateTime.now();
                visibleMonth = DateTime(selectedDay.year, selectedDay.month);
              }),
              child: Text(
                '今天',
                style: sans(13, c: JC.gold, w: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          selectedTasks.isEmpty
              ? '沒有安排命令'
              : '$pendingCount 項待辦 · ${selectedTasks.length - pendingCount} 項完成',
          style: sans(13, c: JC.muted),
        ),
        const SizedBox(height: 12),
        if (selectedTasks.isEmpty)
          emptyState(
            Icons.event_available_rounded,
            '這天沒有命令',
            '選擇有期限命令的日期，查看當日安排。',
          )
        else
          Container(
            decoration: BoxDecoration(
              color: JC.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: JC.line),
            ),
            child: Column(
              children: List.generate(selectedTasks.length, (i) {
                final memo = selectedTasks[i];
                return Column(
                  children: [
                    _calendarTaskRow(memo),
                    if (i != selectedTasks.length - 1)
                      Padding(
                        padding: const EdgeInsets.only(left: 54),
                        child: Divider(height: 1, color: JC.line),
                      ),
                  ],
                );
              }),
            ),
          ),
      ],
    );
  }

  Widget _calendarMonthButton(IconData icon, VoidCallback onPressed) {
    return Material(
      color: JC.surface2,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Icon(icon, size: 20, color: JC.gold),
        ),
      ),
    );
  }

  Widget _calendarTaskRow(Memo memo) {
    final date = DateTime.tryParse(memo.dueDate);
    final dueTime = date == null
        ? ''
        : '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      minimumSize: Size.zero,
      onPressed: () => openEditor(memo: memo),
      child: Row(
        children: [
          Builder(
            builder: (checkContext) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => toggleDone(memo, centerOnScreen(checkContext)),
              child: Padding(
                padding: const EdgeInsets.only(right: 12, top: 4, bottom: 4),
                child: Icon(
                  memo.isCompleted == 1
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: memo.isCompleted == 1 ? JC.jade : JC.gold,
                  size: 22,
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  memo.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sans(
                    15,
                    w: FontWeight.w600,
                    c: memo.isCompleted == 1 ? JC.muted : JC.ivory,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [if (dueTime.isNotEmpty) dueTime, memo.category].join(' · '),
                  style: sans(12, c: JC.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, color: JC.muted, size: 18),
        ],
      ),
    );
  }

  Widget buildHome() {
    final todo =
        tasks
            .where(
              (m) =>
                  m.isCompleted == 0 &&
                  (m.dueDate.isEmpty ||
                      dueDayOf(m.dueDate) == ymd(selectedDay)),
            )
            .toList()
          ..sort(_cmpTask);
    final shown = todo.take(3).toList();
    final notes = memos.where((m) => kindOf(m) == 'note').take(6).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 130),
      children: [
        buildHeader(eyebrow: dateLabel, title: greetingTitle),
        const SizedBox(height: 14),
        Reveal(child: buildCoachNudge(shown.isEmpty ? null : shown.first)),
        const SizedBox(height: 12),
        WeeklyReportEntry(memos: memos, focus: focusRecords),
        sectionHeader('待辦事項', action: '全部', onAction: () => changePage(2)),
        if (shown.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
            decoration: cardBox(radius: 20),
            child: Column(
              children: [
                Icon(Icons.verified_outlined, color: JC.gold, size: 30),
                const SizedBox(height: 12),
                Text(todo.isEmpty ? '這天沒有待辦事項' : '所有事項都完成了', style: serif(17)),
                const SizedBox(height: 6),
                Text(
                  todo.isEmpty ? '享受這段空檔，或點右下角的頭貼新增一件事。' : '做得很好，記得留點時間休息。',
                  style: sans(13, c: JC.muted),
                ),
              ],
            ),
          )
        else
          ...List.generate(shown.length, (i) => buildTaskTile(shown[i], i)),

        if (notes.isNotEmpty) ...[
          sectionHeader('最近記事', action: '全部', onAction: () => changePage(1)),
          SizedBox(
            height:
                190 *
                math.max(1.0, MediaQuery.textScalerOf(context).scale(14) / 14),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: notes.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) => Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: 156,
                  child: buildNoteCard(notes[i], compact: true),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ============================================================
  //  LIST PAGES (記事 / 命令)
  // ============================================================

  Widget buildListPage() {
    final kind = currentIndex == 2 ? 'task' : 'note';

    final q = searchText.trim().toLowerCase();

    final list = memos.where((m) {
      if (kindOf(m) != kind) return false;
      if (q.isEmpty) return true;
      return m.title.toLowerCase().contains(q) ||
          m.content.toLowerCase().contains(q);
    }).toList();

    final allOfKind = memos.where((m) => kindOf(m) == kind).toList();

    final title = kind == 'note' ? '記事' : '執行命令';
    final caption = kind == 'note'
        ? '共 ${allOfKind.length} 篇'
        : '待辦 ${allOfKind.where((m) => m.isCompleted == 0).length} · 完成 ${allOfKind.where((m) => m.isCompleted == 1).length}';

    final searching = q.isNotEmpty;

    if (kind == 'task') {
      final todo = list.where((m) => m.isCompleted == 0).toList();
      final done = list.where((m) => m.isCompleted == 1).toList();
      return _listPage(
        title: title,
        caption: caption,
        body: taskFilter == 0
            ? _todoBody(todo, doneMatches: searching ? done.length : 0)
            : _doneBody(done, todoMatches: searching ? todo.length : 0),
      );
    }

    Widget body;
    if (list.isEmpty) {
      body = emptyState(
        searching ? Icons.search_off_rounded : Icons.article_outlined,
        searching ? '找不到' : '這裡空空如也',
        searching ? '你確定是這個關鍵字？換一個。' : '我不養閒人，也不留空白。\n去寫下第一篇。',
      );
    } else {
      body = buildNoteGrid(list);
    }
    return _listPage(title: title, caption: caption, body: body);
  }

  Widget _taskColumn(List<Memo> list) => Column(
    children: List.generate(list.length, (i) => buildTaskTile(list[i], i)),
  );

  /// 搜尋時這一頁沒有、另一頁有，就帶使用者過去。
  Widget _foundInOtherTab(int tab, int count) {
    final name = tab == 0 ? '待辦' : '已完成';
    return emptyState(
      Icons.search_rounded,
      '這裡沒有',
      '「$name」裡有 $count 件符合。',
      actionLabel: '去「$name」看看',
      onAction: () => setState(() => taskFilter = tab),
    );
  }

  Widget _todoBody(List<Memo> todo, {required int doneMatches}) {
    final list = todo.where((m) => taskOptions.matches(m)).toList()
      ..sort((a, b) => compareTasks(a, b, taskOptions.sort));
    if (list.isNotEmpty) return _taskColumn(list);

    if (todo.isNotEmpty) {
      return emptyState(
        Icons.filter_alt_off_outlined,
        '沒有${taskOptions.due.label}的命令',
        '其他待辦還在，別忘了。',
        actionLabel: '顯示全部待辦',
        onAction: () => _setTaskOptions(taskOptions.toggleDue(taskOptions.due)),
      );
    }
    if (doneMatches > 0) return _foundInOtherTab(1, doneMatches);
    if (searchText.trim().isNotEmpty) {
      return emptyState(Icons.search_off_rounded, '找不到', '你確定是這個關鍵字？換一個。');
    }
    return emptyState(Icons.gavel_outlined, '沒有待辦命令', '手上沒有任務？\n現在就下一道。');
  }

  /// 最近 30 天完成的直接列出，更早的收在下面。搜尋時一起找，不收起。
  Widget _doneBody(List<Memo> done, {required int todoMatches}) {
    final searching = searchText.trim().isNotEmpty;
    if (done.isEmpty) {
      if (todoMatches > 0) return _foundInOtherTab(0, todoMatches);
      return searching
          ? emptyState(Icons.search_off_rounded, '找不到', '你確定是這個關鍵字？換一個。')
          : emptyState(
              Icons.task_alt_rounded,
              '還沒有完成的命令',
              '先完成一件，我再來驗收。',
              actionLabel: '看待辦',
              onAction: () => setState(() => taskFilter = 0),
            );
    }

    final sorted = [...done]..sort(compareCompleted);
    if (searching) return _taskColumn(sorted);

    final now = DateTime.now();
    final recent = sorted.where((m) => !isOldCompleted(m, now)).toList();
    final older = sorted.where((m) => isOldCompleted(m, now)).toList();
    return Column(
      children: [
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Text('最近 30 天沒有完成的命令。', style: sans(13.5, c: JC.muted)),
          )
        else
          _taskColumn(recent),
        if (older.isNotEmpty)
          TextButton.icon(
            onPressed: () => setState(() => showOlderDone = !showOlderDone),
            style: TextButton.styleFrom(
              foregroundColor: JC.muted,
              textStyle: sans(13),
              minimumSize: const Size.fromHeight(48),
            ),
            iconAlignment: IconAlignment.end,
            icon: Icon(
              showOlderDone
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              size: 18,
            ),
            label: Text(
              showOlderDone ? '收起更早的命令' : '查看更早的命令（${older.length}）',
            ),
          ),
        if (showOlderDone) ...[const SizedBox(height: 6), _taskColumn(older)],
      ],
    );
  }

  Widget _listPage({
    required String title,
    required String caption,
    required Widget body,
  }) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 130),
      children: [
        buildHeader(title: title, caption: caption),
        const SizedBox(height: 18),
        buildSearch(),
        if (currentIndex == 2) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (i, label) in const ['待辦', '已完成'].indexed)
                      pill(
                        label,
                        taskFilter == i,
                        () => setState(() => taskFilter = i),
                      ),
                  ],
                ),
              ),
              if (taskFilter == 0)
                TaskOptionsMenu(
                  options: taskOptions,
                  onChanged: _setTaskOptions,
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        body,
      ],
    );
  }

  // ============================================================
  //  SETTINGS
  // ============================================================

  Widget settingRow(
    IconData icon,
    String title, {
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return Pressable(
      scale: 0.99,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: JC.a(JC.crimson, 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: JC.gold, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: sans(14.5, w: FontWeight.w500)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle, style: sans(12, c: JC.muted)),
                  ],
                ],
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      ),
    );
  }

  Widget settingGroup(List<Widget> rows) {
    final children = <Widget>[];
    for (int i = 0; i < rows.length; i++) {
      children.add(rows[i]);
      if (i != rows.length - 1) {
        children.add(
          Padding(
            padding: EdgeInsets.only(left: 68),
            child: Divider(height: 1, thickness: 1, color: JC.line),
          ),
        );
      }
    }
    return Container(
      decoration: cardBox(radius: 22),
      child: Column(children: children),
    );
  }

  Widget groupLabel(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 26, 0, 10),
      child: Text(text, style: sans(12.5, c: JC.muted, ls: 1.5)),
    );
  }

  Widget buildSettings() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 130),
      children: [
        buildHeader(title: '設定', back: true),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: cardBox(radius: 18),
          child: Row(
            children: [
              BossAvatar(size: 54),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(bossName, style: serif(19, w: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text('會在專注和完成任務時回應你', style: sans(12, c: JC.muted)),
                  ],
                ),
              ),
            ],
          ),
        ),

        groupLabel('帳號'),
        StreamBuilder<User?>(
          stream: AuthService.instance.authStateChanges,
          initialData: AuthService.instance.currentUser,
          builder: (context, snapshot) {
            final user = snapshot.data;
            final isGuest = user == null || user.isAnonymous;
            final accountLabel = user?.displayName?.trim().isNotEmpty == true
                ? user!.displayName!
                : (user?.email ?? (isGuest ? '訪客模式' : 'Google 帳號'));
            return settingGroup([
              settingRow(
                isGuest
                    ? Icons.person_outline_rounded
                    : Icons.account_circle_outlined,
                accountLabel,
                subtitle: isGuest
                    ? '命令保存在本機；訪客身分不適合換機還原'
                    : '金幣與角色會雲端備份；命令仍保存在本機',
              ),
              settingRow(
                isGuest ? Icons.login_rounded : Icons.logout_rounded,
                isGuest ? '連結 Google 帳號' : '切換帳號',
                subtitle: isGuest ? '連結身分，之後可接續雲端同步' : null,
                trailing: Icon(Icons.chevron_right_rounded, color: JC.muted),
                onTap: () async {
                  if (isGuest) {
                    try {
                      final switched = await _signInWithGoogle();
                      if (switched) await _load(checkOverdueOnStartup: true);
                      if (mounted) setState(() {});
                      toast(
                        switched ? '已登入原有帳號，金幣與角色以雲端為準。' : 'Google 帳號已連結。',
                      );
                    } catch (e) {
                      toast(AuthService.userMessage(e));
                    }
                  } else {
                    await AuthService.instance.signOut();
                    if (!mounted) return;
                    Navigator.of(context).pushAndRemoveUntil(
                      fadeRoute(const AccountGateScreen()),
                      (_) => false,
                    );
                  }
                },
              ),
            ]);
          },
        ),

        groupLabel('金幣與角色'),
        buildCoinCard(),
        groupLabel('提醒'),
        settingGroup([
          settingRow(
            Icons.notifications_none_outlined,
            '截止提醒',
            subtitle: reminderEnabled ? '開啟' : '已關閉',
            trailing: JSwitch(
              value: reminderEnabled,
              onChanged: (v) async {
                if (v) {
                  final allowed = await DeadlineNotificationService.instance
                      .requestPermission();
                  if (!allowed) {
                    toast('請在 iPhone「設定 > 通知 > 記吧！」允許通知。');
                    return;
                  }
                }
                setState(() => reminderEnabled = v);
                await _saveReminderPreference(v);
                await _syncDeadlineNotifications();
                toast(v ? '已開啟任務截止提醒。' : '已關閉任務截止提醒。');
              },
            ),
          ),
        ]),

        groupLabel('其他'),
        settingGroup([
          settingRow(
            Icons.theaters_outlined,
            '重播總裁登場',
            trailing: Icon(Icons.chevron_right_rounded, color: JC.muted),
            onTap: replaySplash,
          ),
          settingRow(
            appTheme.isDark
                ? Icons.dark_mode_outlined
                : Icons.light_mode_outlined,
            '深色模式',
            subtitle: appTheme.isDark ? '目前使用深色模式' : '目前使用淺色模式',
            onTap: () => _setDarkMode(!appTheme.isDark),
            trailing: Switch.adaptive(
              value: appTheme.isDark,
              activeTrackColor: JC.crimson,
              onChanged: _setDarkMode,
            ),
          ),
          settingRow(
            Icons.info_outline_rounded,
            '關於記吧！',
            trailing: Text('v2.0', style: sans(13, c: JC.gold)),
            onTap: () => toast('記吧！ — 物件導向軟體工程 期末專題。'),
          ),
        ]),

        const SizedBox(height: 28),
        Center(
          child: Text(
            '把待辦整理好，一次完成一件事。',
            textAlign: TextAlign.center,
            style: sans(12, c: JC.muted, h: 1.7),
          ),
        ),
      ],
    );
  }

  // ============================================================
  //  BOTTOM NAV
  // ============================================================

  Widget navItem(int index, IconData icon, IconData activeIcon, String label) {
    final selected = currentIndex == index;

    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => changePage(index),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            color: selected
                ? JC.a(JC.gold, JC.isDark ? 0.14 : 0.12)
                : Colors.transparent,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).padding.bottom,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    selected ? activeIcon : icon,
                    size: 24,
                    color: selected ? JC.gold : JC.muted,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: sans(
                      11.5,
                      c: selected ? JC.ivory : JC.muted,
                      w: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildNav() {
    final bottom = MediaQuery.of(context).padding.bottom;

    return SizedBox(
      height: 78 + bottom,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            top: 16,
            child: Container(
              decoration: BoxDecoration(
                color: JC.nav,
                border: Border(top: BorderSide(color: JC.line)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  navItem(0, Icons.home_outlined, Icons.home_rounded, '首頁'),
                  navItem(
                    1,
                    Icons.article_outlined,
                    Icons.article_rounded,
                    '記事',
                  ),
                  const SizedBox(width: 84),
                  navItem(2, Icons.gavel_outlined, Icons.gavel_rounded, '命令'),
                  navItem(
                    3,
                    Icons.calendar_month_outlined,
                    Icons.calendar_month_rounded,
                    '月曆',
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.topCenter,
            child: Pressable(
              scale: 0.92,
              onTap: _openFocusPicker,
              child: Semantics(
                button: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: JC.gold,
                        border: Border.all(color: JC.bg, width: 4),
                        boxShadow: [
                          BoxShadow(
                            color: JC.a(JC.gold, 0.22),
                            blurRadius: 12,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Icon(Icons.timer_rounded, color: JC.bg, size: 26),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '專注',
                      style: sans(11.5, c: JC.gold, w: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  //  BUILD
  // ============================================================

  Widget buildBody() {
    if (loading) {
      return Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(strokeWidth: 2.5, color: JC.crimson),
        ),
      );
    }

    if (loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.storage_rounded, color: JC.muted, size: 40),
              const SizedBox(height: 16),
              Text('資料庫讀取失敗', style: serif(18)),
              const SizedBox(height: 8),
              Text(
                loadError!,
                textAlign: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: sans(12.5, c: JC.muted, h: 1.6),
              ),
              const SizedBox(height: 18),
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    loading = true;
                    loadError = null;
                  });
                  _load();
                },
                child: const Text('重試'),
              ),
            ],
          ),
        ),
      );
    }

    if (currentIndex == 0) return buildHome();
    if (currentIndex == 3) return buildCalendarPage();
    if (currentIndex == 4) return buildSettings();
    return buildListPage();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: JC.bg,
      body: Container(
        color: JC.bg,
        child: SafeArea(
          bottom: false,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            switchInCurve: Curves.easeOut,
            child: KeyedSubtree(
              key: ValueKey<int>(currentIndex),
              child: NotificationListener<Notification>(
                onNotification: _onPageScroll,
                child: buildBody(),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: buildNav(),
      floatingActionButton: loading || loadError != null || currentIndex == 4
          ? null
          : ValueListenableBuilder(
              valueListenable: _chatButtonVisible,
              builder: (_, visible, child) => IgnorePointer(
                ignoring: !visible,
                child: ExcludeSemantics(
                  excluding: !visible,
                  child: AnimatedScale(
                    scale: visible ? 1 : 0,
                    duration: Duration(
                      milliseconds: prefersReducedMotion ? 0 : 180,
                    ),
                    curve: Curves.easeOut,
                    child: child,
                  ),
                ),
              ),
              child: QuickChatButton(onTap: _openQuickChat),
            ),
    );
  }
}

/// 先選日期再選時間；中途取消時回傳 null。手動面板和對話視窗共用。
Future<DateTime?> pickDueDateTime(BuildContext context, String due) async {
  final now = DateTime.now();
  final initial = DateTime.tryParse(due) ?? now;
  final picked = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(now.year - 1),
    lastDate: DateTime(now.year + 5),
  );
  if (picked == null || !context.mounted) return null;
  final initialTime = due.length > 10
      ? TimeOfDay.fromDateTime(initial)
      : const TimeOfDay(hour: 23, minute: 59);
  final time = await showModalBottomSheet<TimeOfDay>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: false,
    builder: (pickerContext) {
      var selected = DateTime(
        picked.year,
        picked.month,
        picked.day,
        initialTime.hour,
        initialTime.minute,
      );
      return SafeArea(
        top: false,
        child: Container(
          height: 330,
          decoration: BoxDecoration(
            color: JC.sheet,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(24),
            ),
            border: Border.all(color: JC.line),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(pickerContext),
                      child: Text(
                        '取消',
                        style: sans(15, c: JC.muted),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '選擇截止時間',
                        textAlign: TextAlign.center,
                        style: sans(16, w: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(
                        pickerContext,
                        TimeOfDay.fromDateTime(selected),
                      ),
                      child: Text(
                        '確定',
                        style: sans(
                          15,
                          w: FontWeight.w600,
                          c: JC.gold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: JC.line),
              Expanded(
                child: CupertinoTheme(
                  data: CupertinoThemeData(
                    brightness: JC.isDark
                        ? Brightness.dark
                        : Brightness.light,
                    primaryColor: JC.gold,
                    textTheme: CupertinoTextThemeData(
                      dateTimePickerTextStyle: TextStyle(
                        fontFamily: _appFontFamily,
                        fontFamilyFallback: _appFontFallback,
                        color: JC.ivory,
                        fontSize: 22,
                      ),
                    ),
                  ),
                  child: CupertinoDatePicker(
                    mode: CupertinoDatePickerMode.time,
                    use24hFormat: true,
                    minuteInterval: 1,
                    initialDateTime: selected,
                    onDateTimeChanged: (value) => selected = value,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (time == null) return null;
  return DateTime(
    picked.year,
    picked.month,
    picked.day,
    time.hour,
    time.minute,
  );
}

class _CustomReminderSheet extends StatefulWidget {
  const _CustomReminderSheet();

  @override
  State<_CustomReminderSheet> createState() => _CustomReminderSheetState();
}

class _CustomReminderSheetState extends State<_CustomReminderSheet> {
  final _amount = TextEditingController(text: '30');
  String _unit = '分鐘';

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  int? get _value {
    final value = int.tryParse(_amount.text);
    return value != null && value > 0 && value <= 9999 ? value : null;
  }

  void _step(int delta) {
    final next = ((_value ?? 1) + delta).clamp(1, 9999);
    final text = next.toString();
    _amount.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {});
  }

  void _submit() {
    final value = _value;
    if (value == null) return;
    final multiplier = switch (_unit) {
      '小時' => 60,
      '天' => 1440,
      '週' => 10080,
      _ => 1,
    };
    Navigator.of(context).pop(value * multiplier);
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 20, 22, 20 + keyboard),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('自訂提醒時間', style: sans(20, w: FontWeight.w700))),
                IconButton(
                  tooltip: '關閉',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: JC.muted),
                ),
              ],
            ),
            Text('在截止前多久提醒你？', style: sans(14, c: JC.muted)),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: cardBox(color: JC.surface2, radius: 16),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '減少',
                    onPressed: () => _step(-1),
                    icon: Icon(Icons.remove_rounded, color: JC.gold),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _amount,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      style: sans(22, w: FontWeight.w600),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                  IconButton(
                    tooltip: '增加',
                    onPressed: () => _step(1),
                    icon: Icon(Icons.add_rounded, color: JC.gold),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                for (final unit in const ['分鐘', '小時', '天', '週']) ...[
                  if (unit != '分鐘') const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                      label: Center(child: Text(unit, style: sans(14, c: _unit == unit ? JC.bg : JC.muted))),
                      selected: _unit == unit,
                      selectedColor: JC.gold,
                      backgroundColor: JC.surface2,
                      side: BorderSide(color: _unit == unit ? JC.gold : JC.line),
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _unit = unit),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: _value == null ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: JC.gold,
                foregroundColor: JC.bg,
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Text('加入提醒'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 選擇要專注的待辦；沒有待辦時引導使用者先新增一件。
class FocusPickerSheet extends StatelessWidget {
  final List<Memo> tasks;
  const FocusPickerSheet({super.key, required this.tasks});

  Widget _tile(BuildContext context, Memo task) {
    final due = dueInfoOf(task);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        scale: 0.98,
        onTap: () => Navigator.pop(context, task),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
          decoration: cardBox(),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: sans(15.5, w: FontWeight.w600, h: 1.35),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      due == null
                          ? task.category
                          : '${task.category} · ${due.text}',
                      style: sans(12.5, c: due?.color ?? JC.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(Icons.play_circle_outline_rounded, color: JC.gold, size: 28),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tasks.isEmpty ? '現在沒有待辦' : '要專注哪一件？',
                      style: serif(22),
                    ),
                  ),
                  IconButton(
                    tooltip: '關閉',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: JC.muted),
                  ),
                ],
              ),
              Text(
                tasks.isEmpty ? '先新增一件想完成的事，再開始專注。' : '選好後就能設定時間，開始計時。',
                style: sans(13.5, c: JC.muted),
              ),
              const SizedBox(height: 18),
              if (tasks.isEmpty)
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: JC.gold,
                    foregroundColor: JC.bg,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    '跟$bossName說一件事',
                    style: sans(15, c: JC.bg, w: FontWeight.w700),
                  ),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [for (final task in tasks) _tile(context, task)],
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

const focusMinuteOptions = [5, 15, 25, 45];

/// 距離截止還有幾分鐘（不足一分鐘算一分鐘）。沒有期限或已過期時為 null。
int? minutesUntilDue(String dueDate, DateTime now) {
  final parsed = DateTime.tryParse(dueDate);
  if (parsed == null) return null;
  // 只有日期的舊資料，期限到當天結束。
  final due = dueDate.length <= 10
      ? DateTime(parsed.year, parsed.month, parsed.day + 1)
      : parsed;
  final seconds = due.difference(now).inSeconds;
  return seconds <= 0 ? null : (seconds + 59) ~/ 60;
}

/// 預設 25 分鐘；快截止時改選來得及做完的最長時間，最短 5 分鐘。
int suggestedFocusMinutes(int? minutesLeft) {
  if (minutesLeft == null || minutesLeft >= 25) return 25;
  return focusMinuteOptions.lastWhere(
    (minutes) => minutes <= minutesLeft,
    orElse: () => focusMinuteOptions.first,
  );
}

class FocusSessionScreen extends StatefulWidget {
  final Memo memo;
  final ValueChanged<bool> onRunningChanged;
  final ValueChanged<String> onVoice;
  final bool autoStart;

  const FocusSessionScreen({
    super.key,
    required this.memo,
    required this.onRunningChanged,
    required this.onVoice,
    this.autoStart = false,
  });

  @override
  State<FocusSessionScreen> createState() => _FocusSessionScreenState();
}

class _FocusSessionScreenState extends State<FocusSessionScreen> {
  int _minutes = 25;
  int _remaining = 25 * 60;
  DateTime? _deadline;
  Timer? _timer;
  bool _running = false;
  bool _started = false;
  bool _finished = false;
  bool _minutesPicked = false;
  Timer? _dueTimer;

  int? get _minutesLeft => minutesUntilDue(widget.memo.dueDate, DateTime.now());

  void _suggestMinutes() {
    if (_minutesPicked) return;
    _minutes = suggestedFocusMinutes(_minutesLeft);
    _remaining = _minutes * 60;
  }

  /// 一小時內截止時，用目前角色的語氣提示剩餘時間。
  Widget _dueHint() {
    final left = _minutesLeft;
    if (left == null || left >= 60) return const SizedBox.shrink();
    final over = _minutes > left;
    final text = over
        ? '距離截止只剩 $left 分鐘，專注 $_minutes 分鐘會超過期限。'
        : activePersona.isDuo
        ? '距離截止還有 $left 分鐘，我們一起專注 $_minutes 分鐘吧。'
        : activePersona.id == 'bai'
        ? '距離截止還有 $left 分鐘，先專注 $_minutes 分鐘就好，我陪你。'
        : '距離截止還有 $left 分鐘。先專注 $_minutes 分鐘，把它收尾。';
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            over ? Icons.error_outline_rounded : Icons.schedule_rounded,
            size: 18,
            color: over ? JC.copper : JC.gold,
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              text,
              style: sans(13.5, h: 1.4, c: over ? JC.copper : JC.ivory),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // 從通知按「開始專注 25 分鐘」進來時，照按鈕寫的時間計時。
    if (!widget.autoStart) _suggestMinutes();
    // 停在這個畫面時，剩餘時間和建議也要跟著更新。
    _dueTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_started) setState(_suggestMinutes);
    });
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start();
      });
    }
  }

  int get _secondsLeft {
    final deadline = _deadline;
    if (!_running || deadline == null) return _remaining;
    return ((deadline.difference(DateTime.now()).inMilliseconds + 999) ~/ 1000)
        .clamp(0, _minutes * 60);
  }

  /// 圓環用的剩餘比例，以毫秒計算才不會每秒跳一格。
  double get _progress {
    final deadline = _deadline;
    final total = _minutes * 60 * 1000;
    if (!_running || deadline == null || prefersReducedMotion) {
      return _remaining * 1000 / total;
    }
    return deadline.difference(DateTime.now()).inMilliseconds / total;
  }

  void _start() {
    setState(() {
      _running = true;
      _started = true;
      _deadline = DateTime.now().add(Duration(seconds: _remaining));
    });
    widget.onRunningChanged(true);
    widget.onVoice('audio/focus_start.mp3');
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final left = _secondsLeft;
      if (left <= 0) {
        setState(() => _remaining = 0);
        _finish();
      } else {
        setState(() => _remaining = left);
      }
    });
  }

  void _pause() {
    _timer?.cancel();
    setState(() {
      _remaining = _secondsLeft;
      _running = false;
    });
    widget.onRunningChanged(false);
    widget.onVoice('audio/focus_pause.mp3');
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    _timer?.cancel();
    widget.onRunningChanged(false);
    widget.onVoice('audio/focus_end.mp3');
    final elapsed = Duration(seconds: _minutes * 60 - _secondsLeft);
    Navigator.of(context).pop(elapsed);
  }

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: JC.surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 32),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: JC.line),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('重新計時？', style: sans(20, w: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(
                  '這次已累積的專注時間將不會記錄。',
                  style: sans(14, c: JC.muted, h: 1.5),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context, false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: JC.ivory,
                          side: BorderSide(color: JC.line),
                          minimumSize: const Size(0, 46),
                        ),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        style: FilledButton.styleFrom(
                          backgroundColor: JC.gold,
                          foregroundColor: JC.bg,
                          minimumSize: const Size(0, 46),
                        ),
                        child: const Text('重新計時'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    _timer?.cancel();
    widget.onRunningChanged(false);
    setState(() {
      _running = false;
      _started = false;
      _deadline = null;
      _remaining = _minutes * 60;
      _suggestMinutes();
    });
  }

  Future<void> _close() async {
    if (_started) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('結束專注？'),
          content: const Text('關閉後這次的時間不會記錄。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('繼續專注'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('結束'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      widget.onVoice('audio/focus_end.mp3');
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _dueTimer?.cancel();
    widget.onRunningChanged(false);
    super.dispose();
  }

  String get _clock {
    final m = (_remaining ~/ 60).toString().padLeft(2, '0');
    final s = (_remaining % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: JC.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '關閉',
                    onPressed: _close,
                    icon: Icon(Icons.close_rounded, color: JC.muted),
                  ),
                  Expanded(
                    child: Text(
                      '專注計時',
                      textAlign: TextAlign.center,
                      style: serif(19),
                    ),
                  ),
                  if (_started)
                    IconButton(
                      tooltip: '重新計時',
                      onPressed: _reset,
                      icon: Icon(Icons.restart_alt_rounded, color: JC.muted),
                    )
                  else
                    const SizedBox(width: 48),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, viewport) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                  child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 460,
                      minHeight: math.max(0.0, viewport.maxHeight - 32),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: cardBox(radius: 18),
                          child: Row(
                            children: [
                              const BossAvatar(size: 44),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('專注命令', style: sans(12, c: JC.muted)),
                                    const SizedBox(height: 3),
                                    Text(
                                      widget.memo.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: sans(17),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                        SizedBox(
                          width: 190,
                          height: 190,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox.expand(
                                child: FocusRing(
                                  progress: () => _progress,
                                  running: _running,
                                  started: _started,
                                ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(_clock, style: serif(43, c: JC.gold)),
                                  Text(
                                    _running
                                        ? '專注中'
                                        : _started
                                        ? '已暫停'
                                        : '準備開始',
                                    style: sans(13, c: JC.muted),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 26),
                        if (!_started) ...[
                          Text('選擇專注時間', style: sans(15)),
                          const SizedBox(height: 12),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: focusMinuteOptions
                                .map(
                                  (minute) => ChoiceChip(
                                    label: Text('$minute 分鐘'),
                                    selected: _minutes == minute,
                                    onSelected: (_) => setState(() {
                                      _minutesPicked = true;
                                      _minutes = minute;
                                      _remaining = minute * 60;
                                    }),
                                    selectedColor: JC.gold,
                                    backgroundColor: JC.surface,
                                    labelStyle: sans(
                                      12,
                                      c: _minutes == minute ? JC.bg : JC.ivory,
                                    ),
                                    side: BorderSide(color: JC.line),
                                  ),
                                )
                                .toList(),
                          ),
                          _dueHint(),
                        ] else
                          Text(
                            '專注滿 1 分鐘可記錄並獲得 5 金幣。',
                            textAlign: TextAlign.center,
                            style: sans(13, c: JC.muted),
                          ),
                          ],
                        ),
                        const SizedBox(height: 1),
                      ],
                    ),
                  ),
                ),
              ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      onPressed: _running ? _pause : _start,
                      icon: Icon(
                        _running
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                      label: Text(
                        _running
                            ? '暫停'
                            : _started
                            ? '繼續專注'
                            : '開始專注',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: JC.gold,
                        foregroundColor: JC.bg,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    if (_started)
                      TextButton(
                        onPressed: _finish,
                        child: Text('完成並記錄專注', style: sans(14, c: JC.ivory)),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
