import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';
import 'package:video_player/video_player.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'memo_store.dart';
import 'auth_service.dart';
import 'deadline_notification_service.dart';

// ============================================================
//  記吧！ JIBA — iOS 風格與深淺主題
//
//  設計原則
//  1. 使用 iOS 慣用的淺灰分組底色、圓角卡片與彈性捲動。
//  2. 支援淺色與深色模式，保留暖金色作為品牌點綴。
//  3. 全 APP 使用 Noto Sans TC，以字級和字重建立層次。
//  4. 角色圖片按原比例顯示，避免變形與拼圖裁切。
//  5. 卡片、月曆、按鈕共用同一套色彩語言。
//
//  資料：使用 memo_store.dart（sqflite）持久化，不再是記憶體假資料。
// ============================================================

/// 第一次開啟、資料庫為空時，是否塞入示範資料（正式使用可改成 false）
const bool kSeedDemoData = true;
const String appName = '記吧！';
const String bossName = '顧北辰';
const String openingVideoAsset = 'assets/video/media1.mp4';

/// 顧北辰主視覺：以原圖比例呈現，避免裁切角色。
const String bossAsset = 'assets/boss_ceo.jpg';

/// 小頭像使用另一張照片，避免和首頁主視覺重複。
const String bossAvatarAsset = 'assets/boss_portrait.jpg';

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
  await appTheme.load();
  JC.isDark = appTheme.isDark;
  await AuthService.instance.initialize();
  await DeadlineNotificationService.instance.initialize();

  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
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

/// 全 App 統一使用 Noto Sans TC，以字級、字重與字距建立層次。
TextStyle serif(
  double size, {
  FontWeight w = FontWeight.w700,
  Color? c,
  double? ls,
  double? h,
}) {
  return GoogleFonts.notoSansTc(
    fontSize: size,
    fontWeight: w,
    color: c ?? JC.ivory,
    letterSpacing: ls,
    height: h,
  );
}

TextStyle sans(
  double size, {
  FontWeight w = FontWeight.w400,
  Color? c,
  double? ls,
  double? h,
}) {
  return GoogleFonts.notoSansTc(
    fontSize: size,
    fontWeight: w,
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

/// 備忘錄的「種類」：note（私人記事）/ task（執行命令）/ inbox（機密檔案）
String kindOf(Memo m) {
  if (m.isInbox == 1) return 'inbox';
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
  String asset = bossAsset,
  double? height,
  double? width,
  BoxFit fit = BoxFit.cover,
  Alignment alignment = Alignment.topCenter,
}) {
  return Image.asset(
    asset,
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
          scale: 1.55,
          alignment: Alignment.topCenter,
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
  final VoidCallback onTap;

  const RoundCheck({super.key, required this.checked, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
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
            textTheme: GoogleFonts.notoSansTcTextTheme(baseTheme.textTheme)
                .apply(bodyColor: JC.ivory, displayColor: JC.ivory),
            datePickerTheme: DatePickerThemeData(
              locale: const Locale('zh', 'TW'),
              backgroundColor: JC.sheet,
              surfaceTintColor: Colors.transparent,
              headerBackgroundColor: JC.surface,
              headerForegroundColor: JC.ivory,
              headerHeadlineStyle: GoogleFonts.notoSansTc(
                fontSize: 30,
                fontWeight: FontWeight.w700,
              ),
              headerHelpStyle: GoogleFonts.notoSansTc(
                fontSize: 12,
                color: JC.muted,
              ),
              weekdayStyle: GoogleFonts.notoSansTc(
                fontSize: 12,
                color: JC.gold,
                fontWeight: FontWeight.w600,
              ),
              dayStyle: GoogleFonts.notoSansTc(fontSize: 14),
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
              yearStyle: GoogleFonts.notoSansTc(fontSize: 14, color: JC.ivory),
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
              Navigator.of(ctx)
                  .pushReplacement(fadeRoute(const AccountGateScreen()));
            },
          ),
        );
      },
    );
  }
}

// ============================================================
//  SPLASH — 顧北辰登場
// ============================================================

class SplashScreen extends StatefulWidget {
  final void Function(BuildContext context) onEnter;

  const SplashScreen({super.key, required this.onEnter});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  VideoPlayerController? _videoController;
  late final Animation<double> _portraitFade;
  late final Animation<Offset> _portraitSlide;
  late final Animation<double> _portraitScale;
  late final Animation<double> _copyFade;
  late final Animation<Offset> _copySlide;
  bool _entered = false;

