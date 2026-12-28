import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../data/app_db.dart';
import '../../data/media_store.dart';
import '../../models/delta_models.dart';
import '../../models/voice_persona.dart';
import '../../services/ai_client.dart';
import '../../services/local_review_service.dart';
import '../entry_detail_page.dart';
import 'shared_widgets.dart';

/// Deterministic local-first review panel displayed at the top of the Review tab.
/// Opens with zero network requests and zero API key requirement.
class LocalReviewPanel extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final List<EntryItem> entries;
  final List<ChatMessageItem> messages;
  final UserProfile profile;
  final Map<String, List<String>> bodyTags;
  final Map<String, DailyWeather> dailyWeather;
  final Set<String> closedDietDays;
  final Set<String> reopenedDietDays;
  final VoiceStyle voiceStyle;
  final String? todayDateOverride;
  final int openWeeklyExplainSignal;
  final Future<void> Function() onRefresh;
  final void Function(EntryItem entry)? onJumpToEntry;
  final http.Client Function()? httpClientFactory;

  const LocalReviewPanel({
    super.key,
    required this.db,
    required this.media,
    required this.entries,
    required this.messages,
    required this.profile,
    required this.bodyTags,
    required this.dailyWeather,
    this.closedDietDays = const {},
    this.reopenedDietDays = const {},
    this.voiceStyle = VoiceStyle.buddy,
    this.todayDateOverride,
    this.openWeeklyExplainSignal = 0,
    required this.onRefresh,
    this.onJumpToEntry,
    this.httpClientFactory,
  });

  @override
  State<LocalReviewPanel> createState() => _LocalReviewPanelState();
}

class _LocalReviewPanelState extends State<LocalReviewPanel> {
  ReviewPeriodKind _kind = ReviewPeriodKind.weekly;
  ReviewPeriodRange? _customRange;
  bool _expanded = true;
  bool _detailsExpanded = false;
  bool _showAllDates = false;

  bool _aiBusy = false;
  int _explainSeq = 0;
  int? _activeExplainSeq;
  ({String periodKey, String fingerprint, String text})? _aiReply;
  ({String periodKey, String fingerprint, String text})? _aiNote;

  String get _today => widget.todayDateOverride ?? localTodayIso();

  ReviewPeriodRange get _activePeriod =>
      _customRange ?? ReviewPeriodRange.resolveDefault(_kind, _today);

  String get _periodKey =>
      '${_activePeriod.kind.name}:${_activePeriod.startDate}:${_activePeriod.endDate}';

  LocalReviewReport _buildReport(ReviewPeriodRange period) =>
      LocalReviewService.buildReport(
        period: period,
        entries: widget.entries,
        profile: widget.profile,
        closedDietDays: widget.closedDietDays,
        reopenedDietDays: widget.reopenedDietDays,
        bodyTags: widget.bodyTags,
        dailyWeather: widget.dailyWeather,
      );

