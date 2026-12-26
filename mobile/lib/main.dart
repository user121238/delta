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
import 'ui/timeline_page.dart';
import 'ui/trends_page.dart';
import 'ui/widgets/shared_widgets.dart';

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
    setDeltaDarkMode(dark);
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: kCanvas,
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
    final prev = isDeltaDarkMode;
    final dark = brightness == Brightness.dark;
    setDeltaDarkMode(dark);
    final scheme = dark
        ? ColorScheme.dark(
            primary: kInk,
            onPrimary: kOnInk,
            secondary: kInk,
            onSecondary: kOnInk,
            surface: kCanvas,
            onSurface: kInk,
            primaryContainer: kSurface,
            onPrimaryContainer: kInk,
            secondaryContainer: kSurface,
            onSecondaryContainer: kInk,
            outline: kHairline,
          )
        : ColorScheme.light(
            primary: kInk,
            onPrimary: kOnInk,
            secondary: kInk,
            onSecondary: kOnInk,
            surface: kCanvas,
            onSurface: kInk,
            primaryContainer: kSurface,
            onPrimaryContainer: kInk,
            secondaryContainer: kSurface,
            onSecondaryContainer: kInk,
            outline: kHairline,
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
            color: kInk,
          ),
          pickerTextStyle: TextStyle(
            fontFamily: kAppFontFamily,
            fontFamilyFallback: kAppFontFallback,
            fontSize: 20,
            color: kInk,
          ),
        ),
      ),
      scaffoldBackgroundColor: kCanvas,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      colorScheme: scheme,
      extensions: [brightness == Brightness.dark ? DeltaPalette.dark : DeltaPalette.light],
      chipTheme: ChipThemeData(
        backgroundColor: kCanvas,
        selectedColor: kInk,
        labelStyle: TextStyle(fontSize: 13.5, color: kInk),
        secondaryLabelStyle: TextStyle(fontSize: 13.5, color: kOnInk),
        side: BorderSide(color: kHairline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      dialogTheme: DialogThemeData(backgroundColor: kCanvas),
      datePickerTheme: DatePickerThemeData(backgroundColor: kCanvas),
      timePickerTheme: TimePickerThemeData(backgroundColor: kCanvas),
      tooltipTheme: TooltipThemeData(
        showDuration: const Duration(seconds: 4),
        preferBelow: true,
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: kInk,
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
          color: kOnInk,
          fontFeatures: kTabularFigures,
        ),
      ),
    );
    setDeltaDarkMode(prev);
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
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final double fontScale;
  final ValueChanged<double>? onFontScaleChanged;
  final String weightUnit;
  final ValueChanged<String>? onWeightUnitChanged;

  const DeltaHomeShell({
    super.key,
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

  int _tabIndex = 0;
  int _liteTabIndex = 0;
  String _uiMode = UiModes.full;
  VoiceStyle _voiceStyle = VoiceStyle.buddy;
  int _trendWindowDays = 30;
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
  int _openComposerSeq = 0;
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
    final savedTheme = parseThemeMode(await db.getThemeModeSetting());
    final savedFontScale = await db.getFontScaleSetting();
    final savedWeightUnit = await db.getWeightUnitSetting();
    final savedUiMode = await db.getUiModeSetting();
    final savedVoiceStyle = VoiceStyle.parse(await db.getVoiceStyleSetting());
    setDeltaWeightUnit(savedWeightUnit);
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

  Future<void> _reloadAll() async {
    final db = _db;
    if (db == null) return;
    final today = localTodayIso();
    _lastKnownToday = today;
    final results = await Future.wait([
      db.getEntries(limit: 5000),
      db.getMessages(limit: 2000),
      db.getTrends(today, days: _trendWindowDays),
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
      _trends = results[2] as TrendsSnapshot;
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
      if (_tabIndex == 3) {
        _reloadSeq++;
        _settingsDirty = false;
      } else {
        _settingsDirty = true;
      }
    });
  }

  /// Scoped refresh for timeline/detail/search mutations (skips messages & settings).
  Future<void> _reloadTimelineDomain() async {
    final db = _db;
    if (db == null) return;
    final today = localTodayIso();
    _lastKnownToday = today;
    final results = await Future.wait([
      db.getEntries(limit: 5000),
      db.getTrends(today, days: _trendWindowDays),
      db.getAllDailyWeather(),
      db.getAllBodyTags(),
      db.getClosedDietDays(),
      db.getReopenedDietDays(),
    ]);
    if (!mounted) return;
    setState(() {
      _entries = results[0] as List<EntryItem>;
      _trends = results[1] as TrendsSnapshot;
      _dailyWeather = results[2] as Map<String, DailyWeather>;
      _bodyTags = results[3] as Map<String, List<String>>;
      _closedDietDays = results[4] as Set<String>;
      _reopenedDietDays = results[5] as Set<String>;
      _settingsDirty = true;
    });
  }

  /// Scoped refresh for AI review chat & draft actions (skips weather/tags/settings).
  Future<void> _reloadChatDomain() async {
    final db = _db;
    if (db == null) return;
    final today = localTodayIso();
    _lastKnownToday = today;
    final results = await Future.wait([
      db.getMessages(limit: 2000),
      db.getEntries(limit: 5000),
      db.getTrends(today, days: _trendWindowDays),
      db.getClosedDietDays(),
      db.getReopenedDietDays(),
    ]);
    if (!mounted) return;
    setState(() {
      _messages = results[0] as List<ChatMessageItem>;
      _entries = results[1] as List<EntryItem>;
      _trends = results[2] as TrendsSnapshot;
      _closedDietDays = results[3] as Set<String>;
      _reopenedDietDays = results[4] as Set<String>;
      _settingsDirty = true;
    });
  }

  Future<void> _onChangeTrendWindow(int days) async {
    if (_trendWindowDays == days) return;
    setState(() => _trendWindowDays = days);
    final db = _db;
    if (db == null) return;
    final fresh = await db.getTrends(localTodayIso(), days: days);
    if (mounted) {
      setState(() => _trends = fresh);
    }
  }

  Future<void> _toggleBodyTag(String date, String tag) async {
    final db = _db;
    if (db == null) return;
    await db.toggleBodyTag(date, tag);
    final today = localTodayIso();
    final results = await Future.wait([
      db.getAllBodyTags(),
      db.getTrends(today, days: _trendWindowDays),
    ]);
    if (!mounted) return;
    setState(() {
      _bodyTags = results[0] as Map<String, List<String>>;
      _trends = results[1] as TrendsSnapshot;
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
        _liteTabIndex = 0;
      } else {
        _tabIndex = 0;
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
        builder: (ctx) => Scaffold(
          backgroundColor: kCanvas,
          appBar: AppBar(
            backgroundColor: kCanvas,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            title: Text(
              '顺便聊聊 · ${_voiceStyle.label}',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: kInk),
            ),
            iconTheme: IconThemeData(color: kInk),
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
            onRefresh: _reloadChatDomain,
            onJumpToEntry: (entry) {
              Navigator.of(ctx).pop();
              _jumpToEntry(entry);
            },
          ),
        ),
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

  void _triggerRecordSheet() {
    setState(() {
      if (_tabIndex != 0) _tabIndex = 0;
      _openComposerSeq++;
    });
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
      _tabIndex = 0;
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

    return Scaffold(
      backgroundColor: kCanvas,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: IndexedStack(
                index: _tabIndex,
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
                    onOpenSearch: _openGlobalSearch,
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
                    onRefresh: _reloadChatDomain,
                    onJumpToEntry: _jumpToEntry,
                  ),
                  SettingsPage(
                    db: _db!,
                    media: _media!,
                    latestWeightJin: _trends?.today.weightJin,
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
                    refreshSignal: _reloadSeq,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: kCanvas,
          border: Border(top: BorderSide(color: kHairline)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _navTabItem(
                  index: 0,
                  icon: Icons.access_time_outlined,
                  activeIcon: Icons.access_time_filled,
                  label: '时间线',
                ),
                _navTabItem(
                  index: 1,
                  icon: Icons.bar_chart_outlined,
                  activeIcon: Icons.bar_chart_rounded,
                  label: '趋势',
                ),
                Expanded(
                  child: Tooltip(
                    message: '记一笔',
                    child: GestureDetector(
                      onTap: _triggerRecordSheet,
                      behavior: HitTestBehavior.opaque,
                      child: Center(
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 160),
                          opacity: _tabIndex == 0 ? 1.0 : 0.90,
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: kAmberAccent,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: kAmberAccent.withValues(alpha: 0.30),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.add_rounded,
                              size: 26,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                _navTabItem(
                  index: 2,
                  icon: Icons.chat_bubble_outline_rounded,
                  activeIcon: Icons.chat_bubble_rounded,
                  label: 'AI 复盘',
                ),
                _navTabItem(
                  index: 3,
                  icon: Icons.settings_outlined,
                  activeIcon: Icons.settings_rounded,
                  label: '设置',
                ),
              ],
            ),
          ),
        ),
      ),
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

    return Scaffold(
      backgroundColor: kCanvas,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _liteTabIndex,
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
              onVoiceStyleChanged: _setVoiceStyle,
              onOpenAsk: _openLiteAskPage,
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
            ),
            LiteMePage(
              db: _db!,
              media: _media!,
              profile: _profile,
              latestWeightJin: _trends?.today.weightJin,
              bodyTagOptions: _bodyTagOptions,
              weatherSettings: _weatherSettings,
              voiceStyle: _voiceStyle,
              onVoiceStyleChanged: _setVoiceStyle,
              onSwitchToFull: () => _setUiMode(UiModes.full),
              onChanged: () => _reloadAll(),
              onLockNow: () => setState(() => _pinLocked = true),
              onJumpToEntry: _jumpToEntry,
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: kCanvas,
          border: Border(top: BorderSide(color: kHairline)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 58,
            child: Row(
              children: [
                _liteNavItem(0, Icons.access_time_outlined, Icons.access_time_filled, '今天'),
                _liteNavItem(1, Icons.show_chart_rounded, Icons.show_chart_rounded, '趋势'),
                _liteNavItem(2, Icons.person_outline_rounded, Icons.person_rounded, '我'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _liteNavItem(int index, IconData icon, IconData activeIcon, String label) {
    final active = _liteTabIndex == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _liteTabIndex = index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(active ? activeIcon : icon, size: 21, color: active ? kInk : kMuted),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? kInk : kMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navTabItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
  }) {
    final active = _tabIndex == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() {
          _tabIndex = index;
          if (index == 3 && _settingsDirty) {
            _settingsDirty = false;
            _reloadSeq++;
          }
        }),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: 28,
              child: Center(
                child: Icon(
                  active ? activeIcon : icon,
                  size: 22,
                  color: active ? kInk : kMuted,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                height: 1.0,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? kInk : kMuted,
              ),
            ),
          ],
        ),
      ),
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
