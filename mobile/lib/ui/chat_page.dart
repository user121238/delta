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

  @override
  void initState() {
    super.initState();
    _syncDefaultSelectedDay();
  }

  @override
  void didUpdateWidget(covariant ChatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.messages.isEmpty && widget.messages.isNotEmpty) {
      _syncDefaultSelectedDay();
    }
  }

  void _syncDefaultSelectedDay() {
    final days = widget.messages
        .map((m) => m.createdAt.length >= 10 ? m.createdAt.substring(0, 10) : '')
        .where((d) => d.isNotEmpty)
        .toSet()
        .toList();
    if (days.isNotEmpty) {
      final today = localTodayIso();
      _selectedDay = days.contains(today) ? today : days.last;
      final last = days.last;
      for (final d in days) {
        if (d != last) _collapsedDays.putIfAbsent(d, () => true);
      }
      _scrollToBottom();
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
            msg.createdAt.length >= 10 ? msg.createdAt.substring(0, 10) : localTodayIso(),
          ) ??
          DateTime.now();
      final start = end.subtract(const Duration(days: 6));
      return '✨ 生成本周减脂复盘（${start.month}/${start.day}–${end.month}/${end.day}）';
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
    final today = localTodayIso();
    final prompt = AiClient.buildNextMealPrompt(
      hour: DateTime.now().hour,
      summary: widget.todaySummary,
      profile: widget.profile ?? const UserProfile(),
      todayTags: widget.bodyTags[today] ?? const <String>[],
      todayWeather: widget.dailyWeather[today],
      solarTermName: getSolarTermForIsoDate(today)?.name,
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
    final today = localTodayIso();
    final todayTags = widget.bodyTags[today] ?? const <String>[];
    final todayWeather = widget.dailyWeather[today];
    final todayTerm = getSolarTermForIsoDate(today);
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
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
              const SizedBox(height: 14),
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
                  const SizedBox(width: 8),
                  Text(
                    'AI 参考的数据',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: kInk),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '提问时会附上这些今日数据，仅发送给你配置的 AI 服务',
                style: TextStyle(fontSize: 12, color: kMuted),
              ),
              const SizedBox(height: 14),
              _ctxInfoRow(
                '今日能量账本',
                energyLine,
              ),
              _ctxInfoRow(
                '动态预算与加成',
                profile != null && profile.budgetConfirmed
                    ? '基础 ${profile.dailyCalorieBudget} kcal · 运动折算 ${(profile.exerciseBonusRatio * 100).round()}%'
                    : '预算待确认',
              ),
              _ctxInfoRow(
                '体重与 7 日均线',
                summary?.movingAvg7Jin != null
                    ? '均线 ${formatWeight(summary!.movingAvg7Jin!)}（目标 ${profile != null ? formatWeight(profile.targetWeightJin) : '--'}）'
                    : '暂无均线数据',
              ),
              _ctxInfoRow(
                '今日身体状态',
                todayTags.isNotEmpty ? todayTags.join('、') : '未打卡',
              ),
              _ctxInfoRow(
                '今日天气印记',
                todayWeather != null ? todayWeather.displayText : '未记录',
              ),
              if (todayTerm != null)
                _ctxInfoRow('今日节气', todayTerm.name),
              _ctxInfoRow(
                '食物校准库',
                foodCount > 0 ? '参考 $injectedFoodCount / $foodCount 项' : '未添加',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ctxInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(label, style: TextStyle(fontSize: 13, color: kMuted)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: kInk,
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
      final today = localTodayIso();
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
      builder: (ctx) => AlertDialog(
        title: const Text('清空 AI 对话历史？', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        content: Text('清空后不会删除时间线已记录的卡片。', style: TextStyle(fontSize: 13, color: kSub)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: kDanger),
            child: const Text('清空'),
          ),
        ],
      ),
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
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
              const SizedBox(height: 14),
              Text('筛选 AI 复盘对话日期',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: kInk)),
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
                Divider(height: 1, color: kHairline),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _confirmClearChat();
                    },
                    style: TextButton.styleFrom(foregroundColor: kDanger),
                    icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                    label: const Text('清空全部对话记录', style: TextStyle(fontSize: 12.5)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _datePillText() {
    if (_selectedDay == 'all') return '全部对话';
    final dt = DateTime.tryParse(_selectedDay);
    if (dt == null) return _selectedDay;
    return '${dt.month}月${dt.day}日';
  }

  @override
  Widget build(BuildContext context) {
    final dayGroups = <String, List<ChatMessageItem>>{};
    for (final m in widget.messages) {
      final day = m.createdAt.length >= 10 ? m.createdAt.substring(0, 10) : localTodayIso();
      dayGroups.putIfAbsent(day, () => []).add(m);
    }
    final activeDates = dayGroups.keys.toSet();
    final visibleDays = dayGroups.entries
        .where((e) => _selectedDay == 'all' || _selectedDay == e.key)
        .toList();
    final latestDay = dayGroups.isNotEmpty ? dayGroups.keys.last : localTodayIso();
    final maText = widget.todaySummary?.movingAvg7Jin != null
        ? ' / 7日均线 ${formatWeight(widget.todaySummary!.movingAvg7Jin!, space: false)}'
        : '';

    return Column(
      children: [
        Container(
          color: kCanvas,
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI 复盘顾问',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: kInk,
                      ),
                    ),
                    const SizedBox(height: 3),
                    InkWell(
                      onTap: _openContextSheet,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: kEmeraldAccent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '已同步今日数据$maText',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: kMuted),
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(Icons.chevron_right_rounded, size: 13, color: kMuted),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: _busy ? null : _triggerWeeklyReview,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(
                    color: kSurface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: kHairline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.auto_awesome_outlined, size: 13, color: kInk),
                      SizedBox(width: 4),
                      Text(
                        '周复盘',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: kInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: () => _openDateFilterSheet(activeDates, dayGroups.length),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: kSurface,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _datePillText(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: kSub,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(Icons.keyboard_arrow_down_rounded, size: 14, color: kMuted),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: kHairline),

        Expanded(
          child: Container(
            color: kCanvas,
            child: ListView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              children: [
                LocalReviewPanel(
                  db: widget.db,
                  media: widget.media,
                  entries: widget.entries,
                  messages: widget.messages,
                  profile: widget.profile ?? const UserProfile.unconfigured(),
                  bodyTags: widget.bodyTags,
                  dailyWeather: widget.dailyWeather,
                  closedDietDays: widget.closedDietDays,
                  reopenedDietDays: widget.reopenedDietDays,
                  voiceStyle: widget.voiceStyle,
                  openWeeklyExplainSignal: _openWeeklyExplainSignal,
                  onRefresh: widget.onRefresh,
                  onJumpToEntry: widget.onJumpToEntry,
                  httpClientFactory: widget.httpClientFactory,
                ),
                if (widget.messages.isEmpty) _buildStarterPrompts(),
                if (visibleDays.isEmpty && widget.messages.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      children: [
                        Text(
                          '${_datePillText()} 暂无对话记录',
                          style: TextStyle(fontSize: 13, color: kSub),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () => setState(() => _selectedDay = 'all'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kInk,
                            side: BorderSide(color: kHairline),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          child: const Text('查看全部历史对话', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                for (final entry in visibleDays) ...[
                  _buildCenteredDayPill(entry.key, entry.value, latestDay),
                  if (!(_selectedDay == 'all' &&
                      (_collapsedDays[entry.key] ?? false) &&
                      entry.key != latestDay))
                    for (final msg in entry.value) _buildMessageBubble(msg),
                ],
              ],
            ),
          ),
        ),

        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: kCanvas,
            border: Border(top: BorderSide(color: kHairline)),
          ),
          child: Column(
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
                            onTap: () => setState(() => _images.removeAt(idx)),
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: kInk,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(Icons.close, size: 11, color: kOnInk),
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
                        child: CircularProgressIndicator(strokeWidth: 1.8, color: kInk),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _progressText!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: kMuted),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(_error!, style: TextStyle(fontSize: 11.5, color: kDanger)),
                ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _inputCtrl,
                builder: (_, value, _) {
                  final showQuickPills =
                      !_busy && _images.isEmpty && value.text.trim().isEmpty;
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
                              icon: Icons.restaurant_outlined,
                              label: '下一餐吃什么',
                              onTap: _triggerNextMealSuggest,
                            ),
                            const SizedBox(width: 8),
                            _quickActionPill(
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
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: kHairline),
                        color: kCanvas,
                      ),
                      child: Icon(Icons.photo_library_outlined, size: 18, color: kSub),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      minLines: 1,
                      maxLines: 4,
                      style: TextStyle(fontSize: 16, color: kInk),
                      decoration: InputDecoration(
                        hintText: '问 AI 复盘、饮食建议或调整记录…',
                        hintStyle: TextStyle(fontSize: 14.5, color: kMuted),
                        filled: true,
                        fillColor: kSurface,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: _busy ? null : _send,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: kInk,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: _busy
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: kOnInk,
                                ),
                              )
                            : Icon(Icons.send_rounded, size: 17, color: kOnInk),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _quickActionPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: kHairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: kSub),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: kInk,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStarterPrompts() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '你可以随时这样问：',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final prompt in const [
                '帮我做一下这周热量缺口和掉秤复盘',
                '今晚食堂吃什么能把蛋白质补够又不超标？',
                '昨晚练腿今天有点酸，晚上怎么安排？',
              ])
                InkWell(
                  onTap: () => _inputCtrl.text = prompt,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: kCanvas,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: kHairline),
                    ),
                    child: Text(prompt, style: TextStyle(fontSize: 12, color: kInk)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCenteredDayPill(String day, List<ChatMessageItem> msgs, String latestDay) {
    final isCollapsed =
        _selectedDay == 'all' && (_collapsedDays[day] ?? false) && day != latestDay;
    final turns = msgs.where((m) => m.role == 'user').length;
    final suffix = _selectedDay == 'all'
        ? (isCollapsed ? ' · 展开 ($turns轮)' : ' · 收起')
        : '';

    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16, top: 4),
        child: InkWell(
          onTap: _selectedDay == 'all' && day != latestDay
              ? () => setState(() => _collapsedDays[day] = !(_collapsedDays[day] ?? false))
              : null,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '${formatDayHeading(day)}$suffix',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: kMuted,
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

  Widget _buildMessageBubble(ChatMessageItem msg) {
    final isUser = msg.role == 'user';
    final timeStr = msg.createdAt.length >= 16 ? msg.createdAt.substring(11, 16) : '';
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
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (isUser)
            Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.80),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: kInk,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(4),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(18),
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
                      color: kOnInk,
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.90),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(4),
                        topRight: Radius.circular(18),
                        bottomLeft: Radius.circular(18),
                        bottomRight: Radius.circular(18),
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
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                color: kInk,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '一键确认本轮草稿 (${linkedDraftIds.length})',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: kOnInk,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    for (final item in visibleLinkedEntries) _buildReceiptCard(item),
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
                  fontSize: 10,
                  color: kMuted,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReceiptCard(EntryItem item) {
    final dotColor = switch (item.kind) {
      EntryKinds.meal => kAmberAccent,
      EntryKinds.workout => kCobaltAccent,
      EntryKinds.weight => kIndigoAccent,
      _ => kInk,
    };
    final dateShort = item.occurredDate.length >= 10 ? item.occurredDate.substring(5) : item.occurredDate;
    final timeShort = item.occurredAt.length >= 16 ? item.occurredAt.substring(11, 16) : '';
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
        : (item.rawText.trim().isNotEmpty && item.rawText.trim() != item.summary.trim()
            ? item.rawText.trim()
            : '');

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(
            color: kCanvas,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () => _openEntryDetail(item),
                onLongPress: widget.onJumpToEntry != null ? () => widget.onJumpToEntry!(item) : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: kSurface.withValues(alpha: 0.75),
                    border: Border(bottom: BorderSide(color: kHairline)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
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
                            color: kInk,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$dateShort $timeShort',
                        style: TextStyle(
                          fontSize: 12,
                          color: kMuted,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 15, color: kMuted),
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
                          style: TextStyle(fontSize: 13, height: 1.45, color: kSub),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Container(
                        padding: detailText.isNotEmpty ? const EdgeInsets.only(top: 8) : EdgeInsets.zero,
                        decoration: detailText.isNotEmpty
                            ? BoxDecoration(
                                border: Border(top: BorderSide(color: kHairline)),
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
                                          color: kSub,
                                          fontFeatures: kTabularFigures,
                                        ),
                                        children: [
                                          const TextSpan(text: '蛋白质 '),
                                          TextSpan(
                                            text: '${item.proteinG.toStringAsFixed(1)}g',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: kInk,
                                            ),
                                          ),
                                          const TextSpan(text: ' · 碳水 '),
                                          TextSpan(
                                            text: '${item.carbsG.toStringAsFixed(1)}g',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: kInk,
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
                                      style: TextStyle(fontSize: 13, color: kSub),
                                    ),
                            ),
                            if (metricNumber == null)
                              Text('待补充', style: TextStyle(color: kMuted))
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
                                      color: kInk,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    metricUnit,
                                    style: TextStyle(fontSize: 12, color: kMuted),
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
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: kSurface.withValues(alpha: 0.45),
                    border: Border(top: BorderSide(color: kHairline)),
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
                                        if (mounted) setState(() => _busyDraftIds.remove(item.id));
                                      }
                                    },
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: item.isHalved ? kInk : kCanvas,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: item.isHalved ? kInk : kHairline),
                                ),
                                child: Text(
                                  item.isHalved ? '÷2 已折算' : '÷2 折半',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: item.isHalved ? kOnInk : kInk,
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
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: kCanvas,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: kHairline),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.menu_book_outlined, size: 13, color: kCobaltAccent),
                                    const SizedBox(width: 4),
                                    Text(
                                      '查热量表',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: kCobaltAccent,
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
                                  await widget.db.updateEntry(item.id, status: EntryStatuses.confirmed);
                                  await widget.onRefresh();
                                } finally {
                                  if (mounted) setState(() => _busyDraftIds.remove(item.id));
                                }
                              },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: kEmeraldAccent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            '确认记录',
                            style: TextStyle(
                              fontSize: 12,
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
      ),
    );
  }
}