  /// Canonical content snapshot covering every statistic, day record, macro,
  /// weight, workout, food source, tag, observation, and optional action so
  /// any same-ID mutation invalidates stale AI explanations immediately.
  String _reportFingerprint(LocalReviewReport r) {
    final sb = StringBuffer();
    sb
      ..write(r.period.kind.name)
      ..write('|')
      ..write(r.period.startDate)
      ..write('|')
      ..write(r.period.endDate)
      ..write('|')
      ..write(r.period.isInProgress)
      ..write('|diet:')
      ..write(r.dietSummary.completedDays)
      ..write(',')
      ..write(r.dietSummary.partialDays)
      ..write(',')
      ..write(r.dietSummary.pendingDays)
      ..write(',')
      ..write(r.dietSummary.emptyDays)
      ..write(',')
      ..write(r.dietSummary.avgCompletedIntakeKcal ?? 'null')
      ..write(',')
      ..write(r.dietSummary.withinBudgetDays)
      ..write(',')
      ..write(r.dietSummary.completedWithBudgetDays)
      ..write(',')
      ..write(r.usesCurrentBudgetSetting)
      ..write('|w:')
      ..write(r.weightStats.sampleDays)
      ..write(',')
      ..write(r.weightStats.averageJin ?? 'null')
      ..write(',')
      ..write(r.weightStats.firstDate ?? '')
      ..write(',')
      ..write(r.weightStats.firstJin ?? 'null')
      ..write(',')
      ..write(r.weightStats.lastDate ?? '')
      ..write(',')
      ..write(r.weightStats.lastJin ?? 'null')
      ..write(',')
      ..write(r.weightStats.currentWindowDays)
      ..write(',')
      ..write(r.weightStats.previousWindowDays)
      ..write(',')
      ..write(r.weightStats.windowDeltaJin ?? 'null')
      ..write('|wo:')
      ..write(r.workoutStats.sessionCount)
      ..write(',')
      ..write(r.workoutStats.activeDays)
      ..write(',')
      ..write(r.workoutStats.totalActiveKcal)
      ..write(',')
      ..write(r.workoutStats.totalDistanceKm)
      ..write(',')
      ..write(r.workoutStats.totalDurationMin)
      ..write(',')
      ..write(r.workoutStats.avgHr ?? 'null');
    for (final n in [r.proteinStats, r.carbsStats, r.fatStats]) {
      sb
        ..write('|n:')
        ..write(n.key)
        ..write(':')
        ..write(n.completeDays)
        ..write(',')
        ..write(n.averageG ?? 'null')
        ..write(',')
        ..write(n.goalG ?? 'null')
        ..write(',')
        ..write(n.goalComparableDays)
        ..write(',')
        ..write(n.goalHitDays);
    }
    final srcKeys = r.foodSourceCounts.keys.toList()..sort();
    sb.write('|src:');
    for (final k in srcKeys) {
      sb
        ..write(k)
        ..write('=')
        ..write(r.foodSourceCounts[k])
        ..write(';');
    }
    sb
      ..write('|meta:')
      ..write(r.highSodiumDays)
      ..write(',')
      ..write(r.lateSleepDays)
      ..write('|act:')
      ..write(r.optionalAction ?? '')
      ..write('|days:');
    for (final d in r.days) {
      sb
        ..write(d.date)
        ..write(':')
        ..write(d.energy.intakeKcal)
        ..write('/')
        ..write(d.energy.workoutKcal)
        ..write('/')
        ..write(d.energy.effectiveBudgetKcal ?? 'null')
        ..write('/')
        ..write(d.energy.baseBudgetKcal ?? 'null')
        ..write('/')
        ..write(d.energy.exerciseBonusKcal ?? 'null')
        ..write('/')
        ..write(d.energy.remainingKcal ?? 'null')
        ..write('/')
        ..write(d.energy.confirmedMealCount)
        ..write('/')
        ..write(d.energy.hasConfirmedMeal)
        ..write('/')
        ..write(d.energy.hasUnknownMealEnergy)
        ..write('/')
        ..write(d.energy.hasPendingMeal)
        ..write('/')
        ..write(d.energy.isClosedByUser)
        ..write('/')
        ..write(d.energy.isReopened)
        ..write('/w=')
        ..write(d.weightJin ?? 'null')
        ..write('/p=')
        ..write(d.proteinG ?? 'null')
        ..write('/c=')
        ..write(d.carbsG ?? 'null')
        ..write('/f=')
        ..write(d.fatG ?? 'null')
        ..write('/na=')
        ..write(d.hasHighSodium)
        ..write('/t=')
        ..write(d.bodyTags.join(','))
        ..write('/s=')
        ..write(d.sleepFacts.join(','))
        ..write('/wx=')
        ..write(d.weather?.displayText ?? '')
        ..write('/ids=')
        ..write(d.entryIds.join(','))
        ..write(';');
    }
    sb.write('|ctx:');
    for (final c in r.lifeContext) {
      sb
        ..write(c.date)
        ..write(':')
        ..write(c.category)
        ..write(':')
        ..write(c.fact)
        ..write(':')
        ..write(c.entryIds.join(','))
        ..write(';');
    }
    sb.write('|obs:');
    for (final o in r.adjacentObservations) {
      sb
        ..write(o.date)
        ..write(':')
        ..write(o.relatedDate ?? '')
        ..write(':')
        ..write(o.text)
        ..write(':')
        ..write(o.entryIds.join(','))
        ..write(';');
    }
    return sb.toString();
  }

  void _setNote(String periodKey, String fingerprint, String message) {
    _aiNote = (
      periodKey: periodKey,
      fingerprint: fingerprint,
      text: message,
    );
  }

