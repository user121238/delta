import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../data/app_db.dart';
import '../../data/daily_poems.dart';
import '../../data/food_catalog.dart';
import '../../data/media_store.dart';
import '../../data/solar_terms.dart';
import '../../models/delta_models.dart';
import '../../models/voice_persona.dart';
import '../../services/ai_client.dart';
import '../entry_detail_page.dart';
import '../saved_meals_page.dart';
import '../timeline/month_calendar_overlay.dart';
import '../timeline/record_composer_sheet.dart';
import '../timeline/timeline_models.dart';
import '../timeline/weather_sheet.dart';
import '../widgets/network_consent.dart';
import '../widgets/offline_food_sheet.dart';
import '../widgets/shared_widgets.dart';

class LiteTodayPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final List<EntryItem> entries;
  final UserProfile profile;
  final Map<String, List<String>> bodyTags;
  final List<String> bodyTagOptions;
  final Future<void> Function(String date, String tag)? onToggleBodyTag;
  final Map<String, DailyWeather> dailyWeather;
  final bool dailyPoemEnabled;
  final Set<String> closedDietDays;
  final Set<String> reopenedDietDays;
  final String selectedDate;
  final ValueChanged<String> onSelectDate;
  final DateTime calendarMonth;
  final ValueChanged<DateTime> onChangeCalendarMonth;
  final VoiceStyle voiceStyle;
  final ValueChanged<VoiceStyle> onVoiceStyleChanged;
  final VoidCallback onOpenAsk;
  final Future<void> Function() onRefresh;
  final void Function(String message) onToast;
  final FoodCatalogData? foodCatalog;
  final String Function()? todayProvider;
  final http.Client Function()? httpClientFactory;

  const LiteTodayPage({
    super.key,
    required this.db,
    required this.media,
    required this.entries,
    required this.profile,
    required this.bodyTags,
    required this.bodyTagOptions,
    this.onToggleBodyTag,
    required this.dailyWeather,
    required this.dailyPoemEnabled,
    this.closedDietDays = const {},
    this.reopenedDietDays = const {},
    required this.selectedDate,
    required this.onSelectDate,
    required this.calendarMonth,
    required this.onChangeCalendarMonth,
    required this.voiceStyle,
    required this.onVoiceStyleChanged,
    required this.onOpenAsk,
    required this.onRefresh,
    required this.onToast,
    this.foodCatalog,
    this.todayProvider,
    this.httpClientFactory,
  });

  @override
  State<LiteTodayPage> createState() => _LiteTodayPageState();
}

class _LiteTodayPageState extends State<LiteTodayPage> {
  bool _poemExpanded = false;
  String? _quickParsingText;
  int _quickParseToken = 0;
  http.Client? _quickClient;
  DailyPoem? _cachedPoem;
  String? _cachedPoemDate;

  String get _todayIso => widget.todayProvider?.call() ?? localTodayIso();

  @override
  void initState() {
    super.initState();
    _loadPoemIfNeeded();
  }

