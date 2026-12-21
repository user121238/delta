import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'data/app_db.dart';
import 'data/media_store.dart';
import 'models/delta_models.dart';
import 'ui/chat_page.dart';
import 'ui/search_page.dart';
import 'ui/settings_page.dart';
import 'ui/timeline_page.dart';
import 'ui/trends_page.dart';
import 'ui/widgets/shared_widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DeltaApp());
}

class DeltaApp extends StatelessWidget {
  const DeltaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Delta · 轻迹',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: kAppFontFamily,
        fontFamilyFallback: kAppFontFallback,
        cupertinoOverrideTheme: const CupertinoThemeData(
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
        colorScheme: const ColorScheme.light(
          primary: kInk,
          onPrimary: Colors.white,
          secondary: kInk,
          onSecondary: Colors.white,
          surface: kCanvas,
          onSurface: kInk,
          primaryContainer: kSurface,
          onPrimaryContainer: kInk,
          secondaryContainer: kSurface,
          onSecondaryContainer: kInk,
          outline: kHairline,
        ),
        chipTheme: ChipThemeData(
          backgroundColor: kCanvas,
          selectedColor: kInk,
          labelStyle: const TextStyle(fontSize: 13.5, color: kInk),
          secondaryLabelStyle: const TextStyle(fontSize: 13.5, color: Colors.white),
          side: const BorderSide(color: kHairline),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        ),
        dialogTheme: const DialogThemeData(backgroundColor: kCanvas),
        datePickerTheme: const DatePickerThemeData(backgroundColor: kCanvas),
        timePickerTheme: const TimePickerThemeData(backgroundColor: kCanvas),
      ),
      home: const DeltaHomeShell(),
    );
  }
}

class DeltaHomeShell extends StatefulWidget {
  const DeltaHomeShell({super.key});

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

  int _tabIndex = 0;
  int _trendWindowDays = 30;
  List<EntryItem> _entries = const [];
  List<ChatMessageItem> _messages = const [];
  TrendsSnapshot? _trends;
  UserProfile _profile = const UserProfile();
  Map<String, List<String>> _bodyTags = const {};
  Map<String, int> _waterIntakeMl = const {};

