import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'entry_detail_page.dart';
import 'widgets/shared_widgets.dart';

class ChatPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final List<EntryItem> entries;
  final List<ChatMessageItem> messages;
  final DailySummary? todaySummary;
  final Future<void> Function() onRefresh;
  final void Function(EntryItem entry)? onJumpToEntry;

  const ChatPage({
    super.key,
    required this.db,
    required this.media,
    required this.entries,
    required this.messages,
    this.todaySummary,
    required this.onRefresh,
    this.onJumpToEntry,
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
    await _send(
      overrideText:
          '请基于我近 7 天的摄入热量、蛋白质达标情况、运动消耗、体重 7 日均线变化和身体状态标签，给我做一次精炼务实的本周减脂复盘，并给出下周 2~3 条具体可执行的微调建议。',
      overrideImages: const [],
    );
  }

  Future<void> _send({String? overrideText, List<File>? overrideImages}) async {
    if (_busy) return;
    final isOverride = overrideText != null;
    final text = (overrideText ?? _inputCtrl.text).trim();
    final imagesToSend = overrideImages ?? List<File>.from(_images);
    if (text.isEmpty && imagesToSend.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
      _progressText = imagesToSend.isNotEmpty
          ? 'AI 正在识图（${imagesToSend.length} 张）并复盘…'
          : 'AI 正在思考并结合近期账本回复…';
    });

    try {
      final aiConfig = await widget.db.getAiConfig();
      if (aiConfig.resolveRoute(imagesToSend.isNotEmpty).apiKey.isEmpty) {
        throw StateError('请先在设置中配置 AI API Key。');
      }

      final today = localTodayIso();
      final history = await widget.db.getMessages(limit: 12);
      final snapshot = await widget.db.buildDynamicContextSnapshot(today);
      final dataUrls = <String>[];
      for (final f in imagesToSend) {
        final du = await widget.media.fileToDataUrl(f);
        if (du != null) dataUrls.add(du);
      }

      final parsed = await AiClient.chatWithContext(
        config: aiConfig,
        snapshot: snapshot,
        defaultDate: today,
        history: history,
        userMessage: text,
        imageDataUrls: dataUrls,
        onProgress: (msg) {
          if (mounted) setState(() => _progressText = msg);
        },
      );

      final savedMedia = await widget.media.saveImageFiles(imagesToSend);

      final restored = <EntryItem>[];
      for (final rid in parsed.restoreIds.toSet()) {
        final item = await widget.db.restoreEntry(rid);
        if (item != null) restored.add(item);
      }
      for (final did in parsed.deleteIds.toSet()) {
        await widget.db.deleteEntry(did);
      }

      final entriesToApply = (restored.isNotEmpty && savedMedia.isEmpty)
          ? parsed.entries
              .where((e) => restored.every((r) => r.kind != e.kind || r.occurredDate != e.occurredDate))
              .toList()
          : parsed.entries;

      final historyMedia = history.expand((h) => h.mediaUrls).toSet().toList();
      final created = await AiClient.applyParsedEntries(
        db: widget.db,
        items: entriesToApply,
        rawText: text,
        mediaUrls: savedMedia,
        allowedHistoryMedia: historyMedia,
      );

      final allAffected = [...restored, ...created];
      await widget.db.insertMessage(role: 'user', content: text, mediaUrls: savedMedia);
      await widget.db.insertMessage(
        role: 'assistant',
        content: parsed.reply,
        linkedEntryIds: allAffected.map((e) => e.id).toList(),
      );

      if (!isOverride) {
        _inputCtrl.clear();
        _images.clear();
      }
      _selectedDay = today;
      await widget.onRefresh();
      _scrollToBottom();
    } catch (e) {
      if (mounted) setState(() => _error = '发送失败: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressText = null;
        });
      }
    }
  }

  Future<void> _confirmClearChat() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空 AI 对话历史？', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        content: const Text('清空后不会删除时间线已记录的卡片。', style: TextStyle(fontSize: 13, color: kSub)),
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
              const Text('筛选 AI 复盘对话日期',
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
                const Divider(height: 1, color: kHairline),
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
        ? ' / 7日均线 ${widget.todaySummary!.movingAvg7Jin!.toStringAsFixed(1)}斤'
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
                    const Text(
                      'AI 复盘顾问',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: kInk),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: kEmeraldAccent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '上下文已同步 · 今日账本$maText',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: kMuted),
                          ),
                        ),
                      ],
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
                  child: const Row(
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
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: kSub,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      const SizedBox(width: 3),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 14, color: kMuted),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: kHairline),

        Expanded(
          child: Container(
            color: kCanvas,
            child: ListView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              children: [
                if (widget.messages.isEmpty) _buildStarterPrompts(),
                if (visibleDays.isEmpty && widget.messages.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      children: [
                        Text(
                          '${_datePillText()} 暂无对话记录',
                          style: const TextStyle(fontSize: 13, color: kSub),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () => setState(() => _selectedDay = 'all'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kInk,
                            side: const BorderSide(color: kHairline),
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
          decoration: const BoxDecoration(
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
                              decoration: const BoxDecoration(
                                color: kInk,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.close, size: 11, color: Colors.white),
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
                      const SizedBox(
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
                          style: const TextStyle(fontSize: 11.5, color: kMuted),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(_error!, style: const TextStyle(fontSize: 11.5, color: kDanger)),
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
                      child: const Icon(Icons.photo_library_outlined, size: 18, color: kSub),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      minLines: 1,
                      maxLines: 4,
                      style: const TextStyle(fontSize: 16, color: kInk),
                      decoration: InputDecoration(
                        hintText: '问 AI 复盘或记一笔…',
                        hintStyle: const TextStyle(fontSize: 15, color: kMuted),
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
                      decoration: const BoxDecoration(
                        color: kInk,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: _busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.send_rounded, size: 17, color: Colors.white),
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
          const Text(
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
                    child: Text(prompt, style: const TextStyle(fontSize: 12, color: kInk)),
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
              decoration: const BoxDecoration(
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
                    msg.content,
                    style: const TextStyle(fontSize: 15, height: 1.55, color: Colors.white),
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
                    decoration: const BoxDecoration(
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
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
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
                style: const TextStyle(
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
        ? '${item.kcal}'
        : item.kind == EntryKinds.workout
            ? '${item.activeKcal}'
            : item.kind == EntryKinds.weight && item.jin != null
                ? item.jin!.toStringAsFixed(1)
                : '';
    final metricUnit = item.kind == EntryKinds.weight ? '斤' : 'kcal';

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
                    border: const Border(bottom: BorderSide(color: kHairline)),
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
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: kInk,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$dateShort $timeShort',
                        style: const TextStyle(
                          fontSize: 12,
                          color: kMuted,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(Icons.chevron_right_rounded, size: 15, color: kMuted),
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
                          style: const TextStyle(fontSize: 13, height: 1.45, color: kSub),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Container(
                        padding: detailText.isNotEmpty ? const EdgeInsets.only(top: 8) : EdgeInsets.zero,
                        decoration: detailText.isNotEmpty
                            ? const BoxDecoration(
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
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: kSub,
                                          fontFeatures: kTabularFigures,
                                        ),
                                        children: [
                                          const TextSpan(text: '蛋白质 '),
                                          TextSpan(
                                            text: '${item.proteinG.toStringAsFixed(1)}g',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: kInk,
                                            ),
                                          ),
                                          const TextSpan(text: ' · 碳水 '),
                                          TextSpan(
                                            text: '${item.carbsG.toStringAsFixed(1)}g',
                                            style: const TextStyle(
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
                                      style: const TextStyle(fontSize: 13, color: kSub),
                                    ),
                            ),
                            if (metricNumber.isNotEmpty)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    metricNumber,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                      color: kInk,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    metricUnit,
                                    style: const TextStyle(fontSize: 12, color: kMuted),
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
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: kSurface.withValues(alpha: 0.45),
                    border: const Border(top: BorderSide(color: kHairline)),
                  ),
                  child: Row(
                    children: [
                      if (item.kind == EntryKinds.meal) ...[
                        InkWell(
                          onTap: () async {
                            await widget.db.toggleHalveMeal(item.id);
                            await widget.onRefresh();
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: item.isHalved ? kInk : kCanvas,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: item.isHalved ? kInk : kHairline),
                            ),
                            child: Text(
                              item.isHalved ? '÷2 双人份已折算' : '当前整份 · 点此 ÷2',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: item.isHalved ? Colors.white : kInk,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      InkWell(
                        onTap: () async {
                          await widget.db.updateEntry(item.id, status: EntryStatuses.confirmed);
                          await widget.onRefresh();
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