  @override
  void didUpdateWidget(covariant LiteTodayPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedDate != widget.selectedDate) {
      _poemExpanded = false;
      _loadPoemIfNeeded();
    }
  }

  @override
  void dispose() {
    _quickParseToken++;
    _quickClient?.close();
    _quickClient = null;
    super.dispose();
  }

  Future<void> _loadPoemIfNeeded() async {
    if (!widget.dailyPoemEnabled) return;
    final date = widget.selectedDate;
    if (_cachedPoemDate == date) return;
    final cached = await widget.db.getCachedDailyPoem(date);
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _cachedPoemDate = date;
        _cachedPoem = cached;
      });
      return;
    }
    if (date == _todayIso && getSolarTermForIsoDate(date) == null) {
      final allowed =
          await widget.db.getNetworkConsent(NetworkConsentScopes.onlinePoem);
      if (allowed != true) return;
      final client = widget.httpClientFactory?.call();
      unawaited(
        fetchOnlineDailyPoem(client: client).then((poem) async {
          client?.close();
          if (poem == null) return;
          await widget.db.saveCachedDailyPoem(date, poem);
          if (mounted && widget.selectedDate == date) {
            setState(() {
              _cachedPoemDate = date;
              _cachedPoem = poem;
            });
          }
        }),
      );
    }
  }

  double? _latestWeightJinBefore(String date) {
    final sorted = widget.entries
        .where((e) =>
            e.kind == EntryKinds.weight &&
            e.status == EntryStatuses.confirmed &&
            e.jin != null &&
            e.jin! > 0 &&
            e.occurredDate.compareTo(date) <= 0)
        .toList()
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    return sorted.isEmpty ? null : sorted.first.jin;
  }

  String _shortDate(String iso) {
    if (iso.length < 10) return iso;
    final mm = int.tryParse(iso.substring(5, 7)) ?? 0;
    final dd = int.tryParse(iso.substring(8, 10)) ?? 0;
    return '$mm月$dd日';
  }

  String _weekdayLabel(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return names[dt.weekday - 1];
  }

  Future<void> _openCalendar() async {
    final rollups = computeDailyRollups(
      widget.entries,
      profile: widget.profile,
      closedDietDays: widget.closedDietDays,
      reopenedDietDays: widget.reopenedDietDays,
    );
    await showMonthCalendarSheet(
      context: context,
      initialMonth: widget.calendarMonth,
      rollups: rollups,
      dailyWeather: widget.dailyWeather,
      initialSelectedDate: widget.selectedDate,
      today: localTodayIso(),
      profile: widget.profile,
      onChangeCalendarMonth: widget.onChangeCalendarMonth,
      onSelectDate: widget.onSelectDate,
    );
  }

  Future<void> _openWeather() async {
    final date = widget.selectedDate;
    final existing = widget.dailyWeather[date] ??
        DailyWeather(
          date: date,
          condition: WeatherConditions.cloudy,
          label: '多云',
          updatedAt: DateTime.now().toIso8601String(),
        );
    final res = await showWeatherEditSheet(
      context: context,
      dateKey: date,
      existing: existing,
    );
    if (res == null || !mounted) return;
    if (res.cleared) {
      await widget.db.deleteDailyWeather(date);
      await widget.onRefresh();
      widget.onToast('已清除当日天气');
    } else if (res.weather != null) {
      await widget.db.upsertDailyWeather(res.weather!);
      await widget.onRefresh();
      widget.onToast('已更新天气：${res.weather!.displayText}');
    }
  }

  Future<void> _confirmDraft(EntryItem entry) async {
    final persona = VoicePersona(widget.voiceStyle);
    await widget.db.confirmDrafts(ids: [entry.id]);
    await widget.onRefresh();
    if (mounted) {
      widget.onToast(persona.toastConfirm(entry.summary));
    }
  }

  Future<void> _openBudgetSheet(
    DayRollup rollup,
    DailyEnergySummary energy,
  ) async {
    final date = widget.selectedDate;
    final localTags = List<String>.from(widget.bodyTags[date] ?? const <String>[]);
    await showDeltaBottomSheet<void>(
      context: context,
      isScrollControlled: false,
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final palette = DeltaPalette.of(sheetCtx);
          final options = <String>{...widget.bodyTagOptions, ...localTags}.toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '今天的能量与状态',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '平时不必盯着看，想核对数字或打卡状态时点开就好',
                style: TextStyle(fontSize: 12, color: palette.sub),
              ),
              const SizedBox(height: 14),
              _kv(
                palette,
                '基础每日预算',
                energy.baseBudgetKcal == null
                    ? '待确认'
                    : '${formatCommaInt(energy.baseBudgetKcal!)} kcal',
              ),
              _kv(
                palette,
                '运动加成 (${(widget.profile.exerciseBonusRatio * 100).round()}%)',
                energy.exerciseBonusKcal == null
                    ? '待确认'
                    : '+${formatCommaInt(energy.exerciseBonusKcal!)} kcal',
              ),
              _kv(
                palette,
                '有效预算 / 已记小计',
                '${energy.effectiveBudgetKcal == null ? '待确认' : '${formatCommaInt(energy.effectiveBudgetKcal!)} kcal'} / '
                    '${energy.hasConfirmedMeal ? '${formatCommaInt(energy.intakeKcal)} kcal' : '未记录'}',
              ),
              _kv(
                palette,
                '剩余额度',
                !energy.hasConfirmedMeal
                    ? '未记录饮食'
                    : energy.hasUnknownMealEnergy
                        ? '热量待补充，不计算剩余'
                        : energy.remainingKcal == null
                            ? '预算待确认，不计算剩余'
                            : energy.remainingKcal! < 0
                                ? '超出 ${formatCommaInt(energy.remainingKcal!.abs())} kcal'
                                : '剩余 ${formatCommaInt(energy.remainingKcal!)} kcal',
              ),
              if (energy.hasConfirmedMeal)
                Text(
                  '按已记内容估算${date != localTodayIso() ? ' · 按当前设置回算' : ''}',
                  style: TextStyle(fontSize: 11.5, color: palette.muted),
                ),
              _kv(
                palette,
                '蛋白 / 碳水 / 脂肪',
                _formatDayMacrosText(rollup, energy),
              ),
              const SizedBox(height: 16),
              Text(
                '今日身体状态',
                style: TextStyle(fontSize: 12, color: palette.sub),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final tag in options)
                    ChoiceChip(
                      label: Text(tag),
                      selected: localTags.contains(tag),
                      onSelected: (_) async {
                        setSheetState(() {
                          if (localTags.contains(tag)) {
                            localTags.remove(tag);
                          } else {
                            localTags.add(tag);
                          }
                        });
                        await widget.onToggleBodyTag?.call(date, tag);
                      },
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openEntryDetailSheet(EntryItem entry) async {
    final persona = VoicePersona(widget.voiceStyle);
    final knownKcal = entry.knownKcal;
    final remark = persona.entryRemark(
      entry,
      exerciseBonusRatio: widget.profile.exerciseBonusRatio,
    );
    await showDeltaBottomSheet<void>(
      context: context,
      isScrollControlled: false,
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.summary.trim().isNotEmpty ? entry.summary : entry.rawText,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${entry.occurredDate} ${entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : ''}',
              style: TextStyle(
                fontSize: 12,
                color: palette.sub,
                fontFeatures: kTabularFigures,
              ),
            ),
            if (remark.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  remark,
                  style: TextStyle(fontSize: 13.5, height: 1.55, color: palette.ink),
                ),
              ),
            ],
            if (entry.kind == EntryKinds.meal &&
                entry.status != EntryStatuses.pendingAi) ...[
              const SizedBox(height: 10),
              _kv(
                palette,
                '估算热量',
                knownKcal == null
                    ? '待补充${entry.isHalved ? ' (÷2)' : ''}'
                    : '${formatCommaInt(knownKcal)} kcal${entry.isHalved ? ' (÷2)' : ''}',
              ),
              _kv(
                palette,
                '蛋白 / 碳水 / 脂肪',
                '${entry.proteinG.round()}g · ${entry.carbsG.round()}g · ${entry.fatG.round()}g',
              ),
              const SizedBox(height: 12),
              if (entry.status == EntryStatuses.confirmed) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final saved = await showSaveAsSavedMealSheet(
                        context: context,
                        db: widget.db,
                        entry: entry,
                      );
                      if (saved != null && mounted) {
                        widget.onToast('已保存为常用餐「${saved.name}」');
                      }
                    },
                    icon: const Icon(Icons.restaurant_menu_rounded, size: 16),
                    label: const Text('存为常用餐'),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        final updated = await widget.db.toggleHalveMeal(entry.id);
                        await widget.onRefresh();
                        if (mounted && updated != null) {
                          widget.onToast(persona.toastHalve(updated.isHalved));
                        }
                      },
                      child: Text(entry.isHalved ? '恢复整份' : '两人分吃 ÷2'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: knownKcal == null
                          ? null
                          : () async {
                              Navigator.pop(ctx);
                              final name = entry.summary.trim().isNotEmpty
                                  ? entry.summary.trim()
                                  : '常用餐食';
                              await widget.db.upsertCalibratedFood(
                                CalibratedFood(
                                  id: '',
                                  name: name,
                                  portion: '1份',
                                  kcal: knownKcal.toDouble(),
                                  protein: entry.proteinG,
                                  carbs: entry.carbsG,
                                  fat: entry.fatG,
                                  note: '轻量版记住',
                                  updatedAt: DateTime.now().toIso8601String(),
                                ),
                              );
                              widget.onToast(persona.toastCalibrated(name));
                            },
                      child: const Text('记住这道菜'),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                if (entry.status == EntryStatuses.pendingAi) ...[
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _retryPendingEntry(entry);
                      },
                      style: FilledButton.styleFrom(backgroundColor: palette.ink),
                      child: Text('重新整理', style: TextStyle(color: palette.onInk)),
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else if (entry.status == EntryStatuses.draft) ...[
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _confirmDraft(entry);
                      },
                      style: FilledButton.styleFrom(backgroundColor: palette.ink),
                      child: Text('确认记入', style: TextStyle(color: palette.onInk)),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => EntryDetailPage(
                            db: widget.db,
                            media: widget.media,
                            initialEntry: entry,
                            fallbackWeightJin: _latestWeightJinBefore(entry.occurredDate),
                            onChanged: widget.onRefresh,
                          ),
                        ),
                      );
                    },
                    child: const Text('完整详情'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '移入回收站',
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final deleted = await widget.db.deleteEntry(entry.id);
                    if (!deleted) return;
                    await widget.onRefresh();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(persona.toastDeleted(entry.summary)),
                        action: SnackBarAction(
                          label: '撤销',
                          onPressed: () async {
                            await widget.db.restoreEntry(entry.id);
                            await widget.onRefresh();
                            if (mounted) widget.onToast(persona.toastUndo());
                          },
                        ),
                      ),
                    );
                  },
                  icon: Icon(Icons.delete_outline_rounded, color: palette.danger),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _openQuickCaptureSheet({required int? remainingKcal}) async {
    final palette = DeltaPalette.of(context);
    var openFullComposerAfter = false;
    final savedText = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: palette.canvas,
      barrierColor: Colors.black.withValues(alpha: 0.24),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => _QuickCaptureBar(
        voiceLabel: widget.voiceStyle.label,
        onOpenFullComposer: () {
          openFullComposerAfter = true;
          Navigator.pop(ctx);
        },
      ),
    );
    if (openFullComposerAfter && mounted) {
      await _openFullComposer();
      return;
    }
    if (savedText == null || savedText.trim().isEmpty || !mounted) return;
    await _handleQuickCapture(savedText.trim(), remainingKcal: remainingKcal);
  }

  Future<void> _handleQuickCapture(
    String text, {
    required int? remainingKcal,
  }) async {
    if (_quickParsingText != null) {
      widget.onToast('稍等，上一句还在整理');
      return;
    }
    final persona = VoicePersona(widget.voiceStyle);
    final now = DateTime.now();
    final hhmm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final targetDate = widget.selectedDate.compareTo(_todayIso) <= 0
        ? widget.selectedDate
        : _todayIso;
    final guessed = AiClient.guessSimpleEntry(text, weightUnit: weightUnitLabel);
    final isWeight = guessed.kind == EntryKinds.weight;
    if (isWeight && !await confirmQuickWeight(context, guessed.payload)) return;
    if (!mounted) return;
    final aiConfig = await widget.db.getAiConfig();
    final route = aiConfig.resolveRoute(false);
    final hasAi = route.apiKey.trim().isNotEmpty;

    if (isWeight) {
      await widget.db.insertEntry(
        occurredDate: targetDate,
        occurredAt: '$targetDate $hhmm:00',
        kind: guessed.kind,
        rawText: text,
        mediaUrls: const [],
        summary: guessed.summary,
        payload: guessed.payload,
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await widget.onRefresh();
      if (mounted) widget.onToast('体重已保存');
      return;
    }

    if (!hasAi) {
      await _handleOfflineFoodCapture(
        text: text,
        targetDate: targetDate,
        hhmm: hhmm,
        guessed: guessed,
      );
      return;
    }

    if (!mounted) return;
    final consentOk = await ensureAiNetworkConsent(
      context,
      db: widget.db,
      config: aiConfig,
      imageCount: 0,
      textDataCategories: '输入的文字、当前画像与近期记录摘要',
      imageDataCategories: '输入的文字、附加图片与近期记录摘要',
    );
    if (!consentOk || !mounted) return;

    final placeholder = await widget.db.insertEntry(
      occurredDate: targetDate,
      occurredAt: '$targetDate $hhmm:00',
      kind: guessed.kind,
      rawText: text,
      mediaUrls: const [],
      summary: guessed.summary,
      payload: guessed.payload,
      aiComment: '',
      status: EntryStatuses.pendingAi,
    );
    await widget.onRefresh();
    final preview = text.length <= 12 ? text : '${text.substring(0, 12)}…';
    final client = widget.httpClientFactory?.call() ?? http.Client();
    final token = ++_quickParseToken;
    _quickClient?.close();
    _quickClient = client;
    if (mounted) {
      setState(() => _quickParsingText = '正在整理「$preview」…');
    }

    try {
      final snapshot = await widget.db.buildDynamicContextSnapshot(
        targetDate,
        queryHint: text,
      );
      final parsed = await AiClient.parseTimelineLog(
        config: aiConfig,
        snapshot: snapshot,
        defaultDate: targetDate,
        rawText: text,
        voiceToneInstruction: widget.voiceStyle.aiToneInstruction,
        timeout: const Duration(seconds: 20),
        client: client,
        onProgress: (msg) {
          if (mounted && token == _quickParseToken) {
            setState(() => _quickParsingText = msg);
          }
        },
      );
      if (!mounted || token != _quickParseToken) return;
      if (parsed.entries.isNotEmpty) {
        await AiClient.applyPendingAiRetry(
          db: widget.db,
          pendingItem: placeholder,
          items: parsed.entries,
          expectedUpdatedAt: placeholder.updatedAt,
        );
      } else {
        final reply = parsed.reply.trim();
        await widget.db.updateEntry(
          placeholder.id,
          occurredDate: targetDate,
          occurredAt: placeholder.occurredAt,
          kind: guessed.kind,
          summary: guessed.summary,
          payload: guessed.payload,
          aiComment: reply.isNotEmpty ? reply : '已按原话记下。',
          status: EntryStatuses.confirmed,
          mediaUrls: const [],
        );
      }
      await widget.onRefresh();
      if (mounted) {
        final reply = parsed.reply.trim();
        widget.onToast(
          reply.isNotEmpty
              ? reply
              : persona.captureReaction(
                  VoicePersona.classifyTextKind(text),
                  remainingKcal: remainingKcal,
                  date: targetDate,
                  draft: parsed.entries.isNotEmpty,
                ),
        );
      }
    } catch (e) {
      if (!mounted || token != _quickParseToken) return;
      debugPrint('[LiteQuickCapture] parse failed: $e');
      await widget.onRefresh();
      if (mounted && token == _quickParseToken) {
        widget.onToast(
          _isQuickNetworkError(e)
              ? persona.toastQuickUnreachable()
              : persona.toastQuickPending(),
        );
      }
    } finally {
      if (identical(_quickClient, client)) _quickClient = null;
      client.close();
      if (mounted && token == _quickParseToken) {
        setState(() => _quickParsingText = null);
      }
    }
  }

  bool _isQuickNetworkError(Object e) {
    final raw = e.toString();
    return e is TimeoutException ||
        e is SocketException ||
        e is HandshakeException ||
        e is http.ClientException ||
        raw.contains('SocketException') ||
        raw.contains('TimeoutException') ||
        raw.contains('HandshakeException') ||
        raw.contains('CERTIFICATE_VERIFY_FAILED') ||
        raw.contains('Connection timed out') ||
        raw.contains('Connection refused') ||
        raw.contains('Failed host lookup');
  }

  void _cancelQuickParsing() {
    _quickParseToken++;
    _quickClient?.close();
    _quickClient = null;
    if (mounted) {
      setState(() => _quickParsingText = null);
    }
  }

  Future<void> _handleOfflineFoodCapture({
    required String text,
    required String targetDate,
    required String hhmm,
    required ({String kind, String summary, Map<String, dynamic> payload}) guessed,
  }) async {
    final calibrated = await widget.db.listCalibratedFoods();
    FoodCatalogData? catalog = widget.foodCatalog;
    if (catalog == null) {
      try {
        catalog = await FoodCatalog.load();
      } catch (_) {
        catalog = null;
      }
    }
    final candidates = FoodCatalog.matchOfflineCandidates(
      rawText: text,
      calibratedFoods: calibrated,
      catalog: catalog,
    );

    if (candidates.isEmpty) {
      await widget.db.insertEntry(
        occurredDate: targetDate,
        occurredAt: '$targetDate $hhmm:00',
        kind: EntryKinds.note,
        rawText: text,
        mediaUrls: const [],
        summary: guessed.summary,
        payload: const {},
        aiComment: '未配置 AI 且未匹配到食物，已保存为随记，未计入热量。',
        status: EntryStatuses.confirmed,
      );
      await widget.onRefresh();
      if (mounted) widget.onToast('已保存为随记，未计入热量');
      return;
    }

    if (!mounted) return;
    final decision = await showOfflineFoodCandidateSheet(
      context,
      rawText: text,
      targetDate: targetDate,
      candidates: candidates,
    );
    if (decision == null || !mounted) return;

    if (decision is OfflineFoodKeepNoteOnly) {
      await widget.db.insertEntry(
        occurredDate: targetDate,
        occurredAt: '$targetDate $hhmm:00',
        kind: EntryKinds.note,
        rawText: text,
        mediaUrls: const [],
        summary: guessed.summary,
        payload: const {},
        aiComment: '仅存原话，未计入热量。',
        status: EntryStatuses.confirmed,
      );
      await widget.onRefresh();
      if (mounted) widget.onToast('已保存为随记，未计入热量');
      return;
    }

    if (decision is OfflineFoodConfirmed) {
      await widget.db.insertEntry(
        occurredDate: targetDate,
        occurredAt: '$targetDate $hhmm:00',
        kind: EntryKinds.meal,
        rawText: text,
        mediaUrls: const [],
        summary: decision.summary,
        payload: decision.payload,
        aiComment: decision.aiComment,
        status: EntryStatuses.confirmed,
      );
      await widget.onRefresh();
      if (mounted) widget.onToast('已记入「${decision.summary}」（${decision.candidate.sourceLabel}）');
    }
  }

  String _formatDayMacrosText(DayRollup rollup, DailyEnergySummary energy) {
    if (!energy.hasConfirmedMeal) return '未记录';
    final dayMeals = widget.entries
        .where((e) =>
            e.occurredDate == energy.date &&
            e.status == EntryStatuses.confirmed &&
            e.kind == EntryKinds.meal)
        .toList();
    String fmt(double? Function(EntryItem) getter) {
      var sum = 0.0;
      var anyKnown = false;
      var anyUnknown = false;
      for (final m in dayMeals) {
        final v = getter(m);
        if (v == null) {
          anyUnknown = true;
        } else {
          anyKnown = true;
          sum += v;
        }
      }
      if (!anyKnown) return '待补充';
      final n = sum == sum.roundToDouble() ? '${sum.round()}g' : '${sum.toStringAsFixed(1)}g';
      return anyUnknown ? '已记 $n*' : n;
    }

    return '${fmt((e) => e.knownProteinG)} · ${fmt((e) => e.knownCarbsG)} · ${fmt((e) => e.knownFatG)}';
  }

  Future<void> _retryPendingEntry(EntryItem entry) async {
    if (_quickParsingText != null) {
      widget.onToast('稍等，正在整理另一条');
      return;
    }
    final persona = VoicePersona(widget.voiceStyle);
    final aiConfig = await widget.db.getAiConfig();
    final route = aiConfig.resolveRoute(entry.mediaUrls.isNotEmpty);
    if (route.apiKey.trim().isEmpty) {
      widget.onToast('请先去设置里配置 AI 服务');
      return;
    }
    if (!mounted) return;
    final consentOk = await ensureAiNetworkConsent(
      context,
      db: widget.db,
      config: aiConfig,
      imageCount: entry.mediaUrls.length,
      textDataCategories: '待整理文字及近期记录摘要',
      imageDataCategories: '待整理文字、附加图片及近期记录摘要',
    );
    if (!consentOk || !mounted) return;
    final preview =
        entry.summary.trim().isEmpty ? '这条记录' : entry.summary.trim();
    final client = widget.httpClientFactory?.call() ?? http.Client();
    final token = ++_quickParseToken;
    _quickClient?.close();
    _quickClient = client;
    setState(() => _quickParsingText = '正在整理「$preview」…');

    try {
      final snapshot = await widget.db.buildDynamicContextSnapshot(
        entry.occurredDate,
        queryHint: entry.rawText,
      );
      final dataUrls = await widget.media.loadAsDataUrls(entry.mediaUrls);
      final parsed = await AiClient.parseTimelineLog(
        config: aiConfig,
        snapshot: snapshot,
        defaultDate: entry.occurredDate,
        rawText: entry.rawText,
        imageDataUrls: dataUrls,
        voiceToneInstruction: widget.voiceStyle.aiToneInstruction,
        timeout: const Duration(seconds: 20),
        client: client,
        onProgress: (msg) {
          if (mounted && token == _quickParseToken) {
            setState(() => _quickParsingText = msg);
          }
        },
      );
      if (!mounted || token != _quickParseToken) return;
      if (parsed.entries.isNotEmpty) {
        await AiClient.applyPendingAiRetry(
          db: widget.db,
          pendingItem: entry,
          items: parsed.entries,
          expectedUpdatedAt: entry.updatedAt,
        );
        await widget.onRefresh();
        if (mounted) {
          final reply = parsed.reply.trim();
          widget.onToast(
            reply.isNotEmpty ? reply : '${entry.occurredDate} · 草稿待确认，暂未计入。',
          );
        }
      } else {
        await widget.onRefresh();
        if (mounted) widget.onToast('没整理出有效内容，原话已保留');
      }
    } catch (e) {
      if (!mounted || token != _quickParseToken) return;
      debugPrint('[LiteQuickCapture] retry failed: $e');
      await widget.onRefresh();
      if (mounted && token == _quickParseToken) {
        widget.onToast(
          _isQuickNetworkError(e)
              ? persona.toastQuickUnreachable()
              : persona.toastQuickPending(),
        );
      }
    } finally {
      if (identical(_quickClient, client)) _quickClient = null;
      client.close();
      if (mounted && token == _quickParseToken) {
        setState(() => _quickParsingText = null);
      }
    }
  }

  Future<void> _openFullComposer() async {
    await showRecordComposerSheet(
      context: context,
      db: widget.db,
      media: widget.media,
      initialDate: widget.selectedDate,
      initialWeightJin: _latestWeightJinBefore(widget.selectedDate) ?? 140.0,
      onRefresh: widget.onRefresh,
      onToast: widget.onToast,
    );
  }

  Widget _kv(DeltaPalette palette, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.hairline)),
      ),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: 13.5, color: palette.sub)),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: palette.ink,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }

  Color _dotColorForKind(DeltaPalette palette, String kind) => switch (kind) {
        EntryKinds.meal => palette.amberAccent,
        EntryKinds.workout => palette.cobaltAccent,
        EntryKinds.weight => palette.indigoAccent,
        _ => palette.muted,
      };

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final persona = VoicePersona(widget.voiceStyle);
    final date = widget.selectedDate;
    final today = _todayIso;
    final isToday = date == today;

    final rollups = computeDailyRollups(
      widget.entries,
      profile: widget.profile,
      closedDietDays: widget.closedDietDays,
      reopenedDietDays: widget.reopenedDietDays,
    );
    final rollup = rollups[date] ?? const DayRollup();
    final energy = rollup.resolveEnergy(widget.profile);
    final dayEntries = widget.entries
        .where((e) => e.occurredDate == date)
        .toList()
      ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));

    final hasHighSodium = dayEntries.any(
      (e) =>
          e.status == EntryStatuses.confirmed &&
          e.kind == EntryKinds.meal &&
          e.isHighSodium,
    );
    final sleepEntry = dayEntries
        .where((e) => e.kind == EntryKinds.note && e.sleepHours != null && e.sleepHours! > 0)
        .firstOrNull;
    final effectiveBudget = energy.effectiveBudgetKcal;
    final remaining = energy.remainingKcal;
    final ratio = energy.hasConfirmedMeal &&
            effectiveBudget != null &&
            effectiveBudget > 0
        ? (energy.intakeKcal / effectiveBudget).clamp(0.0, 1.0)
        : 0.0;
    final weather = widget.dailyWeather[date];
    final solarTerm = getSolarTermForIsoDate(date);
    final poem = (solarTerm == null && _cachedPoemDate == date && _cachedPoem != null)
        ? _cachedPoem!
        : pickDailyPoem(date, weatherCondition: weather?.condition);

    final parts = persona.heroHeadlineParts(
      isToday: isToday,
      dateShortLabel: _shortDate(date),
      energy: energy,
      workout: rollup.workoutEntry,
      weather: weather,
    );
    final subline = persona.heroSubline(
      energy: energy,
      hasHighSodium: hasHighSodium,
      sleepHours: sleepEntry?.sleepHours,
      weightDeltaJin: rollup.weightDelta,
    );

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 106),
          children: [
            // Quiet top header
            Row(
              children: [
                InkWell(
                  onTap: _openCalendar,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                    child: Row(
                      children: [
                        Text(
                          _shortDate(date),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _weekdayLabel(date),
                          style: TextStyle(fontSize: 13, color: palette.muted),
                        ),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: palette.muted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (!isToday) ...[
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: () => widget.onSelectDate(today),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      '回今天',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: palette.amberAccent,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                InkWell(
                  onTap: _openWeather,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    child: Text(
                      weather != null ? weather.displayText : '天气',
                      style: TextStyle(fontSize: 12.5, color: palette.sub),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: widget.onOpenAsk,
                  tooltip: '顺便聊聊',
                  icon: Icon(
                    Icons.auto_awesome_outlined,
                    size: 19,
                    color: palette.ink,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 22),

            // Human narrative headline
            Text.rich(
              TextSpan(
                children: [
                  for (final seg in parts)
                    TextSpan(
                      text: seg.text,
                      style: TextStyle(
                        color: seg.isOver
                            ? palette.danger
                            : seg.isAccent
                                ? palette.amberAccent
                                : palette.ink,
                        fontWeight: (seg.isAccent || seg.isOver)
                            ? FontWeight.w700
                            : FontWeight.w600,
                      ),
                    ),
                ],
              ),
              style: const TextStyle(
                fontSize: 25,
                height: 1.42,
                letterSpacing: -0.4,
                fontFeatures: kTabularFigures,
              ),
            ),

            const SizedBox(height: 12),
            Text(
              subline,
              style: TextStyle(
                fontSize: 14,
                height: 1.65,
                color: palette.sub,
              ),
            ),

            // Single 4px breath bar
            const SizedBox(height: 22),
            InkWell(
              onTap: () => _openBudgetSheet(rollup, energy),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: Container(
                        height: 4,
                        width: double.infinity,
                        color: palette.surface,
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: ratio,
                          child: Container(
                          color: remaining != null && remaining < 0
                                ? palette.danger
                                : palette.amberAccent,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          energy.hasConfirmedMeal
                              ? energy.hasUnknownMealEnergy
                                  ? '已记小计 ${formatCommaInt(energy.intakeKcal)} kcal'
                                  : '已吃 ${formatCommaInt(energy.intakeKcal)} kcal'
                              : '尚未记录饮食',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.muted,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            !energy.hasConfirmedMeal
                                ? '不计算剩余额度'
                                : energy.hasUnknownMealEnergy
                                    ? '热量待补充 · 不计算剩余'
                                    : remaining == null
                                        ? '预算待确认 · 不计算剩余'
                                        : '有效预算 ${formatCommaInt(effectiveBudget!)} · '
                                            '${remaining < 0 ? '超出 ${formatCommaInt(remaining.abs())}' : '剩余 ${formatCommaInt(remaining)}'}',
                            textAlign: TextAlign.right,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.muted,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (energy.hasConfirmedMeal) ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '按已记内容估算${!isToday ? ' · 按当前设置回算' : ''}',
                          style: TextStyle(fontSize: 11, color: palette.muted),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 22),
            if (_quickParsingText != null) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: palette.amberAccent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _quickParsingText!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.sub,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _cancelQuickParsing,
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        '取消',
                        style: TextStyle(fontSize: 12, color: palette.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '今日痕迹',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.muted,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      energy.dietStatus.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: energy.isClosed ? palette.emeraldAccent : palette.sub,
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (energy.canCloseDiet)
                      TextButton(
                        key: ValueKey('lite-close-diet-$date'),
                        onPressed: () async {
                          final ok = await widget.db.closeDietDay(date);
                          await widget.onRefresh();
                          if (ok) widget.onToast('已收尾当日饮食记录');
                        },
                        style: TextButton.styleFrom(
                          minimumSize: Size.zero,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          '今天就这些了',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                      )
                    else if (energy.isClosed)
                      TextButton(
                        key: ValueKey('lite-reopen-diet-$date'),
                        onPressed: () async {
                          await widget.db.reopenDietDay(date);
                          await widget.onRefresh();
                          widget.onToast('已重新打开当日记录');
                        },
                        style: TextButton.styleFrom(
                          minimumSize: Size.zero,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          '重新打开',
                          style: TextStyle(fontSize: 11.5, color: palette.sub),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Text(
                      '${dayEntries.length} 条',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.muted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (energy.isReopened &&
                energy.dietStatus != DailyDietStatus.completed)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '记录已变更，请重新确认',
                  style: TextStyle(fontSize: 11.5, color: palette.amberAccent),
                ),
              ),
            const SizedBox(height: 4),

            if (dayEntries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 34),
                child: Center(
                  child: Text(
                    '今天还空着，点下面随便说一句就行',
                    style: TextStyle(fontSize: 13.5, color: palette.muted),
                  ),
                ),
              )
            else
              for (final entry in dayEntries)
                _buildEntryRow(palette, persona, entry),

            if (widget.dailyPoemEnabled) ...[
              const SizedBox(height: 36),
              InkWell(
                onTap: poem.hasFullText
                    ? () => setState(() => _poemExpanded = !_poemExpanded)
                    : null,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                  child: Column(
                    children: [
                      Text(
                        '“${poem.text}”',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.8,
                          color: palette.sub,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        solarTerm != null
                            ? '${poem.author} · ${solarTerm.name}'
                            : poem.author,
                        style: TextStyle(fontSize: 11.5, color: palette.muted),
                      ),
                      if (_poemExpanded && poem.hasFullText) ...[
                        const SizedBox(height: 12),
                        Divider(height: 1, color: palette.hairline),
                        const SizedBox(height: 12),
                        if (poem.title != null)
                          Text(
                            '《${poem.title}》',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                            ),
                          ),
                        const SizedBox(height: 4),
                        for (final line in poem.fullLines)
                          Text(
                            line,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.9,
                              color: line.contains(poem.text)
                                  ? palette.amberAccent
                                  : palette.sub,
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),

        // Bottom floating capture dock
        Positioned(
          left: 20,
          right: 20,
          bottom: 14,
          child: Row(
            children: [
              Expanded(
                child: Material(
                  color: palette.canvas,
                  elevation: 3,
                  shadowColor: Colors.black.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                  child: InkWell(
                    onTap: () => _openQuickCaptureSheet(remainingKcal: remaining),
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: palette.hairline),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.add_rounded, size: 19, color: palette.sub),
                          const SizedBox(width: 8),
                          Text(
                            '说一句话，记下此刻…',
                            style: TextStyle(fontSize: 14, color: palette.sub),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: palette.canvas,
                elevation: 2,
                shadowColor: Colors.black.withValues(alpha: 0.12),
                shape: const CircleBorder(),
                child: InkWell(
                  onTap: () async {
                    final created = await showSavedMealPickerSheet(
                      context: context,
                      db: widget.db,
                      targetDate: widget.selectedDate,
                      onRefresh: widget.onRefresh,
                    );
                    if (created != null && mounted) {
                      widget.onToast('已记入常用餐「${created.summary}」');
                    }
                  },
                  customBorder: const CircleBorder(),
                  child: Tooltip(
                    message: '常用餐',
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: palette.hairline),
                      ),
                      child: Icon(
                        Icons.restaurant_menu_rounded,
                        size: 20,
                        color: palette.ink,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: palette.amberAccent,
                elevation: 3,
                shadowColor: palette.amberAccent.withValues(alpha: 0.35),
                shape: const CircleBorder(),
                child: InkWell(
                  onTap: _openFullComposer,
                  customBorder: const CircleBorder(),
                  child: const SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(
                      Icons.camera_alt_outlined,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEntryRow(
    DeltaPalette palette,
    VoicePersona persona,
    EntryItem entry,
  ) {
    final hhmm =
        entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '--:--';
    final title = entry.summary.trim().isNotEmpty ? entry.summary.trim() : entry.rawText;
    final remark = persona.entryRemark(
      entry,
      exerciseBonusRatio: widget.profile.exerciseBonusRatio,
    );

    Widget right;
    if (entry.status == EntryStatuses.draft) {
      right = InkWell(
        onTap: () => _confirmDraft(entry),
        borderRadius: BorderRadius.circular(99),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: palette.amberSoftBg,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            '确认',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: palette.amberAccent,
            ),
          ),
        ),
      );
    } else if (entry.status == EntryStatuses.pendingAi) {
      right = InkWell(
        onTap: () => _retryPendingEntry(entry),
        borderRadius: BorderRadius.circular(99),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: palette.amberSoftBg,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            '整理',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: palette.amberAccent,
            ),
          ),
        ),
      );
    } else if (entry.kind == EntryKinds.meal) {
      final knownKcal = entry.knownKcal;
      right = Text(
        knownKcal == null ? '待补充' : formatCommaInt(knownKcal),
        style: TextStyle(
          fontSize: knownKcal == null ? 12.5 : 14,
          fontWeight: FontWeight.w600,
          color: knownKcal == null ? palette.muted : palette.ink,
          fontFeatures: kTabularFigures,
        ),
      );
    } else if (entry.kind == EntryKinds.workout) {
      right = Text(
        '-${formatCommaInt(entry.activeKcal)}',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: palette.emeraldAccent,
          fontFeatures: kTabularFigures,
        ),
      );
    } else if (entry.kind == EntryKinds.weight && entry.jin != null) {
      right = Text(
        formatWeight(entry.jin!),
        style: TextStyle(
          fontSize: 12.5,
          color: palette.sub,
          fontFeatures: kTabularFigures,
        ),
      );
    } else if (entry.kind == EntryKinds.note && entry.sleepHours != null) {
      right = Text(
        '${entry.sleepHours!.toStringAsFixed(1)}h',
        style: TextStyle(
          fontSize: 12.5,
          color: palette.sub,
          fontFeatures: kTabularFigures,
        ),
      );
    } else {
      right = const SizedBox.shrink();
    }

    return InkWell(
      onTap: () => _openEntryDetailSheet(entry),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: palette.hairline)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 42,
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  hhmm,
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.muted,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 7, right: 10),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: _dotColorForKind(palette, entry.kind),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: palette.ink,
                    ),
                  ),
                  if (remark.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      remark,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: palette.sub,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            right,
          ],
        ),
      ),
    );
  }
}

class _QuickCaptureBar extends StatefulWidget {
  final String voiceLabel;
  final VoidCallback onOpenFullComposer;

  const _QuickCaptureBar({
    required this.voiceLabel,
    required this.onOpenFullComposer,
  });

  @override
  State<_QuickCaptureBar> createState() => _QuickCaptureBarState();
}

class _QuickCaptureBarState extends State<_QuickCaptureBar> {
  static const List<String> _chips = [
    '点了一杯全糖奶茶',
    '偷吃了一块炸鸡腿',
    '昨晚熬到 1 点才睡',
    '下楼慢跑 5 公里',
    '喝了一杯无糖冰美式',
  ];

  final TextEditingController _ctrl = TextEditingController();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    final nonEmpty = _ctrl.text.trim().isNotEmpty;
    if (nonEmpty != _hasText) {
      setState(() => _hasText = nonEmpty);
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onTextChanged);
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final txt = _ctrl.text.trim();
    if (txt.isEmpty) return;
    FocusScope.of(context).unfocus();
    Navigator.pop(context, txt);
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      bottom: bottomInset == 0,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: palette.canvas,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            border: Border(top: BorderSide(color: palette.hairline)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Single-row scrollable quick phrases + compact full-composer entry
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (var i = 0; i < _chips.length; i++) ...[
                              if (i > 0) const SizedBox(width: 6),
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () {
                                  final sample = _chips[i];
                                  _ctrl.text = sample;
                                  _ctrl.selection = TextSelection.collapsed(
                                    offset: sample.length,
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.surface,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: palette.hairline),
                                  ),
                                  child: Text(
                                    _chips[i],
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: palette.sub,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () {
                        FocusScope.of(context).unfocus();
                        widget.onOpenFullComposer();
                      },
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        '完整记账',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.amberAccent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Compact keyboard-docked input row
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        autofocus: true,
                        keyboardType: TextInputType.text,
                        minLines: 1,
                        maxLines: 3,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _submit(),
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.4,
                          color: palette.ink,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '用「${widget.voiceLabel}」语气，说一句话…',
                          hintStyle: TextStyle(
                            fontSize: 13.5,
                            color: palette.muted,
                          ),
                          filled: true,
                          fillColor: palette.surface,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide(color: palette.hairline),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide(color: palette.hairline),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide(
                              color: palette.amberAccent.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: '记下来',
                      child: Material(
                        color: _hasText ? palette.ink : palette.surface,
                        shape: const CircleBorder(),
                        child: InkWell(
                          onTap: _hasText ? _submit : null,
                          customBorder: const CircleBorder(),
                          child: SizedBox(
                            width: 38,
                            height: 38,
                            child: Icon(
                              Icons.arrow_upward_rounded,
                              size: 19,
                              color: _hasText ? palette.onInk : palette.muted,
                            ),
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
      ),
    );
  }
}