  @override
  void didUpdateWidget(covariant LocalReviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openWeeklyExplainSignal != oldWidget.openWeeklyExplainSignal) {
      setState(() {
        _kind = ReviewPeriodKind.weekly;
        _customRange = null;
        _expanded = true;
        _showAllDates = false;
        _activeExplainSeq = null;
        _aiBusy = false;
        _aiNote = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final report = _buildReport(
          ReviewPeriodRange.resolveDefault(ReviewPeriodKind.weekly, _today),
        );
        unawaited(_openAiExplain(report));
      });
    }
  }

  void _selectKind(ReviewPeriodKind kind) {
    if (_kind == kind && _customRange == null) return;
    setState(() {
      _kind = kind;
      _customRange = null;
      _showAllDates = false;
      // Invalidate any in-flight explain tied to the previous period.
      _activeExplainSeq = null;
      _aiBusy = false;
      _aiNote = null;
    });
  }

  void _shiftPeriod(int delta) {
    final next = _activePeriod.shift(delta, _today);
    if (next == null) return;
    setState(() {
      _customRange = next;
      _showAllDates = false;
      _activeExplainSeq = null;
      _aiBusy = false;
      _aiNote = null;
    });
  }

  void _cancelExplain() {
    if (!_aiBusy) return;
    final fp = _reportFingerprint(_buildReport(_activePeriod));
    setState(() {
      _activeExplainSeq = null;
      _aiBusy = false;
      _setNote(_periodKey, fp, '已取消 AI 解释，本地统计结果未变化。');
    });
  }

  Future<void> _openAiExplain(LocalReviewReport report) async {
    if (_aiBusy) return;
    final targetPeriodKey = _periodKey;
    final targetFingerprint = _reportFingerprint(report);
    final aiConfig = await widget.db.getAiConfig();
    final route = aiConfig.resolveRoute(false);
    if (route.apiKey.trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        _setNote(targetPeriodKey, targetFingerprint, '未配置 AI API Key，已保留完整本地复盘结果。');
      });
      return;
    }

    final noteIds = widget.entries
        .where((e) => e.kind == EntryKinds.note)
        .map((e) => e.id)
        .toSet();
    final nonNoteIds = widget.entries
        .where((e) => e.kind != EntryKinds.note)
        .map((e) => e.id)
        .toSet();
    final highSodiumIds = widget.entries
        .where((e) => e.kind == EntryKinds.meal && e.isHighSodium)
        .map((e) => e.id)
        .toSet();

    if (!mounted) return;
    final confirmedPayload = await showAiExplainConsentSheet(
      context,
      db: widget.db,
      config: aiConfig,
      report: report,
      todayDate: _today,
      history: widget.messages,
      noteEntryIds: noteIds,
      knownNonNoteEntryIds: nonNoteIds,
      highSodiumEntryIds: highSodiumIds,
      voiceToneInstruction: widget.voiceStyle.aiToneInstruction,
    );
    if (confirmedPayload == null || !mounted) return;

    // Discard if period or underlying report changed while consent sheet was open.
    if (_periodKey != targetPeriodKey ||
        _reportFingerprint(_buildReport(_activePeriod)) != targetFingerprint) {
      return;
    }

    final reqSeq = ++_explainSeq;
    setState(() {
      _aiBusy = true;
      _activeExplainSeq = reqSeq;
      _aiNote = null;
      // Never retain a reply generated for a different period or report snapshot.
      if (_aiReply != null &&
          (_aiReply!.periodKey != targetPeriodKey ||
              _aiReply!.fingerprint != targetFingerprint)) {
        _aiReply = null;
      }
    });

    final client = widget.httpClientFactory?.call();
    bool isStillCurrent() =>
        mounted &&
        _activeExplainSeq == reqSeq &&
        _periodKey == targetPeriodKey &&
        _reportFingerprint(_buildReport(_activePeriod)) == targetFingerprint;

    try {
      final reply = await AiClient.explainLocalReview(
        config: aiConfig,
        payload: confirmedPayload,
        client: client,
      );
      if (!isStillCurrent()) return;
      setState(() {
        _aiReply = (
          periodKey: targetPeriodKey,
          fingerprint: targetFingerprint,
          text: reply.trim(),
        );
        _aiNote = null;
      });
    } on TimeoutException {
      if (!isStillCurrent()) return;
      setState(() {
        _setNote(targetPeriodKey, targetFingerprint, 'AI 请求超时，本地复盘结果未变化。');
      });
    } on SocketException {
      if (!isStillCurrent()) return;
      setState(() {
        _setNote(targetPeriodKey, targetFingerprint, '当前无法连接网络，已保留本地复盘结果。');
      });
    } catch (e) {
      if (!isStillCurrent()) return;
      final isTimeout = e.toString().contains('TimeoutException');
      setState(() {
        _setNote(
          targetPeriodKey,
          targetFingerprint,
          isTimeout
              ? 'AI 请求超时，本地复盘结果未变化。'
              : 'AI 解释失败，本地数据未变。',
        );
      });
    } finally {
      client?.close();
      if (mounted && _activeExplainSeq == reqSeq) {
        setState(() {
          _aiBusy = false;
          _activeExplainSeq = null;
        });
      }
    }
  }

  Future<void> _openDrillDownSheet({
    required String title,
    required List<EntryItem> items,
    String? emptyHint,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        final sorted = [...items]
          ..sort((a, b) {
            final dc = b.occurredDate.compareTo(a.occurredDate);
            if (dc != 0) return dc;
            return b.occurredAt.compareTo(a.occurredAt);
          });
        return Container(
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.74,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: palette.hairline,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (sorted.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            emptyHint ?? '暂无对应原始记录',
                            style: TextStyle(fontSize: 13.5, color: palette.muted),
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: sorted.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 1, color: palette.hairline),
                          itemBuilder: (_, idx) {
                            final entry = sorted[idx];
                            final metric = entry.kind == EntryKinds.meal
                                ? (entry.knownKcal != null
                                    ? '${entry.knownKcal} kcal'
                                    : '热量未填写')
                                : entry.kind == EntryKinds.workout
                                    ? '${entry.activeKcal} kcal'
                                    : entry.kind == EntryKinds.weight &&
                                            entry.jin != null
                                        ? formatWeight(entry.jin!)
                                        : '随记';
                            return InkWell(
                              onTap: () async {
                                Navigator.pop(ctx);
                                await Navigator.of(context).push<void>(
                                  MaterialPageRoute(
                                    builder: (_) => EntryDetailPage(
                                      db: widget.db,
                                      media: widget.media,
                                      initialEntry: entry,
                                      onChanged: widget.onRefresh,
                                    ),
                                  ),
                                );
                              },
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 52),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              entry.summary,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                color: palette.ink,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${entry.occurredDate} · $metric',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: palette.muted,
                                                fontFeatures: kTabularFigures,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18,
                                        color: palette.muted,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _buildConciseSummary(LocalReviewReport report) {
    final ds = report.dietSummary;
    if (ds.completedDays == 0 &&
        ds.partialDays == 0 &&
        ds.pendingDays == 0 &&
        !report.weightStats.hasData &&
        !report.workoutStats.hasData) {
      return '这一周期还没有有效记录，暂无可比较数据。';
    }
    final parts = <String>[];
    if (ds.completedDays > 0) {
      parts.add('完整日均 ${report.avgIntakeText}');
      if (ds.completedWithBudgetDays > 0) {
        parts.add('预算内 ${report.withinBudgetText}');
      } else {
        parts.add('预算待确认');
      }
    } else if (ds.partialDays > 0 || ds.pendingDays > 0) {
      parts.add('暂无完整收尾日，不计算日均摄入与达标比例');
    } else {
      parts.add('饮食暂无完整日');
    }
    if (report.weightStats.hasData) {
      parts.add(
        '晨重均值 ${formatWeight(report.weightStats.averageJin!)}（${report.weightStats.sampleDays} 天）',
      );
    }
    if (report.workoutStats.hasData) {
      parts.add(
        '运动 ${report.workoutStats.sessionCount} 次 · ${formatCommaInt(report.workoutStats.totalActiveKcal)} kcal',
      );
    }
    return '${parts.join('，')}。';
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final period = _activePeriod;
    final report = _buildReport(period);
    final currentFingerprint = _reportFingerprint(report);
    final entryById = {for (final e in widget.entries) e.id: e};
    List<EntryItem> resolveIds(List<int> ids) =>
        ids.map((id) => entryById[id]).whereType<EntryItem>().toList();

    final canStepForward = period.shift(1, _today) != null;
    final activeReply = (_aiReply != null &&
            _aiReply!.periodKey == _periodKey &&
            _aiReply!.fingerprint == currentFingerprint &&
            _aiReply!.text.isNotEmpty)
        ? _aiReply!.text
        : null;
    final activeNote = (_aiNote != null &&
            _aiNote!.periodKey == _periodKey &&
            _aiNote!.fingerprint == currentFingerprint)
        ? _aiNote!.text
        : null;
    final daysWithEntries =
        report.days.where((day) => day.entryIds.isNotEmpty).toList();
    final visibleDays =
        _showAllDates ? daysWithEntries : daysWithEntries.take(10).toList();
    final hiddenDayCount = daysWithEntries.length - visibleDays.length;

    return Container(
      key: const ValueKey('local-review-panel'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header + collapse toggle
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: palette.positive,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '本地复盘（离线可用）',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: palette.accent,
                  ),
                ),
              ),
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        _expanded ? '收起' : '展开',
                        style: TextStyle(fontSize: 12.5, color: palette.sub),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Period selector (horizontal 4-up segmented control; wraps cleanly to 2x2 only when cramped)
          LayoutBuilder(
            builder: (ctx, c) {
              final textScale = MediaQuery.textScalerOf(ctx).scale(1.0);
              final useTwoRows = c.maxWidth < 290 || textScale >= 1.38;
              final items = ReviewPeriodKind.values;
              Widget seg(ReviewPeriodKind k) => _PeriodPillButton(
                    key: ValueKey('review-period-${k.name}'),
                    label: k.label,
                    selected: _kind == k,
                    onTap: () => _selectKind(k),
                  );
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: palette.fill,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: useTwoRows
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(child: seg(items[0])),
                              const SizedBox(width: 4),
                              Expanded(child: seg(items[1])),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(child: seg(items[2])),
                              const SizedBox(width: 4),
                              Expanded(child: seg(items[3])),
                            ],
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          for (var i = 0; i < items.length; i++) ...[
                            if (i > 0) const SizedBox(width: 4),
                            Expanded(child: seg(items[i])),
                          ],
                        ],
                      ),
              );
            },
          ),
          const SizedBox(height: 10),

          // Date range + arrows (all >=44x44)
          Row(
            children: [
              IconButton(
                onPressed: () => _shiftPeriod(-1),
                tooltip: '上一周期',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: Icon(
                  Icons.chevron_left_rounded,
                  size: 20,
                  color: palette.sub,
                ),
              ),
              Expanded(
                child: Text(
                  period.displayLabel,
                  key: const ValueKey('local-review-range'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: palette.ink,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
              IconButton(
                onPressed: canStepForward ? () => _shiftPeriod(1) : null,
                tooltip: '下一周期',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: canStepForward ? palette.sub : palette.hairline,
                ),
              ),
            ],
          ),

          // Coverage pill
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: palette.hairline),
              ),
              child: Text(
                report.coverageHeadline,
                key: const ValueKey('local-review-coverage'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: palette.sub,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
          ),

          if (_expanded) ...[
            const SizedBox(height: 12),
            // One-sentence verifiable summary (first-screen priority per A1.2)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    _buildConciseSummary(report),
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.55,
                      fontWeight: FontWeight.w500,
                      color: palette.ink,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                if (report.usesCurrentBudgetSetting &&
                    report.dietSummary.completedWithBudgetDays > 0) ...[
                  const SizedBox(width: 6),
                  deltaTapTooltip(
                    message: '历史预算按当前设置计算。',
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: palette.muted,
                      ),
                    ),
                  ),
                ],
              ],
            ),

            // Optional single action
            if (report.optionalAction != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: palette.tint
                      .withValues(alpha: palette.isDark ? 0.55 : 0.7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: palette.accent.withValues(alpha: 0.22),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.tips_and_updates_outlined,
                      size: 16,
                      color: palette.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '可选行动：${report.optionalAction!}',
                        key: const ValueKey('local-review-action'),
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: palette.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Compact drill-down date strip (always reachable; expands past 10 days for monthly reports)
            if (daysWithEntries.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final d in visibleDays)
                    ActionChip(
                      key: ValueKey('review-date-${d.date}'),
                      label: Text(
                        '${d.date.substring(5)} (${d.entryIds.length})',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: palette.ink,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      backgroundColor: palette.surface,
                      side: BorderSide(color: palette.hairline),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      onPressed: () => _openDrillDownSheet(
                        title: '${d.date} 原始记录',
                        items: resolveIds(d.entryIds),
                      ),
                    ),
                  if (daysWithEntries.length > 10)
                    ActionChip(
                      key: const ValueKey('review-toggle-all-dates'),
                      label: Text(
                        _showAllDates
                            ? '收起多余日期'
                            : '展开全部 ${daysWithEntries.length} 天 (+$hiddenDayCount)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: palette.accent,
                        ),
                      ),
                      backgroundColor: palette.tint,
                      side: BorderSide(
                        color: palette.accent.withValues(alpha: 0.28),
                      ),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      onPressed: () =>
                          setState(() => _showAllDates = !_showAllDates),
                    ),
                ],
              ),
            ],

            // Collapsible detailed stats section
            const SizedBox(height: 10),
            InkWell(
              key: const ValueKey('review-toggle-details'),
              onTap: () =>
                  setState(() => _detailsExpanded = !_detailsExpanded),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 44),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.hairline),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.analytics_outlined,
                      size: 16,
                      color: palette.sub,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _detailsExpanded
                            ? '收起详细统计'
                            : '展开详细统计（饮食 / 体重 / 运动 / 营养）',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: palette.sub,
                        ),
                      ),
                    ),
                    Icon(
                      _detailsExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: palette.muted,
                    ),
                  ],
                ),
              ),
            ),

            if (_detailsExpanded) ...[
              const SizedBox(height: 10),
              _reviewRow(
                palette,
                label: '饮食与预算',
                value: '日均 ${report.avgIntakeText} · 预算内 ${report.withinBudgetText}',
                meta: '完整 ${report.dietSummary.completedDays} 天 · 有预算 ${report.dietSummary.completedWithBudgetDays} 天',
                onTap: () => _openDrillDownSheet(
                  title: '饮食记录 · ${period.shortRangeLabel}',
                  items: resolveIds(
                    report.days.expand((d) => d.mealEntryIds).toList(),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _reviewRow(
                palette,
                label: '晨重',
                value: report.weightStats.hasData
                    ? '均值 ${formatWeight(report.weightStats.averageJin!)}（${report.weightStats.sampleDays} 天）'
                    : '暂无可比较数据',
                meta: report.weightStats.windowDeltaJin != null
                    ? '较前7日 ${report.weightStats.windowDeltaJin! > 0 ? '+' : ''}${formatWeight(report.weightStats.windowDeltaJin!)}（${report.weightStats.currentWindowDays}/7 vs ${report.weightStats.previousWindowDays}/7）'
                    : '记录还少，先看实测',
                onTap: () => _openDrillDownSheet(
                  title: '晨重记录 · ${period.shortRangeLabel}',
                  items: resolveIds(report.weightStats.entryIds),
                ),
              ),
              const SizedBox(height: 8),
              _reviewRow(
                palette,
                label: '运动记录',
                value: report.workoutStats.hasData
                    ? '${report.workoutStats.sessionCount} 次 / ${report.workoutStats.activeDays} 天 · ${formatCommaInt(report.workoutStats.totalActiveKcal)} kcal'
                    : '暂无可比较数据',
                meta: report.workoutStats.hasData
                    ? [
                        if (report.workoutStats.totalDistanceKm > 0)
                          '${report.workoutStats.totalDistanceKm.toStringAsFixed(1)} km',
                        if (report.workoutStats.avgHr != null)
                          '心率 ${report.workoutStats.avgHr}',
                      ].join(' · ')
                    : '本周期无运动记录',
                onTap: () => _openDrillDownSheet(
                  title: '运动记录 · ${period.shortRangeLabel}',
                  items: resolveIds(report.workoutStats.entryIds),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '营养素（仅统计完整且数据已知日）',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.sub,
                ),
              ),
              const SizedBox(height: 4),
              for (final n in [
                report.proteinStats,
                report.carbsStats,
                report.fatStats,
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2.5),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 48,
                        child: Text(
                          n.label,
                          style: TextStyle(fontSize: 12, color: palette.muted),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '${n.averageText} · ${n.completeDays} 天 · ${n.goalText}',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.ink,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (report.foodSourceCounts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in report.foodSourceCounts.entries)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: palette.hairline),
                        ),
                        child: Text(
                          '${e.key} ${e.value}',
                          style: TextStyle(fontSize: 11, color: palette.sub),
                        ),
                      ),
                  ],
                ),
              ],
              if (report.adjacentObservations.isNotEmpty ||
                  report.lifeContext.isNotEmpty) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: palette.hairline),
                const SizedBox(height: 8),
                Text(
                  '同期记录',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.sub,
                  ),
                ),
                const SizedBox(height: 4),
                for (final obs in report.adjacentObservations.take(4))
                  InkWell(
                    onTap: obs.entryIds.isEmpty
                        ? null
                        : () => _openDrillDownSheet(
                              title: '关联记录 · ${obs.date}',
                              items: resolveIds(obs.entryIds),
                            ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '• ${obs.text}',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: palette.ink,
                        ),
                      ),
                    ),
                  ),
                if (report.adjacentObservations.isEmpty)
                  for (final item in report.lifeContext.take(4))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        '• ${item.date.substring(5)}：${item.fact}',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: palette.ink,
                        ),
                      ),
                    ),
              ],
            ],

            // Optional AI explain bar (never auto-runs)
            const SizedBox(height: 12),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 6,
              children: [
                if (_aiBusy)
                  OutlinedButton.icon(
                    onPressed: _cancelExplain,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      foregroundColor: palette.ink,
                      side: BorderSide(color: palette.hairline),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 1.8),
                    ),
                    label:
                        const Text('取消 AI 解释', style: TextStyle(fontSize: 12.5)),
                  )
                else
                  OutlinedButton.icon(
                    key: const ValueKey('btn-ai-explain'),
                    onPressed: () => _openAiExplain(report),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      foregroundColor: palette.accent,
                      backgroundColor: palette.tint.withValues(alpha: 0.45),
                      side: BorderSide(
                        color: palette.accent.withValues(alpha: 0.25),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.privacy_tip_outlined, size: 16),
                    label: const Text(
                      '让 AI 解释（可选）',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Text(
                  'AI 不参与统计计算',
                  style: TextStyle(fontSize: 11.5, color: palette.muted),
                ),
              ],
            ),

            if (activeNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  activeNote,
                  style: TextStyle(fontSize: 12, color: palette.muted),
                ),
              ),
            if (activeReply != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI 文字解释（不改动上方本地数字）',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: palette.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    MarkdownBubble(content: activeReply),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _reviewRow(
    DeltaPalette palette, {
    required String label,
    required String value,
    required String meta,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.hairline),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(fontSize: 11.5, color: palette.muted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: palette.sub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: palette.muted),
          ],
        ),
      ),
    );
  }
}

