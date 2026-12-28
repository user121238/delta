import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../data/solar_terms.dart';
import '../models/delta_models.dart';
import '../models/voice_persona.dart';
import '../services/ai_client.dart';
import '../services/local_review_service.dart';
import 'entry_detail_page.dart';
import 'settings/food_catalog_page.dart';
import 'widgets/delta_nav_bar.dart';
import 'widgets/delta_scene_backdrop.dart';
import 'widgets/local_review_panel.dart';
import 'widgets/network_consent.dart';
import 'widgets/shared_widgets.dart';

const String kWeeklyReviewPrompt =
    '请基于上一个完整自然周（周一至周日）的本地统计摘要做客观解释，不要编造未提供的信息，不把相关写成因果，最多给出 1 条可选行动。';

class ChatPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final List<EntryItem> entries;
  final List<ChatMessageItem> messages;
  final DailySummary? todaySummary;
  final UserProfile? profile;
  final Map<String, List<String>> bodyTags;
  final Map<String, DailyWeather> dailyWeather;
  final Set<String> closedDietDays;
  final Set<String> reopenedDietDays;
  final VoiceStyle voiceStyle;
  final String? todayDateOverride;
  final VoidCallback? onOpenAppearance;
  final Future<void> Function() onRefresh;
  final void Function(EntryItem entry)? onJumpToEntry;
  final http.Client Function()? httpClientFactory;

  const ChatPage({
    super.key,
    required this.db,
    required this.media,
    required this.entries,
    required this.messages,
    this.todaySummary,
    this.profile,
    this.bodyTags = const {},
    this.dailyWeather = const {},
    this.closedDietDays = const {},
    this.reopenedDietDays = const {},
    this.voiceStyle = VoiceStyle.buddy,
    this.todayDateOverride,
    this.onOpenAppearance,
    required this.onRefresh,
    this.onJumpToEntry,
    this.httpClientFactory,
  });

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _picker = ImagePicker();

  String _selectedDay = localTodayIso();
  final Map<String, bool> _collapsedDays = {};
  final List<File> _images = [];
  final Set<int> _busyDraftIds = {};
  int _openWeeklyExplainSignal = 0;
  bool _busy = false;
  String? _progressText;
  String? _error;

  String get _today => widget.todayDateOverride ?? localTodayIso();

  @override
  void initState() {
    super.initState();
    _selectedDay = _today;
    _syncDefaultSelectedDay();
  }

  @override
  void didUpdateWidget(covariant ChatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.messages.isEmpty && widget.messages.isNotEmpty) {
      _syncDefaultSelectedDay();
    }
  }

  /// Syncs default chat filter day & collapses older days WITHOUT scrolling
  /// away from the top local review report on first open.
  void _syncDefaultSelectedDay() {
    final days = widget.messages
        .map((m) => m.createdAt.length >= 10 ? m.createdAt.substring(0, 10) : '')
        .where((d) => d.isNotEmpty)
        .toSet()
        .toList();
    if (days.isNotEmpty) {
      _selectedDay = days.contains(_today) ? _today : days.last;
      final last = days.last;
      for (final d in days) {
        if (d != last) _collapsedDays.putIfAbsent(d, () => true);
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    if (_images.length >= 9) return;
    final picked = await _picker.pickMultiImage(
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 80,
      limit: 9 - _images.length,
    );
    if (picked.isNotEmpty && mounted) {
      setState(() {
        for (final f in picked) {
          if (_images.length < 9) _images.add(File(f.path));
        }
      });
    }
  }

  Future<void> _triggerWeeklyReview() async {
    if (_busy) return;
    // Route top-right "周复盘" through the exact same scoped preview/consent
    // flow as LocalReviewPanel so narrow approvals can never silently widen.
    setState(() => _openWeeklyExplainSignal++);
  }

  String _formatUserBubbleText(ChatMessageItem msg) {
    final raw = msg.content.trim();
    if (raw == kWeeklyReviewPrompt ||
        (raw.startsWith('请基于我近 7 天') && raw.contains('本周减脂复盘'))) {
      final end = DateTime.tryParse(
            msg.createdAt.length >= 10
                ? msg.createdAt.substring(0, 10)
                : _today,
          ) ??
          DateTime.now();
      final start = end.subtract(const Duration(days: 6));
      return '✨ 生成本周复盘解释（${start.month}/${start.day}–${end.month}/${end.day}）';
    }
    if (raw.startsWith(AiClient.nextMealPromptMarker)) {
      return '✨ 按当前剩余额度推荐下一餐';
    }
    if (raw.startsWith(AiClient.nutritionGapPromptMarker)) {
      return '✨ 分析今日营养缺口';
    }
    return msg.content;
  }

  Future<void> _triggerNextMealSuggest() async {
    if (_busy) return;
    final prompt = AiClient.buildNextMealPrompt(
      hour: DateTime.now().hour,
      summary: widget.todaySummary,
      profile: widget.profile ?? const UserProfile(),
      todayTags: widget.bodyTags[_today] ?? const <String>[],
      todayWeather: widget.dailyWeather[_today],
      solarTermName: getSolarTermForIsoDate(_today)?.name,
    );
    await _send(overrideText: prompt, overrideImages: const []);
  }

  Future<void> _triggerNutritionGapCheck() async {
    if (_busy) return;
    final prompt = AiClient.buildNutritionGapPrompt(
      summary: widget.todaySummary,
      profile: widget.profile ?? const UserProfile(),
    );
    await _send(overrideText: prompt, overrideImages: const []);
  }

  Future<void> _openContextSheet() async {
    final summary = widget.todaySummary;
    final profile = widget.profile;
    final todayTags = widget.bodyTags[_today] ?? const <String>[];
    final todayWeather = widget.dailyWeather[_today];
    final todayTerm = getSolarTermForIsoDate(_today);
    final foodCount = await widget.db.countCalibratedFoods();
    final injectedFoodCount = foodCount > 30 ? 30 : foodCount;
    final energy = summary?.resolveEnergy(profile ?? const UserProfile());
    final energyLine = energy == null || !energy.hasConfirmedMeal
        ? '尚未记录饮食 · 不计算剩余'
        : energy.hasUnknownMealEnergy
            ? '已记小计 ${formatCommaInt(energy.intakeKcal)} · 热量待补充 · 不计算剩余'
            : energy.remainingKcal == null
                ? '已记小计 ${formatCommaInt(energy.intakeKcal)} · 预算待确认 · 不计算剩余'
                : '已记 ${formatCommaInt(energy.intakeKcal)} / 有效预算 ${formatCommaInt(energy.effectiveBudgetKcal!)} / '
                    '${energy.remainingKcal! < 0 ? '超出 ${formatCommaInt(energy.remainingKcal!.abs())}' : '剩余 ${formatCommaInt(energy.remainingKcal!)}'} · '
                    '消耗 ${formatCommaInt(energy.workoutKcal)} kcal';
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        return Container(
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                      Text(
                        'AI 参考的数据',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: palette.ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '主动提问时才会附带这些本地数据，且仅发送给你配置的 AI 服务',
                    style: TextStyle(fontSize: 12, color: palette.muted),
                  ),
                  const SizedBox(height: 14),
                  _ctxInfoRow(palette, '今日能量账本', energyLine),
                  _ctxInfoRow(
                    palette,
                    '动态预算与加成',
                    profile != null && profile.budgetConfirmed
                        ? '基础 ${profile.dailyCalorieBudget} kcal · 运动折算 ${(profile.exerciseBonusRatio * 100).round()}%'
                        : '预算待确认',
                  ),
                  _ctxInfoRow(
                    palette,
                    '体重与 7 日均线',
                    summary?.movingAvg7Jin != null
                        ? '均线 ${formatWeight(summary!.movingAvg7Jin!)}（目标 ${profile != null ? formatWeight(profile.targetWeightJin) : '--'}）'
                        : '暂无均线数据',
                  ),
                  _ctxInfoRow(
                    palette,
                    '今日身体状态',
                    todayTags.isNotEmpty ? todayTags.join('、') : '未打卡',
                  ),
                  _ctxInfoRow(
                    palette,
                    '今日天气印记',
                    todayWeather != null ? todayWeather.displayText : '未记录',
                  ),
                  if (todayTerm != null)
                    _ctxInfoRow(palette, '今日节气', todayTerm.name),
                  _ctxInfoRow(
                    palette,
                    '食物校准库',
                    foodCount > 0 ? '参考 $injectedFoodCount / $foodCount 项' : '未添加',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _ctxInfoRow(DeltaPalette palette, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(label, style: TextStyle(fontSize: 13, color: palette.muted)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: palette.ink,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _send({String? overrideText, List<File>? overrideImages}) async {
    if (_busy) return;
    final isOverride = overrideText != null;
    final text = (overrideText ?? _inputCtrl.text).trim();
    final imagesToSend = overrideImages ?? List<File>.from(_images);
    if (text.isEmpty && imagesToSend.isEmpty) return;

    final aiConfig = await widget.db.getAiConfig();
    final route = aiConfig.resolveRoute(imagesToSend.isNotEmpty);
    if (route.apiKey.isEmpty) {
      if (mounted) setState(() => _error = '发送失败：请先去设置里配置 AI 服务');
      return;
    }
    if (!mounted) return;
    final consentOk = await ensureAiNetworkConsent(
      context,
      db: widget.db,
      config: aiConfig,
      imageCount: imagesToSend.length,
      textDataCategories: '对话文字、近期记录与画像摘要',
      imageDataCategories: '对话文字、附加图片、近期记录与画像摘要',
    );
    if (!consentOk || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
      _progressText = imagesToSend.isNotEmpty
          ? 'AI 正在识图（${imagesToSend.length} 张）并复盘…'
          : 'AI 正在思考并结合近期账本回复…';
    });

    try {
      final today = _today;
      final history = await widget.db.getMessages(limit: 12);
      final snapshot = await widget.db.buildDynamicContextSnapshot(
        today,
        queryHint: text,
      );
      final dataUrls = <String>[];
      for (final f in imagesToSend) {
        final du = await widget.media.fileToDataUrl(f);
        if (du != null) dataUrls.add(du);
      }

      final client = widget.httpClientFactory?.call();
      final AiParseResult parsed;
      try {
        parsed = await AiClient.chatWithContext(
          config: aiConfig,
          snapshot: snapshot,
          defaultDate: today,
          history: history,
          userMessage: text,
          imageDataUrls: dataUrls,
          voiceToneInstruction: widget.voiceStyle.aiToneInstruction,
          onProgress: (msg) {
            if (mounted) setState(() => _progressText = msg);
          },
          client: client,
        );
      } finally {
        client?.close();
      }

      final savedMedia = await widget.media.saveImageFiles(imagesToSend);
      final historyMedia = history.expand((h) => h.mediaUrls).toSet().toList();
      final affectedIds = <int>[];
      var assistantReply = parsed.reply;

      if (parsed.hasMutatingActions) {
        final proposal = await AiClient.buildChangeProposal(
          db: widget.db,
          parsed: parsed,
          rawText: text,
          mediaUrls: savedMedia,
          allowedHistoryMedia: historyMedia,
        );
        if (proposal.items.isNotEmpty) {
          if (!mounted) return;
          final approved = await showAiChangeConfirmDialog(
            context,
            proposal: proposal,
          );
          if (approved) {
            try {
              final applied = await widget.db.applyAiChangeProposal(proposal);
              affectedIds.addAll(applied.affectedEntryIds);
            } on AiChangeStaleException catch (e) {
              assistantReply = '$assistantReply\n\n> ⚠️ 未执行变更：${e.message}';
            }
          } else {
            assistantReply = '$assistantReply\n\n> 已取消上述变更，本地数据未修改。';
          }
        }
      } else {
        final created = await AiClient.applyParsedEntries(
          db: widget.db,
          items: parsed.entries,
          rawText: text,
          mediaUrls: savedMedia,
          allowedHistoryMedia: historyMedia,
        );
        affectedIds.addAll(created.map((e) => e.id));
      }

      await widget.db.insertMessage(
        role: 'user',
        content: text,
        mediaUrls: savedMedia,
        linkedEntryIds: affectedIds,
      );
      await widget.db.insertMessage(
        role: 'assistant',
        content: assistantReply,
        linkedEntryIds: affectedIds,
      );

      if (!isOverride) {
        _inputCtrl.clear();
        _images.clear();
      }
      _selectedDay = today;
      await widget.onRefresh();
      _scrollToBottom();
    } catch (e) {
      debugPrint('[ChatPage] send failed: $e');
      if (mounted) setState(() => _error = '发送失败：${_formatSendError(e)}');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressText = null;
        });
      }
    }
  }

  String _formatSendError(Object e) {
    final raw = e.toString();
    final isNetwork = e is TimeoutException ||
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
    if (isNetwork) {
      return '连不上 AI：网络超时、代理或系统证书异常，请检查后再试';
    }
    if (e is StateError) return e.message;
    if (e is FormatException) return e.message;
    return raw;
  }

  Future<void> _confirmClearChat() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        return AlertDialog(
          backgroundColor: palette.card,
          title: Text(
            '清空对话历史？',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            ),
          ),
          content: Text(
            '清空后不会删除时间线已记录的卡片。',
            style: TextStyle(fontSize: 13, color: palette.sub),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('取消', style: TextStyle(color: palette.sub)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: palette.danger),
              child: const Text('清空'),
            ),
          ],
        );
      },
    );
    if (ok == true) {
      await widget.db.clearMessages();
      widget.media.cleanupOrphanFiles(await widget.db.getAllReferencedMediaUrls());
      await widget.onRefresh();
    }
  }

  Future<void> _openDateFilterSheet(Set<String> activeDates, int dayCount) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        return Container(
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                    '筛选复盘对话日期',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DateFilterBar(
                    selectedDate: _selectedDay,
                    onSelectDate: (d) {
                      setState(() {
                        _selectedDay = d;
                        if (d != 'all') _collapsedDays[d] = false;
                      });
                      Navigator.pop(ctx);
                    },
                    activeDates: activeDates,
                    allLabel: '全部 ($dayCount天)',
                  ),
                  if (widget.messages.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Divider(height: 1, color: palette.hairline),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _confirmClearChat();
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: palette.danger,
                          minimumSize: const Size(44, 44),
                        ),
                        icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                        label: const Text(
                          '清空全部对话记录',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _datePillText() {
    if (_selectedDay == 'all') return '全部对话';
    final dt = DateTime.tryParse(_selectedDay);
    if (dt == null) return _selectedDay;
    return '${dt.month}月${dt.day}日';
  }

  Widget _buildSceneBanner(DeltaPalette palette) {
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final tokens = DeltaSceneTokens.of(palette);
    final scrimColors = palette.isDark
        ? (isChestnut
            ? [const Color(0x9E2E2433), const Color(0x332E2433)]
            : [const Color(0x9E0E1A38), const Color(0x330E1A38)])
        : (isChestnut
            ? [const Color(0xC2FFF3D1), const Color(0x28FFF3D1)]
            : [const Color(0xD8F1F9FF), const Color(0x36F1F9FF)]);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      height: 108,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(palette.cardRadius),
        boxShadow: palette.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DeltaSceneBackdrop(
            style: palette.style,
            isDark: palette.isDark,
            compact: true,
            banner: true,
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: const [0.0, 0.72],
                colors: scrimColors,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: isChestnut ? 0.62 : 0.72,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isChestnut ? '先看数字，再聊感受' : '本地统计优先',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: tokens.heroInk,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '没记下来的日子，不替你下结论',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                        color: tokens.heroSub,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final mq = MediaQuery.of(context);
    final textScale = mq.textScaler.scale(1.0);
    final keyboardOpen = mq.viewInsets.bottom > 40;

    final dayGroups = <String, List<ChatMessageItem>>{};
    for (final m in widget.messages) {
      final day = m.createdAt.length >= 10 ? m.createdAt.substring(0, 10) : _today;
      dayGroups.putIfAbsent(day, () => []).add(m);
    }
    final activeDates = dayGroups.keys.toSet();
    final visibleDays = dayGroups.entries
        .where((e) => _selectedDay == 'all' || _selectedDay == e.key)
        .toList();
    final latestDay = dayGroups.isNotEmpty ? dayGroups.keys.last : _today;
    final maText = widget.todaySummary?.movingAvg7Jin != null
        ? ' · 均线 ${formatWeight(widget.todaySummary!.movingAvg7Jin!, space: false)}'
        : '';

    final headerTitle =
        palette.style == DeltaThemeStyle.chestnut ? '复盘 · 小栗' : '复盘';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= kDeltaWideBreakpoint;
        final horizontalPad = isWide ? 24.0 : 16.0;
        // Scaffold consumes viewInsets.bottom before laying out its body, so
        // detect cramped keyboard height using actual LayoutBuilder constraints.
        final compactKeyboard = constraints.maxHeight < 380;
        final showBanner = !keyboardOpen &&
            !compactKeyboard &&
            constraints.maxHeight >= 560 &&
            textScale < 1.35;

        Widget centered(Widget child) => isWide
            ? Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: child,
                ),
              )
            : child;

        return ColoredBox(
          color: palette.canvas,
          child: Column(
            children: [
              // Clean dual-theme header (tightens vertically during compact keyboard typing)
              Container(
                color: palette.canvas,
                padding: EdgeInsets.fromLTRB(
                  horizontalPad + 4,
                  compactKeyboard ? 4 : 10,
                  horizontalPad,
                  compactKeyboard ? 4 : 10,
                ),
                child: centered(
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: compactKeyboard ? 4 : 6,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: isWide
                              ? 420
                              : (constraints.maxWidth - 36).clamp(160, 420),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              headerTitle,
                              style: TextStyle(
                                fontSize: compactKeyboard ? 19 : (isWide ? 26 : 24),
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                                color: palette.ink,
                              ),
                            ),
                            if (!compactKeyboard)
                              InkWell(
                                onTap: _openContextSheet,
                                borderRadius: BorderRadius.circular(10),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    widthFactor: 1.0,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                        vertical: 4,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                              color: palette.positive,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              '已同步本地数据$maText',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: palette.sub,
                                              ),
                                            ),
                                          ),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 14,
                                            color: palette.muted,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            onTap: _busy ? null : _triggerWeeklyReview,
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: palette.card,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: palette.hairline),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.auto_awesome_outlined,
                                    size: 15,
                                    color: palette.accent,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '周复盘',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: () =>
                                _openDateFilterSheet(activeDates, dayGroups.length),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: palette.card,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: palette.hairline),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _datePillText(),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: palette.sub,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: palette.muted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (widget.onOpenAppearance != null) ...[
                            const SizedBox(width: 6),
                            IconButton(
                              onPressed: widget.onOpenAppearance,
                              tooltip: '外观与主题',
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              style: IconButton.styleFrom(
                                backgroundColor: palette.card,
                                side: BorderSide(color: palette.hairline),
                                shape: const CircleBorder(),
                              ),
                              icon: Icon(
                                Icons.palette_outlined,
                                size: 19,
                                color: palette.ink,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              Expanded(
                child: ListView(
                  controller: _scrollCtrl,
                  padding: EdgeInsets.fromLTRB(
                    horizontalPad,
                    4,
                    horizontalPad,
                    16,
                  ),
                  children: [
                    centered(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showBanner) _buildSceneBanner(palette),
                          LocalReviewPanel(
                            db: widget.db,
                            media: widget.media,
                            entries: widget.entries,
                            messages: widget.messages,
                            profile:
                                widget.profile ?? const UserProfile.unconfigured(),
                            bodyTags: widget.bodyTags,
                            dailyWeather: widget.dailyWeather,
                            closedDietDays: widget.closedDietDays,
                            reopenedDietDays: widget.reopenedDietDays,
                            voiceStyle: widget.voiceStyle,
                            todayDateOverride: widget.todayDateOverride,
                            openWeeklyExplainSignal: _openWeeklyExplainSignal,
                            onRefresh: widget.onRefresh,
                            onJumpToEntry: widget.onJumpToEntry,
                            httpClientFactory: widget.httpClientFactory,
                          ),
                          if (widget.messages.isEmpty)
                            _buildStarterPrompts(palette),
                          if (visibleDays.isEmpty && widget.messages.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 32),
                              child: Column(
                                children: [
                                  Text(
                                    '${_datePillText()} 暂无对话记录',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: palette.sub,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  OutlinedButton(
                                    onPressed: () =>
                                        setState(() => _selectedDay = 'all'),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(44, 44),
                                      foregroundColor: palette.ink,
                                      side: BorderSide(color: palette.hairline),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                    ),
                                    child: const Text(
                                      '查看全部历史对话',
                                      style: TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          for (final entry in visibleDays) ...[
                            _buildCenteredDayPill(
                              palette,
                              entry.key,
                              entry.value,
                              latestDay,
                            ),
                            if (!(_selectedDay == 'all' &&
                                (_collapsedDays[entry.key] ?? false) &&
                                entry.key != latestDay))
                              for (final msg in entry.value)
                                _buildMessageBubble(palette, msg),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Bottom chat composer dock
              Container(
                padding: EdgeInsets.fromLTRB(
                  horizontalPad,
                  8,
                  horizontalPad,
                  10,
                ),
                decoration: BoxDecoration(
                  color: palette.canvas,
                  border: Border(top: BorderSide(color: palette.hairline)),
                ),
                child: centered(
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_images.isNotEmpty)
                        Container(
                          height: 54,
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _images.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 8),
                            itemBuilder: (_, idx) => Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.file(
                                    _images[idx],
                                    width: 52,
                                    height: 52,
                                    fit: BoxFit.cover,
                                    cacheWidth: 140,
                                    cacheHeight: 140,
                                  ),
                                ),
                                Positioned(
                                  right: 2,
                                  top: 2,
                                  child: InkWell(
                                    onTap: () =>
                                        setState(() => _images.removeAt(idx)),
                                    child: Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                        color: palette.ink,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.close,
                                        size: 11,
                                        color: palette.onInk,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (_progressText != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: palette.accent,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _progressText!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: palette.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: palette.danger,
                            ),
                          ),
                        ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _inputCtrl,
                        builder: (_, value, _) {
                          final showQuickPills = !_busy &&
                              !keyboardOpen &&
                              !compactKeyboard &&
                              _images.isEmpty &&
                              value.text.trim().isEmpty;
                          if (!showQuickPills) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    _quickActionPill(
                                      palette,
                                      icon: Icons.restaurant_outlined,
                                      label: '下一餐吃什么',
                                      onTap: _triggerNextMealSuggest,
                                    ),
                                    const SizedBox(width: 8),
                                    _quickActionPill(
                                      palette,
                                      icon: Icons.donut_large_outlined,
                                      label: '今日营养缺口',
                                      onTap: _triggerNutritionGapCheck,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      Row(
                        children: [
                          InkWell(
                            onTap: _busy ? null : _pickImages,
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: palette.hairline),
                                color: palette.card,
                              ),
                              child: Icon(
                                Icons.photo_library_outlined,
                                size: 19,
                                color: palette.sub,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _inputCtrl,
                              minLines: 1,
                              maxLines: 4,
                              style: TextStyle(fontSize: 15.5, color: palette.ink),
                              decoration: InputDecoration(
                                hintText: '问复盘、饮食建议或调整记录…',
                                hintStyle: TextStyle(
                                  fontSize: 14,
                                  color: palette.muted,
                                ),
                                filled: true,
                                fillColor: palette.card,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 11,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(999),
                                  borderSide: BorderSide(color: palette.hairline),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(999),
                                  borderSide: BorderSide(
                                    color: palette.accent,
                                    width: 1.4,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: _busy ? null : _send,
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: palette.mainButton,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: palette.mainButtonShadow
                                        .withValues(alpha: 0.45),
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Center(
                                child: _busy
                                    ? SizedBox(
                                        width: 17,
                                        height: 17,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: palette.onMainButton,
                                        ),
                                      )
                                    : Icon(
                                        Icons.send_rounded,
                                        size: 18,
                                        color: palette.onMainButton,
                                      ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _quickActionPill(
    DeltaPalette palette, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: palette.tint,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: palette.accent),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: palette.accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStarterPrompts(DeltaPalette palette) {
    return Container(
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
          Text(
            '想进一步了解时，可以问：',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final prompt in const [
                '帮我解释一下这周热量缺口和晨重变化',
                '今晚吃什么能把蛋白质补够又不超预算？',
                '昨晚练腿有点酸，今天怎么安排？',
              ])
                InkWell(
                  onTap: () => _inputCtrl.text = prompt,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: palette.tint,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      prompt,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: palette.accent,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCenteredDayPill(
    DeltaPalette palette,
    String day,
    List<ChatMessageItem> msgs,
    String latestDay,
  ) {
    final isCollapsed =
        _selectedDay == 'all' && (_collapsedDays[day] ?? false) && day != latestDay;
    final turns = msgs.where((m) => m.role == 'user').length;
    final suffix = _selectedDay == 'all'
        ? (isCollapsed ? ' · 展开 ($turns轮)' : ' · 收起')
        : '';

    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14, top: 4),
        child: InkWell(
          onTap: _selectedDay == 'all' && day != latestDay
              ? () => setState(
                    () => _collapsedDays[day] = !(_collapsedDays[day] ?? false),
                  )
              : null,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: palette.hairline),
            ),
            child: Text(
              '${formatDayHeading(day)}$suffix',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: palette.muted,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openEntryDetail(EntryItem item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EntryDetailPage(
          db: widget.db,
          media: widget.media,
          initialEntry: item,
          onChanged: widget.onRefresh,
        ),
      ),
    );
  }

  Widget _buildMessageBubble(DeltaPalette palette, ChatMessageItem msg) {
    final isUser = msg.role == 'user';
    final timeStr =
        msg.createdAt.length >= 16 ? msg.createdAt.substring(11, 16) : '';
    final visibleLinkedEntries = <EntryItem>[];
    for (final eid in msg.linkedEntryIds) {
      for (final e in widget.entries) {
        if (e.id == eid) {
          visibleLinkedEntries.add(e);
          break;
        }
      }
    }
    final linkedDraftIds = visibleLinkedEntries
        .where((e) => e.status == EntryStatuses.draft)
        .map((e) => e.id)
        .toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment:
            isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (isUser)
            Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.80,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: palette.primaryCtaBg,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(6),
                  bottomLeft: Radius.circular(20),
                  bottomRight: Radius.circular(20),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (msg.mediaUrls.isNotEmpty) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final u in msg.mediaUrls)
                          LocalMediaThumb(
                            media: widget.media,
                            relativeUrl: u,
                            galleryUrls: msg.mediaUrls,
                            size: 56,
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    _formatUserBubbleText(msg),
                    style: TextStyle(
                      fontFamily: kProseFontFamily,
                      fontFamilyFallback: kProseFontFallback,
                      fontSize: 15,
                      height: 1.55,
                      color: palette.onMainButton,
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.90,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: palette.card,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(6),
                        topRight: Radius.circular(palette.cardRadius),
                        bottomLeft: Radius.circular(palette.cardRadius),
                        bottomRight: Radius.circular(palette.cardRadius),
                      ),
                      border: palette.cardBorder,
                      boxShadow: palette.cardShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (msg.mediaUrls.isNotEmpty) ...[
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final u in msg.mediaUrls)
                                LocalMediaThumb(
                                  media: widget.media,
                                  relativeUrl: u,
                                  galleryUrls: msg.mediaUrls,
                                  size: 56,
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                        MarkdownBubble(content: msg.content),
                      ],
                    ),
                  ),
                  if (visibleLinkedEntries.isNotEmpty) ...[
                    if (linkedDraftIds.length >= 2)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: InkWell(
                            onTap: () async {
                              await widget.db.confirmDrafts(ids: linkedDraftIds);
                              await widget.onRefresh();
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: palette.primaryCtaBg,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '一键确认本轮草稿 (${linkedDraftIds.length})',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: palette.onMainButton,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    for (final item in visibleLinkedEntries)
                      _buildReceiptCard(palette, item),
                  ],
                ],
              ),
            ),
          if (timeStr.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
              child: Text(
                timeStr,
                style: TextStyle(
                  fontSize: 10.5,
                  color: palette.muted,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReceiptCard(DeltaPalette palette, EntryItem item) {
    final dotColor = switch (item.kind) {
      EntryKinds.meal => palette.amberAccent,
      EntryKinds.workout => palette.cobaltAccent,
      EntryKinds.weight => palette.indigoAccent,
      _ => palette.ink,
    };
    final dateShort =
        item.occurredDate.length >= 10 ? item.occurredDate.substring(5) : item.occurredDate;
    final timeShort =
        item.occurredAt.length >= 16 ? item.occurredAt.substring(11, 16) : '';
    final isDraft = item.status == EntryStatuses.draft;

    final metricNumber = item.kind == EntryKinds.meal
        ? item.knownKcal?.toString()
        : item.kind == EntryKinds.workout
            ? '${item.activeKcal}'
            : item.kind == EntryKinds.weight && item.jin != null
                ? formatWeightNum(item.jin!)
                : '';
    final metricUnit = item.kind == EntryKinds.weight ? weightUnitLabel : 'kcal';

    final detailText = item.kind == EntryKinds.meal && item.mealItems.isNotEmpty
        ? item.mealItems.map((m) => m.name).join('、')
        : (item.rawText.trim().isNotEmpty &&
                item.rawText.trim() != item.summary.trim()
            ? item.rawText.trim()
            : '');

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () => _openEntryDetail(item),
                onLongPress: widget.onJumpToEntry != null
                    ? () => widget.onJumpToEntry!(item)
                    : null,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    border: Border(bottom: BorderSide(color: palette.hairline)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration:
                            BoxDecoration(color: dotColor, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$dateShort $timeShort',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.muted,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 15,
                        color: palette.muted,
                      ),
                    ],
                  ),
                ),
              ),
              InkWell(
                onTap: () => _openEntryDetail(item),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (detailText.isNotEmpty) ...[
                        Text(
                          detailText,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: palette.sub,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Container(
                        padding: detailText.isNotEmpty
                            ? const EdgeInsets.only(top: 8)
                            : EdgeInsets.zero,
                        decoration: detailText.isNotEmpty
                            ? BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: palette.hairline),
                                ),
                              )
                            : null,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Expanded(
                              child: item.kind == EntryKinds.meal
                                  ? Text.rich(
                                      TextSpan(
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: palette.sub,
                                          fontFeatures: kTabularFigures,
                                        ),
                                        children: [
                                          const TextSpan(text: '蛋白质 '),
                                          TextSpan(
                                            text:
                                                '${item.proteinG.toStringAsFixed(1)}g',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: palette.ink,
                                            ),
                                          ),
                                          const TextSpan(text: ' · 碳水 '),
                                          TextSpan(
                                            text:
                                                '${item.carbsG.toStringAsFixed(1)}g',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: palette.ink,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  : Text(
                                      item.kind == EntryKinds.workout
                                          ? (item.distanceKm != null
                                              ? '${item.distanceKm} km 运动消耗'
                                              : '活动消耗')
                                          : '已同步至个人档案',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: palette.sub,
                                      ),
                                    ),
                            ),
                            if (metricNumber == null)
                              Text(
                                '待补充',
                                style: TextStyle(color: palette.muted),
                              )
                            else if (metricNumber.isNotEmpty)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    metricNumber,
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                      color: palette.ink,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    metricUnit,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: palette.muted,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (isDraft)
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    border: Border(top: BorderSide(color: palette.hairline)),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (item.kind == EntryKinds.meal) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            InkWell(
                              onTap: _busyDraftIds.contains(item.id)
                                  ? null
                                  : () async {
                                      setState(() => _busyDraftIds.add(item.id));
                                      try {
                                        await widget.db.toggleHalveMeal(item.id);
                                        await widget.onRefresh();
                                      } finally {
                                        if (mounted) {
                                          setState(
                                            () => _busyDraftIds.remove(item.id),
                                          );
                                        }
                                      }
                                    },
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 36),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: item.isHalved
                                      ? palette.primaryCtaBg
                                      : palette.card,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: item.isHalved
                                        ? palette.primaryCtaBg
                                        : palette.hairline,
                                  ),
                                ),
                                child: Text(
                                  item.isHalved ? '÷2 已折算' : '÷2 折半',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: item.isHalved
                                        ? palette.onMainButton
                                        : palette.ink,
                                    fontFeatures: kTabularFigures,
                                  ),
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () => Navigator.of(context).push<void>(
                                MaterialPageRoute(
                                  builder: (_) => FoodCatalogSubPage(
                                    db: widget.db,
                                    onCalibrated: widget.onRefresh,
                                  ),
                                ),
                              ),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 36),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.card,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: palette.hairline),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.menu_book_outlined,
                                      size: 13,
                                      color: palette.accent,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '查热量表',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: palette.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      InkWell(
                        onTap: _busyDraftIds.contains(item.id)
                            ? null
                            : () async {
                                setState(() => _busyDraftIds.add(item.id));
                                try {
                                  await widget.db.updateEntry(
                                    item.id,
                                    status: EntryStatuses.confirmed,
                                  );
                                  await widget.onRefresh();
                                } finally {
                                  if (mounted) {
                                    setState(
                                      () => _busyDraftIds.remove(item.id),
                                    );
                                  }
                                }
                              },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: palette.positive,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '确认记录',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.isDark
                                  ? palette.canvas
                                  : Colors.white,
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
