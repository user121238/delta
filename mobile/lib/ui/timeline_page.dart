import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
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
import 'widgets/delta_scene_backdrop.dart';
import 'widgets/network_consent.dart';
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
  final Set<String> closedDietDays;
  final Set<String> reopenedDietDays;
  final String filterKind;
  final ValueChanged<String> onFilterKindChanged;
  final String selectedDate;
  final ValueChanged<String> onSelectDate;
  final DateTime calendarMonth;
  final ValueChanged<DateTime> onChangeCalendarMonth;
  final int? highlightedEntryId;
  final int jumpSequence;
  final int openComposerSignal;
  final int pendingAiCount;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenAppearance;
  final VoidCallback? onOpenGoal;
  final Future<void> Function() onRefresh;
  final void Function(String message) onToast;
  final String Function()? todayProvider;
  final DateTime Function()? nowProvider;
  final bool isActiveTab;
  final http.Client Function()? httpClientFactory;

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
    this.closedDietDays = const {},
    this.reopenedDietDays = const {},
    required this.filterKind,
    required this.onFilterKindChanged,
    required this.selectedDate,
    required this.onSelectDate,
    required this.calendarMonth,
    required this.onChangeCalendarMonth,
    required this.highlightedEntryId,
    required this.jumpSequence,
    required this.openComposerSignal,
    this.pendingAiCount = 0,
    this.onOpenSearch,
    this.onOpenAppearance,
    this.onOpenGoal,
    required this.onRefresh,
    required this.onToast,
    this.todayProvider,
    this.nowProvider,
    this.isActiveTab = true,
    this.httpClientFactory,
  });

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const List<String> _kindOrder = ['all', 'meal', 'workout', 'weight', 'note'];
  static const List<String> _kindLabels = ['全部', '饮食', '运动', '体重', '随记'];

  final Map<String, GlobalKey> _cardKeys = {};
  late final PageController _dayPageCtrl;
  late final TabController _filterTabCtrl;

  Map<String, DayRollup> _rollups = const {};
  List<String> _weightDatesAsc = const [];
  List<String> _navigableDates = const [];
  final Set<String> _pinnedEmptyDates = {};
  Map<String, List<String>> _localBodyTags = {};

  bool _syncingDayPage = false;
  int _daySyncToken = 0;

  bool _busy = false;
  String? _progressText;
  int _retryToken = 0;
  http.Client? _retryClient;

  String get _todayIso => widget.todayProvider?.call() ?? localTodayIso();

  String? _cachedOnlinePoemDate;
  DailyPoem? _cachedOnlinePoem;
  bool _poemExpanded = false;
  bool _fetchingOnlinePoem = false;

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
    _rollups = computeDailyRollups(
      widget.entries,
      profile: widget.profile,
      closedDietDays: widget.closedDietDays,
      reopenedDietDays: widget.reopenedDietDays,
    );
    final today = _todayIso;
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
    if (widget.selectedDate.compareTo(today) <= 0) {
      _pinnedEmptyDates.add(widget.selectedDate);
    }
    _rebuildRollupCache();
    _dayPageCtrl = PageController(initialPage: _dayPageIndexForDate(widget.selectedDate));
    final initKindIdx = _kindOrder.indexOf(widget.filterKind).clamp(0, _kindOrder.length - 1);
    _filterTabCtrl = TabController(
      length: _kindOrder.length,
      vsync: this,
      initialIndex: initKindIdx,
    )..addListener(_onFilterTabTick);
    _scheduleScrollToHighlight();
    _ensureOnlineDailyPoem();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      // Re-evaluate injectable clock for scene light/pose without DB queries or polling.
      setState(() {});
    }
  }

  Future<void> _ensureOnlineDailyPoem() async {
    if (!widget.dailyPoemEnabled || _fetchingOnlinePoem) return;
    final today = localTodayIso();
    // Preserve dedicated solar-term poems on solar term days.
    if (getSolarTermForIsoDate(today) != null) return;
    if (_cachedOnlinePoemDate == today && _cachedOnlinePoem != null) return;

    _fetchingOnlinePoem = true;
    try {
      final cached = await widget.db.getCachedDailyPoem(today);
      if (cached != null) {
        if (mounted) {
          setState(() {
            _cachedOnlinePoemDate = today;
            _cachedOnlinePoem = cached;
          });
        }
        return;
      }
      final consent =
          await widget.db.getNetworkConsent(NetworkConsentScopes.onlinePoem);
      if (consent != true) return;
      final client = widget.httpClientFactory?.call();
      final fetched = await fetchOnlineDailyPoem(client: client);
      client?.close();
      if (fetched == null) return;
      await widget.db.saveCachedDailyPoem(today, fetched);
      if (mounted) {
        setState(() {
          _cachedOnlinePoemDate = today;
          _cachedOnlinePoem = fetched;
        });
      }
    } catch (_) {
      // Silently stay on the deterministic offline poem pool.
    } finally {
      _fetchingOnlinePoem = false;
    }
  }

  @override
  void didUpdateWidget(covariant TimelinePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.bodyTags, oldWidget.bodyTags)) {
      _localBodyTags = Map<String, List<String>>.from(widget.bodyTags);
    }
    final today = localTodayIso();
    if (widget.selectedDate != oldWidget.selectedDate &&
        widget.selectedDate.compareTo(today) <= 0) {
      _pinnedEmptyDates.add(widget.selectedDate);
    }
    final entriesChanged = !identical(widget.entries, oldWidget.entries);
    final profileChanged =
        widget.profile.dailyCalorieBudget != oldWidget.profile.dailyCalorieBudget ||
            widget.profile.budgetConfirmed != oldWidget.profile.budgetConfirmed ||
            widget.profile.exerciseBonusRatio != oldWidget.profile.exerciseBonusRatio;
    final dietStateChanged =
        !identical(widget.closedDietDays, oldWidget.closedDietDays) ||
            !identical(widget.reopenedDietDays, oldWidget.reopenedDietDays);
    if (entriesChanged) {
      _pruneStaleCardKeys();
      if (widget.selectedDate != today) {
        final hadEntries = oldWidget.entries.any((e) => e.occurredDate == widget.selectedDate);
        final hasEntries = widget.entries.any((e) => e.occurredDate == widget.selectedDate);
        if (hadEntries && !hasEntries) {
          _pinnedEmptyDates.remove(widget.selectedDate);
        }
      }
    }
    if (entriesChanged ||
        profileChanged ||
        dietStateChanged ||
        widget.selectedDate != oldWidget.selectedDate) {
      _rebuildRollupCache();
    }
    if (widget.highlightedEntryId != null &&
        (widget.highlightedEntryId != oldWidget.highlightedEntryId ||
            widget.jumpSequence != oldWidget.jumpSequence)) {
      _scheduleScrollToHighlight();
    }
    if (widget.dailyPoemEnabled && !oldWidget.dailyPoemEnabled) {
      _ensureOnlineDailyPoem();
    }
    if (widget.openComposerSignal != oldWidget.openComposerSignal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openRecordSheet();
      });
    }
    if (widget.selectedDate != oldWidget.selectedDate) {
      _poemExpanded = false;
      if (widget.selectedDate == localTodayIso()) _ensureOnlineDailyPoem();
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
    } else if (entriesChanged) {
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
    WidgetsBinding.instance.removeObserver(this);
    _retryToken++;
    _retryClient?.close();
    _retryClient = null;
    _dayPageCtrl.dispose();
    _filterTabCtrl
      ..removeListener(_onFilterTabTick)
      ..dispose();
    super.dispose();
  }

  void _cancelPendingRetry() {
    _retryToken++;
    _retryClient?.close();
    _retryClient = null;
    if (mounted) {
      setState(() {
        _busy = false;
        _progressText = null;
      });
    }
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
    final hasAnyImage = pendingList.any((e) => e.mediaUrls.isNotEmpty);
    final route = aiConfig.resolveRoute(hasAnyImage);
    if (route.apiKey.isEmpty) {
      widget.onToast('未配置 AI，请去设置填写');
      return;
    }
    final maxImageCount = pendingList.fold<int>(
      0,
      (maxLen, e) => e.mediaUrls.length > maxLen ? e.mediaUrls.length : maxLen,
    );
    if (!mounted) return;
    final ok = await ensureAiNetworkConsent(
      context,
      db: widget.db,
      config: aiConfig,
      imageCount: maxImageCount,
      textDataCategories: '待整理文字及近期记录摘要',
      imageDataCategories: '待整理文字、附加图片及近期记录摘要',
    );
    if (!ok || !mounted) return;

    final token = ++_retryToken;
    final client = widget.httpClientFactory?.call() ?? http.Client();
    _retryClient?.close();
    _retryClient = client;

    setState(() {
      _busy = true;
      _progressText = '正在识别 ${pendingList.length} 条待处理记录…';
    });

    var okCount = 0;
    try {
      for (final item in pendingList) {
        if (!mounted || token != _retryToken) return;
        final snapshot = await widget.db.buildDynamicContextSnapshot(
          item.occurredDate,
          queryHint: item.rawText,
        );
        final dataUrls = await widget.media.loadAsDataUrls(item.mediaUrls);
        final parsed = await AiClient.parseTimelineLog(
          config: aiConfig,
          snapshot: snapshot,
          defaultDate: item.occurredDate,
          rawText: item.rawText,
          imageDataUrls: dataUrls,
          client: client,
        );
        if (!mounted || token != _retryToken) return;
        if (parsed.entries.isNotEmpty) {
          final applied = await AiClient.applyPendingAiRetry(
            db: widget.db,
            pendingItem: item,
            items: parsed.entries,
            expectedUpdatedAt: item.updatedAt,
          );
          if (applied.isNotEmpty) okCount++;
        }
      }
      if (!mounted || token != _retryToken) return;
      await widget.onRefresh();
      if (mounted) widget.onToast('已识别完成 $okCount 条记录');
    } catch (_) {
      if (mounted && token == _retryToken) {
        widget.onToast('还有记录没整理出来，稍后再试');
      }
    } finally {
      if (identical(_retryClient, client)) _retryClient = null;
      client.close();
      if (mounted && token == _retryToken) {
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
    return kindFiltered.where((e) => e.occurredDate == widget.selectedDate).toList();
  }

  ({double? protein, double? carbs, double? fat, bool anyUnknown}) _macroTotalsForDate(
    String dateKey,
  ) {
    final meals = widget.entries
        .where((e) =>
            e.occurredDate == dateKey &&
            e.status == EntryStatuses.confirmed &&
            e.kind == EntryKinds.meal)
        .toList();
    if (meals.isEmpty) {
      return (protein: null, carbs: null, fat: null, anyUnknown: false);
    }
    var pSum = 0.0;
    var cSum = 0.0;
    var fSum = 0.0;
    var pKnown = false;
    var cKnown = false;
    var fKnown = false;
    var anyUnknown = false;
    for (final m in meals) {
      final p = m.knownProteinG;
      final c = m.knownCarbsG;
      final f = m.knownFatG;
      if (p == null) {
        anyUnknown = true;
      } else {
        pKnown = true;
        pSum += p;
      }
      if (c == null) {
        anyUnknown = true;
      } else {
        cKnown = true;
        cSum += c;
      }
      if (f == null) {
        anyUnknown = true;
      } else {
        fKnown = true;
        fSum += f;
      }
    }
    double round1(double v) => double.parse(v.toStringAsFixed(1));
    return (
      protein: pKnown ? round1(pSum) : null,
      carbs: cKnown ? round1(cSum) : null,
      fat: fKnown ? round1(fSum) : null,
      anyUnknown: anyUnknown,
    );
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

  Future<void> _openRecordSheet() async {
    final composerDate = widget.selectedDate;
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

  Future<void> _duplicateEntryToToday(EntryItem entry) async {
    if (entry.status != EntryStatuses.confirmed) {
      widget.onToast('请先确认或整理该记录后再复记');
      return;
    }
    final dup = await widget.db.duplicateEntryToDate(
      entry.id,
      targetDate: localTodayIso(),
    );
    if (dup != null) {
      await widget.onRefresh();
      widget.onToast('已复制「${dup.summary}」到今天');
    }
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
          onDuplicateToToday: _duplicateEntryToToday,
          onDelete: _softDeleteEntry,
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

  void _openMonthCalendarSheet() {
    showMonthCalendarSheet(
      context: context,
      initialMonth: widget.calendarMonth,
      rollups: _rollups,
      dailyWeather: widget.dailyWeather,
      initialSelectedDate: widget.selectedDate,
      today: localTodayIso(),
      profile: widget.profile,
      onChangeCalendarMonth: widget.onChangeCalendarMonth,
      onSelectDate: widget.onSelectDate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final today = _todayIso;
    final pendingAiEntries =
        widget.entries.where((e) => e.status == EntryStatuses.pendingAi).toList();

    final curKindEntries = _entriesForKind(widget.filterKind);
    final visibleDraftIds = curKindEntries
        .where((e) => e.status == EntryStatuses.draft)
        .map((e) => e.id)
        .toList();
    final hasAnyWeight = _weightSnapshotForDate(widget.selectedDate).$1 != null;
    final activeRollup = _rollups[widget.selectedDate] ?? const DayRollup();
    final activeEnergy = activeRollup.resolveEnergy(widget.profile);
    final macros = _macroTotalsForDate(widget.selectedDate);
    final hasWorkout = activeRollup.workoutEntry != null;
    final anyPageHasWorkout =
        _navigableDates.any((d) => _rollups[d]?.workoutEntry != null);
    final anyPageHasWeight =
        _navigableDates.any((d) => _weightSnapshotForDate(d).$1 != null);
    final macroCard = DeltaMacroCard(
      energy: activeEnergy,
      proteinG: macros.protein,
      carbsG: macros.carbs,
      fatG: macros.fat,
      profile: widget.profile,
      hasAnyUnknownMacros: macros.anyUnknown,
      onOpenGoal: widget.onOpenGoal,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 820;
        final maxContentW = isWide ? 1060.0 : constraints.maxWidth;
        final heroH = HeroBand.preferredHeight(
          context,
          hasWeight: hasAnyWeight || anyPageHasWeight,
          showDietAction: true,
          hasWorkout: hasWorkout || anyPageHasWorkout,
          maxWidth: maxContentW,
        );

        List<Widget> headerSlivers(BuildContext hdrCtx, bool innerBoxIsScrolled) => <Widget>[
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: heroH,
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
                          final dayWeather = widget.weatherEnabled || widget.dailyWeather[dateKey] != null
                              ? widget.dailyWeather[dateKey]
                              : null;
                          final daySolarTerm = getSolarTermForIsoDate(dateKey);
                          return HeroBand(
                            activeDateKey: dateKey,
                            today: today,
                            rollup: r,
                            profile: widget.profile,
                            displayWeight: wSnap.$1,
                            displayDelta: wSnap.$2,
                            dayTags: _localBodyTags[dateKey] ?? const <String>[],
                            tagOptions: widget.bodyTagOptions,
                            onToggleTag: (tag) => _handleToggleBodyTag(dateKey, tag),
                            weather: dayWeather,
                            onTapWeather: dayWeather != null
                                ? () => _handleTapWeather(dateKey)
                                : null,
                            solarTerm: daySolarTerm,
                            onTapDate: _openMonthCalendarSheet,
                            onBackToToday: () => widget.onSelectDate(today),
                            onOpenSearch: widget.onOpenSearch,
                            onOpenAppearance: widget.onOpenAppearance,
                            pendingAiCount: widget.pendingAiCount,
                            flushTop: !isWide,
                            isActiveTab: widget.isActiveTab,
                            nowProvider: widget.nowProvider,
                            onCloseDietDay: () async {
                              final ok = await widget.db.closeDietDay(dateKey);
                              await widget.onRefresh();
                              if (ok) {
                                widget.onToast('已收尾当日饮食记录');
                              } else {
                                widget.onToast('仍有待整理或缺热量项，暂不能收尾');
                              }
                            },
                            onReopenDietDay: () async {
                              await widget.db.reopenDietDay(dateKey);
                              await widget.onRefresh();
                              widget.onToast('已重新打开当日记录');
                            },
                          );
                        },
                      ),
                    ),
                    if (!isWide)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                        child: macroCard,
                      ),
                    if (_progressText != null)
                      Container(
                        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: palette.card,
                          borderRadius: BorderRadius.circular(16),
                          border: palette.cardBorder,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: palette.ink),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _progressText!,
                                style: TextStyle(fontSize: 12, color: palette.sub),
                              ),
                            ),
                            TextButton(
                              onPressed: _cancelPendingRetry,
                              style: TextButton.styleFrom(
                                minimumSize: Size.zero,
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text('取消', style: TextStyle(fontSize: 12, color: palette.muted)),
                            ),
                          ],
                        ),
                      )
                    else if (pendingAiEntries.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: palette.amberSoftBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: palette.draftBorder),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.pending_actions_rounded, size: 15, color: palette.amberAccent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${pendingAiEntries.length} 条记录待整理',
                                style: TextStyle(fontSize: 12, color: palette.draftFg),
                              ),
                            ),
                            TextButton(
                              onPressed: _busy ? null : () => _retryPendingAi(pendingAiEntries),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 32),
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              child: Text(
                                '重新整理',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: palette.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (visibleDraftIds.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: palette.card,
                          borderRadius: BorderRadius.circular(16),
                          border: palette.cardBorder,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(color: palette.amberAccent, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${visibleDraftIds.length} 条记录待确认',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: palette.ink),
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
                                        if (cnt > 0) widget.onToast('已确认 $cnt 条记录');
                                      } finally {
                                        if (mounted) setState(() => _busy = false);
                                      }
                                    },
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: palette.ink,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '全部确认 (${visibleDraftIds.length})',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: palette.onInk,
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
                    palette: palette,
                    onTapTab: (idx) => widget.onFilterKindChanged(_kindOrder[idx]),
                  ),
                ),
              ),
            ];

        final tabBody = TabBarView(
          controller: _filterTabCtrl,
          children: [
            for (final kind in _kindOrder) _buildCategoryTabScrollView(kind),
          ],
        );

        final content = ColoredBox(
          color: palette.canvas,
          child: isWide
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1060),
                    child: NestedScrollView(
                      headerSliverBuilder: headerSlivers,
                      body: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 6, child: tabBody),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 4,
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(0, 14, 16, 48),
                              child: macroCard,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : NestedScrollView(
                  headerSliverBuilder: headerSlivers,
                  body: tabBody,
                ),
        );
        return content;
      },
    );
  }

  Widget _buildCategoryTabScrollView(String kind) {
    final entries = _entriesForKind(kind);
    final activeWeather = widget.dailyWeather[widget.selectedDate];
    final isSolarTerm = getSolarTermForIsoDate(widget.selectedDate) != null;
    final activePoem = widget.dailyPoemEnabled
        ? (!isSolarTerm &&
                _cachedOnlinePoemDate == widget.selectedDate &&
                _cachedOnlinePoem != null
            ? _cachedOnlinePoem!
            : pickDailyPoem(widget.selectedDate, weatherCondition: activeWeather?.condition))
        : null;
    return Builder(
      builder: (tabCtx) => CustomScrollView(
        key: PageStorageKey<String>('timeline_tab_$kind'),
        slivers: [
          SliverOverlapInjector(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(tabCtx),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              124 + MediaQuery.paddingOf(tabCtx).bottom,
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                children: [
                  entries.isEmpty
                      ? _buildEmptyTimeline()
                      : _buildDayStream(entries, kind),
                  if (activePoem != null) _buildPoemFooter(activePoem),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPoemFooter(DailyPoem poem) {
    final canExpand = poem.hasFullText;
    final bylineParts = <String>[
      if (poem.dynasty != null && poem.dynasty!.isNotEmpty) poem.dynasty!,
      poem.author,
    ];
    final byline = poem.title != null && poem.title!.isNotEmpty
        ? '—— ${bylineParts.join(' · ')}《${poem.title}》'
        : '—— ${bylineParts.join(' · ')}';
    final featuredClean = poem.text.replaceAll(RegExp(r'[，。！？、；：]'), '');

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 26, 12, 12),
      child: GestureDetector(
        onTap: canExpand ? () => setState(() => _poemExpanded = !_poemExpanded) : null,
        behavior: HitTestBehavior.opaque,
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            children: [
              if (canExpand && _poemExpanded) ...[
                if (poem.title != null && poem.title!.isNotEmpty) ...[
                  Text(
                    '《${poem.title}》',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: kProseFontFamily,
                      fontFamilyFallback: kProseFontFallback,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                Text(
                  bylineParts.join(' · '),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: kProseFontFamily,
                    fontFamilyFallback: kProseFontFallback,
                    fontSize: 11.5,
                    color: kMuted,
                  ),
                ),
                const SizedBox(height: 10),
                for (final line in poem.fullLines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      line,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: kProseFontFamily,
                        fontFamilyFallback: kProseFontFallback,
                        fontSize: 13,
                        height: 1.65,
                        fontWeight: featuredClean.isNotEmpty &&
                                line.replaceAll(RegExp(r'[，。！？、；：]'), '').contains(featuredClean)
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: featuredClean.isNotEmpty &&
                                line.replaceAll(RegExp(r'[，。！？、；：]'), '').contains(featuredClean)
                            ? kInk
                            : kSub,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('收起', style: TextStyle(fontSize: 11.5, color: kMuted)),
                    const SizedBox(width: 2),
                    Icon(Icons.expand_less_rounded, size: 15, color: kMuted),
                  ],
                ),
              ] else ...[
                Text(
                  '「${poem.text}」',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: kProseFontFamily,
                    fontFamilyFallback: kProseFontFallback,
                    fontSize: 12.5,
                    height: 1.5,
                    color: kMuted,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        byline,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: kProseFontFamily,
                          fontFamilyFallback: kProseFontFallback,
                          fontSize: 11.5,
                          color: kMuted.withValues(alpha: 0.78),
                        ),
                      ),
                    ),
                    if (canExpand) ...[
                      const SizedBox(width: 2),
                      Icon(
                        Icons.expand_more_rounded,
                        size: 14,
                        color: kMuted.withValues(alpha: 0.78),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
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
        ],
      ),
    );
  }

  Widget _buildDayStream(List<EntryItem> list, String tabKind) {
    final palette = DeltaPalette.of(context);
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final isToday = widget.selectedDate == _todayIso;
    final rows = Column(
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
              onDuplicateToToday: () => _duplicateEntryToToday(list[i]),
              onToggleHalve: () async {
                final updated = await widget.db.toggleHalveMeal(list[i].id);
                if (updated == null) {
                  widget.onToast('记录已不存在');
                  return;
                }
                await widget.onRefresh();
                widget.onToast(updated.isHalved ? '已按半份计算' : '已恢复整份');
              },
              onDelete: () => _softDeleteEntry(list[i]),
            ),
          ),
      ],
    );

    if (isChestnut) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Row(
              children: [
                Text(
                  isToday ? '今天的小事' : '当日记录',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: palette.tint,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${list.length}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: palette.accent,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
              ],
            ),
          ),
          rows,
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: Row(
              children: [
                Text(
                  isToday ? '今日记录' : '当日记录',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: palette.fill,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${list.length}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: palette.sub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
              ],
            ),
          ),
          rows,
        ],
      ),
    );
  }
}

class _StickyFilterHeaderDelegate extends SliverPersistentHeaderDelegate {
  final TabController controller;
  final List<String> labels;
  final int count;
  final DeltaPalette palette;
  final ValueChanged<int> onTapTab;

  _StickyFilterHeaderDelegate({
    required this.controller,
    required this.labels,
    required this.count,
    required this.palette,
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
        color: palette.canvas,
        border: Border(bottom: BorderSide(color: palette.hairline.withValues(alpha: 0.7))),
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
                        child: Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: controller.index == i ? palette.mainButton : palette.fill,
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
                              color: controller.index == i ? palette.onMainButton : palette.sub,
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
              color: palette.muted,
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
      oldDelegate.palette.style != palette.style ||
      oldDelegate.palette.isDark != palette.isDark ||
      oldDelegate.palette.canvas != palette.canvas ||
      oldDelegate.palette.mainButton != palette.mainButton ||
      oldDelegate.palette.fill != palette.fill;
}
