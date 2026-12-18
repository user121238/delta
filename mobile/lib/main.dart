import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'data/app_db.dart';
import 'data/media_store.dart';
import 'models/delta_models.dart';
import 'ui/chat_page.dart';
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
        scaffoldBackgroundColor: kPaper,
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
          surface: Colors.white,
          onSurface: kInk,
          primaryContainer: Color(0xFFF4F4F5),
          onPrimaryContainer: kInk,
          secondaryContainer: Color(0xFFF4F4F5),
          onSecondaryContainer: kInk,
          outline: kBorder,
        ),
        chipTheme: ChipThemeData(
          backgroundColor: Colors.white,
          selectedColor: kInk,
          labelStyle: const TextStyle(fontSize: 13, color: kInk),
          secondaryLabelStyle: const TextStyle(fontSize: 13, color: Colors.white),
          side: const BorderSide(color: kBorder),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        ),
        dialogTheme: const DialogThemeData(backgroundColor: Colors.white),
        datePickerTheme: const DatePickerThemeData(backgroundColor: Colors.white),
        timePickerTheme: const TimePickerThemeData(backgroundColor: Colors.white),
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

class _DeltaHomeShellState extends State<DeltaHomeShell> {
  AppDb? _db;
  MediaStore? _media;

  bool _initializing = true;
  bool _pinLocked = false;
  String? _pinHash;
  final _pinInputCtrl = TextEditingController();
  String? _pinError;

  int _tabIndex = 0;
  List<EntryItem> _entries = const [];
  List<EntryItem> _trashEntries = const [];
  List<ChatMessageItem> _messages = const [];
  TrendsSnapshot? _trends;
  UserProfile _profile = const UserProfile();

  String _filterKind = 'all';
  String _timelineDate = localTodayIso();
  int? _highlightedEntryId;
  int _jumpSequence = 0;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final docDir = await getApplicationDocumentsDirectory();
    final db = await AppDb.openAt(p.join(docDir.path, 'delta.db'));
    final media = MediaStore(docDir);
    final pinHash = await db.getLocalPinHash();

