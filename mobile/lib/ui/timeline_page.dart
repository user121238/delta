import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/app_db.dart';
import '../data/daily_poems.dart';
import '../data/media_store.dart';
import '../data/solar_terms.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'entry_detail_page.dart';
import 'timeline/hero_band.dart';
import 'timeline/month_calendar_overlay.dart';
import 'timeline/record_composer_sheet.dart';
import 'timeline/timeline_entry_row.dart';
import 'timeline/timeline_models.dart';
import 'timeline/weather_sheet.dart';
import 'widgets/shared_widgets.dart';

class TimelinePage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final List<EntryItem> entries;
  final UserProfile profile;
  final Map<String, List<String>> bodyTags;
  final List<String> bodyTagOptions;
  final Future<void> Function(String date, String tag)? onToggleBodyTag;
  final Map<String, DailyWeather> dailyWeather;
  final bool weatherEnabled;
  final bool dailyPoemEnabled;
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
  final int pendingAiCount;
  final VoidCallback? onOpenSearch;
  final Future<void> Function() onRefresh;
  final void Function(String message) onToast;

  const TimelinePage({
    super.key,
    required this.db,
    required this.media,
    required this.entries,
    required this.profile,
    this.bodyTags = const {},
    this.bodyTagOptions = kBodyStateTags,
    this.onToggleBodyTag,
    this.dailyWeather = const {},
    this.weatherEnabled = false,
    this.dailyPoemEnabled = true,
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
    this.pendingAiCount = 0,
    this.onOpenSearch,
    required this.onRefresh,
    required this.onToast,
  });

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> with SingleTickerProviderStateMixin {
  static const List<String> _kindOrder = ['all', 'meal', 'workout', 'weight', 'note'];
  static const List<String> _kindLabels = ['全部', '饮食', '运动', '体重', '随记'];

  final Map<String, GlobalKey> _cardKeys = {};
  late final PageController _dayPageCtrl;
  late PageController _monthPageCtrl;
  late final TabController _filterTabCtrl;

  Map<String, DayRollup> _rollups = const {};
  List<String> _weightDatesAsc = const [];
  List<String> _navigableDates = const [];
  final Set<String> _pinnedEmptyDates = {};
  Map<String, List<String>> _localBodyTags = {};

  bool _syncingDayPage = false;
  bool _syncingMonthPage = false;
  int _daySyncToken = 0;
  int _monthSyncToken = 0;

  bool _busy = false;
  String? _progressText;
  bool _poemBannerExpanded = true;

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

  int _monthIndex(int year, int month) {
    final idx = (year - 2020) * 12 + (month - 1);
    return idx < 0 ? 0 : idx;
  }

  DateTime _monthFromIndex(int index) {
    final y = 2020 + (index ~/ 12);
    final m = (index % 12) + 1;
    return DateTime(y, m);
  }

  void _pruneStaleCardKeys() {
    final validIds = widget.entries.map((e) => e.id).toSet();
    _cardKeys.removeWhere((k, _) {
      final sep = k.indexOf(':');
      if (sep < 0) return true;
      final id = int.tryParse(k.substring(sep + 1));
      return id == null || !validIds.contains(id);
    });
  }

  void _rebuildRollupCache() {
    _rollups = computeDailyRollups(widget.entries);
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
    for (final d in _pinnedEmptyDates) {
      if (d.compareTo(today) <= 0) nav.add(d);
    }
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
    final today = localTodayIso();
    if (widget.selectedDate != 'all' && widget.selectedDate.compareTo(today) <= 0) {
      _pinnedEmptyDates.add(widget.selectedDate);
    }
    _rebuildRollupCache();
    final activeDate =
        widget.selectedDate == 'all' ? localTodayIso() : widget.selectedDate;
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
    final today = localTodayIso();
    if (widget.selectedDate != oldWidget.selectedDate &&
        widget.selectedDate != 'all' &&
        widget.selectedDate.compareTo(today) <= 0) {
      _pinnedEmptyDates.add(widget.selectedDate);
    }
    final entriesChanged = !identical(widget.entries, oldWidget.entries);
    if (entriesChanged) {
      _pruneStaleCardKeys();
      if (widget.selectedDate != 'all' && widget.selectedDate != today) {
        final hadEntries = oldWidget.entries.any((e) => e.occurredDate == widget.selectedDate);
        final hasEntries = widget.entries.any((e) => e.occurredDate == widget.selectedDate);
        if (hadEntries && !hasEntries) {
          _pinnedEmptyDates.remove(widget.selectedDate);
        }
      }
    }
    if (entriesChanged || widget.selectedDate != oldWidget.selectedDate) {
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
      final targetDay = _dayPageIndexForDate(widget.selectedDate);
      if (_dayPageCtrl.hasClients && (_dayPageCtrl.page?.round() ?? targetDay) != targetDay) {
        final token = ++_daySyncToken;
        _syncingDayPage = true;
        _dayPageCtrl
            .animateToPage(
              targetDay,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() {
          if (token == _daySyncToken) _syncingDayPage = false;
        });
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
        final token = ++_monthSyncToken;
        _syncingMonthPage = true;
        _monthPageCtrl
            .animateToPage(
              targetMonth,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() {
          if (token == _monthSyncToken) _syncingMonthPage = false;
        });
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

  Future<void> _retryPendingAi(List<EntryItem> pendingList) async {
    if (_busy || pendingList.isEmpty) return;
    final aiConfig = await widget.db.getAiConfig();
    if (aiConfig.resolveRoute(false).apiKey.isEmpty) {
      widget.onToast('请先在设置中填写 AI API Key');
      return;
    }
    if (!mounted) return;

    setState(() {
      _busy = true;
      _progressText = '正在补解析 ${pendingList.length} 条离线暂存记录…';
    });

    var okCount = 0;
    try {
      final snapshot = await widget.db.buildDynamicContextSnapshot(
        localTodayIso(),
        queryHint: pendingList.map((e) => e.rawText).join(' '),
      );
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
          await AiClient.applyPendingAiRetry(
            db: widget.db,
            pendingItem: item,
            items: parsed.entries,
          );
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

  Future<void> _handleToggleBodyTag(String dateKey, String tag) async {
    HapticFeedback.selectionClick();
    final prev = _localBodyTags[dateKey] != null
        ? List<String>.from(_localBodyTags[dateKey]!)
        : null;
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
    try {
      if (widget.onToggleBodyTag != null) {
        await widget.onToggleBodyTag!(dateKey, tag);
      } else {
        await widget.db.toggleBodyTag(dateKey, tag);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (prev == null || prev.isEmpty) {
          _localBodyTags.remove(dateKey);
        } else {
          _localBodyTags[dateKey] = prev;
        }
      });
      widget.onToast('标签保存失败: $e');
    }
  }

  Future<void> _handleTapWeather(String dateKey) async {
    final existing = widget.dailyWeather[dateKey];
    if (existing == null) return;
    final res = await showWeatherEditSheet(
      context: context,
      dateKey: dateKey,
      existing: existing,
    );
    if (res == null || !mounted) return;
    try {
      if (res.cleared) {
        await widget.db.deleteDailyWeather(dateKey);
        await widget.onRefresh();
        widget.onToast('已清除当日天气');
      } else if (res.weather != null) {
        await widget.db.upsertDailyWeather(res.weather!);
        await widget.onRefresh();
        widget.onToast('已更新天气：${res.weather!.displayText}');
      }
    } catch (e) {
      if (mounted) widget.onToast('天气保存失败: $e');
    }
  }

  Future<void> _copyPoem(DailyPoem poem) async {
    await Clipboard.setData(ClipboardData(text: poem.copyText));
    if (mounted) widget.onToast('已复制诗句');
  }

  Future<void> _openRecordSheet() async {
    final composerDate =
        widget.selectedDate == 'all' ? localTodayIso() : widget.selectedDate;
    await showRecordComposerSheet(
      context: context,
      db: widget.db,
      media: widget.media,
      initialDate: composerDate,
      initialWeightJin: _weightSnapshotForDate(composerDate).$1 ?? 140.0,
      onRefresh: widget.onRefresh,
      onToast: widget.onToast,
    );
  }

  Future<void> _openEntryDetailPage(
    EntryItem entry, {
    bool initialEditing = false,
  }) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EntryDetailPage(
          db: widget.db,
          media: widget.media,
          initialEntry: entry,
          fallbackWeightJin: _weightSnapshotForDate(entry.occurredDate).$1,
          onChanged: widget.onRefresh,
          initialEditing: initialEditing,
        ),
      ),
    );
  }

  Future<void> _softDeleteEntry(EntryItem entry) async {
    await widget.db.deleteEntry(entry.id);
    await widget.onRefresh();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '已将「${entry.summary}」移入回收站',
              style: TextStyle(fontSize: 13, color: kOnInk),
            ),
            backgroundColor: kInk,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            duration: const Duration(seconds: 3),
            action: SnackBarAction(
              label: '撤销',
              textColor: kSelectedSubAccent,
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

  void _stepSelectedDate(int deltaDays) {
    final today = localTodayIso();
    final baseStr = widget.selectedDate == 'all' ? today : widget.selectedDate;
    final base = DateTime.tryParse(baseStr) ?? DateTime.now();
    final target = DateTime(base.year, base.month, base.day + deltaDays);
    final targetKey = fmtIsoDate(target);
    if (targetKey.compareTo(today) > 0) return;
    widget.onSelectDate(targetKey);
  }

  @override
  Widget build(BuildContext context) {
    final today = localTodayIso();
    final todayParsed = DateTime.tryParse(today) ?? DateTime.now();
    final pendingAiEntries =
        widget.entries.where((e) => e.status == EntryStatuses.pendingAi).toList();

    final curKindEntries = _entriesForKind(widget.filterKind);
    final visibleDraftIds = curKindEntries
        .where((e) => e.status == EntryStatuses.draft)
        .map((e) => e.id)
        .toList();

    final activeDateKey = widget.selectedDate == 'all' ? today : widget.selectedDate;
    final activeRollup = _rollups[activeDateKey] ?? const DayRollup();
    final headerMonthText = '${widget.calendarMonth.year}年${widget.calendarMonth.month}月';
    final activeWeather = widget.dailyWeather[activeDateKey];
    final activeSolarTerm = getSolarTermForIsoDate(activeDateKey);
    final activePoem = widget.dailyPoemEnabled
        ? pickDailyPoem(activeDateKey, weatherCondition: activeWeather?.condition)
        : null;
    final dateHeading = widget.selectedDate == 'all'
        ? '全部历史日期'
        : formatDayHeading(activeDateKey);

    return Stack(
      children: [
        Column(
          children: [
            Container(
          color: kCanvas,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Title row: Brand + Month pill + circular action buttons
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Delta · 轻迹',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                              color: kInk,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        InkWell(
                          onTap: () => widget.onToggleMonthCalendar(null),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                              color: kSurface,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  headerMonthText,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: kInk,
                                    fontFeatures: kTabularFigures,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                AnimatedRotation(
                                  turns: widget.monthCalendarOpen ? 0.5 : 0.0,
                                  duration: const Duration(milliseconds: 200),
                                  child: Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: kSub,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.dailyPoemEnabled) ...[
                    InkWell(
                      onTap: () => setState(() => _poemBannerExpanded = !_poemBannerExpanded),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: kSurface,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _poemBannerExpanded
                              ? Icons.menu_book_rounded
                              : Icons.menu_book_outlined,
                          size: 18,
                          color: kInk,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (widget.onOpenSearch != null)
                    InkWell(
                      onTap: widget.onOpenSearch,
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: kSurface,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.search_rounded, size: 20, color: kInk),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              // Subtitle row: Date · weather (clickable) · solar term + right quick "今天"/pending pill
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          if (widget.selectedDate != 'all')
                            InkWell(
                              onTap: () => _stepSelectedDate(-1),
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.only(right: 4, top: 2, bottom: 2),
                                child: Icon(Icons.chevron_left_rounded, size: 17, color: kSub),
                              ),
                            ),
                          GestureDetector(
                            onTap: () => widget.onToggleMonthCalendar(null),
                            behavior: HitTestBehavior.opaque,
                            child: Text(
                              dateHeading,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: kSub,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ),
                          if (widget.selectedDate != 'all')
                            InkWell(
                              onTap: activeDateKey.compareTo(today) >= 0
                                  ? null
                                  : () => _stepSelectedDate(1),
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.only(left: 4, top: 2, bottom: 2),
                                child: Icon(
                                  Icons.chevron_right_rounded,
                                  size: 17,
                                  color: activeDateKey.compareTo(today) >= 0
                                      ? kHairline
                                      : kSub,
                                ),
                              ),
                            ),
                          if (activeWeather != null) ...[
                            Text(' · ', style: TextStyle(fontSize: 12.5, color: kMuted)),
                            GestureDetector(
                              onTap: () => _handleTapWeather(activeDateKey),
                              behavior: HitTestBehavior.opaque,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    weatherIconFor(activeWeather.condition, activeWeather.label),
                                    size: 13,
                                    color: kSub,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    activeWeather.displayText,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: kSub,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (activeSolarTerm != null) ...[
                            Text(' · ', style: TextStyle(fontSize: 12.5, color: kMuted)),
                            Text(
                              activeSolarTerm.name,
                              style: TextStyle(fontSize: 12.5, color: kAmberAccent),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (widget.selectedDate != today) ...[
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: () => widget.onSelectDate(today),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: kSurface,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '回到今天',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: kInk,
                          ),
                        ),
                      ),
                    ),
                  ] else if (widget.pendingAiCount > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: kAmberSoftBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: kAmberAccent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${widget.pendingAiCount} 待解析',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: kAmberAccent,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              // Daily poem lightweight single-line pill banner
              if (activePoem != null && _poemBannerExpanded) ...[
                const SizedBox(height: 10),
                InkWell(
                  onTap: () => _copyPoem(activePoem),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: kBackdrop,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '「${activePoem.text}」',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: kProseFontFamily,
                              fontFamilyFallback: kProseFontFallback,
                              fontSize: 12.5,
                              color: kSub,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          activePoem.author,
                          style: TextStyle(
                            fontFamily: kProseFontFamily,
                            fontFamilyFallback: kProseFontFallback,
                            fontSize: 12,
                            color: kMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: NestedScrollView(
          headerSliverBuilder: (hdrCtx, innerBoxIsScrolled) => [
            SliverToBoxAdapter(
              child: Column(
                children: [
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 256,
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
                        final r = _rollups[dateKey] ?? const DayRollup();
                        final wSnap = _weightSnapshotForDate(dateKey);
                        return Column(
                          children: [
                            RouteMicroStrip(
                              rollup: r,
                              isAllMode: widget.selectedDate == 'all' && dateKey == activeDateKey,
                            ),
                            Expanded(
                              child: HeroBand(
                                activeDateKey: dateKey,
                                today: today,
                                rollup: r,
                                profile: widget.profile,
                                displayWeight: wSnap.$1,
                                displayDelta: wSnap.$2,
                                dayTags: _localBodyTags[dateKey] ?? const <String>[],
                                tagOptions: widget.bodyTagOptions,
                                onToggleTag: (tag) => _handleToggleBodyTag(dateKey, tag),
                                weather: widget.weatherEnabled || widget.dailyWeather[dateKey] != null
                                    ? widget.dailyWeather[dateKey]
                                    : null,
                                onTapWeather: widget.dailyWeather[dateKey] != null
                                    ? () => _handleTapWeather(dateKey)
                                    : null,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  if (_progressText != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                      decoration: BoxDecoration(
                        color: kSurface,
                        border: Border(bottom: BorderSide(color: kHairline)),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: kInk),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(_progressText!,
                                style: TextStyle(fontSize: 12, color: kSub)),
                          ),
                        ],
                      ),
                    )
                  else if (pendingAiEntries.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                      decoration: BoxDecoration(
                        color: kAmberSoftBg,
                        border: Border(bottom: BorderSide(color: kDraftBorder)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.cloud_off_rounded, size: 15, color: kAmberAccent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '有 ${pendingAiEntries.length} 条离线暂存记录待 AI 解析',
                              style: TextStyle(fontSize: 12, color: kDraftFg),
                            ),
                          ),
                          TextButton(
                            onPressed: _busy ? null : () => _retryPendingAi(pendingAiEntries),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            child: Text('联网重试',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kInk)),
                          ),
                        ],
                      ),
                    ),
                  if (visibleDraftIds.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                      decoration: BoxDecoration(
                        color: kSurface,
                        border: Border(bottom: BorderSide(color: kHairline)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(color: kAmberAccent, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '有 ${visibleDraftIds.length} 条 AI 识别草稿待确认',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: kInk),
                            ),
                          ),
                          InkWell(
                            onTap: _busy
                                ? null
                                : () async {
                                    setState(() => _busy = true);
                                    try {
                                      final cnt = await widget.db.confirmDrafts(ids: visibleDraftIds);
                                      await widget.onRefresh();
                                      if (cnt > 0) widget.onToast('已一键确认 $cnt 条记录');
                                    } finally {
                                      if (mounted) setState(() => _busy = false);
                                    }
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
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: kOnInk,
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
            SliverOverlapAbsorber(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(hdrCtx),
              sliver: SliverPersistentHeader(
                pinned: true,
                delegate: _StickyFilterHeaderDelegate(
                  controller: _filterTabCtrl,
                  labels: _kindLabels,
                  count: curKindEntries.length,
                  isDark: isDeltaDarkMode,
                  onTapTab: (idx) => widget.onFilterKindChanged(_kindOrder[idx]),
                ),
              ),
            ),
          ],
          body: TabBarView(
            controller: _filterTabCtrl,
            children: [
              for (final kind in _kindOrder) _buildCategoryTabScrollView(kind),
            ],
          ),
        ),
        ),
        ],
        ),
        if (widget.monthCalendarOpen)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onToggleMonthCalendar(false),
              child: Container(color: Colors.black.withValues(alpha: 0.24)),
            ),
          ),
        if (widget.monthCalendarOpen)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.80,
              ),
              child: Material(
                color: kCanvas,
                elevation: 16,
                shadowColor: const Color(0x38000000),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  child: MonthCalendarOverlay(
                    controller: _monthPageCtrl,
                    calendarMonth: widget.calendarMonth,
                    maxMonthIndex: _monthIndex(todayParsed.year, todayParsed.month),
                    currentMonthIndex:
                        _monthIndex(widget.calendarMonth.year, widget.calendarMonth.month),
                    monthFromIndex: _monthFromIndex,
                    rollups: _rollups,
                    dailyWeather: widget.dailyWeather,
                    selectedDate: widget.selectedDate,
                    activeDateKey: activeDateKey,
                    activeRollup: activeRollup,
                    today: today,
                    onChangeCalendarMonth: widget.onChangeCalendarMonth,
                    onMonthPageChanged: (pageIdx) {
                      if (_syncingMonthPage) return;
                      final nextM = _monthFromIndex(pageIdx);
                      if (nextM.year != widget.calendarMonth.year ||
                          nextM.month != widget.calendarMonth.month) {
                        widget.onChangeCalendarMonth(nextM);
                      }
                    },
                    onSelectDate: widget.onSelectDate,
                    onClose: () => widget.onToggleMonthCalendar(false),
                  ),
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
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              108 + MediaQuery.paddingOf(context).bottom,
            ),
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

  Widget _buildEmptyTimeline() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 42),
      child: Column(
        children: [
          Text(
            '当日暂无此类记录',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: kSub),
          ),
          const SizedBox(height: 6),
          Text(
            '点击底部「+ 记一笔」快速录入或让 AI 拆解',
            style: TextStyle(fontSize: 13, color: kMuted),
          ),
          if (widget.selectedDate != 'all' && widget.entries.isNotEmpty) ...[
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: () => widget.onSelectDate('all'),
              style: OutlinedButton.styleFrom(
                foregroundColor: kInk,
                side: BorderSide(color: kHairline),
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
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kInk),
                ),
                Text(
                  '${g.value.length} 条',
                  style: TextStyle(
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
          TimelineEntryRow(
            key: _cardKeys.putIfAbsent('$tabKind:${list[i].id}', () => GlobalKey()),
            entry: list[i],
            media: widget.media,
            isLast: i == list.length - 1,
            isHighlighted: widget.highlightedEntryId == list[i].id,
            onTap: () => _openEntryDetailPage(list[i]),
            onLongPress: () => showNodeQuickMenu(
              context: context,
              entry: list[i],
              onEdit: () => _openEntryDetailPage(list[i], initialEditing: true),
              onDuplicateToToday: () async {
                final dup = await widget.db.duplicateEntryToDate(
                  list[i].id,
                  targetDate: localTodayIso(),
                );
                if (dup != null) {
                  await widget.onRefresh();
                  widget.onToast('已复制「${dup.summary}」到今天');
                }
              },
              onToggleHalve: () async {
                final updated = await widget.db.toggleHalveMeal(list[i].id);
                if (updated == null) {
                  widget.onToast('记录已不存在');
                  return;
                }
                await widget.onRefresh();
                widget.onToast(updated.isHalved ? '已按 ÷2 折半' : '已恢复整份记录');
              },
              onDelete: () => _softDeleteEntry(list[i]),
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
  final bool isDark;
  final ValueChanged<int> onTapTab;

  _StickyFilterHeaderDelegate({
    required this.controller,
    required this.labels,
    required this.count,
    required this.isDark,
    required this.onTapTab,
  });

  @override
  double get minExtent => 50;

  @override
  double get maxExtent => 50;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      height: 50,
      padding: const EdgeInsets.fromLTRB(16, 8, 20, 8),
      decoration: BoxDecoration(
        color: kCanvas,
        border: Border(bottom: BorderSide(color: kHairline.withValues(alpha: 0.7))),
      ),
      child: Row(
        children: [
          Expanded(
            child: AnimatedBuilder(
              animation: controller,
              builder: (_, _) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < labels.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () {
                          controller.animateTo(i);
                          onTapTab(i);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: controller.index == i ? kInk : kBackdrop,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            labels[i],
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.1,
                              fontWeight: controller.index == i
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: controller.index == i ? kOnInk : kSub,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$count 条',
            style: TextStyle(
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
      oldDelegate.count != count ||
      oldDelegate.controller != controller ||
      oldDelegate.isDark != isDark;
}
