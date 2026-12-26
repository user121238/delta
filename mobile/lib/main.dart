import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'data/app_db.dart';
import 'data/media_store.dart';
import 'models/delta_models.dart';
import 'models/voice_persona.dart';
import 'services/weather_service.dart';
import 'ui/chat_page.dart';
import 'ui/lite/lite_me_page.dart';
import 'ui/lite/lite_today_page.dart';
import 'ui/lite/lite_trends_page.dart';
import 'ui/onboarding_page.dart';
import 'ui/search_page.dart';
import 'ui/settings_page.dart';
import 'ui/timeline/record_composer_sheet.dart';
import 'ui/timeline_page.dart';
import 'ui/trends_page.dart';
import 'ui/widgets/delta_trends_widgets.dart';
import 'ui/widgets/delta_nav_bar.dart';
import 'ui/widgets/shared_widgets.dart';
import 'ui/widgets/theme_style_picker.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DeltaApp());
}

class DeltaApp extends StatefulWidget {
  const DeltaApp({super.key});

  @override
  State<DeltaApp> createState() => _DeltaAppState();
}

ThemeMode parseThemeMode(String raw) => switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

String themeModeToSetting(ThemeMode mode) => switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };

class _DeltaAppState extends State<DeltaApp> with WidgetsBindingObserver {
  DeltaThemeStyle _themeStyle = DeltaThemeStyle.shanlan;
  ThemeMode _themeMode = ThemeMode.system;
  double _fontScale = 1.0;
  String _weightUnit = 'jin';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncEffectiveBrightness();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (_themeMode == ThemeMode.system) {
      _applyAndRebuild();
    }
  }

  bool _resolveIsDark() {
    if (_themeMode == ThemeMode.dark) return true;
    if (_themeMode == ThemeMode.light) return false;
    final brightness = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    return brightness == Brightness.dark;
  }

  void _syncEffectiveBrightness() {
    final dark = _resolveIsDark();
    setDeltaPalette(style: _themeStyle, isDark: dark);
    final active = DeltaPalette.resolve(style: _themeStyle, isDark: dark);
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: active.card,
        systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      ),
    );
  }

  void _applyAndRebuild() {
    setState(_syncEffectiveBrightness);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) rebuildWidgetTree(context);
    });
  }

  void _setThemeStyle(DeltaThemeStyle style) {
    if (_themeStyle == style) return;
    _themeStyle = style;
    _applyAndRebuild();
  }

  void _setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _applyAndRebuild();
  }

  void _setFontScale(double scale) {
    final clean = scale.clamp(0.85, 1.40);
    if ((_fontScale - clean).abs() < 0.005) return;
    setState(() => _fontScale = clean);
  }

  void _setWeightUnit(String unit) {
    final clean = unit.trim().toLowerCase() == 'kg' ? 'kg' : 'jin';
    if (_weightUnit == clean && isWeightUnitKg == (clean == 'kg')) return;
    _weightUnit = clean;
    setDeltaWeightUnit(clean);
    _applyAndRebuild();
  }

  ThemeData _buildTheme(Brightness brightness) {
    final prevStyle = activeDeltaThemeStyle;
    final prevDark = isDeltaDarkMode;
    final dark = brightness == Brightness.dark;
    final palette = DeltaPalette.resolve(style: _themeStyle, isDark: dark);
    setDeltaPalette(style: _themeStyle, isDark: dark);
    final scheme = dark
        ? ColorScheme.dark(
            primary: palette.mainButton,
            onPrimary: palette.onMainButton,
            secondary: palette.accent,
            onSecondary: palette.onInk,
            surface: palette.canvas,
            onSurface: palette.ink,
            primaryContainer: palette.tint,
            onPrimaryContainer: palette.ink,
            secondaryContainer: palette.surface,
            onSecondaryContainer: palette.ink,
            outline: palette.hairline,
          )
        : ColorScheme.light(
            primary: palette.mainButton,
            onPrimary: palette.onMainButton,
            secondary: palette.accent,
            onSecondary: palette.onInk,
            surface: palette.canvas,
            onSurface: palette.ink,
            primaryContainer: palette.tint,
            onPrimaryContainer: palette.ink,
            secondaryContainer: palette.surface,
            onSecondaryContainer: palette.ink,
            outline: palette.hairline,
          );
    final data = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: kAppFontFamily,
      fontFamilyFallback: kAppFontFallback,
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        textTheme: CupertinoTextThemeData(
          textStyle: TextStyle(
            fontFamily: kAppFontFamily,
            fontFamilyFallback: kAppFontFallback,
            color: palette.ink,
          ),
          pickerTextStyle: TextStyle(
            fontFamily: kAppFontFamily,
            fontFamilyFallback: kAppFontFallback,
            fontSize: 20,
            color: palette.ink,
          ),
        ),
      ),
      scaffoldBackgroundColor: palette.canvas,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      colorScheme: scheme,
      extensions: [palette],
      chipTheme: ChipThemeData(
        backgroundColor: palette.card,
        selectedColor: palette.tint,
        labelStyle: TextStyle(
          fontFamily: kAppFontFamily,
          fontFamilyFallback: kAppFontFallback,
          fontSize: 13.5,
          color: palette.ink,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: kAppFontFamily,
          fontFamilyFallback: kAppFontFallback,
          fontSize: 13.5,
          color: palette.accent,
        ),
        side: BorderSide(color: palette.hairline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(palette.cardRadius),
        ),
      ),
      datePickerTheme: DatePickerThemeData(backgroundColor: palette.card),
      timePickerTheme: TimePickerThemeData(backgroundColor: palette.card),
      tooltipTheme: TooltipThemeData(
        showDuration: const Duration(seconds: 4),
        preferBelow: true,
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: palette.ink,
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        textStyle: TextStyle(
          fontFamily: kProseFontFamily,
          fontFamilyFallback: kProseFontFallback,
          fontSize: 12,
          height: 1.45,
          color: palette.onInk,
          fontFeatures: kTabularFigures,
        ),
      ),
    );
    setDeltaPalette(style: prevStyle, isDark: prevDark);
    return data;
  }

  @override
  Widget build(BuildContext context) {
    final lightTheme = _buildTheme(Brightness.light);
    final darkTheme = _buildTheme(Brightness.dark);
    _syncEffectiveBrightness();
    return MaterialApp(
      title: 'Delta · 轻迹',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: _themeMode,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return DeltaPrefsScope(
          themeStyle: _themeStyle,
          isDark: isDeltaDarkMode,
          weightUnit: _weightUnit,
          fontScale: _fontScale,
          child: MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(_fontScale)),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: DeltaHomeShell(
        themeStyle: _themeStyle,
        onThemeStyleChanged: _setThemeStyle,
        themeMode: _themeMode,
        onThemeModeChanged: _setThemeMode,
        fontScale: _fontScale,
        onFontScaleChanged: _setFontScale,
        weightUnit: _weightUnit,
        onWeightUnitChanged: _setWeightUnit,
      ),
    );
  }
}