  @override
  void initState() {
    super.initState();
    updateSystemUiStyle(true);
    unawaited(_initializeOpeningVideo());

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _portraitFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.04, 0.62, curve: Curves.easeOut),
    );
    _portraitSlide =
        Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _controller,
            curve: const Interval(0.04, 0.78, curve: Curves.easeOutCubic),
          ),
        );
    _portraitScale = Tween<double>(begin: 1.08, end: 1).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0, 0.82, curve: Curves.easeOutCubic),
      ),
    );
    _copyFade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.42, 0.86, curve: Curves.easeOut),
    );
    _copySlide = Tween<Offset>(begin: const Offset(0, 0.18), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _controller,
            curve: const Interval(0.42, 0.9, curve: Curves.easeOutCubic),
          ),
        );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _enter();
    });
    _controller.forward();
  }

  Future<void> _initializeOpeningVideo() async {
    VideoPlayerController? player;
    try {
      final data = await rootBundle.load(openingVideoAsset);
      final tempDir = await getTemporaryDirectory();
      final videoFile = File(
        '${tempDir.path}${Platform.pathSeparator}jiba_opening_media1.mp4',
      );
      await videoFile.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      player = VideoPlayerController.file(videoFile);
      _videoController = player;
      await player.initialize();
      await player.setLooping(true);
      await player.setVolume(0.9);
      if (!mounted || _entered) {
        await player.dispose();
        _videoController = null;
        return;
      }
      await player.play();
      setState(() {});
    } catch (error) {
      debugPrint('開場影片載入失敗：$error');
      if (player != null) {
        await player.dispose();
        if (identical(_videoController, player)) _videoController = null;
      }
    }
  }

  void _enter() {
    if (_entered || !mounted) return;

    _entered = true;
    unawaited(_videoController?.pause());
    updateSystemUiStyle(appTheme.isDark);
    widget.onEnter(context);
  }

  @override
  void dispose() {
    final video = _videoController;
    if (video != null) unawaited(video.dispose());
    _controller.dispose();
    super.dispose();
  }

  Widget _openingVideoBackground() {
    final video = _videoController;
    if (video == null || !video.value.isInitialized) {
      return const ColoredBox(color: Color(0xFF101114));
    }
    final size = video.value.size;
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: VideoPlayer(video),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final splashGold = appTheme.isDark ? JC.gold : const Color(0xFFD5AE73);
    return Scaffold(
      backgroundColor: const Color(0xFF101114),
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Stack(
            fit: StackFit.expand,
            children: [
              FadeTransition(
                opacity: _portraitFade,
                child: SlideTransition(
                  position: _portraitSlide,
                  child: ScaleTransition(
                    scale: _portraitScale,
                    child: _openingVideoBackground(),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 8, 14, 0),
                    child: Row(
                      children: [
                        const Spacer(),
                        TextButton(
                          onPressed: _enter,
                          child: Text(
                            '跳過',
                            style: sans(12, c: JC.a(Colors.white, 0.86)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 18,
                right: 18,
                bottom: MediaQuery.of(context).padding.bottom + 16,
                child: FadeTransition(
                  opacity: _copyFade,
                  child: SlideTransition(
                    position: _copySlide,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                      decoration: BoxDecoration(
                        color: const Color(0xEA101114),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: JC.a(splashGold, 0.42)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withAlpha(100),
                            blurRadius: 28,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.workspace_premium_rounded,
                                size: 16,
                                color: splashGold,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                '北辰集團・執行長',
                                style: sans(11, c: splashGold, ls: 1.2),
                              ),
                              const Spacer(),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            bossName,
                            style: serif(29, c: Colors.white, ls: 3),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            '「從現在起，進度由我盯著。」',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: sans(
                              15,
                              c: JC.a(Colors.white, 0.9),
                              w: FontWeight.w500,
                              h: 1.5,
                            ),
                          ),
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
    );
  }
}

// ============================================================
//  ACCOUNT GATE — 訪客或 Google 帳號
// ============================================================

class AccountGateScreen extends StatefulWidget {
  const AccountGateScreen({super.key});

  @override
  State<AccountGateScreen> createState() => _AccountGateScreenState();
}

class _AccountGateScreenState extends State<AccountGateScreen> {
  bool _busy = false;

  void _enterApp() {
    if (!mounted) return;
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
    setState(() => _busy = true);
    try {
      await AuthService.instance.signInWithGoogle();
      _enterApp();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AuthService.userMessage(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final hasAccount = user != null && !user.isAnonymous;

    return Scaffold(
      backgroundColor: JC.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(26),
                  child: AspectRatio(
                    aspectRatio: 0.95,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.asset(bossAsset, fit: BoxFit.cover),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Color(0xDD111214)],
                              stops: [0.48, 1],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 22,
                          right: 22,
                          bottom: 22,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('顧北辰', style: serif(27, c: Colors.white)),
                              const SizedBox(height: 5),
                              Text(
                                '你的安排，我會替你記著。',
                                style: sans(14, c: Colors.white.withAlpha(220)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 25),
                Text(
                  hasAccount ? '歡迎回來' : '先選擇你的使用方式',
                  textAlign: TextAlign.center,
                  style: serif(22, w: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  hasAccount
                      ? (user.email ?? user.displayName ?? 'Google 帳號已登入')
                      : '登入後可備份好感度；命令仍保存在這台裝置',
                  textAlign: TextAlign.center,
                  style: sans(13, c: JC.muted),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  height: 54,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _continueWithGoogle,
                    icon: const Icon(Icons.g_mobiledata_rounded, size: 28),
                    label: Text(
                      hasAccount ? '繼續使用 Google 帳號' : '使用 Google 註冊／登入',
                      style: sans(15, w: FontWeight.w700, c: JC.bg),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: JC.gold,
                      foregroundColor: JC.bg,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 52,
                  child: OutlinedButton(
                    onPressed: _busy ? null : _continueAsGuest,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: JC.ivory,
                      side: BorderSide(color: JC.line),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      hasAccount ? '改用訪客模式' : '以訪客身分繼續',
                      style: sans(14, w: FontWeight.w600),
                    ),
                  ),
                ),
                if (_busy) ...[
                  const SizedBox(height: 16),
                  Center(child: CircularProgressIndicator(color: JC.gold)),
                ],
                if (!AuthService.instance.firebaseReady) ...[
                  const SizedBox(height: 14),
                  Text(
                    '目前可使用本機訪客模式。完成 Firebase 設定後即可啟用 Google 登入。',
                    textAlign: TextAlign.center,
                    style: sans(11.5, c: JC.muted, h: 1.5),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  '命令目前保存在這台裝置；登入後可備份好感度。',
                  textAlign: TextAlign.center,
                  style: sans(11, c: JC.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
  // 0 首頁 / 1 私人記事 / 2 執行命令 / 3 機密檔案 / 4 設定
  int currentIndex = 0;
  DateTime selectedDay = DateTime.now();

  bool reminderEnabled = true;
  bool gentleTone = false;
  String searchText = '';
  int taskFilter = 0; // 0 全部 / 1 待辦 / 2 已完成

  List<Memo> memos = [];
  bool loading = true;
  String? loadError;
  bool _seeded = false;
  int affectionPoints = 0;
  bool _focusRunning = false;
  bool _focusLeftApp = false;
  bool _reminderPreferenceLoaded = false;

  final TextEditingController searchController = TextEditingController();
  final math.Random _random = math.Random();
  late final AudioPlayer _taskVoicePlayer;
  bool _startupOverdueVoiceChecked = false;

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

  String get randomQuote {
    final list = gentleTone ? gentleQuotes : commandQuotes;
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

  String get affectionLevel {
    if (affectionPoints >= 300) return '專屬默契';
    if (affectionPoints >= 150) return '高度信任';
    if (affectionPoints >= 50) return '逐漸熟悉';
    return '初步合作';
  }

  int get nextAffectionTarget {
    if (affectionPoints < 50) return 50;
    if (affectionPoints < 150) return 150;
    if (affectionPoints < 300) return 300;
    return 300;
  }

  double get affectionProgress {
    if (affectionPoints >= 300) return 1;
    final previous = affectionPoints < 50
        ? 0
        : affectionPoints < 150
        ? 50
        : 150;
    return ((affectionPoints - previous) / (nextAffectionTarget - previous))
        .clamp(0.0, 1.0)
        .toDouble();
  }

  String get bossQuote {
    final unfinished = unfinishedCount;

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
    _load(checkOverdueOnStartup: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncDeadlineNotifications());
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
    searchController.dispose();
    unawaited(_taskVoicePlayer.dispose());
    super.dispose();
  }

  Future<void> _playTaskAddedVoice() async {
    await _playTaskVoice('audio/task_added.mp3', '新增任務');
  }

  Future<void> _playTaskVoice(String asset, String label) async {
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

  Future<void> _load({bool checkOverdueOnStartup = false}) async {
    try {
      await _loadReminderPreference();
      var list = await MemoStore.instance.fetchMemos();
      var points = await MemoStore.instance.fetchAffectionPoints();
      final cloudAffection = await AuthService.instance
          .fetchCloudAffectionPoints();
      if (cloudAffection != null) {
        final cloudPoints = cloudAffection.points;
        if (cloudPoints == null) {
          unawaited(AuthService.instance.saveCloudAffectionPoints(points));
        } else if (cloudPoints != points) {
          await MemoStore.instance.setAffectionPoints(cloudPoints);
          points = cloudPoints;
        }
      }

      if (list.isEmpty && kSeedDemoData && !_seeded) {
        _seeded = true;
        await _seed();
        list = await MemoStore.instance.fetchMemos();
      }

      if (!mounted) return;
      setState(() {
        memos = list;
        affectionPoints = points;
        loading = false;
        loadError = null;
      });
      unawaited(_syncDeadlineNotifications(list));
      if (checkOverdueOnStartup && !_startupOverdueVoiceChecked) {
        _startupOverdueVoiceChecked = true;
        final hasOverdueTask = list.any(
          (memo) =>
              kindOf(memo) == 'task' &&
              memo.isCompleted == 0 &&
              isDueOverdue(memo.dueDate),
        );
        if (hasOverdueTask) {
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
        isInbox: 1,
      ),
    ];

    for (final m in seeds) {
      await MemoStore.instance.insertMemo(m);
    }
  }

  Future<void> _saveMemo({
    Memo? old,
    required String title,
    required String content,
    required String category,
    required String priority,
    required String due,
    required String kind,
    required bool pinned,
  }) async {
    final memoType = kind == 'task' ? 'task' : 'note';
    final isInbox = kind == 'inbox' ? 1 : 0;

    try {
      if (old == null) {
        await MemoStore.instance.insertMemo(
          Memo(
            title: title,
            content: content,
            category: category,
            priority: priority,
            dueDate: due,
            isCompleted: 0,
            createdAt: DateTime.now().toIso8601String(),
            memoType: memoType,
            isInbox: isInbox,
            isPinned: pinned ? 1 : 0,
          ),
        );
      } else {
        await MemoStore.instance.updateMemo(
          old.copyWith(
            title: title,
            content: content,
            category: category,
            priority: priority,
            dueDate: due,
            memoType: memoType,
            isInbox: isInbox,
            isPinned: pinned ? 1 : 0,
          ),
        );
      }
      await _load();
      if (old == null && kind == 'task') {
        unawaited(_playTaskAddedVoice());
      }
      if (kind == 'task' && due.isNotEmpty && reminderEnabled) {
        final allowed = await DeadlineNotificationService.instance
            .requestPermission();
        if (!allowed) {
          reminderEnabled = false;
          await _saveReminderPreference(false);
        }
        await _syncDeadlineNotifications();
        if (!allowed && mounted) {
          toast('任務已儲存。允許「記吧！」通知後，才能在鎖定畫面收到期限提醒。');
          return;
        }
      }
      toast(old == null ? '已經替你記下來了。別讓我提醒第二次。' : '修改完成。照這個執行。');
    } catch (e) {
      toast('寫入失敗：$e');
    }
  }

  Future<void> toggleDone(Memo m) async {
    final id = m.id;
    if (id == null) return;

    final done = m.isCompleted == 0;
    final i = memos.indexWhere((x) => x.id == id);
    if (i < 0) return;
    final previousLevel = affectionLevel;
    String? completionMessage;

    // 先更新畫面（樂觀更新），再寫資料庫
    setState(() {
      memos[i] = m.copyWith(
        isCompleted: done ? 1 : 0,
        completedAt: done ? DateTime.now().toIso8601String() : null,
        clearCompletedAt: !done,
      );
    });
    try {
      if (done && kindOf(m) == 'task') {
        final gained = await MemoStore.instance.completeMemoAndAward(
          id,
          m.dueDate,
        );
        unawaited(_playTaskVoice('audio/task_done.mp3', '完成任務'));
        if (gained > 0) {
          completionMessage = '任務完成。顧北辰好感度 +$gained';
        } else if (gained < 0) {
          completionMessage = '任務逾期了。好感度 $gained，下一次提早安排。';
        } else if (isDueOverdue(m.dueDate)) {
          completionMessage = '任務已完成。雖然逾期了，但至少你沒有放棄。';
        } else {
          completionMessage = '任務完成。這項任務的好感度獎勵已領取過。';
        }
      } else {
        await MemoStore.instance.updateCompletionStatus(id, done);
        toast(done ? '已完成。做得不錯。' : '已恢復待辦狀態，重新安排吧。');
      }
      final points = await MemoStore.instance.fetchAffectionPoints();
      await _syncDeadlineNotifications();
      unawaited(AuthService.instance.saveCloudAffectionPoints(points));
      if (mounted) {
        setState(() => affectionPoints = points);
        if (done && kindOf(m) == 'task') {
          final unlockedLevel = affectionLevel != previousLevel;
          toast(
            unlockedLevel
                ? '關係升級：$affectionLevel。$completionMessage'
                : completionMessage ?? '任務狀態已更新。',
          );
        }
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

  Future<void> startFocusSession(Memo memo) async {
    if (_focusRunning) {
      toast('專注模式已經開始了。先把眼前這件事完成。');
      return;
    }
    _focusRunning = false;
    final elapsed = await Navigator.of(context).push<Duration>(
      fadeRoute(
        FocusSessionScreen(
          memo: memo,
          onRunningChanged: (running) => _focusRunning = running,
        ),
        ms: 350,
      ),
    );
    _focusRunning = false;
    _focusLeftApp = false;
    if (elapsed == null || elapsed.inSeconds < 60 || memo.id == null) return;
    try {
      await MemoStore.instance.recordFocusSession(memo.id!, elapsed.inSeconds);
      final points = await MemoStore.instance.fetchAffectionPoints();
      unawaited(AuthService.instance.saveCloudAffectionPoints(points));
      if (mounted) setState(() => affectionPoints = points);
      toast('專注了 ${elapsed.inMinutes} 分鐘。顧北辰好感度 +5');
    } catch (e) {
      toast('專注完成，但紀錄沒有存好：$e');
    }
  }

  Future<void> deleteNow(Memo m) async {
    final id = m.id;
    if (id == null) return;

    setState(() => memos.removeWhere((x) => x.id == id));
    toast('已處理乾淨。這種事，不必再提。');

    try {
      await MemoStore.instance.deleteMemo(id);
      await _syncDeadlineNotifications();
    } catch (e) {
      toast('刪除失敗：$e');
      await _load();
    }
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
        margin: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.of(context).padding.bottom + 92,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: JC.a(JC.gold, 0.25)),
        ),
        content: Row(
          children: [
            Container(
              width: 3,
              height: 18,
              decoration: BoxDecoration(
                color: JC.crimson,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(message, style: sans(13.5, w: FontWeight.w500)),
            ),
          ],
        ),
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
              Text('想刪掉它？', style: serif(21)),
              const SizedBox(height: 10),
              Text(
                '「${m.title}」一旦消失，我可不會替你找回來。\n你確定？',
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
                      child: Text('我再想想', style: sans(14, w: FontWeight.w600)),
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
    setState(() {
      currentIndex = index;
      searchText = '';
      searchController.clear();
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
    bool titleError = false;

    String kind = memo != null
        ? kindOf(memo)
        : (currentIndex == 2
              ? 'task'
              : currentIndex == 3
              ? 'inbox'
              : 'note');

    const kindKeys = ['note', 'task', 'inbox'];
    const kindLabels = ['私人記事', '執行命令', '機密檔案'];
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
              final now = DateTime.now();
              final initial = DateTime.tryParse(due) ?? now;
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: DateTime(now.year - 1),
                lastDate: DateTime(now.year + 5),
              );
              if (picked == null || !context.mounted) return;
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
                                  dateTimePickerTextStyle:
                                      GoogleFonts.notoSansTc(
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
              if (time == null) return;
              final selected = DateTime(
                picked.year,
                picked.month,
                picked.day,
                time.hour,
                time.minute,
              );
              setS(() => due = selected.toIso8601String());
            }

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
                            memo == null ? '下達新命令' : '修改命令',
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
                    const SizedBox(height: 6),
                    Text(
                      memo == null ? '說吧，這次有什麼事要我替你記住？' : '想改？可以。我只認最新的版本。',
                      style: sans(13.5, c: JC.muted),
                    ),
                    const SizedBox(height: 20),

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

                    label('內容'),
                    TextField(
                      controller: contentController,
                      minLines: 3,
                      maxLines: 6,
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

                    label('分類'),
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
                            Icon(Icons.event_rounded, color: JC.gold, size: 20),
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
                          style: sans(16, w: FontWeight.w700, ls: 3),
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
    ).whenComplete(() {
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
          if (!back) ...[
            Pressable(
              onTap: reminderEnabled
                  ? showBossMessage
                  : () => toast('角色訊息目前已關閉。'),
              child: Container(
                width: 42,
                height: 42,
                decoration: cardBox(radius: 21),
                child: Icon(
                  reminderEnabled
                      ? Icons.notifications_none_rounded
                      : Icons.notifications_off_outlined,
                  color: reminderEnabled ? JC.gold : JC.muted,
                  size: 22,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Pressable(
              onTap: () => changePage(4),
              child: const BossAvatar(size: 44),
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

  Widget emptyState(IconData icon, String title, String caption) {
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
            onPressed: () => openEditor(),
            style: OutlinedButton.styleFrom(
              foregroundColor: JC.ivory,
              side: BorderSide(color: JC.a(JC.gold, 0.5)),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
            ),
            child: Text('現在就新增', style: sans(13.5, w: FontWeight.w600)),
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

  /// 任務列：圓形勾選 + 標題 + 分類 / 截止 + 優先標籤，可左滑刪除、長按選單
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
            RoundCheck(checked: done, onTap: () => toggleDone(m)),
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
  Widget buildNoteCard(Memo m) {
    final created = DateTime.tryParse(m.createdAt);
    final accent = catColor(m.category);

    return Pressable(
      scale: 0.97,
      onTap: () => openEditor(memo: m),
      onLongPress: () => showMemoActions(m),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: cardBox(radius: 20),
        child: Column(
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
              ],
            ),
            const SizedBox(height: 12),
            Text(
              m.title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: serif(16, h: 1.4),
            ),
            if (m.content.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                m.content,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: sans(12.5, c: JC.muted, h: 1.65),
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

  Widget buildNoteGrid(List<Memo> list) {
    final left = <Widget>[];
    final right = <Widget>[];

    for (int i = 0; i < list.length; i++) {
      final w = Reveal(
        delayMs: 50 * math.min(i, 8),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: buildNoteCard(list[i]),
        ),
      );
      (i.isEven ? left : right).add(w);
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
    final due = nextTask == null ? null : dueInfoOf(nextTask);
    final line = nextTask == null
        ? '「今天暫時沒待辦，正好。先把明天安排好。」'
        : due?.overdue == true
        ? '「${nextTask.title}逾期了。現在重新安排。」'
        : '「${nextTask.title}先完成，其他的晚點再說。」';

    return Container(
      height: 148,
      clipBehavior: Clip.antiAlias,
      decoration: cardBox(radius: 18),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(width: 18, height: 2, color: JC.gold),
                      const SizedBox(width: 8),
                      Text('顧北辰・總裁指示', style: sans(10.5, c: JC.gold)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        line,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: serif(14, w: FontWeight.w600, h: 1.5),
                      ),
                    ),
                  ),
                  if (nextTask != null)
                    SizedBox(
                      height: 28,
                      child: TextButton.icon(
                        onPressed: () => startFocusSession(nextTask),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          foregroundColor: JC.gold,
                          alignment: Alignment.centerLeft,
                        ),
                        icon: const Icon(Icons.timer_outlined, size: 15),
                        label: Text('開始專注', style: sans(11.5, c: JC.gold)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 108,
            height: double.infinity,
            child: bossPicture(
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
            ),
          ),
        ],
      ),
    );
  }

  Widget buildAffectionCard() {
    final remaining = (nextAffectionTarget - affectionPoints).clamp(0, 999999);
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
                child: Icon(
                  Icons.workspace_premium_rounded,
                  color: JC.gold,
                  size: 21,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('與顧北辰的默契', style: sans(12, c: JC.muted, ls: 1)),
                    const SizedBox(height: 3),
                    Text(
                      affectionLevel,
                      style: serif(17, c: JC.ivory, w: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$affectionPoints',
                    style: serif(22, c: JC.gold, w: FontWeight.w700),
                  ),
                  Text('AFFECTION', style: sans(9, c: JC.muted, ls: 1.2)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 13),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(
              value: affectionProgress,
              minHeight: 7,
              backgroundColor: JC.line,
              valueColor: AlwaysStoppedAnimation<Color>(JC.gold),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            affectionPoints >= 300
                ? '已達最高階段，繼續累積你們的默契。'
                : '距離下一階段還差 $remaining 點好感度',
            style: sans(11.5, c: JC.muted),
          ),
        ],
      ),
    );
  }

  int _cmpTask(Memo a, Memo b) {
    if (a.isPinned != b.isPinned) return b.isPinned - a.isPinned;
    final da = a.dueDate.isEmpty ? '9999-99-99' : a.dueDate;
    final db = b.dueDate.isEmpty ? '9999-99-99' : b.dueDate;
    final c = da.compareTo(db);
    if (c != 0) return c;
    return priorityRank(a.priority).compareTo(priorityRank(b.priority));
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
        Reveal(child: buildWeekPlanner()),
        const SizedBox(height: 12),
        Reveal(child: buildCoachNudge(shown.isEmpty ? null : shown.first)),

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
                  todo.isEmpty ? '享受這段空檔，或按下「＋」新增一件事。' : '做得很好，記得留點時間休息。',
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
            height: 168,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: notes.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) =>
                  SizedBox(width: 176, child: buildNoteCard(notes[i])),
            ),
          ),
        ],
      ],
    );
  }

  // ============================================================
  //  LIST PAGES (記事 / 命令 / 機密)
  // ============================================================

  Widget buildListPage() {
    final kind = currentIndex == 1
        ? 'note'
        : currentIndex == 2
        ? 'task'
        : 'inbox';

    final q = searchText.trim().toLowerCase();

    var list = memos.where((m) {
      if (kindOf(m) != kind) return false;
      if (q.isEmpty) return true;
      return m.title.toLowerCase().contains(q) ||
          m.content.toLowerCase().contains(q);
    }).toList();

    final allOfKind = memos.where((m) => kindOf(m) == kind).toList();

    String title;
    String caption;
    IconData emptyIcon;
    String emptyTitle;
    String emptyCaption;

    if (kind == 'note') {
      title = '私人記事';
      caption = '共 ${allOfKind.length} 篇';
      emptyIcon = Icons.article_outlined;
      emptyTitle = '這裡空空如也';
      emptyCaption = '我不養閒人，也不留空白。\n去寫下第一篇。';
    } else if (kind == 'task') {
      title = '執行命令';
      caption =
          '待辦 ${allOfKind.where((m) => m.isCompleted == 0).length} · 完成 ${allOfKind.where((m) => m.isCompleted == 1).length}';
      emptyIcon = Icons.gavel_outlined;
      emptyTitle = '沒有命令';
      emptyCaption = '一件任務都沒有？\n現在就下一道。';
    } else {
      title = '機密檔案';
      caption = '共 ${allOfKind.length} 份';
      emptyIcon = Icons.lock_outline_rounded;
      emptyTitle = '保險箱是空的';
      emptyCaption = '重要的想法，先放進來，\n我替你保管。';
    }

    if (kind == 'task') {
      final todo = list.where((m) => m.isCompleted == 0).toList()
        ..sort(_cmpTask);
      final done = list.where((m) => m.isCompleted == 1).toList();

      if (taskFilter == 1) {
        list = todo;
      } else if (taskFilter == 2) {
        list = done;
      } else {
        list = [...todo, ...done];
      }
    }

    final searching = q.isNotEmpty;

    Widget body;
    if (list.isEmpty) {
      body = emptyState(
        searching ? Icons.search_off_rounded : emptyIcon,
        searching ? '找不到' : emptyTitle,
        searching ? '你確定是這個關鍵字？換一個。' : emptyCaption,
      );
    } else if (kind == 'note') {
      body = buildNoteGrid(list);
    } else if (kind == 'task') {
      body = Column(
        children: List.generate(list.length, (i) => buildTaskTile(list[i], i)),
      );
    } else {
      body = Column(
        children: List.generate(
          list.length,
          (i) => buildSecretTile(list[i], i),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 130),
      children: [
        buildHeader(title: title, caption: caption),
        const SizedBox(height: 18),
        buildSearch(),
        if (kind == 'task') ...[
          const SizedBox(height: 14),
          Row(
            children: [
              pill('全部', taskFilter == 0, () => setState(() => taskFilter = 0)),
              const SizedBox(width: 8),
              pill('待辦', taskFilter == 1, () => setState(() => taskFilter = 1)),
              const SizedBox(width: 8),
              pill(
                '已完成',
                taskFilter == 2,
                () => setState(() => taskFilter = 2),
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
                subtitle: isGuest ? '命令保存在本機；訪客身分不適合換機還原' : '好感度會雲端備份；命令仍保存在本機',
              ),
              settingRow(
                isGuest ? Icons.login_rounded : Icons.logout_rounded,
                isGuest ? '連結 Google 帳號' : '切換帳號',
                subtitle: isGuest ? '連結身分，之後可接續雲端同步' : null,
                trailing: Icon(Icons.chevron_right_rounded, color: JC.muted),
                onTap: () async {
                  if (isGuest) {
                    try {
                      await AuthService.instance.signInWithGoogle();
                      if (mounted) setState(() {});
                      toast('Google 帳號已連結。');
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

        groupLabel('默契'),
        buildAffectionCard(),

        groupLabel('提醒與角色語氣'),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 10, top: 6),
                  child: Text('回饋語氣', style: sans(12.5, c: JC.muted)),
                ),
                Segmented(
                  options: const ['直接', '溫和'],
                  index: gentleTone ? 1 : 0,
                  onChanged: (i) {
                    setState(() => gentleTone = i == 1);
                    toast(i == 1 ? '回饋語氣已調整為溫和。' : '回饋語氣已調整為直接。');
                  },
                ),
              ],
            ),
          ),
        ]),

        groupLabel('其他'),
        settingGroup([
          settingRow(
            Icons.theaters_outlined,
            '重播總裁登場',
            subtitle: '再看一次他怎麼出場',
            trailing: Icon(Icons.chevron_right_rounded, color: JC.muted),
            onTap: replaySplash,
          ),
          settingRow(
            Icons.dark_mode_outlined,
            '深色模式',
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
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => changePage(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: selected ? 18 : 0,
              height: 3,
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: JC.crimson,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Icon(
              selected ? activeIcon : icon,
              size: 24,
              color: selected ? JC.ivory : JC.muted,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: sans(
                10.5,
                c: selected ? JC.ivory : JC.muted,
                w: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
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
              padding: EdgeInsets.only(bottom: bottom),
              decoration: BoxDecoration(
                color: JC.nav,
                border: Border(top: BorderSide(color: JC.line)),
              ),
              child: Row(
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
                    Icons.lock_outline_rounded,
                    Icons.lock_rounded,
                    '機密',
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.topCenter,
            child: Pressable(
              scale: 0.92,
              onTap: () => openEditor(),
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: JC.gold,
                  border: Border.all(color: JC.bg, width: 4),
                  boxShadow: [
                    BoxShadow(
                      color: JC.a(JC.crimson, 0.45),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Icon(Icons.add_rounded, color: JC.bg, size: 30),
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
              child: buildBody(),
            ),
          ),
        ),
      ),
      bottomNavigationBar: buildNav(),
    );
  }
}

class FocusSessionScreen extends StatefulWidget {
  final Memo memo;
  final ValueChanged<bool> onRunningChanged;

  const FocusSessionScreen({
    super.key,
    required this.memo,
    required this.onRunningChanged,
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
  bool _finished = false;

  void _start() {
    setState(() {
      _running = true;
      _deadline = DateTime.now().add(Duration(seconds: _remaining));
    });
    widget.onRunningChanged(true);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final left = _deadline!.difference(DateTime.now()).inSeconds;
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
      _remaining = _deadline!
          .difference(DateTime.now())
          .inSeconds
          .clamp(0, 1 << 30)
          .toInt();
      _running = false;
    });
    widget.onRunningChanged(false);
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    _timer?.cancel();
    widget.onRunningChanged(false);
    final elapsed = Duration(
      seconds: (_minutes * 60 - _remaining).clamp(0, _minutes * 60).toInt(),
    );
    Navigator.of(context).pop(elapsed);
  }

  @override
  void dispose() {
    _timer?.cancel();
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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: JC.muted),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '專注監工',
                textAlign: TextAlign.center,
                style: sans(13, c: JC.gold, ls: 3),
              ),
              const SizedBox(height: 12),
              Text(
                widget.memo.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: serif(24),
              ),
              const SizedBox(height: 14),
              Container(
                height: 132,
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: JC.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: JC.line),
                ),
                child: Center(
                  child: bossPicture(
                    height: 132,
                    fit: BoxFit.fitHeight,
                    alignment: Alignment.topCenter,
                  ),
                ),
              ),
              const Spacer(),
              Center(
                child: Container(
                  width: 210,
                  height: 210,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: JC.a(JC.gold, .55), width: 2),
                    boxShadow: [
                      BoxShadow(color: JC.a(JC.gold, .1), blurRadius: 32),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      _clock,
                      style: serif(48, c: JC.gold, w: FontWeight.w600),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              if (!_running)
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [5, 15, 25, 45]
                      .map(
                        (minute) => ChoiceChip(
                          label: Text('$minute 分鐘'),
                          selected: _minutes == minute,
                          onSelected: _running
                              ? null
                              : (_) => setState(() {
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
              const Spacer(),
              Text(
                _running ? '把注意力留給眼前這件事。' : '期間切出 App 回來，他會發現。',
                textAlign: TextAlign.center,
                style: sans(13, c: JC.muted),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _running ? _pause : _start,
                icon: Icon(
                  _running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
                label: Text(_running ? '暫停專注' : '開始專注'),
                style: FilledButton.styleFrom(
                  backgroundColor: JC.gold,
                  foregroundColor: JC.bg,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              if (_remaining < _minutes * 60) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _finish,
                  child: Text('完成並記錄專注', style: sans(13, c: JC.ivory)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