    _db = db;
    _media = media;
    _pinHash = pinHash;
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
    final results = await Future.wait([
      db.getEntries(limit: 500),
      db.getDeletedEntries(limit: 50),
      db.getMessages(limit: 500),
      db.getTrends(today, days: 30),
      db.getProfile(),
      db.getLocalPinHash(),
    ]);
    if (!mounted) return;
    setState(() {
      _entries = results[0] as List<EntryItem>;
      _trashEntries = results[1] as List<EntryItem>;
      _messages = results[2] as List<ChatMessageItem>;
      _trends = results[3] as TrendsSnapshot;
      _profile = results[4] as UserProfile;
      _pinHash = results[5] as String?;
    });
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(fontSize: 12.5)),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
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
    _highlightTimer?.cancel();
    _pinInputCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initializing) {
      return const Scaffold(
        backgroundColor: kPaper,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_pinLocked) {
      return _buildPinGate();
    }

    final today = _trends?.today;
    final intake = today?.intakeKcal ?? 0;
    final budget = today?.budgetKcal ?? _profile.dailyCalorieBudget;
    final burn = today?.workoutKcal ?? 0;
    final weight = today?.weightJin;
    final progress = (intake / (budget > 0 ? budget : 1)).clamp(0.0, 1.0);
    final over = (today?.remainingKcal ?? budget) < 0;

    return Scaffold(
      backgroundColor: kPaper,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Container(
              color: kPaper,
              padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: kInk,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Δ',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Delta',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                            color: kInk,
                          )),
                      Text('轻迹',
                          style: TextStyle(fontSize: 11, height: 1.2, color: kMuted)),
                    ],
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Container(
                          height: 38,
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: kBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.restaurant, size: 13.5, color: Color(0xFFD97706)),
                              const SizedBox(width: 4),
                              Text(
                                '$intake',
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w700, color: kInk),
                              ),
                              Text(
                                '/$budget',
                                style: const TextStyle(fontSize: 12, color: kMuted),
                              ),
                              Container(
                                margin: const EdgeInsets.symmetric(horizontal: 7),
                                width: 1,
                                height: 12,
                                color: kBorder,
                              ),
                              const Icon(Icons.local_fire_department,
                                  size: 13.5, color: Color(0xFF0284C7)),
                              const SizedBox(width: 3),
                              Text(
                                '$burn',
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w700, color: kInk),
                              ),
                              Container(
                                margin: const EdgeInsets.symmetric(horizontal: 7),
                                width: 1,
                                height: 12,
                                color: kBorder,
                              ),
                              const Icon(Icons.monitor_weight_outlined,
                                  size: 13.5, color: Color(0xFF7C3AED)),
                              const SizedBox(width: 3),
                              Text(
                                weight != null ? '$weight斤' : '--',
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w700, color: kInk),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SettingsPage(
                            db: _db!,
                            media: _media!,
                            onChanged: () => _reloadAll(),
                            onLockNow: () => setState(() => _pinLocked = true),
                          ),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kBorder),
                      ),
                      child: const Icon(Icons.settings_outlined, size: 20, color: kInk),
                    ),
                  ),
                ],
              ),
            ),
            LinearProgressIndicator(
              value: progress,
              minHeight: 2,
              backgroundColor: kBorder,
              color: over ? const Color(0xFFE11D48) : kInk,
            ),
            Expanded(
              child: IndexedStack(
        index: _tabIndex,
        children: [
          TimelinePage(
            db: _db!,
            media: _media!,
            entries: _entries,
            trashEntries: _trashEntries,
            filterKind: _filterKind,
            onFilterKindChanged: (k) => setState(() => _filterKind = k),
            selectedDate: _timelineDate,
            onSelectDate: (d) => setState(() => _timelineDate = d),
            highlightedEntryId: _highlightedEntryId,
            jumpSequence: _jumpSequence,
            onRefresh: _reloadAll,
            onToast: _showToast,
          ),
          TrendsPage(
            trends: _trends ??
                TrendsSnapshot(
                  today: DailySummary(
                    date: localTodayIso(),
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
          ),
          ChatPage(
            db: _db!,
            media: _media!,
            entries: _entries,
            messages: _messages,
            onRefresh: _reloadAll,
            onJumpToEntry: _jumpToEntry,
          ),
        ],
      ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: kBorder)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(
              children: [
                for (final item in const [
                  (0, Icons.schedule_outlined, Icons.schedule, '时间线'),
                  (1, Icons.bar_chart_outlined, Icons.bar_chart_rounded, '趋势'),
                  (2, Icons.chat_bubble_outline, Icons.chat_bubble, 'AI 复盘'),
                ])
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _tabIndex = item.$1),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _tabIndex == item.$1 ? item.$3 : item.$2,
                            size: 22,
                            color: _tabIndex == item.$1 ? kInk : const Color(0xFFA1A1AA),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.$4,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: _tabIndex == item.$1 ? FontWeight.w600 : FontWeight.w500,
                              color: _tabIndex == item.$1 ? kInk : const Color(0xFFA1A1AA),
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
    );
  }

  Widget _buildPinGate() {
    return Scaffold(
      backgroundColor: kPaper,
      body: Center(
        child: Container(
          width: 300,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: kBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Delta · 轻迹',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kInk)),
              const SizedBox(height: 4),
              const Text('请输入本机访问 PIN 解锁个人账本',
                  style: TextStyle(fontSize: 12, color: kMuted)),
              const SizedBox(height: 14),
              TextField(
                controller: _pinInputCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: '输入 PIN',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_pinError != null) ...[
                const SizedBox(height: 6),
                Text(_pinError!, style: const TextStyle(fontSize: 11.5, color: Color(0xFFE11D48))),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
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
                  style: FilledButton.styleFrom(backgroundColor: kInk),
                  child: const Text('解锁进入'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