class DeltaHomeShell extends StatefulWidget {
  final DeltaThemeStyle themeStyle;
  final ValueChanged<DeltaThemeStyle>? onThemeStyleChanged;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final double fontScale;
  final ValueChanged<double>? onFontScaleChanged;
  final String weightUnit;
  final ValueChanged<String>? onWeightUnitChanged;

  const DeltaHomeShell({
    super.key,
    this.themeStyle = DeltaThemeStyle.shanlan,
    this.onThemeStyleChanged,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    this.fontScale = 1.0,
    this.onFontScaleChanged,
    this.weightUnit = 'jin',
    this.onWeightUnitChanged,
  });

  @override
  State<DeltaHomeShell> createState() => _DeltaHomeShellState();
}

class _DeltaHomeShellState extends State<DeltaHomeShell> with WidgetsBindingObserver {
  AppDb? _db;
  MediaStore? _media;

  bool _initializing = true;
  bool _pinLocked = false;
  bool _autoLockOnBg = true;
  String? _pinHash;
  DateTime? _pausedAt;
  String _lastKnownToday = localTodayIso();
  final _pinInputCtrl = TextEditingController();
  String? _pinError;
  bool _pinVerifying = false;

  DeltaNavTab _fullTab = DeltaNavTab.today;
  DeltaNavTab _liteTab = DeltaNavTab.today;
  bool _composerOpen = false;
  String _uiMode = UiModes.full;
  VoiceStyle _voiceStyle = VoiceStyle.buddy;
  final TrendWindowCoordinator _trendCoord = TrendWindowCoordinator(initialWindowDays: 30);
  int get _trendWindowDays => _trendCoord.displayedWindowDays;
  bool get _trendLoading => _trendCoord.isLoading;
  List<EntryItem> _entries = const [];
  List<ChatMessageItem> _messages = const [];
  TrendsSnapshot? _trends;
  UserProfile _profile = const UserProfile();
  Map<String, List<String>> _bodyTags = const {};
  List<String> _bodyTagOptions = kBodyStateTags;
  Map<String, DailyWeather> _dailyWeather = const {};
  WeatherSettings _weatherSettings = const WeatherSettings();
  bool _dailyPoemEnabled = true;
  Set<String> _closedDietDays = const {};
  Set<String> _reopenedDietDays = const {};
  bool _showOnboarding = false;

