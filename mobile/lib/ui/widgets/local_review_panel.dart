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

  bool _aiBusy = false;
  int _explainSeq = 0;
  int? _activeExplainSeq;
  String? _aiExplanation;
  String? _aiExplainNote;
  String? _aiExplainPeriodKey;

  String get _today => widget.todayDateOverride ?? localTodayIso();

  ReviewPeriodRange get _activePeriod =>
      _customRange ?? ReviewPeriodRange.resolveDefault(_kind, _today);

  String get _periodKey =>
      '${_activePeriod.kind.name}:${_activePeriod.startDate}:${_activePeriod.endDate}';

  @override
  void didUpdateWidget(covariant LocalReviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openWeeklyExplainSignal != oldWidget.openWeeklyExplainSignal) {
      setState(() {
        _kind = ReviewPeriodKind.weekly;
        _customRange = null;
        _expanded = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final report = LocalReviewService.buildReport(
          period: ReviewPeriodRange.resolveDefault(ReviewPeriodKind.weekly, _today),
          entries: widget.entries,
          profile: widget.profile,
          closedDietDays: widget.closedDietDays,
          reopenedDietDays: widget.reopenedDietDays,
          bodyTags: widget.bodyTags,
          dailyWeather: widget.dailyWeather,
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
    });
  }

  void _shiftPeriod(int delta) {
    final next = _activePeriod.shift(delta, _today);
    if (next == null) return;
    setState(() => _customRange = next);
  }

  void _cancelExplain() {
    if (!_aiBusy) return;
    setState(() {
      _activeExplainSeq = null;
      _aiBusy = false;
      _aiExplainNote = '已取消 AI 解释，本地统计结果未变化。';
      _aiExplainPeriodKey = _periodKey;
    });
  }

  Future<void> _openAiExplain(LocalReviewReport report) async {
    if (_aiBusy) return;
    final aiConfig = await widget.db.getAiConfig();
    final route = aiConfig.resolveRoute(false);
    if (route.apiKey.trim().isEmpty) {
      if (!mounted) return;
      setState(() {
        _aiExplainNote = '未配置 AI API Key，已保留完整本地复盘结果。';
        _aiExplainPeriodKey = _periodKey;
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

    final reqSeq = ++_explainSeq;
    final targetPeriodKey = _periodKey;
    setState(() {
      _aiBusy = true;
      _activeExplainSeq = reqSeq;
      _aiExplainNote = null;
      _aiExplainPeriodKey = targetPeriodKey;
    });

    final client = widget.httpClientFactory?.call();
    try {
      final reply = await AiClient.explainLocalReview(
        config: aiConfig,
        payload: confirmedPayload,
        client: client,
      );
      if (!mounted || _activeExplainSeq != reqSeq) return;
      setState(() {
        _aiExplanation = reply.trim();
        _aiExplainNote = null;
        _aiExplainPeriodKey = targetPeriodKey;
      });
    } on TimeoutException {
      if (!mounted || _activeExplainSeq != reqSeq) return;
      setState(() {
        _aiExplainNote = 'AI 请求超时，本地复盘结果未变化。';
        _aiExplainPeriodKey = targetPeriodKey;
      });
    } on SocketException {
      if (!mounted || _activeExplainSeq != reqSeq) return;
      setState(() {
        _aiExplainNote = '当前无法连接网络，已保留本地复盘结果。';
        _aiExplainPeriodKey = targetPeriodKey;
      });
    } catch (e) {
      if (!mounted || _activeExplainSeq != reqSeq) return;
      final isTimeout = e.toString().contains('TimeoutException');
      setState(() {
        _aiExplainNote = isTimeout
            ? 'AI 请求超时，本地复盘结果未变化。'
            : 'AI 解释暂不可用，已保留本地复盘结果。';
        _aiExplainPeriodKey = targetPeriodKey;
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
      backgroundColor: kCanvas,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final sorted = [...items]
          ..sort((a, b) {
            final dc = b.occurredDate.compareTo(a.occurredDate);
            if (dc != 0) return dc;
            return b.occurredAt.compareTo(a.occurredAt);
          });
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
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
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (sorted.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          emptyHint ?? '暂无对应原始记录',
                          style: TextStyle(fontSize: 13, color: kMuted),
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: sorted.length,
                        separatorBuilder: (_, _) => Divider(height: 1, color: kHairline),
                        itemBuilder: (_, idx) {
                          final entry = sorted[idx];
                          final metric = entry.kind == EntryKinds.meal
                              ? (entry.knownKcal != null
                                  ? '${entry.knownKcal} kcal'
                                  : '热量未填写')
                              : entry.kind == EntryKinds.workout
                                  ? '${entry.activeKcal} kcal'
                                  : entry.kind == EntryKinds.weight && entry.jin != null
                                      ? formatWeight(entry.jin!)
                                      : '随记';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(
                              entry.summary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: kInk,
                              ),
                            ),
                            subtitle: Text(
                              '${entry.occurredDate} · $metric',
                              style: TextStyle(
                                fontSize: 12,
                                color: kMuted,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                            trailing: Icon(Icons.chevron_right_rounded, size: 18, color: kMuted),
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
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final period = _activePeriod;
    final report = LocalReviewService.buildReport(
      period: period,
      entries: widget.entries,
      profile: widget.profile,
      closedDietDays: widget.closedDietDays,
      reopenedDietDays: widget.reopenedDietDays,
      bodyTags: widget.bodyTags,
      dailyWeather: widget.dailyWeather,
    );
    final entryById = {for (final e in widget.entries) e.id: e};
    List<EntryItem> resolveIds(List<int> ids) =>
        ids.map((id) => entryById[id]).whereType<EntryItem>().toList();

    final canStepForward = period.shift(1, _today) != null;
    final showExplainForCurrent = _aiExplainPeriodKey == _periodKey;

    return Container(
      key: const ValueKey('local-review-panel'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header + collapse toggle
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: kEmeraldAccent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '本地复盘（离线可用）',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: kInk,
                  ),
                ),
              ),
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    _expanded ? '收起' : '展开',
                    style: TextStyle(fontSize: 12, color: kSub),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Period selector
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final k in ReviewPeriodKind.values)
                ChoiceChip(
                  key: ValueKey('review-period-${k.name}'),
                  label: Text(k.label, style: const TextStyle(fontSize: 12)),
                  selected: _kind == k,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (_) => _selectKind(k),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Date range + coverage (always first per D16-01)
          Row(
            children: [
              InkWell(
                onTap: () => _shiftPeriod(-1),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(Icons.chevron_left_rounded, size: 18, color: kSub),
                ),
              ),
              Expanded(
                child: Text(
                  period.displayLabel,
                  key: const ValueKey('local-review-range'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: kInk,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
              InkWell(
                onTap: canStepForward ? () => _shiftPeriod(1) : null,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: canStepForward ? kSub : kHairline,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              report.coverageHeadline,
              key: const ValueKey('local-review-coverage'),
              style: TextStyle(
                fontSize: 12,
                color: kSub,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),

          if (_expanded) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: kHairline),
            const SizedBox(height: 10),

            // 1. Diet & Budget
            _reviewRow(
              label: '饮食与预算',
              value: '完整日均 ${report.avgIntakeText}'
                  ' · 预算内 ${report.withinBudgetText}',
              meta: '完整日样本 ${report.dietSummary.completedDays} 天'
                  ' · 有预算样本 ${report.dietSummary.completedWithBudgetDays} 天'
                  '${report.usesCurrentBudgetSetting ? '（按当前设置回算）' : ''}',
              onTap: () => _openDrillDownSheet(
                title: '饮食记录 · ${period.shortRangeLabel}',
                items: resolveIds(
                  report.days.expand((d) => d.mealEntryIds).toList(),
                ),
              ),
            ),
            const SizedBox(height: 8),

            // 2. Morning weight
            _reviewRow(
              label: '晨重样本',
              value: report.weightStats.hasData
                  ? '均值 ${formatWeight(report.weightStats.averageJin!)}（${report.weightStats.sampleDays} 天）'
                  : '暂无可比较数据',
              meta: report.weightStats.windowDeltaJin != null
                  ? '较前7日窗口 ${report.weightStats.windowDeltaJin! > 0 ? '+' : ''}${formatWeight(report.weightStats.windowDeltaJin!)}'
                      '（近7日 ${report.weightStats.currentWindowDays}/7，前7日 ${report.weightStats.previousWindowDays}/7）'
                  : '样本不足时不外推速率或精确达标日',
              onTap: () => _openDrillDownSheet(
                title: '晨重记录 · ${period.shortRangeLabel}',
                items: resolveIds(report.weightStats.entryIds),
              ),
            ),
            const SizedBox(height: 8),

            // 3. Workout
            _reviewRow(
              label: '运动记录',
              value: report.workoutStats.hasData
                  ? '${report.workoutStats.sessionCount} 次 / ${report.workoutStats.activeDays} 天 · ${formatCommaInt(report.workoutStats.totalActiveKcal)} kcal'
                  : '暂无可比较数据',
              meta: report.workoutStats.hasData
                  ? [
                      if (report.workoutStats.totalDistanceKm > 0)
                        '距离 ${report.workoutStats.totalDistanceKm.toStringAsFixed(1)} km',
                      if (report.workoutStats.avgHr != null)
                        '均心率 ${report.workoutStats.avgHr} bpm',
                      '不因饮食未记而排除运动',
                    ].join(' · ')
                  : '本周期无已确认运动记录',
              onTap: () => _openDrillDownSheet(
                title: '运动记录 · ${period.shortRangeLabel}',
                items: resolveIds(report.workoutStats.entryIds),
              ),
            ),
            const SizedBox(height: 8),

            // 4. Nutrition
            Text(
              '营养素（仅统计完整且数据已知日）',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kSub),
            ),
            const SizedBox(height: 4),
            for (final n in [report.proteinStats, report.carbsStats, report.fatStats])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 46,
                      child: Text(n.label, style: TextStyle(fontSize: 12, color: kMuted)),
                    ),
                    Expanded(
                      child: Text(
                        '${n.averageText} · 样本 ${n.completeDays} 天 · ${n.goalText}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: kInk,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Food sources (D15 labels)
            if (report.foodSourceCounts.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final e in report.foodSourceCounts.entries)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: kCanvas,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: kHairline),
                      ),
                      child: Text(
                        '${e.key} ${e.value}',
                        style: TextStyle(fontSize: 11, color: kSub),
                      ),
                    ),
                ],
              ),
            ],

            // Drill-down date chips
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final d in report.days.where((day) => day.entryIds.isNotEmpty).take(10))
                  ActionChip(
                    key: ValueKey('review-date-${d.date}'),
                    label: Text(
                      '${d.date.substring(5)} (${d.entryIds.length})',
                      style: const TextStyle(fontSize: 11),
                    ),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onPressed: () => _openDrillDownSheet(
                      title: '${d.date} 原始记录',
                      items: resolveIds(d.entryIds),
                    ),
                  ),
              ],
            ),

            // 5. Life background (D16-02)
            if (report.adjacentObservations.isNotEmpty ||
                report.lifeContext.isNotEmpty) ...[
              const SizedBox(height: 10),
              Divider(height: 1, color: kHairline),
              const SizedBox(height: 8),
              Text(
                '生活背景（仅并列事实，不代表因果）',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kSub),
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
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '• ${obs.text}',
                      style: TextStyle(fontSize: 11.5, height: 1.45, color: kInk),
                    ),
                  ),
                ),
              if (report.adjacentObservations.isEmpty)
                for (final item in report.lifeContext.take(4))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '• ${item.date.substring(5)}：${item.fact}',
                      style: TextStyle(fontSize: 11.5, height: 1.45, color: kInk),
                    ),
                  ),
            ],

            // 6. Optional single action
            if (report.optionalAction != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: kCanvas,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kHairline),
                ),
                child: Text(
                  '可选行动：${report.optionalAction!}',
                  key: const ValueKey('local-review-action'),
                  style: TextStyle(fontSize: 12, height: 1.45, color: kSub),
                ),
              ),
            ],

            // 7. Optional AI explain button (never auto-runs)
            const SizedBox(height: 10),
            Row(
              children: [
                if (_aiBusy)
                  OutlinedButton.icon(
                    onPressed: _cancelExplain,
                    icon: const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 1.8),
                    ),
                    label: const Text('取消 AI 解释', style: TextStyle(fontSize: 12)),
                  )
                else
                  OutlinedButton.icon(
                    key: const ValueKey('btn-ai-explain'),
                    onPressed: () => _openAiExplain(report),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kInk,
                      side: BorderSide(color: kHairline),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.privacy_tip_outlined, size: 15),
                    label: const Text('让 AI 解释（可选）', style: TextStyle(fontSize: 12)),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'AI 不参与统计计算',
                    style: TextStyle(fontSize: 11, color: kMuted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),

            if (showExplainForCurrent && _aiExplainNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _aiExplainNote!,
                  style: TextStyle(fontSize: 11.5, color: kMuted),
                ),
              ),
            if (showExplainForCurrent &&
                _aiExplanation != null &&
                _aiExplanation!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kCanvas,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kHairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI 文字解释（不改动上方本地数字）',
                      style: TextStyle(fontSize: 11, color: kMuted),
                    ),
                    const SizedBox(height: 4),
                    MarkdownBubble(content: _aiExplanation!),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _reviewRow({
    required String label,
    required String value,
    required String meta,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: kCanvas,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kHairline),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(fontSize: 11.5, color: kMuted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: TextStyle(
                      fontSize: 11,
                      color: kSub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 17, color: kMuted),
          ],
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
    backgroundColor: kCanvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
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

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                  child: Column(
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
                      Text(
                        '联网发送确认',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: kInk,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '接收方：${payload.providerHost}（${payload.providerModel}）',
                        style: TextStyle(fontSize: 12.5, color: kSub),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          FilterChip(
                            key: const ValueKey('scope-profile'),
                            label: const Text('画像', style: TextStyle(fontSize: 12)),
                            selected: scope.includeProfile,
                            onSelected: (v) =>
                                updateScope(scope.copyWith(includeProfile: v)),
                          ),
                          FilterChip(
                            key: const ValueKey('scope-history'),
                            label: const Text('历史', style: TextStyle(fontSize: 12)),
                            selected: scope.includeHistory,
                            onSelected: (v) =>
                                updateScope(scope.copyWith(includeHistory: v)),
                          ),
                          FilterChip(
                            key: const ValueKey('scope-state'),
                            label: const Text('状态', style: TextStyle(fontSize: 12)),
                            selected: scope.includeBodyState,
                            onSelected: (v) =>
                                updateScope(scope.copyWith(includeBodyState: v)),
                          ),
                          FilterChip(
                            key: const ValueKey('scope-notes'),
                            label: const Text('随记', style: TextStyle(fontSize: 12)),
                            selected: scope.includeNotes,
                            onSelected: (v) =>
                                updateScope(scope.copyWith(includeNotes: v)),
                          ),
                          FilterChip(
                            key: const ValueKey('scope-weather'),
                            label: const Text('天气', style: TextStyle(fontSize: 12)),
                            selected: scope.includeWeather,
                            onSelected: (v) =>
                                updateScope(scope.copyWith(includeWeather: v)),
                          ),
                          FilterChip(
                            key: const ValueKey('scope-images'),
                            label: const Text('图片', style: TextStyle(fontSize: 12)),
                            selected: scope.includeImages,
                            onSelected: (v) =>
                                updateScope(scope.copyWith(includeImages: v)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '实际发送预览（关闭的类别不会出现在请求或附件中）',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kSub),
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: kSurface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: kHairline),
                          ),
                          child: SingleChildScrollView(
                            child: SelectableText(
                              payload.previewText,
                              key: const ValueKey('ai-send-preview-text'),
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.5,
                                color: kInk,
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
                              onPressed: () async {
                                await db.setNetworkConsent(consentScope, false);
                                if (ctx.mounted) Navigator.pop(ctx, null);
                              },
                              child: const Text('暂不发送'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: kInk),
                              onPressed: snap.connectionState == ConnectionState.waiting
                                  ? null
                                  : () async {
                                      await db.setNetworkConsent(consentScope, true);
                                      if (ctx.mounted) Navigator.pop(ctx, payload);
                                    },
                              child: Text('同意并发送', style: TextStyle(color: kOnInk)),
                            ),
                          ),
                        ],
                      ),
                    ],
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
    builder: (ctx) => AlertDialog(
      title: Text(
        '确认 AI 变更（共 ${proposal.affectedCount} 项）',
        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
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
            separatorBuilder: (_, _) => Divider(height: 14, color: kHairline),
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
                      color: kInk,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text('变更前：${item.beforeSummary}', style: TextStyle(fontSize: 11.5, color: kSub)),
                  Text('变更后：${item.afterSummary}', style: TextStyle(fontSize: 11.5, color: kInk)),
                  Text('差值：${item.diffText}', style: TextStyle(fontSize: 11.5, color: kAmberAccent)),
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
          child: const Text('拒绝'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: kInk),
          onPressed: () {
            if (tapped) return;
            tapped = true;
            Navigator.pop(ctx, true);
          },
          child: Text('确认执行', style: TextStyle(color: kOnInk)),
        ),
      ],
    ),
  );
  return result == true;
}
