import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'widgets/shared_widgets.dart';

class ChatPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final List<EntryItem> entries;
  final List<ChatMessageItem> messages;
  final Future<void> Function() onRefresh;
  final void Function(EntryItem entry) onJumpToEntry;

  const ChatPage({
    super.key,
    required this.db,
    required this.media,
    required this.entries,
    required this.messages,
    required this.onRefresh,
    required this.onJumpToEntry,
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

  Future<void> _send() async {
    if (_busy) return;
    final text = _inputCtrl.text.trim();
    if (text.isEmpty && _images.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
      _progressText = _images.isNotEmpty
          ? 'AI 正在识图（${_images.length} 张）并复盘…'
          : 'AI 正在思考并结合近期账本回复…';
    });

    try {
      final aiConfig = await widget.db.getAiConfig();
      if (aiConfig.resolveRoute(_images.isNotEmpty).apiKey.isEmpty) {
        throw StateError('请先在设置中配置 AI API Key。');
      }

      final today = localTodayIso();
      final history = await widget.db.getMessages(limit: 12);
      final snapshot = await widget.db.buildDynamicContextSnapshot(today);
      final dataUrls = <String>[];
      for (final f in _images) {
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
      );

      final savedMedia = await widget.media.saveImageFiles(_images);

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

      _inputCtrl.clear();
      _images.clear();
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
        title: const Text('清空 AI 对话历史？', style: TextStyle(fontSize: 15)),
        content: const Text('清空后不会删除时间线已记录的卡片。', style: TextStyle(fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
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

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('AI 复盘对话',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: kInk)),
                        Text('按天归档 · 自动注入今日账本与近期趋势',
                            style: TextStyle(fontSize: 11, color: kMuted)),
                      ],
                    ),
                  ),
                  if (widget.messages.isNotEmpty)
                    IconButton(
                      onPressed: _confirmClearChat,
                      icon: const Icon(Icons.delete_sweep_outlined, size: 19, color: kMuted),
                      tooltip: '清空对话',
                    ),
                ],
              ),
              if (dayGroups.isNotEmpty) ...[
                const SizedBox(height: 8),
                DateFilterBar(
                  selectedDate: _selectedDay,
                  onSelectDate: (d) => setState(() {
                    _selectedDay = d;
                    if (d != 'all') _collapsedDays[d] = false;
                  }),
                  activeDates: activeDates,
                  allLabel: '全部 (${dayGroups.length}天)',
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1, color: kBorder),
        Expanded(
          child: ListView(
            controller: _scrollCtrl,
            padding: const EdgeInsets.all(14),
            children: [
              if (widget.messages.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: kBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('你可以随时这样问：',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final prompt in const [
                            '帮我做一下这周热量缺口和掉秤复盘',
                            '今晚食堂吃什么能把蛋白质补够又不超标？',
                            '昨晚练腿今天有点酸，晚上怎么安排？',
                          ])
                            ActionChip(
                              label: Text(prompt, style: const TextStyle(fontSize: 11.5)),
                              onPressed: () => _inputCtrl.text = prompt,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              for (final entry in visibleDays) ...[
                _buildDayHeader(entry.key, entry.value, latestDay),
                if (!(_selectedDay == 'all' &&
                    (_collapsedDays[entry.key] ?? false) &&
                    entry.key != latestDay))
                  for (final msg in entry.value) _buildMessageBubble(msg),
              ],
            ],
          ),
        ),
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_images.isNotEmpty)
                Container(
                  height: 54,
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _images.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, idx) => Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(_images[idx], width: 52, height: 52, fit: BoxFit.cover),
                        ),
                        Positioned(
                          right: 2,
                          top: 2,
                          child: InkWell(
                            onTap: () => setState(() => _images.removeAt(idx)),
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(color: kInk, shape: BoxShape.circle),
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
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      ),
                      const SizedBox(width: 6),
                      Text(_progressText!, style: const TextStyle(fontSize: 11.5, color: kMuted)),
                    ],
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(_error!,
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFFE11D48))),
                ),
              Row(
                children: [
                  InkWell(
                    onTap: _busy ? null : _pickImages,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kBorder),
                        color: Colors.white,
                      ),
                      child: const Icon(Icons.photo_library_outlined, size: 21, color: kInk),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      minLines: 1,
                      maxLines: 4,
                      style: const TextStyle(fontSize: 15),
                      decoration: InputDecoration(
                        hintText: '问 AI 复盘或规划…',
                        hintStyle: const TextStyle(fontSize: 14, color: kMuted),
                        filled: true,
                        fillColor: const Color(0xFFFAFAFA),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: kBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: kBorder),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy ? null : _send,
                    style: FilledButton.styleFrom(
                      backgroundColor: kInk,
                      minimumSize: const Size(48, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.send_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDayHeader(String day, List<ChatMessageItem> msgs, String latestDay) {
    final isCollapsed =
        _selectedDay == 'all' && (_collapsedDays[day] ?? false) && day != latestDay;
    final turns = msgs.where((m) => m.role == 'user').length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => setState(() => _collapsedDays[day] = !(_collapsedDays[day] ?? false)),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: kBorder),
          ),
          child: Row(
            children: [
              Icon(
                isCollapsed ? Icons.chevron_right : Icons.expand_more,
                size: 16,
                color: kMuted,
              ),
              const SizedBox(width: 4),
              Text(formatDayHeading(day),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kInk)),
              const Spacer(),
              Text('${turns > 0 ? turns : msgs.length} 轮',
                  style: const TextStyle(fontSize: 11, color: kMuted)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessageItem msg) {
    final isUser = msg.role == 'user';
    final timeStr = msg.createdAt.length >= 16 ? msg.createdAt.substring(11, 16) : '';
    final linkedDraftIds = msg.linkedEntryIds
        .where((eid) =>
            widget.entries.any((e) => e.id == eid && e.status == EntryStatuses.draft))
        .toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.86),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isUser ? kInk : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: isUser ? null : Border.all(color: kBorder),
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
                        LocalMediaThumb(media: widget.media, relativeUrl: u, size: 60),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                if (isUser)
                  Text(msg.content,
                      style: const TextStyle(fontSize: 15, height: 1.45, color: Colors.white))
                else
                  MarkdownBubble(content: msg.content),
                if (msg.linkedEntryIds.isNotEmpty) ...[
                  const Divider(height: 18, color: kBorder),
                  if (linkedDraftIds.length >= 2)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          onTap: () async {
                            await widget.db.confirmDrafts(ids: linkedDraftIds);
                            await widget.onRefresh();
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            height: 38,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: kInk,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '一键确认本轮草稿 (${linkedDraftIds.length})',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  for (final eid in msg.linkedEntryIds) _buildLinkedEntryBar(eid),
                ],
              ],
            ),
          ),
          if (timeStr.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3, left: 4, right: 4),
              child: Text(timeStr, style: const TextStyle(fontSize: 10, color: kMuted)),
            ),
        ],
      ),
    );
  }

  Widget _buildLinkedEntryBar(int eid) {
    EntryItem? linked;
    for (final e in widget.entries) {
      if (e.id == eid) {
        linked = e;
        break;
      }
    }
    if (linked == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text('关联记录 #$eid（已删除）',
            style: const TextStyle(fontSize: 10.5, color: kMuted)),
      );
    }

    final item = linked;
    final metricText = item.kind == EntryKinds.meal && item.kcal > 0
        ? '${item.kcal} kcal'
        : item.kind == EntryKinds.workout && item.activeKcal > 0
            ? '${item.activeKcal} kcal'
            : item.kind == EntryKinds.weight && item.jin != null
                ? '${item.jin} 斤'
                : '';

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        onTap: () => widget.onJumpToEntry(item),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFFAFAFA),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kInk),
                    ),
                  ),
                  if (metricText.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(metricText,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: kMuted)),
                  ],
                  const SizedBox(width: 2),
                  const Icon(Icons.chevron_right, size: 16, color: kMuted),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (item.kind == EntryKinds.meal) ...[
                    InkWell(
                      onTap: () async {
                        await widget.db.toggleHalveMeal(item.id);
                        await widget.onRefresh();
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        height: 36,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: kBorder),
                        ),
                        child: Text(item.isHalved ? '×2 还原' : '÷2 折半',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: kInk)),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  const Spacer(),
                  if (item.status == EntryStatuses.draft)
                    InkWell(
                      onTap: () async {
                        await widget.db.updateEntry(item.id, status: EntryStatuses.confirmed);
                        await widget.onRefresh();
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        height: 36,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: kInk,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text('确认记录',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white)),
                      ),
                    )
                  else
                    Container(
                      height: 32,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text('已记录',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF047857))),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