  String _filterKind = 'all';
  String _timelineDate = localTodayIso();
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month);
  int? _highlightedEntryId;
  int _jumpSequence = 0;
  final int _openComposerSeq = 0;
  int _reloadSeq = 0;
  bool _settingsDirty = false;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final pausedAt = _pausedAt;
      _pausedAt = null;
      final hasPin = _pinHash != null && _pinHash!.isNotEmpty;
      if (hasPin &&
          _autoLockOnBg &&
          !_pinLocked &&
          pausedAt != null &&
          DateTime.now().difference(pausedAt).inSeconds >= 15) {
        Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
        setState(() => _pinLocked = true);
      }

      // Auto-rollover if the app remained open across midnight
      final nowToday = localTodayIso();
      if (nowToday != _lastKnownToday) {
        final prevToday = _lastKnownToday;
        _lastKnownToday = nowToday;
        if (_timelineDate == prevToday) {
          final parsed = DateTime.tryParse(nowToday) ?? DateTime.now();
          setState(() {
            _timelineDate = nowToday;
            _calendarMonth = DateTime(parsed.year, parsed.month);
          });
        }
        if (!_pinLocked) {
          _reloadAll();
          _refreshWeatherSilently();
        }
      }
    }
  }

  Future<void> _bootstrap() async {
    final docDir = await getApplicationDocumentsDirectory();
    final db = await AppDb.openAt(p.join(docDir.path, 'delta.db'));
    final media = MediaStore(docDir);
    final pinHash = await db.getLocalPinHash();
    final autoLock = await db.getAutoLockOnBackground();
    final savedThemeStyle = DeltaThemeStyle.parse(await db.getThemeStyleSetting());
    final savedTheme = parseThemeMode(await db.getThemeModeSetting());
    final savedFontScale = await db.getFontScaleSetting();
    final savedWeightUnit = await db.getWeightUnitSetting();
    final savedUiMode = await db.getUiModeSetting();
    final savedVoiceStyle = VoiceStyle.parse(await db.getVoiceStyleSetting());
    setDeltaWeightUnit(savedWeightUnit);
    widget.onThemeStyleChanged?.call(savedThemeStyle);
    widget.onThemeModeChanged?.call(savedTheme);
    widget.onFontScaleChanged?.call(savedFontScale);
    widget.onWeightUnitChanged?.call(savedWeightUnit);

    _db = db;
    _media = media;
    _pinHash = pinHash;
    _autoLockOnBg = autoLock;
    _uiMode = savedUiMode;
    _voiceStyle = savedVoiceStyle;
    _pinLocked = pinHash != null && pinHash.isNotEmpty;

    if (!_pinLocked) {
      await _reloadAll();
      final onboardingDone = await db.getOnboardingCompleted();
      if (!onboardingDone && _entries.isEmpty) {
        _showOnboarding = true;
      }
      unawaited(_refreshWeatherSilently());
    }
    if (mounted) {
      setState(() => _initializing = false);
    }
  }

  Future<void> _refreshWeatherSilently() async {
    final db = _db;
    if (db == null) return;
    final allowed =
        await db.getNetworkConsent(NetworkConsentScopes.weatherForecast);
    if (allowed != true) return;
    final updated = await WeatherService.maybeRefreshTodayWeather(db);
    if (updated == null || !mounted) return;
    final allWeather = await db.getAllDailyWeather();
    if (mounted) {
      setState(() => _dailyWeather = allWeather);
    }
  }

  void _markOrRefreshSettings() {
    final activeTab = _uiMode == UiModes.lite ? _liteTab : _fullTab;
    if (activeTab == DeltaNavTab.me) {
      _reloadSeq++;
      _settingsDirty = false;
    } else {
      _settingsDirty = true;
    }
  }

  Future<void> _reloadAll() async {
    final db = _db;
    if (db == null) return;
    final today = localTodayIso();
    _lastKnownToday = today;
    final trendReq = _trendCoord.beginRefresh();
    final results = await Future.wait([
      db.getEntries(limit: 5000),
      db.getMessages(limit: 2000),
      db.getTrends(today, days: trendReq.days),
      db.getProfile(),
      db.getLocalPinHash(),
      db.getAllBodyTags(),
      db.getBodyTagOptions(),
      db.getAutoLockOnBackground(),
      db.getAllDailyWeather(),
      db.getWeatherSettings(),
      db.getDailyPoemEnabled(),
      db.getClosedDietDays(),
      db.getReopenedDietDays(),
    ]);
    if (!mounted) return;
    setState(() {
      _entries = results[0] as List<EntryItem>;
      _messages = results[1] as List<ChatMessageItem>;
      if (_trendCoord.completeSuccess(
        reqId: trendReq.reqId,
        days: trendReq.days,
        fresh: results[2] as TrendsSnapshot,
      )) {
        _trends = _trendCoord.snapshot;
      }
      _profile = results[3] as UserProfile;
      _pinHash = results[4] as String?;
      _bodyTags = results[5] as Map<String, List<String>>;
      _bodyTagOptions = results[6] as List<String>;
      _autoLockOnBg = results[7] as bool;
      _dailyWeather = results[8] as Map<String, DailyWeather>;
      _weatherSettings = results[9] as WeatherSettings;
      _dailyPoemEnabled = results[10] as bool;
      _closedDietDays = results[11] as Set<String>;
      _reopenedDietDays = results[12] as Set<String>;
      _markOrRefreshSettings();
    });
  }

  /// Scoped refresh for timeline/detail/search mutations (skips messages & settings).
  Future<void> _reloadTimelineDomain() async {
    final db = _db;
    if (db == null) return;
    final today = localTodayIso();
    _lastKnownToday = today;
    final trendReq = _trendCoord.beginRefresh();
    final results = await Future.wait([
      db.getEntries(limit: 5000),
      db.getTrends(today, days: trendReq.days),
      db.getAllDailyWeather(),
      db.getAllBodyTags(),
      db.getClosedDietDays(),
      db.getReopenedDietDays(),
    ]);
    if (!mounted) return;
    setState(() {
      _entries = results[0] as List<EntryItem>;
      if (_trendCoord.completeSuccess(
        reqId: trendReq.reqId,
        days: trendReq.days,
        fresh: results[1] as TrendsSnapshot,
      )) {
        _trends = _trendCoord.snapshot;
      }
      _dailyWeather = results[2] as Map<String, DailyWeather>;
      _bodyTags = results[3] as Map<String, List<String>>;
      _closedDietDays = results[4] as Set<String>;
      _reopenedDietDays = results[5] as Set<String>;
      _markOrRefreshSettings();
    });
  }

  /// Scoped refresh for AI review chat & draft actions (skips weather/tags/settings).
  Future<void> _reloadChatDomain() async {
    final db = _db;
    if (db == null) return;
    final today = localTodayIso();
    _lastKnownToday = today;
    final trendReq = _trendCoord.beginRefresh();
    final results = await Future.wait([
      db.getMessages(limit: 2000),
      db.getEntries(limit: 5000),
      db.getTrends(today, days: trendReq.days),
      db.getClosedDietDays(),
      db.getReopenedDietDays(),
    ]);
    if (!mounted) return;
    setState(() {
      _messages = results[0] as List<ChatMessageItem>;
      _entries = results[1] as List<EntryItem>;
      if (_trendCoord.completeSuccess(
        reqId: trendReq.reqId,
        days: trendReq.days,
        fresh: results[2] as TrendsSnapshot,
      )) {
        _trends = _trendCoord.snapshot;
      }
      _closedDietDays = results[3] as Set<String>;
      _reopenedDietDays = results[4] as Set<String>;
      _markOrRefreshSettings();
    });
  }

  Future<void> _onChangeTrendWindow(int days) async {
    final db = _db;
    if (db == null) return;
    final req = _trendCoord.beginWindowChange(days);
    if (req == null) return;
    setState(() {});
    try {
      final fresh = await db.getTrends(localTodayIso(), days: req.days);
      if (!mounted) return;
      if (_trendCoord.completeSuccess(
        reqId: req.reqId,
        days: req.days,
        fresh: fresh,
      )) {
        setState(() => _trends = _trendCoord.snapshot);
      }
    } catch (e) {
      if (!mounted) return;
      if (_trendCoord.completeFailure(reqId: req.reqId)) {
        setState(() {});
        _showToast('切换趋势区间失败：$e');
      }
    }
  }

  Future<void> _toggleBodyTag(String date, String tag) async {
    final db = _db;
    if (db == null) return;
    await db.toggleBodyTag(date, tag);
    final today = localTodayIso();
    final trendReq = _trendCoord.beginRefresh();
    final results = await Future.wait([
      db.getAllBodyTags(),
      db.getTrends(today, days: trendReq.days),
    ]);
    if (!mounted) return;
    setState(() {
      _bodyTags = results[0] as Map<String, List<String>>;
      if (_trendCoord.completeSuccess(
        reqId: trendReq.reqId,
        days: trendReq.days,
        fresh: results[1] as TrendsSnapshot,
      )) {
        _trends = _trendCoord.snapshot;
      }
    });
  }

  Future<void> _setUiMode(String mode) async {
    final clean = mode == UiModes.lite ? UiModes.lite : UiModes.full;
    if (_uiMode == clean) return;
    await _db?.saveUiModeSetting(clean);
    if (!mounted) return;
    setState(() {
      _uiMode = clean;
      if (clean == UiModes.lite) {
        _liteTab = DeltaNavTab.today;
      } else {
        _fullTab = DeltaNavTab.today;
      }
    });
    _showToast(VoicePersona(_voiceStyle).toastModeSwitched(clean));
  }

  Future<void> _setVoiceStyle(VoiceStyle style) async {
    if (_voiceStyle == style) return;
    await _db?.saveVoiceStyleSetting(style.code);
    if (!mounted) return;
    setState(() => _voiceStyle = style);
    _showToast('说话风格已切换为「${style.label}」');
  }

  Future<void> _openLiteAskPage() async {
    final db = _db;
    final media = _media;
    if (db == null || media == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (ctx) {
          final palette = DeltaPalette.of(ctx);
          return Scaffold(
            backgroundColor: palette.canvas,
            appBar: AppBar(
              backgroundColor: palette.canvas,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              title: Text(
                '顺便聊聊 · ${_voiceStyle.label}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                ),
              ),
              iconTheme: IconThemeData(color: palette.ink),
            ),
            body: ChatPage(
              db: db,
              media: media,
              entries: _entries,
              messages: _messages,
              todaySummary: _trends?.today,
              profile: _profile,
              bodyTags: _bodyTags,
              dailyWeather: _dailyWeather,
              closedDietDays: _closedDietDays,
              reopenedDietDays: _reopenedDietDays,
              voiceStyle: _voiceStyle,
              onOpenAppearance: _openAppearanceSheet,
              onRefresh: _reloadChatDomain,
              onJumpToEntry: (entry) {
                Navigator.of(ctx).pop();
                _jumpToEntry(entry);
              },
            ),
          );
        },
      ),
    );
  }

  void _showToast(String msg) {
    if (!mounted) return;
    showAppToast(context, msg);
  }

  void _selectTimelineDate(String dateKey) {
    setState(() {
      _timelineDate = dateKey;
      final parsed = DateTime.tryParse(dateKey);
      if (parsed != null) {
        _calendarMonth = DateTime(parsed.year, parsed.month);
      }
    });
  }

  Future<void> _triggerRecordSheet() async {
    final db = _db;
    final media = _media;
    if (db == null || media == null || _composerOpen) return;
    _composerOpen = true;
    try {
      await showRecordComposerSheet(
        context: context,
        db: db,
        media: media,
        initialDate: _timelineDate,
        initialWeightJin: _trends?.today.weightJin ?? _profile.targetWeightJin,
        onRefresh: _reloadTimelineDomain,
        onToast: _showToast,
      );
    } finally {
      _composerOpen = false;
    }
  }

  void _selectFullTab(DeltaNavTab tab) {
    setState(() {
      _fullTab = tab;
      if (tab == DeltaNavTab.me && _settingsDirty) {
        _settingsDirty = false;
        _reloadSeq++;
      }
    });
  }

  void _selectLiteTab(DeltaNavTab tab) {
    setState(() {
      _liteTab = tab;
      if (tab == DeltaNavTab.me && _settingsDirty) {
        _settingsDirty = false;
        _reloadSeq++;
      }
    });
  }

  Future<void> _openAppearanceSheet() async {
    final db = _db;
    if (db == null) return;
    await showThemeStylePickerSheet(
      context,
      currentStyle: widget.themeStyle,
      currentMode: widget.themeMode,
      onStyleChanged: (style) async {
        try {
          await db.saveThemeStyleSetting(style.code);
          if (!mounted) return;
          widget.onThemeStyleChanged?.call(style);
        } catch (e) {
          if (mounted) _showToast('保存失败: $e');
        }
      },
      onModeChanged: (mode) async {
        try {
          await db.saveThemeModeSetting(themeModeToSetting(mode));
          if (!mounted) return;
          widget.onThemeModeChanged?.call(mode);
        } catch (e) {
          if (mounted) _showToast('保存失败: $e');
        }
      },
    );
  }

  Future<void> _openGlobalSearch() async {
    final db = _db;
    final media = _media;
    if (db == null || media == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SearchPage(
          db: db,
          media: media,
          onDataChanged: _reloadTimelineDomain,
          onJumpToTimeline: _jumpToEntry,
        ),
      ),
    );
  }

  void _jumpToEntry(EntryItem entry) {
    _highlightTimer?.cancel();
    setState(() {
      if (_filterKind != 'all' && _filterKind != entry.kind) {
        _filterKind = 'all';
      }
      if (_timelineDate != entry.occurredDate) {
        _timelineDate = entry.occurredDate;
        final parsed = DateTime.tryParse(entry.occurredDate);
        if (parsed != null) {
          _calendarMonth = DateTime(parsed.year, parsed.month);
        }
      }
      _fullTab = DeltaNavTab.today;
      _liteTab = DeltaNavTab.today;
      _highlightedEntryId = entry.id;
      _jumpSequence++;
    });
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _highlightedEntryId = null);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _highlightTimer?.cancel();
    _pinInputCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initializing) {
      return Scaffold(
        backgroundColor: kCanvas,
        body: Center(child: CircularProgressIndicator(color: kInk, strokeWidth: 2)),
      );
    }

    if (_pinLocked) {
      return _buildPinGate();
    }

    if (_showOnboarding) {
      return OnboardingPage(
        db: _db!,
        media: _media!,
        initialWeightUnit: widget.weightUnit,
        initialProfile: _profile,
        onWeightUnitChanged: widget.onWeightUnitChanged,
        onFinished: () async {
          await _reloadAll();
          if (mounted) setState(() => _showOnboarding = false);
        },
      );
    }

    final today = localTodayIso();
    final pendingAiCount = _trends?.today.pendingAiCount ?? 0;

    if (_uiMode == UiModes.lite) {
      return _buildLiteShell(today);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= kDeltaWideBreakpoint;
        final palette = DeltaPalette.of(context);
        return Scaffold(
          backgroundColor: palette.canvas,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                if (isWide)
                  DeltaTopNavBar(
                    activeTab: _fullTab,
                    onSelectTab: _selectFullTab,
                    onTapRecord: _triggerRecordSheet,
                    modeLabel: '完整版',
                  ),
                Expanded(
                  child: IndexedStack(
                    index: _fullTab.index,
                    children: [
                      TimelinePage(
                        db: _db!,
                        media: _media!,
                        entries: _entries,
                        profile: _profile,
                        bodyTags: _bodyTags,
                        bodyTagOptions: _bodyTagOptions,
                        onToggleBodyTag: _toggleBodyTag,
                        dailyWeather: _dailyWeather,
                        weatherEnabled: _weatherSettings.enabled,
                        dailyPoemEnabled: _dailyPoemEnabled,
                        closedDietDays: _closedDietDays,
                        reopenedDietDays: _reopenedDietDays,
                        filterKind: _filterKind,
                        onFilterKindChanged: (k) => setState(() => _filterKind = k),
                        selectedDate: _timelineDate,
                        onSelectDate: _selectTimelineDate,
                        calendarMonth: _calendarMonth,
                        onChangeCalendarMonth: (m) => setState(() => _calendarMonth = m),
                        highlightedEntryId: _highlightedEntryId,
                        jumpSequence: _jumpSequence,
                        openComposerSignal: _openComposerSeq,
                        pendingAiCount: pendingAiCount,
                        isActiveTab: _fullTab == DeltaNavTab.today,
                        onOpenSearch: _openGlobalSearch,
                        onOpenAppearance: _openAppearanceSheet,
                        onRefresh: _reloadTimelineDomain,
                        onToast: _showToast,
                      ),
                      TrendsPage(
                        trends: _trends ??
                            TrendsSnapshot(
                              today: DailySummary(
                                date: today,
                                intakeKcal: 0,
                                proteinG: 0,
                                carbsG: 0,
                                fatG: 0,
                                workoutKcal: 0,
                                budgetKcal: _profile.confirmedBaseBudgetKcal ?? 0,
                                remainingKcal: 0,
                                weightJin: null,
                                movingAvg7Jin: null,
                                hasHighSodium: false,
                                draftCount: 0,
                              ),
                              weightPoints: const [],
                              calorieDays: const [],
                            ),
                        targetWeightJin: _profile.targetWeightJin,
                        dailyBudgetKcal: _profile.dailyCalorieBudget,
                        profile: _profile,
                        windowDays: _trendWindowDays,
                        onWindowDaysChanged: _onChangeTrendWindow,
                        isLoadingWindow: _trendLoading,
                        onOpenAppearance: _openAppearanceSheet,
                        onOpenReview: () => _selectFullTab(DeltaNavTab.review),
                      ),
                      ChatPage(
                        db: _db!,
                        media: _media!,
                        entries: _entries,
                        messages: _messages,
                        todaySummary: _trends?.today,
                        profile: _profile,
                        bodyTags: _bodyTags,
                        dailyWeather: _dailyWeather,
                        closedDietDays: _closedDietDays,
                        reopenedDietDays: _reopenedDietDays,
                        voiceStyle: _voiceStyle,
                        onOpenAppearance: _openAppearanceSheet,
                        onRefresh: _reloadChatDomain,
                        onJumpToEntry: _jumpToEntry,
                      ),
                      SettingsPage(
                        db: _db!,
                        media: _media!,
                        latestWeightJin: _trends?.today.weightJin,
                        themeStyle: widget.themeStyle,
                        onThemeStyleChanged: widget.onThemeStyleChanged,
                        themeMode: widget.themeMode,
                        onThemeModeChanged: widget.onThemeModeChanged,
                        fontScale: widget.fontScale,
                        onFontScaleChanged: widget.onFontScaleChanged,
                        weightUnit: widget.weightUnit,
                        onWeightUnitChanged: widget.onWeightUnitChanged,
                        uiMode: _uiMode,
                        onUiModeChanged: _setUiMode,
                        voiceStyle: _voiceStyle,
                        onVoiceStyleChanged: _setVoiceStyle,
                        onChanged: () => _reloadAll(),
                        onLockNow: () => setState(() => _pinLocked = true),
                        onJumpToEntry: _jumpToEntry,
                        refreshSignal: _reloadSeq,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: isWide
              ? null
              : DeltaBottomNavBar(
                  activeTab: _fullTab,
                  onSelectTab: _selectFullTab,
                  onTapRecord: _triggerRecordSheet,
                ),
        );
      },
    );
  }

  Widget _buildLiteShell(String today) {
    final fallbackTrends = TrendsSnapshot(
      today: DailySummary(
        date: today,
        intakeKcal: 0,
        proteinG: 0,
        carbsG: 0,
        fatG: 0,
        workoutKcal: 0,
        budgetKcal: _profile.confirmedBaseBudgetKcal ?? 0,
        remainingKcal: 0,
        weightJin: null,
        movingAvg7Jin: null,
        hasHighSodium: false,
        draftCount: 0,
      ),
      weightPoints: const [],
      calorieDays: const [],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= kDeltaWideBreakpoint;
        final palette = DeltaPalette.of(context);
        return Scaffold(
          backgroundColor: palette.canvas,
          resizeToAvoidBottomInset: _liteTab == DeltaNavTab.review,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                if (isWide)
                  DeltaTopNavBar(
                    activeTab: _liteTab,
                    onSelectTab: _selectLiteTab,
                    onTapRecord: _triggerRecordSheet,
                    modeLabel: '轻量版',
                  ),
                Expanded(
                  child: IndexedStack(
                    index: _liteTab.index,
                    children: [
                      LiteTodayPage(
                        db: _db!,
                        media: _media!,
                        entries: _entries,
                        profile: _profile,
                        bodyTags: _bodyTags,
                        bodyTagOptions: _bodyTagOptions,
                        onToggleBodyTag: _toggleBodyTag,
                        dailyWeather: _dailyWeather,
                        dailyPoemEnabled: _dailyPoemEnabled,
                        closedDietDays: _closedDietDays,
                        reopenedDietDays: _reopenedDietDays,
                        selectedDate: _timelineDate,
                        onSelectDate: _selectTimelineDate,
                        calendarMonth: _calendarMonth,
                        onChangeCalendarMonth: (m) => setState(() => _calendarMonth = m),
                        voiceStyle: _voiceStyle,
                        isActiveTab: _liteTab == DeltaNavTab.today,
                        onVoiceStyleChanged: _setVoiceStyle,
                        onOpenAsk: _openLiteAskPage,
                        onOpenAppearance: _openAppearanceSheet,
                        onRefresh: _reloadTimelineDomain,
                        onToast: _showToast,
                      ),
                      LiteTrendsPage(
                        trends: _trends ?? fallbackTrends,
                        entries: _entries,
                        profile: _profile,
                        voiceStyle: _voiceStyle,
                        onVoiceStyleChanged: _setVoiceStyle,
                        onOpenAsk: _openLiteAskPage,
                        windowDays: _trendWindowDays,
                        onWindowDaysChanged: _onChangeTrendWindow,
                        isLoadingWindow: _trendLoading,
                        onOpenAppearance: _openAppearanceSheet,
                        onOpenReview: () => _selectLiteTab(DeltaNavTab.review),
                      ),
                      ChatPage(
                        db: _db!,
                        media: _media!,
                        entries: _entries,
                        messages: _messages,
                        todaySummary: _trends?.today,
                        profile: _profile,
                        bodyTags: _bodyTags,
                        dailyWeather: _dailyWeather,
                        closedDietDays: _closedDietDays,
                        reopenedDietDays: _reopenedDietDays,
                        voiceStyle: _voiceStyle,
                        onOpenAppearance: _openAppearanceSheet,
                        onRefresh: _reloadChatDomain,
                        onJumpToEntry: _jumpToEntry,
                      ),
                      LiteMePage(
                        db: _db!,
                        media: _media!,
                        profile: _profile,
                        latestWeightJin: _trends?.today.weightJin,
                        bodyTagOptions: _bodyTagOptions,
                        weatherSettings: _weatherSettings,
                        themeStyle: widget.themeStyle,
                        onThemeStyleChanged: widget.onThemeStyleChanged,
                        themeMode: widget.themeMode,
                        onThemeModeChanged: widget.onThemeModeChanged,
                        fontScale: widget.fontScale,
                        onFontScaleChanged: widget.onFontScaleChanged,
                        weightUnit: widget.weightUnit,
                        onWeightUnitChanged: widget.onWeightUnitChanged,
                        voiceStyle: _voiceStyle,
                        onVoiceStyleChanged: _setVoiceStyle,
                        onSwitchToFull: () => _setUiMode(UiModes.full),
                        onChanged: () => _reloadAll(),
                        onLockNow: () => setState(() => _pinLocked = true),
                        onJumpToEntry: _jumpToEntry,
                        refreshSignal: _reloadSeq,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: isWide
              ? null
              : DeltaBottomNavBar(
                  activeTab: _liteTab,
                  onSelectTab: _selectLiteTab,
                  onTapRecord: _triggerRecordSheet,
                ),
        );
      },
    );
  }

  Future<void> _submitPinUnlock() async {
    if (_pinVerifying) return;
    final db = _db;
    final hash = _pinHash;
    if (db == null || hash == null) return;
    final enteredPin = _pinInputCtrl.text;
    setState(() {
      _pinVerifying = true;
      _pinError = null;
    });
    try {
      final ok = await db.verifyPinAsync(enteredPin, hash);
      if (!mounted) return;
      if (ok) {
        _pinInputCtrl.clear();
        if (AppDb.isLegacyPinHash(hash)) {
          await db.saveLocalPin(enteredPin);
          final upgraded = await db.getLocalPinHash();
          if (mounted && upgraded != null) _pinHash = upgraded;
        }
        await _reloadAll();
        unawaited(_refreshWeatherSilently());
        if (mounted) {
          setState(() {
            _pinError = null;
            _pinLocked = false;
          });
        }
      } else {
        setState(() => _pinError = 'PIN 错误');
      }
    } finally {
      if (mounted) setState(() => _pinVerifying = false);
    }
  }

  Widget _buildPinGate() {
    return Scaffold(
      backgroundColor: kSurface,
      body: Center(
        child: Container(
          width: 315,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: kCanvas,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: kHairline),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  DeltaLogoBadge(size: 24),
                  SizedBox(width: 8),
                  Text('Delta · 轻迹',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: kInk)),
                ],
              ),
              const SizedBox(height: 6),
              Text('请输入本机隐私锁 PIN 解锁个人账本',
                  style: TextStyle(fontSize: 13, color: kSub)),
              const SizedBox(height: 16),
              TextField(
                controller: _pinInputCtrl,
                obscureText: true,
                enabled: !_pinVerifying,
                keyboardType: TextInputType.number,
                onSubmitted: (_) => _submitPinUnlock(),
                style: const TextStyle(fontSize: 16, fontFeatures: kTabularFigures),
                decoration: InputDecoration(
                  hintText: '输入 PIN 码',
                  hintStyle: TextStyle(fontSize: 15, color: kMuted),
                  filled: true,
                  fillColor: kSurface,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              if (_pinError != null) ...[
                const SizedBox(height: 8),
                Text(_pinError!, style: TextStyle(fontSize: 13, color: kDanger)),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton(
                  onPressed: _pinVerifying ? null : _submitPinUnlock,
                  style: FilledButton.styleFrom(
                    backgroundColor: kInk,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _pinVerifying
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kOnInk,
                          ),
                        )
                      : const Text(
                          '解锁进入',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
