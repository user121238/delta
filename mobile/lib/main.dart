import 'dart:async';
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
        colorScheme: ColorScheme.fromSeed(
          seedColor: kInk,
          surface: Colors.white,
        ),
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
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(62),
        child: Container(
          color: kPaper,
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: kInk,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Δ',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Delta · 轻迹',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: kInk)),
                          Text('离线可用 · 记下三餐与风',
                              style: TextStyle(fontSize: 10, color: kMuted)),
                        ],
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: kBorder),
                        ),
                        child: Text(
                          '$intake/$budget · 燃$burn · ${weight != null ? '$weight斤' : '--'}',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: kInk),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        onPressed: () {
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
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                        icon: const Icon(Icons.settings_outlined, size: 20, color: kInk),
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
              ],
            ),
          ),
        ),
      ),
      body: IndexedStack(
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
      bottomNavigationBar: NavigationBar(
        backgroundColor: Colors.white,
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        height: 62,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.schedule_outlined),
            selectedIcon: Icon(Icons.schedule),
            label: '时间线',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: '趋势',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'AI 复盘',
          ),
        ],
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