  String _filterKind = 'all';
  String _timelineDate = localTodayIso();
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month);
  bool _monthCalendarOpen = false;
  int? _highlightedEntryId;
  int _jumpSequence = 0;
  int _openComposerSeq = 0;
  int _reloadSeq = 0;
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

    _db = db;
    _media = media;
    _pinHash = pinHash;
    _autoLockOnBg = autoLock;
    _pinLocked = pinHash != null && pinHash.isNotEmpty;

    if (!_pinLocked) {
      await _reloadAll();
    }
    if (mounted) {
      setState(() => _initializing = false);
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
      db.getAllWaterIntake(),
      db.getAutoLockOnBackground(),
    ]);
    if (!mounted) return;
    setState(() {
      _entries = results[0] as List<EntryItem>;
      _messages = results[1] as List<ChatMessageItem>;
      _trends = results[2] as TrendsSnapshot;
      _profile = results[3] as UserProfile;
      _pinHash = results[4] as String?;
      _bodyTags = results[5] as Map<String, List<String>>;
      _waterIntakeMl = results[6] as Map<String, int>;
      _autoLockOnBg = results[7] as bool;
      _reloadSeq++;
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

  Future<void> _addWaterMl(String date, int deltaMl) async {
    final db = _db;
    if (db == null) return;
    await db.addWaterMl(date, deltaMl);
    final fresh = await db.getAllWaterIntake();
    if (!mounted) return;
    setState(() => _waterIntakeMl = fresh);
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

  void _toggleMonthCalendar([bool? forceState]) {
    setState(() {
      if (_tabIndex != 0) _tabIndex = 0;
      _monthCalendarOpen = forceState ?? !_monthCalendarOpen;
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
    if (_monthCalendarOpen) {
      setState(() => _monthCalendarOpen = false);
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SearchPage(
          db: db,
          media: media,
          onDataChanged: _reloadAll,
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
      if (_timelineDate != 'all' && _timelineDate != entry.occurredDate) {
        _timelineDate = entry.occurredDate;
        final parsed = DateTime.tryParse(entry.occurredDate);
        if (parsed != null) {
          _calendarMonth = DateTime(parsed.year, parsed.month);
        }
      }
      _tabIndex = 0;
      _monthCalendarOpen = false;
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
      return const Scaffold(
        backgroundColor: kCanvas,
        body: Center(child: CircularProgressIndicator(color: kInk, strokeWidth: 2)),
      );
    }

    if (_pinLocked) {
      return _buildPinGate();
    }

    final today = localTodayIso();
    final pendingAiCount = _trends?.today.pendingAiCount ?? 0;
    final showMainHeader = _tabIndex != 3;
    final headerMonthText = '${_calendarMonth.year}年${_calendarMonth.month}月';

    return PopScope(
      canPop: !(_tabIndex == 0 && _monthCalendarOpen),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _monthCalendarOpen) {
          setState(() => _monthCalendarOpen = false);
        }
      },
      child: Scaffold(
        backgroundColor: kCanvas,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (showMainHeader)
                Container(
                  color: kCanvas,
                  padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
                  child: Row(
                    children: [
                      const DeltaLogoBadge(size: 24),
                      const SizedBox(width: 8),
                      const Text(
                        'Delta',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.3,
                          color: kInk,
                        ),
                      ),
                      const SizedBox(width: 5),
                      const Text(
                        '轻迹',
                        style: TextStyle(fontSize: 13, color: kMuted),
                      ),

                      // Center: Clickable Month Switcher
                      Expanded(
                        child: Center(
                          child: InkWell(
                            onTap: () => _toggleMonthCalendar(),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    headerMonthText,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      color: kInk,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  AnimatedRotation(
                                    turns: _monthCalendarOpen ? 0.5 : 0.0,
                                    duration: const Duration(milliseconds: 200),
                                    child: const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: kMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Right: Back to Today / Pending AI + Search button
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_tabIndex == 0 && _timelineDate != today)
                            InkWell(
                              onTap: () => _selectTimelineDate(today),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                decoration: BoxDecoration(
                                  color: kSurface,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: kHairline),
                                ),
                                child: const Text(
                                  '今天',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: kInk,
                                  ),
                                ),
                              ),
                            )
                          else if (pendingAiCount > 0)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: kAmberAccent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '$pendingAiCount',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: kAmberAccent,
                                    fontFeatures: kTabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          const SizedBox(width: 4),
                          IconButton(
                            onPressed: _openGlobalSearch,
                            tooltip: '搜索记录',
                            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                            padding: EdgeInsets.zero,
                            icon: const Icon(Icons.search_rounded, size: 21, color: kInk),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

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
                      onToggleBodyTag: _toggleBodyTag,
                      waterIntakeMl: _waterIntakeMl,
                      onAddWaterMl: _addWaterMl,
                      filterKind: _filterKind,
                      onFilterKindChanged: (k) => setState(() => _filterKind = k),
                      selectedDate: _timelineDate,
                      onSelectDate: _selectTimelineDate,
                      monthCalendarOpen: _monthCalendarOpen,
                      onToggleMonthCalendar: _toggleMonthCalendar,
                      calendarMonth: _calendarMonth,
                      onChangeCalendarMonth: (m) => setState(() => _calendarMonth = m),
                      highlightedEntryId: _highlightedEntryId,
                      jumpSequence: _jumpSequence,
                      openComposerSignal: _openComposerSeq,
                      onRefresh: _reloadAll,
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
                              budgetKcal: _profile.dailyCalorieBudget,
                              remainingKcal: _profile.dailyCalorieBudget,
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
                      onRefresh: _reloadAll,
                      onJumpToEntry: _jumpToEntry,
                    ),
                    SettingsPage(
                      db: _db!,
                      media: _media!,
                      latestWeightJin: _trends?.today.weightJin,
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
          decoration: const BoxDecoration(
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
                    child: InkWell(
                      onTap: _triggerRecordSheet,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 48,
                            height: 28,
                            decoration: BoxDecoration(
                              color: kInk,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: const Icon(Icons.add_rounded, size: 18, color: Colors.white),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '记一笔',
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.0,
                              fontWeight: FontWeight.w600,
                              color: kInk,
                            ),
                          ),
                        ],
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
        onTap: () => setState(() => _tabIndex = index),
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
              const Row(
                children: [
                  DeltaLogoBadge(size: 24),
                  SizedBox(width: 8),
                  Text('Delta · 轻迹',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: kInk)),
                ],
              ),
              const SizedBox(height: 6),
              const Text('请输入本机隐私锁 PIN 解锁个人账本',
                  style: TextStyle(fontSize: 13, color: kSub)),
              const SizedBox(height: 16),
              TextField(
                controller: _pinInputCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontSize: 16, fontFeatures: kTabularFigures),
                decoration: InputDecoration(
                  hintText: '输入 PIN 码',
                  hintStyle: const TextStyle(fontSize: 15, color: kMuted),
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
                Text(_pinError!, style: const TextStyle(fontSize: 13, color: kDanger)),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton(
                  onPressed: () async {
                    final db = _db;
                    final hash = _pinHash;
                    if (db == null || hash == null) return;
                    if (db.verifyPin(_pinInputCtrl.text, hash)) {
                      _pinInputCtrl.clear();
                      await _reloadAll();
                      if (mounted) {
                        setState(() {
                          _pinError = null;
                          _pinLocked = false;
                        });
                      }
                    } else {
                      setState(() => _pinError = 'PIN 错误');
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: kInk,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('解锁进入', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