class _PeriodPillButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PeriodPillButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minWidth: 58, minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? palette.card : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black
                          .withValues(alpha: palette.isDark ? 0.22 : 0.07),
                      blurRadius: 5,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? palette.ink : palette.sub,
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows provider info, 6 category toggles, and the exact outbound payload preview
/// generated from the same [FilteredAiPayload] that will be transmitted.
Future<FilteredAiPayload?> showAiExplainConsentSheet(
  BuildContext context, {
  required AppDb db,
  required AiConfig config,
  required LocalReviewReport report,
  required String todayDate,
  List<ChatMessageItem> history = const [],
  List<String> imageDataUrls = const [],
  Set<int> noteEntryIds = const {},
  Set<int> knownNonNoteEntryIds = const {},
  Set<int> highSodiumEntryIds = const {},
  AiSendScope initialScope = const AiSendScope(),
  String? voiceToneInstruction,
}) async {
  var scope = initialScope;
  Future<String> snapshotFuture =
      db.buildScopedContextSnapshot(todayDate, scope: scope);
  return showModalBottomSheet<FilteredAiPayload?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final palette = DeltaPalette.of(ctx);
        void updateScope(AiSendScope next) {
          setSheetState(() {
            scope = next;
            snapshotFuture =
                db.buildScopedContextSnapshot(todayDate, scope: scope);
          });
        }

        return FutureBuilder<String>(
          future: snapshotFuture,
          builder: (ctx, snap) {
            final snapshotText = snap.data ?? '';
            final payload = buildFilteredAiPayload(
              config: config,
              scope: scope,
              snapshotText: snapshotText,
              reviewReport: report,
              history: history,
              imageDataUrls: imageDataUrls,
              noteEntryIds: noteEntryIds,
              knownNonNoteEntryIds: knownNonNoteEntryIds,
              highSodiumEntryIds: highSodiumEntryIds,
              voiceToneInstruction: voiceToneInstruction,
            );
            // Save approval strictly under this exact scoped explain key —
            // never pre-authorize broader aiText/aiImages or other categories.
            final consentScope = NetworkConsentScopes.aiExplain(
              config.resolveRoute(payload.imageDataUrls.isNotEmpty).baseUrl,
              scope.scopeKeySuffix,
            );

            return Container(
              decoration: BoxDecoration(
                color: palette.card,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(26)),
              ),
              child: SafeArea(
                top: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            decoration: BoxDecoration(
                              color: palette.hairline,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '联网发送确认',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '接收方：${payload.providerHost}（${payload.providerModel}）',
                          style: TextStyle(fontSize: 12.5, color: palette.sub),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            FilterChip(
                              key: const ValueKey('scope-profile'),
                              label: const Text('画像', style: TextStyle(fontSize: 12.5)),
                              selected: scope.includeProfile,
                              selectedColor: palette.tint,
                              checkmarkColor: palette.accent,
                              materialTapTargetSize: MaterialTapTargetSize.padded,
                              onSelected: (v) =>
                                  updateScope(scope.copyWith(includeProfile: v)),
                            ),
                            FilterChip(
                              key: const ValueKey('scope-history'),
                              label: const Text('历史', style: TextStyle(fontSize: 12.5)),
                              selected: scope.includeHistory,
                              selectedColor: palette.tint,
                              checkmarkColor: palette.accent,
                              materialTapTargetSize: MaterialTapTargetSize.padded,
                              onSelected: (v) =>
                                  updateScope(scope.copyWith(includeHistory: v)),
                            ),
                            FilterChip(
                              key: const ValueKey('scope-state'),
                              label: const Text('状态', style: TextStyle(fontSize: 12.5)),
                              selected: scope.includeBodyState,
                              selectedColor: palette.tint,
                              checkmarkColor: palette.accent,
                              materialTapTargetSize: MaterialTapTargetSize.padded,
                              onSelected: (v) => updateScope(
                                scope.copyWith(includeBodyState: v),
                              ),
                            ),
                            FilterChip(
                              key: const ValueKey('scope-notes'),
                              label: const Text('随记', style: TextStyle(fontSize: 12.5)),
                              selected: scope.includeNotes,
                              selectedColor: palette.tint,
                              checkmarkColor: palette.accent,
                              materialTapTargetSize: MaterialTapTargetSize.padded,
                              onSelected: (v) =>
                                  updateScope(scope.copyWith(includeNotes: v)),
                            ),
                            FilterChip(
                              key: const ValueKey('scope-weather'),
                              label: const Text('天气', style: TextStyle(fontSize: 12.5)),
                              selected: scope.includeWeather,
                              selectedColor: palette.tint,
                              checkmarkColor: palette.accent,
                              materialTapTargetSize: MaterialTapTargetSize.padded,
                              onSelected: (v) =>
                                  updateScope(scope.copyWith(includeWeather: v)),
                            ),
                            FilterChip(
                              key: const ValueKey('scope-images'),
                              label: const Text('图片', style: TextStyle(fontSize: 12.5)),
                              selected: scope.includeImages,
                              selectedColor: palette.tint,
                              checkmarkColor: palette.accent,
                              materialTapTargetSize: MaterialTapTargetSize.padded,
                              onSelected: (v) =>
                                  updateScope(scope.copyWith(includeImages: v)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '实际发送预览（关闭的类别不会出现在请求或附件中）',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.sub,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: palette.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: palette.hairline),
                            ),
                            child: SingleChildScrollView(
                              child: SelectableText(
                                payload.previewText,
                                key: const ValueKey('ai-send-preview-text'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.5,
                                  color: palette.ink,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 46),
                                  foregroundColor: palette.sub,
                                  side: BorderSide(color: palette.hairline),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: () async {
                                  await db.setNetworkConsent(consentScope, false);
                                  if (ctx.mounted) Navigator.pop(ctx, null);
                                },
                                child: const Text('不发送'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 46),
                                  backgroundColor: palette.primaryCtaBg,
                                  foregroundColor: palette.onMainButton,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed:
                                    snap.connectionState == ConnectionState.waiting
                                        ? null
                                        : () async {
                                            await db.setNetworkConsent(
                                              consentScope,
                                              true,
                                            );
                                            if (ctx.mounted) {
                                              Navigator.pop(ctx, payload);
                                            }
                                          },
                                child: const Text(
                                  '同意并发送',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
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
          },
        );
      },
    ),
  );
}

/// Preview and explicit confirmation dialog for AI-proposed edits, batch ops,
/// deletions, restores, or goal updates (D16-04).
Future<bool> showAiChangeConfirmDialog(
  BuildContext context, {
  required AiChangeProposal proposal,
}) async {
  var tapped = false;
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final palette = DeltaPalette.of(ctx);
      return AlertDialog(
        backgroundColor: palette.card,
        title: Text(
          '确认 AI 变更（共 ${proposal.affectedCount} 项）',
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            color: palette.ink,
          ),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.55,
            ),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: proposal.items.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 14, color: palette.hairline),
              itemBuilder: (_, idx) {
                final item = proposal.items[idx];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.kind.label} · ${item.targetDate} · ${item.targetLabel}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '变更前：${item.beforeSummary}',
                      style: TextStyle(fontSize: 11.5, color: palette.sub),
                    ),
                    Text(
                      '变更后：${item.afterSummary}',
                      style: TextStyle(fontSize: 11.5, color: palette.ink),
                    ),
                    Text(
                      '差值：${item.diffText}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: palette.amberAccent,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (tapped) return;
              tapped = true;
              Navigator.pop(ctx, false);
            },
            child: Text('拒绝', style: TextStyle(color: palette.sub)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.primaryCtaBg,
              foregroundColor: palette.onMainButton,
            ),
            onPressed: () {
              if (tapped) return;
              tapped = true;
              Navigator.pop(ctx, true);
            },
            child: const Text('确认执行'),
          ),
        ],
      );
    },
  );
  return result == true;
}
