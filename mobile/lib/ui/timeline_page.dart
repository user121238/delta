import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'widgets/shared_widgets.dart';

class _DayRollup {
  final int intakeKcal;
  final int burnKcal;
  final double? weightJin;
  final double? weightDelta;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final EntryItem? workoutEntry;
  final int entryCount;

  const _DayRollup({
    this.intakeKcal = 0,
    this.burnKcal = 0,
    this.weightJin,
    this.weightDelta,
    this.proteinG = 0,
    this.carbsG = 0,
    this.fatG = 0,
    this.workoutEntry,
    this.entryCount = 0,
  });
}

class TimelinePage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final List<EntryItem> entries;
  final UserProfile profile;
  final Map<String, List<String>> bodyTags;
  final Future<void> Function(String date, String tag)? onToggleBodyTag;
  final String filterKind;
  final ValueChanged<String> onFilterKindChanged;
  final String selectedDate;
  final ValueChanged<String> onSelectDate;
  final bool monthCalendarOpen;
  final ValueChanged<bool?> onToggleMonthCalendar;
  final DateTime calendarMonth;
  final ValueChanged<DateTime> onChangeCalendarMonth;
  final int? highlightedEntryId;
  final int jumpSequence;
  final int openComposerSignal;
  final Future<void> Function() onRefresh;
  final void Function(String message) onToast;

  const TimelinePage({
    super.key,
    required this.db,
    required this.media,
    required this.entries,
    required this.profile,
    this.bodyTags = const {},
    this.onToggleBodyTag,
    required this.filterKind,
    required this.onFilterKindChanged,
    required this.selectedDate,
    required this.onSelectDate,
    required this.monthCalendarOpen,
    required this.onToggleMonthCalendar,
    required this.calendarMonth,
    required this.onChangeCalendarMonth,
    required this.highlightedEntryId,
    required this.jumpSequence,
    required this.openComposerSignal,
    required this.onRefresh,
    required this.onToast,
  });

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> with SingleTickerProviderStateMixin {
  static const List<String> _kindOrder = ['all', 'meal', 'workout', 'weight', 'note'];
  static const List<String> _kindLabels = ['全部', '饮食', '运动', '体重', '随记'];
  static final DateTime _utcEpochMonday = DateTime.utc(2020, 1, 6);

  final _picker = ImagePicker();
  final Map<String, GlobalKey> _cardKeys = {};
  late final PageController _weekPageCtrl;
  late final PageController _dayPageCtrl;
  late PageController _monthPageCtrl;
  late final TabController _filterTabCtrl;

  Map<String, _DayRollup> _rollups = const {};
  List<String> _weightDatesAsc = const [];
  List<String> _navigableDates = const [];
  Map<String, List<String>> _localBodyTags = {};

  bool _syncingWeekPage = false;
  bool _syncingDayPage = false;
  bool _syncingMonthPage = false;

  bool _busy = false;
  String? _progressText;

  int _weekIndexForDate(String dateKey) {
    final anchor = DateTime.tryParse(dateKey) ?? DateTime.now();
    final utc = DateTime.utc(anchor.year, anchor.month, anchor.day);
    final monday = utc.subtract(Duration(days: utc.weekday - 1));
    return monday.difference(_utcEpochMonday).inDays ~/ 7;
  }

  DateTime _mondayForWeekIndex(int weekIndex) =>
      _utcEpochMonday.add(Duration(days: weekIndex * 7));

  int _dayPageIndexForDate(String dateKey) {
    if (_navigableDates.isEmpty) return 0;
    final idx = _navigableDates.indexOf(dateKey);
    if (idx >= 0) return idx;
    if (dateKey.compareTo(_navigableDates.first) < 0) return 0;
    for (var i = _navigableDates.length - 1; i >= 0; i--) {
      if (_navigableDates[i].compareTo(dateKey) <= 0) return i;
    }
    return _navigableDates.length - 1;
  }

  String _dateFromDayPageIndex(int index) {
    if (_navigableDates.isEmpty) return localTodayIso();
    return _navigableDates[index.clamp(0, _navigableDates.length - 1)];
  }

  int _monthIndex(int year, int month) => (year - 2020) * 12 + (month - 1);

  DateTime _monthFromIndex(int index) {
    final y = 2020 + (index ~/ 12);
    final m = (index % 12) + 1;
    return DateTime(y, m);
  }

  void _rebuildRollupCache() {
    _rollups = _computeDailyRollups();
    final today = localTodayIso();
    final wDates = _rollups.keys
        .where((d) => _rollups[d]!.weightJin != null)
        .toList()
      ..sort();
    _weightDatesAsc = wDates;

    final nav = _rollups.entries
        .where((kv) => kv.value.entryCount > 0 && kv.key.compareTo(today) <= 0)
        .map((kv) => kv.key)
        .toSet();
    nav.add(today);
    final sortedNav = nav.toList()..sort();
    _navigableDates = sortedNav;
  }

  void _onFilterTabTick() {
    if (!_filterTabCtrl.indexIsChanging) {
      final kind = _kindOrder[_filterTabCtrl.index];
      if (kind != widget.filterKind) {
        widget.onFilterKindChanged(kind);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _localBodyTags = Map<String, List<String>>.from(widget.bodyTags);
    _rebuildRollupCache();
    final activeDate =
        widget.selectedDate == 'all' ? localTodayIso() : widget.selectedDate;
    _weekPageCtrl = PageController(initialPage: _weekIndexForDate(activeDate));
    _dayPageCtrl = PageController(initialPage: _dayPageIndexForDate(activeDate));
    _monthPageCtrl = PageController(
      initialPage: _monthIndex(widget.calendarMonth.year, widget.calendarMonth.month),
    );
    final initKindIdx = _kindOrder.indexOf(widget.filterKind).clamp(0, _kindOrder.length - 1);
    _filterTabCtrl = TabController(
      length: _kindOrder.length,
      vsync: this,
      initialIndex: initKindIdx,
    )..addListener(_onFilterTabTick);
    _scheduleScrollToHighlight();
  }

  @override
  void didUpdateWidget(covariant TimelinePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.bodyTags, oldWidget.bodyTags)) {
      _localBodyTags = Map<String, List<String>>.from(widget.bodyTags);
    }
    final entriesChanged = !identical(widget.entries, oldWidget.entries);
    if (entriesChanged) {
      _rebuildRollupCache();
    }
    if (widget.highlightedEntryId != null &&
        (widget.highlightedEntryId != oldWidget.highlightedEntryId ||
            widget.jumpSequence != oldWidget.jumpSequence)) {
      _scheduleScrollToHighlight();
    }
    if (widget.openComposerSignal != oldWidget.openComposerSignal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openRecordSheet();
      });
    }
    if (widget.selectedDate != oldWidget.selectedDate && widget.selectedDate != 'all') {
      final targetWeek = _weekIndexForDate(widget.selectedDate);
      if (_weekPageCtrl.hasClients && (_weekPageCtrl.page?.round() ?? targetWeek) != targetWeek) {
        _syncingWeekPage = true;
        _weekPageCtrl
            .animateToPage(
              targetWeek,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() => _syncingWeekPage = false);
      }
      final targetDay = _dayPageIndexForDate(widget.selectedDate);
      if (_dayPageCtrl.hasClients && (_dayPageCtrl.page?.round() ?? targetDay) != targetDay) {
        _syncingDayPage = true;
        _dayPageCtrl
            .animateToPage(
              targetDay,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() => _syncingDayPage = false);
      }
    } else if (entriesChanged && widget.selectedDate != 'all') {
      final resolvedDate = _dateFromDayPageIndex(_dayPageIndexForDate(widget.selectedDate));
      final targetDay = _dayPageIndexForDate(resolvedDate);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (resolvedDate != widget.selectedDate) {
          widget.onSelectDate(resolvedDate);
        } else if (_dayPageCtrl.hasClients &&
            (_dayPageCtrl.page?.round() ?? targetDay) != targetDay) {
          _syncingDayPage = true;
          _dayPageCtrl.jumpToPage(targetDay);
          _syncingDayPage = false;
        }
      });
    }
    if (widget.monthCalendarOpen && !oldWidget.monthCalendarOpen) {
      final targetMonth = _monthIndex(widget.calendarMonth.year, widget.calendarMonth.month);
      _monthPageCtrl.dispose();
      _monthPageCtrl = PageController(initialPage: targetMonth);
    } else if (widget.monthCalendarOpen &&
        (widget.calendarMonth.year != oldWidget.calendarMonth.year ||
            widget.calendarMonth.month != oldWidget.calendarMonth.month)) {
      final targetMonth = _monthIndex(widget.calendarMonth.year, widget.calendarMonth.month);
      if (_monthPageCtrl.hasClients &&
          (_monthPageCtrl.page?.round() ?? targetMonth) != targetMonth) {
        _syncingMonthPage = true;
        _monthPageCtrl
            .animateToPage(
              targetMonth,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() => _syncingMonthPage = false);
      }
    }
    if (widget.filterKind != oldWidget.filterKind) {
      final nextIdx = _kindOrder.indexOf(widget.filterKind).clamp(0, _kindOrder.length - 1);
      if (_filterTabCtrl.index != nextIdx) {
        _filterTabCtrl.animateTo(
          nextIdx,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  void dispose() {
    _weekPageCtrl.dispose();
    _dayPageCtrl.dispose();
    _monthPageCtrl.dispose();
    _filterTabCtrl
      ..removeListener(_onFilterTabTick)
      ..dispose();
    super.dispose();
  }

  void _scheduleScrollToHighlight() {
    final targetId = widget.highlightedEntryId;
    if (targetId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 90), () {
        if (!mounted) return;
        final ctx = _cardKeys['${widget.filterKind}:$targetId']?.currentContext ??
            _cardKeys['all:$targetId']?.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 350),
            alignment: 0.25,
            curve: Curves.easeOutCubic,
          );
        }
      });
    });
  }

  Map<String, _DayRollup> _computeDailyRollups() {
    final byDate = <String, List<EntryItem>>{};
    for (final e in widget.entries) {
      if (e.occurredDate.isEmpty) continue;
      byDate.putIfAbsent(e.occurredDate, () => []).add(e);
    }
    final sortedDates = byDate.keys.toList()..sort();
    final rollups = <String, _DayRollup>{};
    double? prevWeight;

    for (final date in sortedDates) {
      final list = byDate[date]!;
      var intake = 0;
      var burn = 0;
      double protein = 0;
      double carbs = 0;
      double fat = 0;
      double? weightJin;
      EntryItem? workoutEntry;

      for (final e in list) {
        if (e.status != EntryStatuses.confirmed) continue;
        if (e.kind == EntryKinds.meal) {
          intake += e.kcal;
          protein += e.proteinG;
          carbs += e.carbsG;
          fat += e.fatG;
        } else if (e.kind == EntryKinds.workout) {
          burn += e.activeKcal;
          workoutEntry ??= e;
        } else if (e.kind == EntryKinds.weight && weightJin == null && e.jin != null) {
          weightJin = e.jin;
        }
      }

      double? delta;
      if (weightJin != null && prevWeight != null) {
        delta = double.parse((weightJin - prevWeight).toStringAsFixed(1));
      }
      if (weightJin != null) {
        prevWeight = weightJin;
      }

      rollups[date] = _DayRollup(
        intakeKcal: intake,
        burnKcal: burn,
        weightJin: weightJin,
        weightDelta: delta,
        proteinG: double.parse(protein.toStringAsFixed(1)),
        carbsG: double.parse(carbs.toStringAsFixed(1)),
        fatG: double.parse(fat.toStringAsFixed(1)),
        workoutEntry: workoutEntry,
        entryCount: list.length,
      );
    }
    return rollups;
  }

  Future<void> _retryPendingAi(List<EntryItem> pendingList) async {
    if (_busy || pendingList.isEmpty) return;
    final aiConfig = await widget.db.getAiConfig();
    if (aiConfig.resolveRoute(false).apiKey.isEmpty) {
      widget.onToast('请先在设置中填写 AI API Key');
      return;
    }

    setState(() {
      _busy = true;
      _progressText = '正在补解析 ${pendingList.length} 条离线暂存记录…';
    });

    var okCount = 0;
    try {
      final snapshot = await widget.db.buildDynamicContextSnapshot(localTodayIso());
      for (final item in pendingList) {
        final dataUrls = await widget.media.loadAsDataUrls(item.mediaUrls);
        final parsed = await AiClient.parseTimelineLog(
          config: aiConfig,
          snapshot: snapshot,
          defaultDate: item.occurredDate,
          rawText: item.rawText,
          imageDataUrls: dataUrls,
        );
        if (parsed.entries.isNotEmpty) {
          final first = parsed.entries.first;
          await widget.db.updateEntry(
            item.id,
            occurredDate: first.occurredDate,
            kind: first.kind,
            summary: first.summary,
            payload: first.payload,
            aiComment: first.aiComment,
            status: EntryStatuses.draft,
          );
          if (parsed.entries.length > 1) {
            await AiClient.applyParsedEntries(
              db: widget.db,
              items: parsed.entries.sublist(1),
              rawText: item.rawText,
              mediaUrls: const [],
              allowedHistoryMedia: item.mediaUrls,
            );
          }
          okCount++;
        }
      }
      await widget.onRefresh();
      widget.onToast('已完成 $okCount 条离线暂存记录的 AI 解析');
    } catch (e) {
      widget.onToast('补解析未完成: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressText = null;
        });
      }
    }
  }

  (double? weight, double? delta) _weightSnapshotForDate(String dateKey) {
    final direct = _rollups[dateKey];
    if (direct != null && direct.weightJin != null) {
      return (direct.weightJin, direct.weightDelta);
    }
    String? latestPrior;
    for (final d in _weightDatesAsc) {
      if (d.compareTo(dateKey) <= 0) {
        latestPrior = d;
      } else {
        break;
      }
    }
    if (latestPrior == null) return (null, null);
    final r = _rollups[latestPrior]!;
    return (r.weightJin, r.weightDelta);
  }

  List<EntryItem> _entriesForKind(String kind) {
    final kindFiltered = kind == 'all'
        ? widget.entries
        : widget.entries.where((e) => e.kind == kind).toList();
    return widget.selectedDate == 'all'
        ? kindFiltered
        : kindFiltered.where((e) => e.occurredDate == widget.selectedDate).toList();
  }

  @override
  Widget build(BuildContext context) {
    final today = localTodayIso();
    final pendingAiEntries =
        widget.entries.where((e) => e.status == EntryStatuses.pendingAi).toList();

    final curKindEntries = _entriesForKind(widget.filterKind);
    final visibleDraftIds = curKindEntries
        .where((e) => e.status == EntryStatuses.draft)
        .map((e) => e.id)
        .toList();

    final activeDateKey = widget.selectedDate == 'all' ? today : widget.selectedDate;
    final activeRollup = _rollups[activeDateKey] ?? const _DayRollup();

    return Stack(
      children: [
        NestedScrollView(
          headerSliverBuilder: (hdrCtx, innerBoxIsScrolled) => [
            SliverToBoxAdapter(
              child: Column(
                children: [
                  // 1. Week Calendar Strip (PageView; expands at top: 0 as a floating overlay)
                  _buildCalendarSection(_rollups, activeDateKey, today),

                  // 2. Real 1:1 Finger-Following Day PageView (only dates with data + today)
                  SizedBox(
                    height: 260,
                    child: PageView.builder(
                      controller: _dayPageCtrl,
                      itemCount: _navigableDates.length,
                      onPageChanged: (dayIdx) {
                        if (_syncingDayPage) return;
                        final nextKey = _dateFromDayPageIndex(dayIdx);
                        if (nextKey.compareTo(today) <= 0 && nextKey != widget.selectedDate) {
                          widget.onSelectDate(nextKey);
                        }
                      },
                      itemBuilder: (ctx, dayIdx) {
                        final dateKey = _dateFromDayPageIndex(dayIdx);
                        final r = _rollups[dateKey] ?? const _DayRollup();
                        final wSnap = _weightSnapshotForDate(dateKey);
                        return Column(
                          children: [
                            _buildRouteMicroStrip(
                              dateKey: dateKey,
                              rollup: r,
                              isAllMode: widget.selectedDate == 'all' && dateKey == activeDateKey,
                            ),
                            Expanded(
                              child: _buildHeroBand(
                                activeDateKey: dateKey,
                                rollup: r,
                                displayWeight: wSnap.$1,
                                displayDelta: wSnap.$2,
                                today: today,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),

                  // 3. Offline Pending Queue / Bulk Confirm Banners (only when needed)
                  if (_progressText != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                      decoration: const BoxDecoration(
                        color: kSurface,
                        border: Border(bottom: BorderSide(color: kHairline)),
                      ),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: kInk),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(_progressText!,
                                style: const TextStyle(fontSize: 12, color: kSub)),
                          ),
                        ],
                      ),
                    )
                  else if (pendingAiEntries.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                      decoration: const BoxDecoration(
                        color: Color(0xFFFFFBEB),
                        border: Border(bottom: BorderSide(color: Color(0xFFFDE68A))),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.cloud_off_rounded, size: 15, color: kAmberAccent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '有 ${pendingAiEntries.length} 条离线暂存记录待 AI 解析',
                              style: const TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                            ),
                          ),
                          TextButton(
                            onPressed: _busy ? null : () => _retryPendingAi(pendingAiEntries),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            child: const Text('联网重试',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kInk)),
                          ),
                        ],
                      ),
                    ),

                  if (visibleDraftIds.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                      decoration: const BoxDecoration(
                        color: kSurface,
                        border: Border(bottom: BorderSide(color: kHairline)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(color: kAmberAccent, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '有 ${visibleDraftIds.length} 条 AI 识别草稿待确认',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: kInk),
                            ),
                          ),
                          InkWell(
                            onTap: () async {
                              final cnt = await widget.db.confirmDrafts(ids: visibleDraftIds);
                              await widget.onRefresh();
                              if (cnt > 0) widget.onToast('已一键确认 $cnt 条记录');
                            },
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: kInk,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '全部确认 (${visibleDraftIds.length})',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            // 4. Sticky Animated Underline Type Filters
            SliverOverlapAbsorber(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(hdrCtx),
              sliver: SliverPersistentHeader(
                pinned: true,
                delegate: _StickyFilterHeaderDelegate(
                  controller: _filterTabCtrl,
                  labels: _kindLabels,
                  count: curKindEntries.length,
                  onTapTab: (idx) => widget.onFilterKindChanged(_kindOrder[idx]),
                ),
              ),
            ),
          ],

          // 5. Real 1:1 Finger-Following TabBarView for Categories (全部/饮食/运动/体重/随记)
          body: TabBarView(
            controller: _filterTabCtrl,
            children: [
              for (final kind in _kindOrder) _buildCategoryTabScrollView(kind),
            ],
          ),
        ),

        // Floating Month Calendar Scrim
        if (widget.monthCalendarOpen)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onToggleMonthCalendar(false),
              child: Container(color: Colors.black.withValues(alpha: 0.22)),
            ),
          ),

        // Floating Month Calendar Overlay anchored directly at top: 0 (no double calendar, no pushing below)
        if (widget.monthCalendarOpen)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.78,
              ),
              child: Material(
                color: kCanvas,
                elevation: 10,
                shadowColor: const Color(0x24000000),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  child: _buildMonthCalendarPanel(_rollups, activeDateKey, activeRollup, today),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCategoryTabScrollView(String kind) {
    final entries = _entriesForKind(kind);
    return Builder(
      builder: (tabCtx) => CustomScrollView(
        key: PageStorageKey<String>('timeline_tab_$kind'),
        slivers: [
          SliverOverlapInjector(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(tabCtx),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            sliver: SliverToBoxAdapter(
              child: entries.isEmpty
                  ? _buildEmptyTimeline()
                  : widget.selectedDate == 'all'
                      ? _buildGroupedAllDaysStream(entries, kind)
                      : _buildDayStream(entries, kind),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRouteMicroStrip({
    required String dateKey,
    required _DayRollup rollup,
    required bool isAllMode,
  }) {
    return Container(
      height: 38,
      padding: const EdgeInsets.fromLTRB(16, 0, 14, 0),
      decoration: BoxDecoration(
        color: kSurface.withValues(alpha: 0.65),
        border: const Border(bottom: BorderSide(color: kHairline)),
      ),
      child: Row(
        children: [
          if (isAllMode) ...[
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(color: kInk, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '当前正在查看全部历史日期记录',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: kInk),
              ),
            ),
          ] else if (rollup.workoutEntry != null) ...[
            WorkoutRouteThumb(
              seed: rollup.workoutEntry!.id,
              width: 26,
              height: 16,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                rollup.workoutEntry!.summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: kInk,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _workoutMetaText(rollup.workoutEntry!, rollup.burnKcal),
              style: const TextStyle(
                fontSize: 12,
                color: kMuted,
                fontFeatures: kTabularFigures,
              ),
            ),
          ] else ...[
            Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(color: kHairline, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '当日暂无运动轨迹记录',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: kMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCalendarSection(
    Map<String, _DayRollup> rollups,
    String activeDateKey,
    String today,
  ) {
    final anchor = DateTime.tryParse(activeDateKey) ?? DateTime.now();
    final todayParsed = DateTime.tryParse(today) ?? DateTime.now();
    final todayUtc = DateTime.utc(todayParsed.year, todayParsed.month, todayParsed.day);
    const weekLabels = ['一', '二', '三', '四', '五', '六', '日'];

    bool isEnabledDay(DateTime dt, String key) {
      if (dt.isAfter(todayUtc)) return false;
      return key == today || (rollups[key]?.entryCount ?? 0) > 0;
    }

    return Container(
      decoration: const BoxDecoration(
        color: kCanvas,
        border: Border(bottom: BorderSide(color: kHairline)),
      ),
      child: SizedBox(
        height: 102,
        child: PageView.builder(
          controller: _weekPageCtrl,
          itemCount: _weekIndexForDate(today) + 1,
          onPageChanged: (pageIdx) {
            if (_syncingWeekPage) return;
            final monday = _mondayForWeekIndex(pageIdx);
            final anchorIdx = (anchor.weekday - 1).clamp(0, 6);
            String? pickDate;
            final preferredDt = monday.add(Duration(days: anchorIdx));
            final preferredKey = fmtIsoDate(preferredDt);
            if (isEnabledDay(preferredDt, preferredKey)) {
              pickDate = preferredKey;
            } else {
              for (var d = 6; d >= 0; d--) {
                final candidateDt = monday.add(Duration(days: d));
                final candidateKey = fmtIsoDate(candidateDt);
                if (isEnabledDay(candidateDt, candidateKey)) {
                  pickDate = candidateKey;
                  break;
                }
              }
            }
            if (pickDate != null && pickDate != widget.selectedDate) {
              widget.onSelectDate(pickDate);
            }
          },
          itemBuilder: (ctx, pageIdx) {
            final monday = _mondayForWeekIndex(pageIdx);
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: List.generate(7, (idx) {
                  final dayDt = monday.add(Duration(days: idx));
                  final dateKey = fmtIsoDate(dayDt);
                  final r = rollups[dateKey] ?? const _DayRollup();
                  final isSelected = widget.selectedDate == dateKey;
                  final isToday = dateKey == today;
                  final isDisabled = !isEnabledDay(dayDt, dateKey);

                  return Expanded(
                    child: Opacity(
                      opacity: isDisabled ? 0.30 : 1.0,
                      child: InkWell(
                        onTap: isDisabled ? null : () => widget.onSelectDate(dateKey),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? kInk
                                : isToday
                                    ? kSurface
                                    : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                weekLabels[idx],
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.0,
                                  color: isSelected
                                      ? Colors.white.withValues(alpha: 0.70)
                                      : kMuted,
                                ),
                              ),
                              Text(
                                '${dayDt.day}',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  height: 1.05,
                                  color: isSelected ? Colors.white : kInk,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                              Text(
                                r.weightJin != null ? r.weightJin!.toStringAsFixed(1) : ' ',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  height: 1.0,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: kTabularFigures,
                                  color: r.weightJin == null
                                      ? Colors.transparent
                                      : isSelected
                                          ? Colors.white.withValues(alpha: 0.95)
                                          : kSub,
                                ),
                              ),
                              _burnBarIndicator(r.burnKcal, isSelected),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            );
          },
        ),
      ),
    );
  }

  String _workoutMetaText(EntryItem w, int totalBurn) {
    final parts = <String>[
      if (w.distanceKm != null && w.distanceKm! > 0) '${w.distanceKm!.toStringAsFixed(1)} km',
      if (totalBurn > 0) '$totalBurn kcal',
    ];
    return parts.join(' · ');
  }

  Widget _buildMonthGridFor(
    int year,
    int month,
    Map<String, _DayRollup> rollups,
    String today,
  ) {
    final firstDay = DateTime.utc(year, month, 1);
    final leadingBlanks = firstDay.weekday - 1;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final todayParsed = DateTime.tryParse(today) ?? DateTime.now();
    final todayUtc = DateTime.utc(todayParsed.year, todayParsed.month, todayParsed.day);

    final cells = <Widget>[];
    for (var i = 0; i < leadingBlanks; i++) {
      cells.add(const SizedBox(height: 58));
    }
    for (var day = 1; day <= daysInMonth; day++) {
      final dt = DateTime.utc(year, month, day);
      final dateKey = fmtIsoDate(dt);
      final r = rollups[dateKey] ?? const _DayRollup();
      final isSelected = widget.selectedDate == dateKey;
      final isToday = dateKey == today;
      final isFuture = dt.isAfter(todayUtc);
      final hasWorkout = r.workoutEntry != null;
      final hasAny = r.entryCount > 0;
      final isDisabled = isFuture || (!isToday && !hasAny);

      cells.add(
        Opacity(
          opacity: isDisabled ? 0.30 : 1.0,
          child: InkWell(
            onTap: isDisabled ? null : () => widget.onSelectDate(dateKey),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 58,
              margin: const EdgeInsets.all(1.5),
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
              decoration: BoxDecoration(
                color: isSelected
                    ? kInk
                    : isToday
                        ? kSurface
                        : kCanvas,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected
                      ? kInk
                      : isToday
                          ? kInk.withValues(alpha: 0.30)
                          : Colors.transparent,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Center(
                        child: Text(
                          '$day',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.0,
                            color: isSelected ? Colors.white : kInk,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                      if (hasWorkout || hasAny)
                        Positioned(
                          right: 2,
                          top: 0,
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: hasWorkout
                                  ? (isSelected ? const Color(0xFF38BDF8) : kCobaltAccent)
                                  : (isSelected ? Colors.white54 : kMuted),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Text(
                    r.weightJin != null ? r.weightJin!.toStringAsFixed(1) : ' ',
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.0,
                      fontWeight: FontWeight.w500,
                      fontFeatures: kTabularFigures,
                      color: r.weightJin == null
                          ? Colors.transparent
                          : isSelected
                              ? Colors.white.withValues(alpha: 0.95)
                              : kInk,
                    ),
                  ),
                  _burnBarIndicator(r.burnKcal, isSelected),
                ],
              ),
            ),
          ),
        ),
      );
    }

    while (cells.length % 7 != 0) {
      cells.add(const SizedBox(height: 58));
    }
    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      rows.add(
        Row(
          children: [
            for (var j = 0; j < 7; j++) Expanded(child: cells[i + j]),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
  }

  Widget _buildMonthCalendarPanel(
    Map<String, _DayRollup> rollups,
    String activeDateKey,
    _DayRollup activeRollup,
    String today,
  ) {
    final year = widget.calendarMonth.year;
    final month = widget.calendarMonth.month;
    final todayParsed = DateTime.tryParse(today) ?? DateTime.now();
    final maxMonthIdx = _monthIndex(todayParsed.year, todayParsed.month);
    final atMaxMonth = _monthIndex(year, month) >= maxMonthIdx;
    // Fixed 6-row height guarantees zero RenderFlex overflow when swiping between 5-row and 6-row months.
    const double fixedGridHeight = 382.0;

    final hasPreviewContent =
        activeRollup.workoutEntry != null ||
        activeRollup.weightJin != null ||
        activeRollup.intakeKcal > 0 ||
        activeRollup.entryCount > 0;

    return Container(
      decoration: const BoxDecoration(color: kCanvas),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Month title + prev/next + legend + collapse
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Row(
              children: [
                InkWell(
                  onTap: () => widget.onChangeCalendarMonth(DateTime(year, month - 1)),
                  borderRadius: BorderRadius.circular(8),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.chevron_left_rounded, size: 18, color: kSub),
                  ),
                ),
                Flexible(
                  child: Text(
                    '$year年$month月',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                InkWell(
                  onTap: atMaxMonth
                      ? null
                      : () => widget.onChangeCalendarMonth(DateTime(year, month + 1)),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: atMaxMonth ? kHairline : kSub,
                    ),
                  ),
                ),
                const Spacer(),
                _legendDot(kCobaltAccent, '轨迹'),
                const SizedBox(width: 8),
                _legendBar(kCobaltAccent, '消耗'),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () {
                    widget.onSelectDate('all');
                    widget.onToggleMonthCalendar(false);
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: widget.selectedDate == 'all' ? kInk : kSurface,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '全部',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: widget.selectedDate == 'all' ? Colors.white : kSub,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () => widget.onToggleMonthCalendar(false),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      '收起',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: kSub,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Weekday header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(
              children: [
                for (final w in const ['一', '二', '三', '四', '五', '六', '日'])
                  Expanded(
                    child: Center(
                      child: Text(w, style: const TextStyle(fontSize: 12, color: kMuted)),
                    ),
                  ),
              ],
            ),
          ),

          // Swipeable Month Grid (PageView locked at current month, uniform 6-row height)
          SizedBox(
            height: fixedGridHeight,
            child: PageView.builder(
              controller: _monthPageCtrl,
              itemCount: maxMonthIdx + 1,
              onPageChanged: (pageIdx) {
                if (_syncingMonthPage) return;
                final nextM = _monthFromIndex(pageIdx);
                if (nextM.year != widget.calendarMonth.year ||
                    nextM.month != widget.calendarMonth.month) {
                  widget.onChangeCalendarMonth(nextM);
                }
              },
              itemBuilder: (ctx, pageIdx) {
                final m = _monthFromIndex(pageIdx);
                return Align(
                  alignment: Alignment.topCenter,
                  child: _buildMonthGridFor(m.year, m.month, rollups, today),
                );
              },
            ),
          ),

          // Selected Day Preview Card
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kHairline),
            ),
            child: hasPreviewContent
                ? Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      activeDateKey.substring(5),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: kInk,
                                        fontFeatures: kTabularFigures,
                                      ),
                                    ),
                                    if (activeRollup.weightJin != null) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        '${activeRollup.weightJin!.toStringAsFixed(1)} 斤',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: kInk,
                                          fontFeatures: kTabularFigures,
                                        ),
                                      ),
                                    ],
                                    if (activeRollup.weightDelta != null) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        '${activeRollup.weightDelta! <= 0 ? '↓' : '↑'}${activeRollup.weightDelta!.abs().toStringAsFixed(1)}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: kTabularFigures,
                                          color: activeRollup.weightDelta! <= 0
                                              ? kEmeraldAccent
                                              : kMuted,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  activeRollup.workoutEntry != null
                                      ? '运动：${activeRollup.workoutEntry!.summary}'
                                      : '当日记录 ${activeRollup.entryCount} 条 · 无运动记录',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13, color: kSub),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '摄入 ${activeRollup.intakeKcal} kcal · 消耗 ${activeRollup.burnKcal} kcal',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: kMuted,
                                    fontFeatures: kTabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (activeRollup.workoutEntry != null) ...[
                            const SizedBox(width: 10),
                            Container(
                              width: 54,
                              height: 42,
                              decoration: BoxDecoration(
                                color: kCanvas,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: kHairline),
                              ),
                              child: Center(
                                child: WorkoutRouteThumb(
                                  seed: activeRollup.workoutEntry!.id,
                                  width: 40,
                                  height: 26,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Divider(height: 1, color: kHairline),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '点击日期切换当日明细',
                            style: TextStyle(fontSize: 12, color: kMuted),
                          ),
                          InkWell(
                            onTap: () => widget.onToggleMonthCalendar(false),
                            child: const Text(
                              '查看时间线 →',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: kInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            activeDateKey.substring(5),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: kInk,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            '当日暂无体重、饮食或运动记录',
                            style: TextStyle(fontSize: 13, color: kMuted),
                          ),
                        ],
                      ),
                      TextButton(
                        onPressed: () => widget.onToggleMonthCalendar(false),
                        child: const Text('收起', style: TextStyle(fontSize: 13, color: kSub)),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _burnBarIndicator(int burnKcal, bool isSelected) {
    if (burnKcal <= 0) {
      return const SizedBox(width: 28, height: 3);
    }
    final factor = (burnKcal / 800.0).clamp(0.22, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 28,
        height: 3,
        color: isSelected ? Colors.white.withValues(alpha: 0.22) : kHairline,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: factor,
          heightFactor: 1.0,
          child: Container(
            decoration: BoxDecoration(
              color: isSelected ? const Color(0xFF38BDF8) : kCobaltAccent,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11, color: kMuted)),
      ],
    );
  }

  Widget _legendBar(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 3,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11, color: kMuted)),
      ],
    );
  }

  Future<void> _handleToggleBodyTag(String dateKey, String tag) async {
    HapticFeedback.selectionClick();
    final cur = List<String>.from(_localBodyTags[dateKey] ?? const <String>[]);
    if (cur.contains(tag)) {
      cur.remove(tag);
    } else {
      cur.add(tag);
    }
    setState(() {
      if (cur.isEmpty) {
        _localBodyTags.remove(dateKey);
      } else {
        _localBodyTags[dateKey] = cur;
      }
    });
    if (widget.onToggleBodyTag != null) {
      await widget.onToggleBodyTag!(dateKey, tag);
    } else {
      await widget.db.toggleBodyTag(dateKey, tag);
    }
  }

  Widget _bodyStateChip({
    required String tag,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? kInk : kCanvas,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? kInk : kHairline),
        ),
        child: Text(
          tag,
          style: TextStyle(
            fontSize: 12,
            height: 1.15,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? Colors.white : kSub,
          ),
        ),
      ),
    );
  }

  Widget _buildHeroBand({
    required String activeDateKey,
    required _DayRollup rollup,
    required double? displayWeight,
    required double? displayDelta,
    required String today,
  }) {
    final effBudget =
        widget.profile.dailyCalorieBudget + (rollup.burnKcal * widget.profile.exerciseBonusRatio).round();
    final remaining = effBudget - rollup.intakeKcal;
    final denom = effBudget > 0 ? effBudget : 1900;
    final intakePct = (rollup.intakeKcal / denom).clamp(0.0, 0.85);
    final burnPct = (rollup.burnKcal / denom).clamp(0.0, (1.0 - intakePct).clamp(0.0, 1.0));
    final dayTags = _localBodyTags[activeDateKey] ?? const <String>[];

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      decoration: const BoxDecoration(
        color: kCanvas,
        border: Border(bottom: BorderSide(color: kHairline)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left: Remaining kcal
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          activeDateKey == today
                              ? '今日剩余 kcal'
                              : '${activeDateKey.substring(5)} 剩余 kcal',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: kMuted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          formatCommaInt(remaining),
                          style: TextStyle(
                            fontSize: 38,
                            height: 1.0,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.8,
                            color: remaining < 0 ? kDanger : kInk,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        const SizedBox(height: 10),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text.rich(
                                TextSpan(
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: kSub,
                                    fontFeatures: kTabularFigures,
                                  ),
                                  children: [
                                    const TextSpan(text: '摄入 '),
                                    TextSpan(
                                      text: '${rollup.intakeKcal}',
                                      style: const TextStyle(fontWeight: FontWeight.w600, color: kInk),
                                    ),
                                    TextSpan(text: ' / $effBudget'),
                                  ],
                                ),
                              ),
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 6),
                                child: Text('|', style: TextStyle(fontSize: 12, color: kHairline)),
                              ),
                              Text.rich(
                                TextSpan(
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: kSub,
                                    fontFeatures: kTabularFigures,
                                  ),
                                  children: [
                                    const TextSpan(text: '运动 '),
                                    TextSpan(
                                      text: '+${rollup.burnKcal}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: kCobaltAccent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Hairline Divider
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  color: kHairline,
                ),

                // Right: Weight
                SizedBox(
                  width: 140,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              '空腹体重',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: kMuted,
                              ),
                            ),
                            Text(
                              displayDelta == null
                                  ? '--'
                                  : '${displayDelta <= 0 ? '↓' : '↑'}${displayDelta.abs().toStringAsFixed(1)}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                fontFeatures: kTabularFigures,
                                color: (displayDelta != null && displayDelta <= 0)
                                    ? kEmeraldAccent
                                    : kMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                displayWeight != null ? displayWeight.toStringAsFixed(1) : '--.-',
                                style: const TextStyle(
                                  fontSize: 34,
                                  height: 1.0,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.6,
                                  color: kInk,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Text(
                                '斤',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: kSub,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '目标 ${widget.profile.targetWeightJin.toStringAsFixed(1)} 斤',
                          style: const TextStyle(
                            fontSize: 12,
                            color: kMuted,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Animated Ultra-thin 4px Segmented Energy Bar
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (ctx, constraints) {
              final maxW = constraints.maxWidth;
              final inW = maxW * intakePct;
              final gapW = (intakePct > 0 && burnPct > 0) ? 2.0 : 0.0;
              final burnW = (maxW * burnPct).clamp(0.0, (maxW - inW - gapW).clamp(0.0, maxW));
              return ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  height: 4,
                  width: maxW,
                  color: kSurface,
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        width: inW,
                        height: 4,
                        decoration: BoxDecoration(
                          color: remaining < 0 ? kAmberAccent : kInk,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      if (gapW > 0) SizedBox(width: gapW),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        width: burnW,
                        height: 4,
                        decoration: BoxDecoration(
                          color: kCobaltAccent.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // Lightweight Body-State Micro Tags
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.only(top: 10),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: kHairline, width: 0.7)),
            ),
            child: Row(
              children: [
                const Text('状态', style: TextStyle(fontSize: 12, color: kMuted)),
                const SizedBox(width: 10),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: Row(
                      children: [
                        for (var i = 0; i < kBodyStateTags.length; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          _bodyStateChip(
                            tag: kBodyStateTags[i],
                            active: dayTags.contains(kBodyStateTags[i]),
                            onTap: () => _handleToggleBodyTag(activeDateKey, kBodyStateTags[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyTimeline() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 42),
      child: Column(
        children: [
          const Text(
            '当日暂无此类记录',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: kSub),
          ),
          const SizedBox(height: 6),
          const Text(
            '点击底部「+ 记一笔」快速录入或让 AI 拆解',
            style: TextStyle(fontSize: 13, color: kMuted),
          ),
          if (widget.selectedDate != 'all' && widget.entries.isNotEmpty) ...[
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: () => widget.onSelectDate('all'),
              style: OutlinedButton.styleFrom(
                foregroundColor: kInk,
                side: const BorderSide(color: kHairline),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              child: const Text('查看全部历史日期', style: TextStyle(fontSize: 12)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGroupedAllDaysStream(List<EntryItem> entries, String tabKind) {
    final grouped = <String, List<EntryItem>>{};
    for (final e in entries) {
      grouped.putIfAbsent(e.occurredDate, () => []).add(e);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final g in grouped.entries) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 12, top: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  formatDayHeading(g.key),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kInk),
                ),
                Text(
                  '${g.value.length} 条',
                  style: const TextStyle(
                    fontSize: 11,
                    color: kMuted,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ],
            ),
          ),
          _buildDayStream(g.value, tabKind),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildDayStream(List<EntryItem> list, String tabKind) {
    return Column(
      children: [
        for (var i = 0; i < list.length; i++)
          _buildTimelineRow(list[i], isLast: i == list.length - 1, tabKind: tabKind),
      ],
    );
  }

  Widget _buildTimelineRow(EntryItem entry, {required bool isLast, required String tabKind}) {
    final key = _cardKeys.putIfAbsent('$tabKind:${entry.id}', () => GlobalKey());
    final isDraft = entry.status == EntryStatuses.draft;
    final isPending = entry.status == EntryStatuses.pendingAi;
    final isHighlighted = widget.highlightedEntryId == entry.id;
    final timeStr = entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '--:--';

    final dotColor = switch (entry.kind) {
      EntryKinds.meal => kAmberAccent,
      EntryKinds.workout => kCobaltAccent,
      EntryKinds.weight => kIndigoAccent,
      _ => kInk,
    };

    final (metricStr, metricColor) = _formatEntryMetric(entry);
    final detailLine = _formatEntryDetailLine(entry);

    return Container(
      key: key,
      decoration: isHighlighted
          ? BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: InkWell(
        onTap: () => _openDetailSheet(entry),
        onLongPress: () {
          HapticFeedback.mediumImpact();
          _confirmDeleteEntry(entry);
        },
        borderRadius: BorderRadius.circular(10),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left Time Column
              SizedBox(
                width: 46,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Text(
                      timeStr,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: kMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
                ),
              ),

              // Center Rail (Dot + Vertical Hairline)
              SizedBox(
                width: 24,
                child: Column(
                  children: [
                    const SizedBox(height: 5),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                        boxShadow: const [
                          BoxShadow(color: kCanvas, spreadRadius: 3),
                        ],
                      ),
                    ),
                    if (!isLast)
                      Expanded(
                        child: Container(
                          width: 1,
                          margin: const EdgeInsets.only(top: 4),
                          color: kHairline,
                        ),
                      ),
                  ],
                ),
              ),

              // Right Content Row
              Expanded(
                child: Container(
                  padding: EdgeInsets.only(bottom: isLast ? 4 : 16),
                  margin: EdgeInsets.only(bottom: isLast ? 0 : 14),
                  decoration: BoxDecoration(
                    border: isLast
                        ? null
                        : const Border(bottom: BorderSide(color: kHairline, width: 0.9)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Title + Right Metric
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Expanded(
                                  child: Text(
                                    entry.summary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: kInk,
                                    ),
                                  ),
                                ),
                                if (metricStr.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    metricStr,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: metricColor,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                ],
                              ],
                            ),

                            // Status or trait pills only if special state
                            if (isDraft || isPending || entry.isHalved || entry.isHighSodium) ...[
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (isDraft)
                                    _inlineTag('AI 草稿 · 点此确认', const Color(0xFFFEF3C7), const Color(0xFF92400E)),
                                  if (isPending)
                                    _inlineTag('待联网解析', const Color(0xFFFEF3C7), const Color(0xFF92400E)),
                                  if (entry.isHalved)
                                    _inlineTag('÷2 折算', kSurface, kSub),
                                  if (entry.isHighSodium)
                                    _inlineTag('高钠', const Color(0xFFFFF1F2), kDanger),
                                ],
                              ),
                            ],

                            // Detail summary line
                            if (detailLine.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                detailLine,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 1.5,
                                  color: kSub,
                                ),
                              ),
                            ],

                            // AI Insight
                            if (entry.aiComment.trim().isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                entry.aiComment.replaceAll('\n', ' ').trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  height: 1.45,
                                  color: kMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // Right 52x52 Thumbnail (Photo OR Vector Icon)
                      _buildRightThumb(entry),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRightThumb(EntryItem entry) {
    if (entry.mediaUrls.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(left: 12),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            LocalMediaThumb(
              media: widget.media,
              relativeUrl: entry.mediaUrls.first,
              size: 52,
              borderRadius: 12,
            ),
            if (entry.mediaUrls.length > 1)
              Positioned(
                right: -4,
                bottom: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: kInk,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: kCanvas, width: 1.5),
                  ),
                  child: Text(
                    '+${entry.mediaUrls.length - 1}',
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    if (entry.kind == EntryKinds.workout) {
      return Container(
        margin: const EdgeInsets.only(left: 12),
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kHairline),
        ),
        child: Center(
          child: WorkoutRouteThumb(seed: entry.id, width: 38, height: 26),
        ),
      );
    }

    if (entry.kind == EntryKinds.meal) {
      return Container(
        margin: const EdgeInsets.only(left: 12),
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kHairline),
        ),
        child: const Center(
          child: Icon(Icons.restaurant_rounded, size: 19, color: kAmberAccent),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  (String, Color) _formatEntryMetric(EntryItem entry) {
    if (entry.kind == EntryKinds.meal && entry.kcal > 0) {
      return ('${entry.kcal} kcal', kInk);
    }
    if (entry.kind == EntryKinds.workout && entry.activeKcal > 0) {
      return ('${entry.activeKcal} kcal', kCobaltAccent);
    }
    if (entry.kind == EntryKinds.weight && entry.jin != null) {
      return ('${entry.jin!.toStringAsFixed(1)} 斤', kIndigoAccent);
    }
    if (entry.sleepHours != null && entry.sleepHours! > 0) {
      return ('${entry.sleepHours} h', kInk);
    }
    return ('', kInk);
  }

  String _formatEntryDetailLine(EntryItem entry) {
    if (entry.kind == EntryKinds.meal) {
      if (entry.mealItems.isNotEmpty) {
        return entry.mealItems
            .map((m) => m.amount != null && m.amount!.isNotEmpty ? '${m.name} ${m.amount}' : m.name)
            .join(' · ');
      }
      final macros = <String>[
        if (entry.proteinG > 0) '蛋白质 ${entry.proteinG.toStringAsFixed(1)}g',
        if (entry.carbsG > 0) '碳水 ${entry.carbsG.toStringAsFixed(1)}g',
        if (entry.fatG > 0) '脂肪 ${entry.fatG.toStringAsFixed(1)}g',
      ];
      if (macros.isNotEmpty) return macros.join(' · ');
    }
    if (entry.kind == EntryKinds.workout) {
      final parts = <String>[
        if (entry.distanceKm != null && entry.distanceKm! > 0) '${entry.distanceKm} km',
        if (entry.durationMin != null && entry.durationMin! > 0) '${entry.durationMin} 分钟',
        if (entry.avgHr != null && entry.avgHr! > 0) '均心率 ${entry.avgHr} BPM',
      ];
      if (parts.isNotEmpty) return parts.join(' · ');
    }
    if (entry.rawText.trim().isNotEmpty && entry.rawText.trim() != entry.summary.trim()) {
      return entry.rawText.trim();
    }
    return '';
  }

  Widget _inlineTag(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg)),
    );
  }

  // ==================== OVERLAY 1: RECORDING BOTTOM SHEET ====================
  Future<void> _openRecordSheet() async {
    final aiTextCtrl = TextEditingController();
    final manualTitleCtrl = TextEditingController();
    final manualNoteCtrl = TextEditingController();

    var isAiMode = true;
    var manualKind = EntryKinds.meal;
    var composerDate =
        widget.selectedDate == 'all' ? localTodayIso() : widget.selectedDate;
    var manualMealKcal = 500;
    var manualWorkoutKcal = 300;
    double? manualProteinG;
    double? manualDistanceKm;
    var manualWeightJin = _weightSnapshotForDate(composerDate).$1 ?? 140.0;
    double? manualSleepHours;
    final pickedImages = <File>[];
    var sheetBusy = false;
    String? sheetError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> pickFrom({required bool camera}) async {
            if (pickedImages.length >= 9 || sheetBusy) return;
            try {
              if (camera) {
                final photo = await _picker.pickImage(
                  source: ImageSource.camera,
                  maxWidth: 1024,
                  maxHeight: 1024,
                  imageQuality: 80,
                );
                if (photo != null) {
                  setSheetState(() => pickedImages.add(File(photo.path)));
                }
              } else {
                final photos = await _picker.pickMultiImage(
                  maxWidth: 1024,
                  maxHeight: 1024,
                  imageQuality: 80,
                  limit: 9 - pickedImages.length,
                );
                if (photos.isNotEmpty) {
                  setSheetState(() {
                    for (final p in photos) {
                      if (pickedImages.length < 9) pickedImages.add(File(p.path));
                    }
                  });
                }
              }
            } catch (e) {
              setSheetState(() => sheetError = '选图失败: $e');
            }
          }

          Future<void> submit() async {
            if (sheetBusy) return;
            final now = DateTime.now();
            final occurredAt =
                '${composerDate}T${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

            if (!isAiMode) {
              final payload = <String, dynamic>{};
              var summary = manualTitleCtrl.text.trim();
              final note = manualNoteCtrl.text.trim();

              if (manualKind == EntryKinds.weight) {
                final rounded = double.parse(manualWeightJin.toStringAsFixed(2));
                payload['jin'] = rounded;
                payload['kg'] = double.parse((rounded / 2).toStringAsFixed(2));
                if (summary.isEmpty) summary = '空腹晨重';
              } else if (manualKind == EntryKinds.meal) {
                if (manualMealKcal <= 0) {
                  setSheetState(() => sheetError = '请选择有效热量 (kcal)');
                  return;
                }
                payload['kcal'] = manualMealKcal;
                if (manualProteinG != null && manualProteinG! > 0) {
                  payload['protein_g'] = manualProteinG;
                }
                if (summary.isEmpty) summary = '饮食记录';
              } else if (manualKind == EntryKinds.workout) {
                if (manualWorkoutKcal <= 0) {
                  setSheetState(() => sheetError = '请选择有效活动消耗 (kcal)');
                  return;
                }
                payload['active_kcal'] = manualWorkoutKcal;
                if (manualDistanceKm != null && manualDistanceKm! > 0) {
                  payload['distance_km'] = manualDistanceKm;
                }
                if (summary.isEmpty) summary = '运动记录';
              } else {
                if (summary.isEmpty && note.isEmpty) {
                  setSheetState(() => sheetError = '请输入随记内容');
                  return;
                }
                if (manualSleepHours != null && manualSleepHours! > 0) {
                  payload['sleep_hours'] = manualSleepHours;
                }
                if (summary.isEmpty) summary = note;
              }

              setSheetState(() {
                sheetBusy = true;
                sheetError = null;
              });
              final mediaUrls = await widget.media.saveImageFiles(pickedImages);
              await widget.db.insertEntry(
                occurredDate: composerDate,
                occurredAt: occurredAt,
                kind: manualKind,
                rawText: note.isNotEmpty ? note : summary,
                mediaUrls: mediaUrls,
                summary: summary,
                payload: payload,
                aiComment: '',
                status: EntryStatuses.confirmed,
              );
              await widget.onRefresh();
              if (ctx.mounted) Navigator.pop(ctx);
              widget.onToast('已记录并更新当日账本');
              return;
            }

            final raw = aiTextCtrl.text.trim();
            if (raw.isEmpty && pickedImages.isEmpty) {
              setSheetState(() => sheetError = '请先输入内容或附加图片');
              return;
            }

            setSheetState(() {
              sheetBusy = true;
              sheetError = null;
            });

            try {
              final aiConfig = await widget.db.getAiConfig();
              final route = aiConfig.resolveRoute(pickedImages.isNotEmpty);
              if (route.apiKey.isEmpty) {
                final mediaUrls = await widget.media.saveImageFiles(pickedImages);
                final guessed = AiClient.guessSimpleEntry(raw);
                await widget.db.insertEntry(
                  occurredDate: composerDate,
                  occurredAt: occurredAt,
                  kind: guessed.kind,
                  rawText: raw,
                  mediaUrls: mediaUrls,
                  summary: guessed.summary,
                  payload: guessed.payload,
                  aiComment: '未配置 AI API Key，已按手记保存。',
                  status: EntryStatuses.confirmed,
                );
                await widget.onRefresh();
                if (ctx.mounted) Navigator.pop(ctx);
                widget.onToast('未配置 AI Key，已直接按手记保存');
                return;
              }

              final dataUrls = <String>[];
              for (final f in pickedImages) {
                final du = await widget.media.fileToDataUrl(f);
                if (du != null) dataUrls.add(du);
              }

              try {
                final snapshot = await widget.db.buildDynamicContextSnapshot(localTodayIso());
                final parsed = await AiClient.parseTimelineLog(
                  config: aiConfig,
                  snapshot: snapshot,
                  defaultDate: composerDate,
                  rawText: raw,
                  imageDataUrls: dataUrls,
                );
                final mediaUrls = await widget.media.saveImageFiles(pickedImages);
                await AiClient.applyParsedEntries(
                  db: widget.db,
                  items: parsed.entries,
                  rawText: raw,
                  mediaUrls: mediaUrls,
                );
                await widget.onRefresh();
                if (ctx.mounted) Navigator.pop(ctx);
                widget.onToast(parsed.reply.isNotEmpty ? parsed.reply : '已拆解生成记录草稿');
              } catch (aiErr) {
                final mediaUrls = await widget.media.saveImageFiles(pickedImages);
                final guessed = AiClient.guessSimpleEntry(raw);
                await widget.db.insertEntry(
                  occurredDate: composerDate,
                  occurredAt: occurredAt,
                  kind: guessed.kind,
                  rawText: raw,
                  mediaUrls: mediaUrls,
                  summary: guessed.summary,
                  payload: guessed.payload,
                  aiComment: '离线/AI 暂不可用，已本地暂存：$aiErr',
                  status: EntryStatuses.pendingAi,
                );
                await widget.onRefresh();
                if (ctx.mounted) Navigator.pop(ctx);
                widget.onToast('当前无网或 AI 失败，已暂存到待解析队列');
              }
            } catch (e) {
              setSheetState(() {
                sheetBusy = false;
                sheetError = '保存失败: $e';
              });
            }
          }

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag handle
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 4),
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: kHairline,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    // Header with Segmented Switch + Cancel
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                      decoration: const BoxDecoration(
                        border: Border(bottom: BorderSide(color: kHairline)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: kSurface,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _sheetSegment('AI 智能拆解', isAiMode, () => setSheetState(() => isAiMode = true)),
                                _sheetSegment('快捷手记', !isAiMode, () => setSheetState(() => isAiMode = false)),
                              ],
                            ),
                          ),
                          const Spacer(),
                          InkWell(
                            onTap: () async {
                              final initial = DateTime.tryParse(composerDate) ?? DateTime.now();
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: initial.isAfter(DateTime.now()) ? DateTime.now() : initial,
                                firstDate: DateTime(2024),
                                lastDate: DateTime.now(),
                              );
                              if (picked != null) {
                                setSheetState(() => composerDate = fmtIsoDate(picked));
                              }
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                              decoration: BoxDecoration(
                                color: kSurface,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                composerDate == localTodayIso() ? '今天' : composerDate.substring(5),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: kInk,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: sheetBusy ? null : () => Navigator.pop(ctx),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            child: const Text('取消', style: TextStyle(fontSize: 14, color: kMuted)),
                          ),
                        ],
                      ),
                    ),

                    if (isAiMode)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: aiTextCtrl,
                              maxLines: 3,
                              style: const TextStyle(fontSize: 16, height: 1.5, color: kInk),
                              decoration: InputDecoration(
                                hintText: '像聊天一样记一笔，例如：中午食堂吃了烤鸡腿、炒青菜和半碗米饭，约 580 kcal…',
                                hintStyle: const TextStyle(fontSize: 15, color: kMuted),
                                filled: true,
                                fillColor: kSurface,
                                contentPadding: const EdgeInsets.all(14),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                            if (pickedImages.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 70,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: pickedImages.length < 9
                                      ? pickedImages.length + 1
                                      : pickedImages.length,
                                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                                  itemBuilder: (_, idx) {
                                    if (idx >= pickedImages.length) {
                                      return InkWell(
                                        onTap: sheetBusy ? null : () => pickFrom(camera: false),
                                        borderRadius: BorderRadius.circular(12),
                                        child: Container(
                                          width: 64,
                                          height: 64,
                                          margin: const EdgeInsets.only(top: 4),
                                          decoration: BoxDecoration(
                                            color: kSurface,
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(color: kHairline),
                                          ),
                                          alignment: Alignment.center,
                                          child: const Icon(Icons.add_rounded, size: 22, color: kMuted),
                                        ),
                                      );
                                    }
                                    return SizedBox(
                                      width: 68,
                                      height: 68,
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          Positioned(
                                            left: 0,
                                            top: 4,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(color: kHairline),
                                              ),
                                              child: ClipRRect(
                                                borderRadius: BorderRadius.circular(11),
                                                child: Image.file(
                                                  pickedImages[idx],
                                                  width: 64,
                                                  height: 64,
                                                  fit: BoxFit.cover,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            left: 4,
                                            top: 8,
                                            child: Container(
                                              width: 18,
                                              height: 18,
                                              alignment: Alignment.center,
                                              decoration: const BoxDecoration(
                                                color: kInk,
                                                shape: BoxShape.circle,
                                              ),
                                              child: Text(
                                                '${idx + 1}',
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                  fontFeatures: kTabularFigures,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            right: 0,
                                            top: 0,
                                            child: InkWell(
                                              onTap: () =>
                                                  setSheetState(() => pickedImages.removeAt(idx)),
                                              child: Container(
                                                width: 20,
                                                height: 20,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: kSurface,
                                                  shape: BoxShape.circle,
                                                  border: Border.all(color: kHairline),
                                                ),
                                                child: const Icon(Icons.close_rounded,
                                                    size: 12, color: kSub),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '已选 ${pickedImages.length} 张 · 提交将按序编号【图0】~【图${pickedImages.length - 1}】防串图（最多 9 张）',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: kMuted,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ],
                            if (sheetError != null) ...[
                              const SizedBox(height: 8),
                              Text(sheetError!, style: const TextStyle(fontSize: 12, color: kDanger)),
                            ],
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  onPressed: sheetBusy ? null : () => pickFrom(camera: true),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: kSub,
                                    side: const BorderSide(color: kHairline),
                                    minimumSize: const Size(0, 40),
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  icon: const Icon(Icons.photo_camera_outlined, size: 16),
                                  label: const Text('拍照', style: TextStyle(fontSize: 14)),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: sheetBusy ? null : () => pickFrom(camera: false),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: kSub,
                                    side: const BorderSide(color: kHairline),
                                    minimumSize: const Size(0, 40),
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  icon: const Icon(Icons.photo_library_outlined, size: 16),
                                  label: const Text('选图', style: TextStyle(fontSize: 14)),
                                ),
                                const Spacer(),
                                FilledButton(
                                  onPressed: sheetBusy ? null : submit,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: kInk,
                                    minimumSize: const Size(112, 40),
                                    padding: const EdgeInsets.symmetric(horizontal: 18),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: sheetBusy
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Text(
                                          '拆解并记录',
                                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                                        ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                for (final k in const [
                                  (EntryKinds.meal, '饮食'),
                                  (EntryKinds.workout, '运动'),
                                  (EntryKinds.weight, '体重'),
                                  (EntryKinds.note, '随记'),
                                ])
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 3),
                                      child: InkWell(
                                        onTap: () => setSheetState(() => manualKind = k.$1),
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          height: 38,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: manualKind == k.$1 ? kInk : kCanvas,
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(
                                              color: manualKind == k.$1 ? kInk : kHairline,
                                            ),
                                          ),
                                          child: Text(
                                            k.$2,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: manualKind == k.$1 ? Colors.white : kSub,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: _sheetField(
                                    label: '标题',
                                    ctrl: manualTitleCtrl,
                                    hint: manualKind == EntryKinds.meal
                                        ? '例如 午餐 · 食堂简餐'
                                        : manualKind == EntryKinds.workout
                                            ? '例如 晚高峰骑行'
                                            : manualKind == EntryKinds.weight
                                                ? '空腹晨重'
                                                : '今日随记',
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _wheelFormField(
                                    label: switch (manualKind) {
                                      EntryKinds.meal => '热量 (kcal)',
                                      EntryKinds.workout => '活动消耗 (kcal)',
                                      EntryKinds.weight => '体重 (斤)',
                                      _ => '睡眠小时 (可选)',
                                    },
                                    valueText: switch (manualKind) {
                                      EntryKinds.meal => '$manualMealKcal kcal',
                                      EntryKinds.workout => '$manualWorkoutKcal kcal',
                                      EntryKinds.weight => '${manualWeightJin.toStringAsFixed(1)} 斤',
                                      _ => manualSleepHours != null
                                          ? '${manualSleepHours!.toStringAsFixed(1)} h'
                                          : '选择时长',
                                    },
                                    isPlaceholder:
                                        manualKind == EntryKinds.note && manualSleepHours == null,
                                    onTap: () async {
                                      if (manualKind == EntryKinds.meal) {
                                        final picked = await showIosIntWheelPicker(
                                          ctx,
                                          title: '选择饮食热量',
                                          initialValue: manualMealKcal,
                                          min: 10,
                                          max: 3000,
                                          step: 10,
                                          unit: 'kcal',
                                        );
                                        if (picked != null) {
                                          setSheetState(() => manualMealKcal = picked);
                                        }
                                      } else if (manualKind == EntryKinds.workout) {
                                        final picked = await showIosIntWheelPicker(
                                          ctx,
                                          title: '选择运动消耗',
                                          initialValue: manualWorkoutKcal,
                                          min: 10,
                                          max: 3000,
                                          step: 10,
                                          unit: 'kcal',
                                        );
                                        if (picked != null) {
                                          setSheetState(() => manualWorkoutKcal = picked);
                                        }
                                      } else if (manualKind == EntryKinds.weight) {
                                        final picked = await showIosDecimalWheelPicker(
                                          ctx,
                                          title: '选择体重',
                                          initialValue: manualWeightJin,
                                          minWhole: 60,
                                          maxWhole: 300,
                                          unit: '斤',
                                        );
                                        if (picked != null) {
                                          setSheetState(() => manualWeightJin = picked);
                                        }
                                      } else {
                                        final picked = await showIosDecimalWheelPicker(
                                          ctx,
                                          title: '选择睡眠时长',
                                          initialValue: manualSleepHours ?? 7.5,
                                          minWhole: 1,
                                          maxWhole: 16,
                                          unit: 'h',
                                          decimals: const [0, 5],
                                        );
                                        if (picked != null) {
                                          setSheetState(() => manualSleepHours = picked);
                                        }
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (manualKind == EntryKinds.meal || manualKind == EntryKinds.workout) ...[
                              _wheelFormField(
                                label: manualKind == EntryKinds.meal ? '蛋白质 g（可选）' : '距离 km（可选）',
                                valueText: manualKind == EntryKinds.meal
                                    ? (manualProteinG != null
                                        ? '${manualProteinG!.toStringAsFixed(1)} g'
                                        : '选择蛋白质克数')
                                    : (manualDistanceKm != null
                                        ? '${manualDistanceKm!.toStringAsFixed(1)} km'
                                        : '选择运动距离'),
                                isPlaceholder: manualKind == EntryKinds.meal
                                    ? manualProteinG == null
                                    : manualDistanceKm == null,
                                onTap: () async {
                                  if (manualKind == EntryKinds.meal) {
                                    final picked = await showIosDecimalWheelPicker(
                                      ctx,
                                      title: '选择蛋白质',
                                      initialValue: manualProteinG ?? 25.0,
                                      minWhole: 0,
                                      maxWhole: 250,
                                      unit: 'g',
                                    );
                                    if (picked != null) {
                                      setSheetState(() => manualProteinG = picked);
                                    }
                                  } else {
                                    final picked = await showIosDecimalWheelPicker(
                                      ctx,
                                      title: '选择运动距离',
                                      initialValue: manualDistanceKm ?? 5.0,
                                      minWhole: 0,
                                      maxWhole: 150,
                                      unit: 'km',
                                    );
                                    if (picked != null) {
                                      setSheetState(() => manualDistanceKm = picked);
                                    }
                                  }
                                },
                              ),
                              const SizedBox(height: 12),
                            ],
                            _sheetField(
                              label: '简短备注（可选）',
                              ctrl: manualNoteCtrl,
                              hint: '鸡腿、炒青菜、米饭 120g',
                            ),
                            if (sheetError != null) ...[
                              const SizedBox(height: 8),
                              Text(sheetError!, style: const TextStyle(fontSize: 12, color: kDanger)),
                            ],
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              height: 44,
                              child: FilledButton(
                                onPressed: sheetBusy ? null : submit,
                                style: FilledButton.styleFrom(
                                  backgroundColor: kInk,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: const Text(
                                  '保存记录',
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                                ),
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

  // ==================== OVERLAY 2: DETAIL & EDIT DRAWER ====================
  Future<void> _openDetailSheet(EntryItem entry) async {
    final summaryCtrl = TextEditingController(text: entry.summary);
    final rawCtrl = TextEditingController(text: entry.rawText);
    final hintCtrl = TextEditingController();
    var editDate = entry.occurredDate;
    var editTime = entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '08:00';
    var highSodium = entry.isHighSodium;
    var currentHalved = entry.isHalved;
    var currentProtein = entry.proteinG;
    var currentCarbs = entry.carbsG;
    var currentFat = entry.fatG;
    var editKcal = entry.kind == EntryKinds.workout ? entry.activeKcal : entry.kcal;
    double? editDistanceKm = entry.distanceKm;
    var currentStatus = entry.status;
    var editWeightJin = entry.jin ?? _weightSnapshotForDate(editDate).$1 ?? 140.0;
    double? editSleepHours = entry.sleepHours;
    var recalcBusy = false;
    String? err;

    final unit = entry.kind == EntryKinds.weight
        ? '斤'
        : entry.kind == EntryKinds.note
            ? 'h'
            : 'kcal';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: kHairline,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Header row: editable date · time + title + close
                    Container(
                      padding: const EdgeInsets.only(bottom: 12),
                      decoration: const BoxDecoration(
                        border: Border(bottom: BorderSide(color: kHairline)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    InkWell(
                                      onTap: () async {
                                        final p = await showDatePicker(
                                          context: ctx,
                                          initialDate: (DateTime.tryParse(editDate) ?? DateTime.now())
                                                  .isAfter(DateTime.now())
                                              ? DateTime.now()
                                              : (DateTime.tryParse(editDate) ?? DateTime.now()),
                                          firstDate: DateTime(2024),
                                          lastDate: DateTime.now(),
                                        );
                                        if (p != null) setModalState(() => editDate = fmtIsoDate(p));
                                      },
                                      child: Text(
                                        editDate,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: kMuted,
                                          fontFeatures: kTabularFigures,
                                        ),
                                      ),
                                    ),
                                    const Text('·', style: TextStyle(fontSize: 11, color: kMuted)),
                                    InkWell(
                                      onTap: () async {
                                        final parts = editTime.split(':');
                                        final p = await showTimePicker(
                                          context: ctx,
                                          initialTime: TimeOfDay(
                                            hour: int.tryParse(parts[0]) ?? 8,
                                            minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
                                          ),
                                        );
                                        if (p != null) {
                                          setModalState(() {
                                            editTime =
                                                '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}';
                                          });
                                        }
                                      },
                                      child: Text(
                                        editTime,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: kSub,
                                          fontWeight: FontWeight.w500,
                                          fontFeatures: kTabularFigures,
                                          decoration: TextDecoration.underline,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  entry.summary,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    color: kInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => _confirmDeleteEntry(
                              entry,
                              onDeleted: () {
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                            ),
                            tooltip: '移入回收站',
                            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                            padding: EdgeInsets.zero,
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: kMuted,
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            child: const Text('关闭', style: TextStyle(fontSize: 14, color: kMuted)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    if (currentStatus == EntryStatuses.draft) ...[
                      SizedBox(
                        width: double.infinity,
                        height: 42,
                        child: FilledButton.icon(
                          onPressed: () async {
                            await widget.db.updateEntry(entry.id, status: EntryStatuses.confirmed);
                            await widget.onRefresh();
                            setModalState(() => currentStatus = EntryStatuses.confirmed);
                            widget.onToast('已确认记录');
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: kEmeraldAccent,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.check_rounded, size: 17),
                          label: const Text('确认记录并计入账本', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Numeric quick edit card (iOS wheel picker)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: kSurface,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Text(
                            '记录数值 ($unit)',
                            style: const TextStyle(fontSize: 14, color: kSub),
                          ),
                          const Spacer(),
                          _detailWheelChip(
                            valueText: switch (entry.kind) {
                              EntryKinds.weight => '${editWeightJin.toStringAsFixed(1)} 斤',
                              EntryKinds.note => editSleepHours != null
                                  ? '${editSleepHours!.toStringAsFixed(1)} h'
                                  : '未记录',
                              _ => '$editKcal kcal',
                            },
                            isPlaceholder:
                                entry.kind == EntryKinds.note && editSleepHours == null,
                            onTap: () async {
                              if (entry.kind == EntryKinds.weight) {
                                final picked = await showIosDecimalWheelPicker(
                                  ctx,
                                  title: '选择体重',
                                  initialValue: editWeightJin,
                                  minWhole: 60,
                                  maxWhole: 300,
                                  unit: '斤',
                                );
                                if (picked != null) {
                                  setModalState(() => editWeightJin = picked);
                                }
                              } else if (entry.kind == EntryKinds.note) {
                                final picked = await showIosDecimalWheelPicker(
                                  ctx,
                                  title: '选择睡眠时长',
                                  initialValue: editSleepHours ?? 7.5,
                                  minWhole: 1,
                                  maxWhole: 16,
                                  unit: 'h',
                                  decimals: const [0, 5],
                                );
                                if (picked != null) {
                                  setModalState(() => editSleepHours = picked);
                                }
                              } else {
                                final picked = await showIosIntWheelPicker(
                                  ctx,
                                  title: entry.kind == EntryKinds.meal
                                      ? '选择饮食热量'
                                      : '选择运动消耗',
                                  initialValue: editKcal,
                                  min: 0,
                                  max: 3000,
                                  step: 10,
                                  unit: 'kcal',
                                );
                                if (picked != null) {
                                  setModalState(() => editKcal = picked);
                                }
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (entry.kind == EntryKinds.meal) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '蛋白质 ${currentProtein.toStringAsFixed(1)}g · '
                              '碳水 ${currentCarbs.toStringAsFixed(1)}g · '
                              '脂肪 ${currentFat.toStringAsFixed(1)}g',
                              style: const TextStyle(
                                fontSize: 12,
                                color: kSub,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () async {
                              final updated = await widget.db.toggleHalveMeal(entry.id);
                              await widget.onRefresh();
                              if (updated != null) {
                                setModalState(() {
                                  currentHalved = updated.isHalved;
                                  editKcal = updated.kcal;
                                  currentProtein = updated.proteinG;
                                  currentCarbs = updated.carbsG;
                                  currentFat = updated.fatG;
                                });
                              }
                            },
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: currentHalved
                                    ? kEmeraldAccent.withValues(alpha: 0.08)
                                    : kCanvas,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: currentHalved ? kEmeraldAccent : kInk,
                                ),
                              ),
                              child: Text(
                                currentHalved ? '已按 ÷2 折算' : '÷2 双人份折半',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: currentHalved ? kEmeraldAccent : kInk,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],

                    _sheetField(label: '标题摘要', ctrl: summaryCtrl),
                    if (entry.kind == EntryKinds.meal) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _wheelFormField(
                              label: '蛋白质 (g)',
                              valueText: '${currentProtein.toStringAsFixed(1)} g',
                              onTap: () async {
                                final picked = await showIosDecimalWheelPicker(
                                  ctx,
                                  title: '选择蛋白质',
                                  initialValue: currentProtein,
                                  minWhole: 0,
                                  maxWhole: 250,
                                  unit: 'g',
                                );
                                if (picked != null) {
                                  setModalState(() => currentProtein = picked);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _wheelFormField(
                              label: '碳水 (g)',
                              valueText: '${currentCarbs.toStringAsFixed(1)} g',
                              onTap: () async {
                                final picked = await showIosDecimalWheelPicker(
                                  ctx,
                                  title: '选择碳水化合物',
                                  initialValue: currentCarbs,
                                  minWhole: 0,
                                  maxWhole: 400,
                                  unit: 'g',
                                );
                                if (picked != null) {
                                  setModalState(() => currentCarbs = picked);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _wheelFormField(
                              label: '脂肪 (g)',
                              valueText: '${currentFat.toStringAsFixed(1)} g',
                              onTap: () async {
                                final picked = await showIosDecimalWheelPicker(
                                  ctx,
                                  title: '选择脂肪',
                                  initialValue: currentFat,
                                  minWhole: 0,
                                  maxWhole: 200,
                                  unit: 'g',
                                );
                                if (picked != null) {
                                  setModalState(() => currentFat = picked);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ] else if (entry.kind == EntryKinds.workout) ...[
                      const SizedBox(height: 10),
                      _wheelFormField(
                        label: '距离 (km)',
                        valueText: editDistanceKm != null
                            ? '${editDistanceKm!.toStringAsFixed(1)} km'
                            : '未记录',
                        isPlaceholder: editDistanceKm == null,
                        onTap: () async {
                          final picked = await showIosDecimalWheelPicker(
                            ctx,
                            title: '选择运动距离',
                            initialValue: editDistanceKm ?? 5.0,
                            minWhole: 0,
                            maxWhole: 150,
                            unit: 'km',
                          );
                          if (picked != null) {
                            setModalState(() => editDistanceKm = picked);
                          }
                        },
                      ),
                    ],
                    if (entry.kind == EntryKinds.meal) ...[
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: highSodium,
                        onChanged: (v) => setModalState(() => highSodium = v ?? false),
                        title: const Text('偏咸 / 高钠餐食', style: TextStyle(fontSize: 12.5)),
                      ),
                    ],

                    if (entry.mediaUrls.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final u in entry.mediaUrls)
                            LocalMediaThumb(
                              media: widget.media,
                              relativeUrl: u,
                              size: 68,
                              borderRadius: 10,
                            ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 10),
                    _sheetField(label: '原始录入留档', ctrl: rawCtrl, maxLines: 2),

                    // AI Recalculate row
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: hintCtrl,
                            style: const TextStyle(fontSize: 12.5, color: kInk),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'AI 重算补充（如：米饭只吃一半）',
                              hintStyle: const TextStyle(fontSize: 12, color: kMuted),
                              filled: true,
                              fillColor: kSurface,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: recalcBusy
                              ? null
                              : () async {
                                  setModalState(() {
                                    recalcBusy = true;
                                    err = null;
                                  });
                                  try {
                                    final aiConfig = await widget.db.getAiConfig();
                                    final snap =
                                        await widget.db.buildDynamicContextSnapshot(localTodayIso());
                                    final imgs = await widget.media.loadAsDataUrls(entry.mediaUrls);
                                    final rec = await AiClient.recalculateEntry(
                                      config: aiConfig,
                                      snapshot: snap,
                                      existing: entry,
                                      rawTextOverride: rawCtrl.text,
                                      hint: hintCtrl.text,
                                      imageDataUrls: imgs,
                                    );
                                    await widget.db.updateEntry(
                                      entry.id,
                                      summary: rec.summary,
                                      payload: rec.payload,
                                      aiComment: rec.aiComment,
                                      rawText: rawCtrl.text,
                                    );
                                    await widget.onRefresh();
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    widget.onToast('已用 AI 重新估算热量与明细');
                                  } catch (e) {
                                    setModalState(() => err = '$e');
                                  } finally {
                                    setModalState(() => recalcBusy = false);
                                  }
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kInk,
                            side: const BorderSide(color: kHairline),
                            minimumSize: const Size(76, 40),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: recalcBusy
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: kInk),
                                )
                              : const Text('AI 重算', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    if (err != null) ...[
                      const SizedBox(height: 6),
                      Text(err!, style: const TextStyle(fontSize: 11.5, color: kDanger)),
                    ],

                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: FilledButton(
                        onPressed: () async {
                          final nextPayload = Map<String, dynamic>.from(entry.payload);
                          if (entry.kind == EntryKinds.meal) {
                            nextPayload['kcal'] = editKcal;
                            nextPayload['protein_g'] = currentProtein;
                            nextPayload['carbs_g'] = currentCarbs;
                            nextPayload['fat_g'] = currentFat;
                            nextPayload['is_high_sodium'] = highSodium;
                          } else if (entry.kind == EntryKinds.workout) {
                            nextPayload['active_kcal'] = editKcal;
                            if (editDistanceKm != null) {
                              nextPayload['distance_km'] = editDistanceKm;
                            }
                          } else if (entry.kind == EntryKinds.weight) {
                            nextPayload['jin'] = double.parse(editWeightJin.toStringAsFixed(2));
                            nextPayload['kg'] = double.parse((editWeightJin / 2).toStringAsFixed(2));
                          } else if (editSleepHours != null && editSleepHours! > 0) {
                            nextPayload['sleep_hours'] = editSleepHours;
                          }

                          await widget.db.updateEntry(
                            entry.id,
                            occurredDate: editDate,
                            occurredAt: '${editDate}T$editTime:00',
                            summary: summaryCtrl.text.trim(),
                            rawText: rawCtrl.text,
                            payload: nextPayload,
                          );
                          await widget.onRefresh();
                          if (ctx.mounted) Navigator.pop(ctx);
                          widget.onToast('已更新修改');
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: kInk,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('保存更新',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Divider(height: 1, color: kHairline),
                    const SizedBox(height: 10),
                    const Center(
                      child: Text(
                        '提示：长按时间线节点可删除，删除后可在设置回收站恢复',
                        style: TextStyle(fontSize: 11.5, color: kMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteEntry(EntryItem entry, {VoidCallback? onDeleted}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          '删除这条记录？',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        content: Text(
          '将「${entry.summary}」(${entry.occurredDate}) 移入回收站，可在设置 → 回收站中随时恢复。',
          style: const TextStyle(fontSize: 13.5, color: kSub),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: kDanger),
            child: const Text('移入回收站'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.db.deleteEntry(entry.id);
    await widget.onRefresh();
    onDeleted?.call();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '已将「${entry.summary}」移入回收站',
              style: const TextStyle(fontSize: 13, color: Colors.white),
            ),
            backgroundColor: kInk,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            duration: const Duration(seconds: 3),
            action: SnackBarAction(
              label: '撤销',
              textColor: const Color(0xFF38BDF8),
              onPressed: () async {
                await widget.db.restoreEntry(entry.id);
                await widget.onRefresh();
              },
            ),
          ),
        );
    } else {
      widget.onToast('已移入回收站');
    }
  }

  Widget _sheetSegment(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? kCanvas : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: active
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 3)]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? kInk : kSub,
          ),
        ),
      ),
    );
  }

  Widget _wheelFormField({
    required String label,
    required String valueText,
    required VoidCallback onTap,
    bool isPlaceholder = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
        const SizedBox(height: 5),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    valueText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isPlaceholder ? kMuted : kInk,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                const Icon(Icons.unfold_more_rounded, size: 15, color: kMuted),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _detailWheelChip({
    required String valueText,
    required VoidCallback onTap,
    bool isPlaceholder = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: kCanvas,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kHairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              valueText,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: isPlaceholder ? kMuted : kInk,
                fontFeatures: kTabularFigures,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.unfold_more_rounded, size: 16, color: kMuted),
          ],
        ),
      ),
    );
  }

  Widget _sheetField({
    required String label,
    required TextEditingController ctrl,
    String? hint,
    bool number = false,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
          maxLines: maxLines,
          style: TextStyle(
            fontSize: 16,
            fontWeight: number ? FontWeight.w600 : FontWeight.w400,
            color: kInk,
            fontFeatures: number ? kTabularFigures : null,
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 14.5, color: kMuted),
            filled: true,
            fillColor: kSurface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    );
  }
}

class _StickyFilterHeaderDelegate extends SliverPersistentHeaderDelegate {
  final TabController controller;
  final List<String> labels;
  final int count;
  final ValueChanged<int> onTapTab;

  _StickyFilterHeaderDelegate({
    required this.controller,
    required this.labels,
    required this.count,
    required this.onTapTab,
  });

  @override
  double get minExtent => 46;

  @override
  double get maxExtent => 46;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      height: 46,
      padding: const EdgeInsets.only(left: 10, right: 20),
      decoration: const BoxDecoration(
        color: kCanvas,
        border: Border(bottom: BorderSide(color: kHairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: TabBar(
              controller: controller,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: kInk,
              indicatorWeight: 2,
              indicatorSize: TabBarIndicatorSize.label,
              dividerColor: Colors.transparent,
              overlayColor: WidgetStateProperty.all(Colors.transparent),
              labelColor: kInk,
              unselectedLabelColor: kMuted,
              labelPadding: const EdgeInsets.symmetric(horizontal: 10),
              labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              unselectedLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
              onTap: onTapTab,
              tabs: [
                for (final label in labels) Tab(height: 44, text: label),
              ],
            ),
          ),
          Text(
            '$count 条',
            style: const TextStyle(
              fontSize: 12,
              color: kMuted,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _StickyFilterHeaderDelegate oldDelegate) =>
      oldDelegate.count != count || oldDelegate.controller != controller;
}
