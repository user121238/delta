import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'widgets/shared_widgets.dart';

class TimelinePage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final List<EntryItem> entries;
  final List<EntryItem> trashEntries;
  final String filterKind;
  final ValueChanged<String> onFilterKindChanged;
  final String selectedDate;
  final ValueChanged<String> onSelectDate;
  final int? highlightedEntryId;
  final int jumpSequence;
  final Future<void> Function() onRefresh;
  final void Function(String message) onToast;

  const TimelinePage({
    super.key,
    required this.db,
    required this.media,
    required this.entries,
    required this.trashEntries,
    required this.filterKind,
    required this.onFilterKindChanged,
    required this.selectedDate,
    required this.onSelectDate,
    required this.highlightedEntryId,
    required this.jumpSequence,
    required this.onRefresh,
    required this.onToast,
  });

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> {
  final _textCtrl = TextEditingController();
  final _manualNumCtrl = TextEditingController();
  final _manualSubCtrl = TextEditingController();
  final _picker = ImagePicker();
  final Map<int, GlobalKey> _cardKeys = {};

  bool _useAi = true;
  String _composerDate = localTodayIso();
  String _manualKind = EntryKinds.weight;
  final List<File> _pickedImages = [];
  bool _busy = false;
  String? _progressText;
  String? _errorText;
  bool _showTrash = false;

  @override
  void initState() {
    super.initState();
    _scheduleScrollToHighlight();
  }

  @override
  void didUpdateWidget(covariant TimelinePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlightedEntryId != null &&
        (widget.highlightedEntryId != oldWidget.highlightedEntryId ||
            widget.jumpSequence != oldWidget.jumpSequence)) {
      _scheduleScrollToHighlight();
    }
  }

  void _scheduleScrollToHighlight() {
    final targetId = widget.highlightedEntryId;
    if (targetId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 80), () {
        if (!mounted) return;
        final ctx = _cardKeys[targetId]?.currentContext;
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

  @override
  void dispose() {
    _textCtrl.dispose();
    _manualNumCtrl.dispose();
    _manualSubCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImages({required bool camera}) async {
    if (_pickedImages.length >= 9) return;
    try {
      if (camera) {
        final photo = await _picker.pickImage(
          source: ImageSource.camera,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 80,
        );
        if (photo != null && mounted) {
          setState(() => _pickedImages.add(File(photo.path)));
        }
      } else {
        final photos = await _picker.pickMultiImage(
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 80,
          limit: 9 - _pickedImages.length,
        );
        if (photos.isNotEmpty && mounted) {
          setState(() {
            for (final p in photos) {
              if (_pickedImages.length < 9) _pickedImages.add(File(p.path));
            }
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => _errorText = '选图失败: $e');
    }
  }

  Future<void> _submitComposer() async {
    if (_busy) return;
    final raw = _textCtrl.text.trim();
    if (_useAi && raw.isEmpty && _pickedImages.isEmpty) return;

    setState(() {
      _errorText = null;
      _busy = true;
      _progressText = _useAi
          ? (_pickedImages.isNotEmpty
              ? 'AI 正在识图（${_pickedImages.length} 张）并拆解…'
              : 'AI 正在解析并整理时间线…')
          : '正在保存手记…';
    });

    try {
      if (!_useAi) {
        await _saveManualEntry(raw);
        return;
      }

      final aiConfig = await widget.db.getAiConfig();
      final route = aiConfig.resolveRoute(_pickedImages.isNotEmpty);
      if (route.apiKey.isEmpty) {
        final mediaUrls = await widget.media.saveImageFiles(_pickedImages);
        final guessed = AiClient.guessSimpleEntry(raw);
        await widget.db.insertEntry(
          occurredDate: _composerDate,
          occurredAt: _composerAt(_composerDate),
          kind: guessed.kind,
          rawText: raw,
          mediaUrls: mediaUrls,
          summary: guessed.summary,
          payload: guessed.payload,
          aiComment: '未配置 AI API Key，已按手记保存。',
          status: EntryStatuses.confirmed,
        );
        _clearComposer();
        await widget.onRefresh();
        widget.onToast('未配置 AI API Key，已直接按手记保存。');
        return;
      }

      final dataUrls = <String>[];
      for (final f in _pickedImages) {
        final du = await widget.media.fileToDataUrl(f);
        if (du != null) dataUrls.add(du);
      }

      try {
        final snapshot = await widget.db.buildDynamicContextSnapshot(localTodayIso());
        final parsed = await AiClient.parseTimelineLog(
          config: aiConfig,
          snapshot: snapshot,
          defaultDate: _composerDate,
          rawText: raw,
          imageDataUrls: dataUrls,
        );
        final mediaUrls = await widget.media.saveImageFiles(_pickedImages);
        await AiClient.applyParsedEntries(
          db: widget.db,
          items: parsed.entries,
          rawText: raw,
          mediaUrls: mediaUrls,
        );
        _clearComposer();
        await widget.onRefresh();
        if (parsed.reply.isNotEmpty) widget.onToast(parsed.reply);
      } catch (aiErr) {
        // Offline / AI failure fallback: save locally as pending_ai so data is never lost!
        final mediaUrls = await widget.media.saveImageFiles(_pickedImages);
        final guessed = AiClient.guessSimpleEntry(raw);
        await widget.db.insertEntry(
          occurredDate: _composerDate,
          occurredAt: _composerAt(_composerDate),
          kind: guessed.kind,
          rawText: raw,
          mediaUrls: mediaUrls,
          summary: guessed.summary,
          payload: guessed.payload,
          aiComment: '离线/AI 暂不可用，已本地暂存（联网后可重试解析）：$aiErr',
          status: EntryStatuses.pendingAi,
        );
        _clearComposer();
        await widget.onRefresh();
        widget.onToast('当前无网或 AI 失败，已暂存到本地「待解析队列」，联网后点重试即可。');
      }
    } catch (e) {
      if (mounted) setState(() => _errorText = '保存失败: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressText = null;
        });
      }
    }
  }

  Future<void> _saveManualEntry(String raw) async {
    final payload = <String, dynamic>{};
    var summary = raw;
    if (_manualKind == EntryKinds.weight) {
      final jin = double.tryParse(_manualNumCtrl.text.trim());
      if (jin == null || jin <= 0) {
        setState(() => _errorText = '请输入体重（斤）');
        return;
      }
      final rounded = double.parse(jin.toStringAsFixed(2));
      payload['jin'] = rounded;
      payload['kg'] = double.parse((rounded / 2).toStringAsFixed(2));
      if (summary.isEmpty) summary = '空腹体重 $rounded 斤';
    } else if (_manualKind == EntryKinds.meal) {
      final kcal = double.tryParse(_manualNumCtrl.text.trim())?.round() ?? 0;
      payload['kcal'] = kcal;
      final protein = double.tryParse(_manualSubCtrl.text.trim());
      if (protein != null) payload['protein_g'] = protein;
      if (summary.isEmpty) summary = '饮食 $kcal kcal';
    } else if (_manualKind == EntryKinds.workout) {
      final kcal = double.tryParse(_manualNumCtrl.text.trim())?.round() ?? 0;
      payload['active_kcal'] = kcal;
      final km = double.tryParse(_manualSubCtrl.text.trim());
      if (km != null) payload['distance_km'] = km;
      if (summary.isEmpty) summary = '运动消耗 $kcal kcal';
    } else {
      if (raw.isEmpty && _pickedImages.isEmpty) {
        setState(() => _errorText = '请输入随记内容或选择图片');
        return;
      }
      final sleep = double.tryParse(_manualNumCtrl.text.trim());
      if (sleep != null) payload['sleep_hours'] = sleep;
      if (summary.isEmpty) summary = '随记';
    }

    final mediaUrls = await widget.media.saveImageFiles(_pickedImages);
    await widget.db.insertEntry(
      occurredDate: _composerDate,
      occurredAt: _composerAt(_composerDate),
      kind: _manualKind,
      rawText: raw,
      mediaUrls: mediaUrls,
      summary: summary,
      payload: payload,
      aiComment: '',
      status: EntryStatuses.confirmed,
    );
    _clearComposer();
    await widget.onRefresh();
    widget.onToast('已保存到时间线。');
  }

  Future<void> _retryPendingAi(List<EntryItem> pendingList) async {
    if (_busy || pendingList.isEmpty) return;
    final aiConfig = await widget.db.getAiConfig();
    if (aiConfig.resolveRoute(false).apiKey.isEmpty) {
      widget.onToast('请先在设置中填写 AI API Key。');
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
      widget.onToast('已完成 $okCount 条离线暂存记录的 AI 解析。');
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

  void _clearComposer() {
    _textCtrl.clear();
    _manualNumCtrl.clear();
    _manualSubCtrl.clear();
    _pickedImages.clear();
  }

  String _composerAt(String date) {
    final now = DateTime.now();
    return '${date}T${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final pendingAiEntries =
        widget.entries.where((e) => e.status == EntryStatuses.pendingAi).toList();

    final kindFiltered = widget.filterKind == 'all'
        ? widget.entries
        : widget.entries.where((e) => e.kind == widget.filterKind).toList();

    final activeDates = kindFiltered
        .map((e) => e.occurredDate)
        .where((d) => d.isNotEmpty)
        .toSet();

    final visibleEntries = widget.selectedDate == 'all'
        ? kindFiltered
        : kindFiltered.where((e) => e.occurredDate == widget.selectedDate).toList();

    final visibleDraftIds = visibleEntries
        .where((e) => e.status == EntryStatuses.draft)
        .map((e) => e.id)
        .toList();

    // Daily confirmed summaries across all kinds
    final dayTotals = <String, ({int intake, int burn, double? weightJin})>{};
    for (final e in widget.entries) {
      if (e.status != EntryStatuses.confirmed) continue;
      final cur = dayTotals[e.occurredDate] ?? (intake: 0, burn: 0, weightJin: null);
      if (e.kind == EntryKinds.meal) {
        dayTotals[e.occurredDate] = (intake: cur.intake + e.kcal, burn: cur.burn, weightJin: cur.weightJin);
      } else if (e.kind == EntryKinds.workout) {
        dayTotals[e.occurredDate] = (intake: cur.intake, burn: cur.burn + e.activeKcal, weightJin: cur.weightJin);
      } else if (e.kind == EntryKinds.weight && cur.weightJin == null && e.jin != null) {
        dayTotals[e.occurredDate] = (intake: cur.intake, burn: cur.burn, weightJin: e.jin);
      }
    }

    final grouped = <String, List<EntryItem>>{};
    for (final e in visibleEntries) {
      grouped.putIfAbsent(e.occurredDate, () => []).add(e);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
      children: [
        _buildComposer(),
        if (pendingAiEntries.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              children: [
                const Icon(Icons.cloud_off, size: 16, color: Color(0xFFB45309)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '有 ${pendingAiEntries.length} 条离线暂存记录待 AI 解析',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                  ),
                ),
                TextButton(
                  onPressed: _busy ? null : () => _retryPendingAi(pendingAiEntries),
                  child: const Text('联网重试', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),

        // 分类筛选 + 全部确认 + 回收站
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final item in const [
                ('all', '全部'),
                ('meal', '饮食'),
                ('workout', '运动'),
                ('weight', '体重'),
                ('note', '随记'),
              ]) ...[
                _filterChip(
                  label: item.$2,
                  active: widget.filterKind == item.$1,
                  onTap: () => widget.onFilterKindChanged(item.$1),
                ),
                const SizedBox(width: 6),
              ],
              if (visibleDraftIds.isNotEmpty) ...[
                InkWell(
                  onTap: () async {
                    final cnt = await widget.db.confirmDrafts(ids: visibleDraftIds);
                    await widget.onRefresh();
                    if (cnt > 0) widget.onToast('已一键确认 $cnt 条草稿记录。');
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    height: 36,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: kInk,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      '全部确认 (${visibleDraftIds.length})',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              _filterChip(
                label: widget.trashEntries.isNotEmpty
                    ? '回收站 (${widget.trashEntries.length})'
                    : '回收站',
                active: _showTrash,
                onTap: () => setState(() => _showTrash = !_showTrash),
              ),
            ],
          ),
        ),

        if (_showTrash) ...[
          const SizedBox(height: 10),
          _buildTrashPanel(),
        ],

        const SizedBox(height: 10),
        DateFilterBar(
          selectedDate: widget.selectedDate,
          onSelectDate: widget.onSelectDate,
          activeDates: activeDates,
        ),
        const SizedBox(height: 10),

        if (visibleEntries.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: kBorder),
            ),
            child: Column(
              children: [
                Text(
                  widget.selectedDate == 'all' ? '时间线还是空的' : '${widget.selectedDate} 暂无记录',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: kInk),
                ),
                const SizedBox(height: 6),
                const Text(
                  '输入“140.2”、“早餐鸡蛋玉米”或拍照即可离线记录，联网后自动识图解析。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: kMuted),
                ),
                if (widget.selectedDate != 'all' && widget.entries.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => widget.onSelectDate('all'),
                    child: const Text('查看全部日期记录', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ],
            ),
          )
        else
          for (final mapEntry in grouped.entries) ...[
            _buildDayHeader(mapEntry.key, mapEntry.value.length, dayTotals[mapEntry.key]),
            const SizedBox(height: 6),
            for (final entry in mapEntry.value) ...[
              _buildEntryCard(entry),
              const SizedBox(height: 8),
            ],
          ],
      ],
    );
  }

  Widget _buildComposer() {
    final today = localTodayIso();
    final yesterday = localOffsetIso(-1);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Apple HIG style segmented control
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFEFF2),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _modeChip('AI 记录', _useAi, () => setState(() => _useAi = true)),
                    const SizedBox(width: 2),
                    _modeChip('快捷手记', !_useAi, () => setState(() => _useAi = false)),
                  ],
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: () async {
                  final initial = DateTime.tryParse(_composerDate) ?? DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: initial,
                    firstDate: DateTime(2024),
                    lastDate: DateTime.now().add(const Duration(days: 7)),
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _composerDate = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                    });
                  }
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF4F4F5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.event_outlined, size: 15, color: kInk),
                      const SizedBox(width: 5),
                      Text(
                        _composerDate == today
                            ? '今天'
                            : _composerDate == yesterday
                                ? '昨天'
                                : _composerDate.substring(5),
                        style: const TextStyle(fontSize: 13, color: kInk, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (!_useAi) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final k in const [
                    (EntryKinds.weight, '体重'),
                    (EntryKinds.meal, '饮食'),
                    (EntryKinds.workout, '运动'),
                    (EntryKinds.note, '随记'),
                  ]) ...[
                    _filterChip(
                      label: k.$2,
                      active: _manualKind == k.$1,
                      onTap: () => setState(() => _manualKind = k.$1),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _manualNumCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(fontSize: 12.5),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: _manualKind == EntryKinds.weight
                          ? '体重 (斤)'
                          : _manualKind == EntryKinds.meal
                              ? '热量 (kcal)'
                              : _manualKind == EntryKinds.workout
                                  ? '消耗 (kcal)'
                                  : '睡眠小时 (可选)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                if (_manualKind == EntryKinds.meal || _manualKind == EntryKinds.workout) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _manualSubCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(fontSize: 12.5),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: _manualKind == EntryKinds.meal ? '蛋白 g (可选)' : '距离 km (可选)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _textCtrl,
            minLines: 1,
            maxLines: 4,
            style: const TextStyle(fontSize: 15, height: 1.4),
            decoration: InputDecoration(
              hintText: _useAi
                  ? '记一句饮食、体重、骑行，或拍照/选图自动拆解…'
                  : '备注描述（可选）…',
              hintStyle: const TextStyle(fontSize: 14, color: kMuted),
              filled: true,
              fillColor: const Color(0xFFFAFAFA),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
          if (_pickedImages.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 58,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _pickedImages.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, idx) => Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(_pickedImages[idx], width: 56, height: 56, fit: BoxFit.cover),
                    ),
                    Positioned(
                      right: 2,
                      top: 2,
                      child: InkWell(
                        onTap: () => setState(() => _pickedImages.removeAt(idx)),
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
          ],
          if (_progressText != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.8),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(_progressText!,
                      style: const TextStyle(fontSize: 11.5, color: kMuted)),
                ),
              ],
            ),
          ],
          if (_errorText != null) ...[
            const SizedBox(height: 6),
            Text(_errorText!, style: const TextStyle(fontSize: 11.5, color: Color(0xFFE11D48))),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              _smallIconBtn(
                icon: Icons.photo_library_outlined,
                tooltip: '从相册选图（自动转 JPEG）',
                onTap: _busy ? null : () => _pickImages(camera: false),
              ),
              const SizedBox(width: 8),
              _smallIconBtn(
                icon: Icons.photo_camera_outlined,
                tooltip: '拍照',
                onTap: _busy ? null : () => _pickImages(camera: true),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _busy ? null : _submitComposer,
                style: FilledButton.styleFrom(
                  backgroundColor: kInk,
                  minimumSize: const Size(104, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: _busy
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.send_rounded, size: 16),
                label: Text(_useAi ? '记一笔' : '保存',
                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTrashPanel() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('回收站（可恢复或彻底删除）',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk)),
              TextButton(
                onPressed: () => setState(() => _showTrash = false),
                child: const Text('收起', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
          if (widget.trashEntries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('回收站为空。', style: TextStyle(fontSize: 12, color: kMuted)),
            )
          else
            for (final item in widget.trashEntries)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAFAFA),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.summary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                            Text('${item.occurredDate} · ${_kindLabel(item.kind)}',
                                style: const TextStyle(fontSize: 10.5, color: kMuted)),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await widget.db.restoreEntry(item.id);
                          await widget.onRefresh();
                          widget.onToast('已恢复记录。');
                        },
                        child: const Text('恢复', style: TextStyle(fontSize: 11.5)),
                      ),
                      TextButton(
                        onPressed: () async {
                          await widget.db.purgeEntry(item.id);
                          widget.media.cleanupOrphanFiles(
                            await widget.db.getAllReferencedMediaUrls(),
                          );
                          await widget.onRefresh();
                        },
                        child: const Text('彻底删',
                            style: TextStyle(fontSize: 11.5, color: Color(0xFFE11D48))),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildDayHeader(
    String date,
    int count,
    ({int intake, int burn, double? weightJin})? stats,
  ) {
    final parts = <String>[];
    if (stats != null) {
      if (stats.intake > 0) parts.add('摄入 ${stats.intake}');
      if (stats.burn > 0) parts.add('消耗 ${stats.burn}');
      if (stats.weightJin != null) parts.add('${stats.weightJin} 斤');
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            formatDayHeading(date),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk),
          ),
          Text(
            '${parts.isNotEmpty ? '${parts.join(' · ')} · ' : ''}$count 条',
            style: const TextStyle(fontSize: 11, color: kMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildEntryCard(EntryItem entry) {
    final key = _cardKeys.putIfAbsent(entry.id, () => GlobalKey());
    final isDraft = entry.status == EntryStatuses.draft;
    final isPending = entry.status == EntryStatuses.pendingAi;
    final isHighlighted = widget.highlightedEntryId == entry.id;
    final timeStr = entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '--:--';

    return Container(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isHighlighted
              ? kInk
              : isDraft || isPending
                  ? const Color(0xFFFCD34D)
                  : kBorder,
          width: isHighlighted ? 2 : 1,
        ),
        boxShadow: isHighlighted
            ? [BoxShadow(color: kInk.withValues(alpha: 0.12), blurRadius: 12)]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _kindBadge(entry.kind),
              if (isDraft) ...[
                const SizedBox(width: 6),
                _tagPill('AI 草稿 · 待确认', const Color(0xFFFEF3C7), const Color(0xFF92400E)),
              ] else if (isPending) ...[
                const SizedBox(width: 6),
                _tagPill('待联网解析', const Color(0xFFFEF3C7), const Color(0xFF92400E)),
              ],
              if (entry.isHalved) ...[
                const SizedBox(width: 6),
                _tagPill('已 ÷2', const Color(0xFFF4F4F5), kMuted),
              ],
              if (entry.isHighSodium) ...[
                const SizedBox(width: 6),
                _tagPill('高钠', const Color(0xFFFFF1F2), const Color(0xFFE11D48)),
              ],
              const Spacer(),
              InkWell(
                onTap: () => _pickEntryTime(entry),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F7F8),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.access_time, size: 13, color: kMuted),
                      const SizedBox(width: 4),
                      Text(timeStr,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: kMuted)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            entry.summary,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.3, color: kInk),
          ),
          if (_hasMetricChip(entry)) ...[
            const SizedBox(height: 4),
            _buildMetricChip(entry),
          ],
          if (entry.rawText.trim().isNotEmpty && entry.rawText.trim() != entry.summary.trim()) ...[
            const SizedBox(height: 6),
            Text(entry.rawText, style: const TextStyle(fontSize: 14, height: 1.45, color: kMuted)),
          ],
          if (entry.mediaUrls.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final url in entry.mediaUrls)
                  LocalMediaThumb(media: widget.media, relativeUrl: url, size: 80),
              ],
            ),
          ],
          if (entry.aiComment.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFFAFAFA),
                borderRadius: BorderRadius.circular(12),
              ),
              child: MarkdownBubble(
                content: entry.aiComment,
                baseStyle: const TextStyle(fontSize: 13.5, height: 1.45, color: kMuted),
              ),
            ),
          ],
          const SizedBox(height: 10),
          const Divider(height: 1, color: Color(0xFFF1F1F3)),
          const SizedBox(height: 6),
          Row(
            children: [
              if (isDraft) ...[
                InkWell(
                  onTap: () async {
                    await widget.db.updateEntry(entry.id, status: EntryStatuses.confirmed);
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
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check, size: 15, color: Colors.white),
                        SizedBox(width: 4),
                        Text('确认记录',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (entry.kind == EntryKinds.meal) ...[
                _cardActionBtn(
                  icon: Icons.exposure_outlined,
                  label: entry.isHalved ? '×2 还原' : '÷2 折半',
                  onTap: () async {
                    await widget.db.toggleHalveMeal(entry.id);
                    await widget.onRefresh();
                  },
                ),
                const SizedBox(width: 6),
              ],
              _cardActionBtn(
                icon: Icons.edit_outlined,
                label: '编辑',
                onTap: () => _openEditSheet(entry),
              ),
              const Spacer(),
              _cardActionBtn(
                icon: Icons.delete_outline,
                label: '删除',
                danger: true,
                onTap: () => _confirmDeleteEntry(entry),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickEntryTime(EntryItem entry) async {
    final curStr = entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '08:00';
    final parts = curStr.split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 8,
      minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
    );
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null) return;
    final hh = picked.hour.toString().padLeft(2, '0');
    final mm = picked.minute.toString().padLeft(2, '0');
    await widget.db.updateEntry(
      entry.id,
      occurredAt: '${entry.occurredDate}T$hh:$mm:00',
    );
    await widget.onRefresh();
  }

  Future<void> _confirmDeleteEntry(EntryItem entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移入回收站？', style: TextStyle(fontSize: 15)),
        content: Text('“${entry.summary}” 删除后可在回收站恢复。', style: const TextStyle(fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.db.deleteEntry(entry.id);
      await widget.onRefresh();
    }
  }

  Future<void> _openEditSheet(EntryItem entry) async {
    final summaryCtrl = TextEditingController(text: entry.summary);
    final rawCtrl = TextEditingController(text: entry.rawText);
    final m1Ctrl = TextEditingController(
      text: entry.kind == EntryKinds.meal
          ? '${entry.kcal}'
          : entry.kind == EntryKinds.workout
              ? '${entry.activeKcal}'
              : entry.kind == EntryKinds.weight
                  ? '${entry.jin ?? ''}'
                  : '${entry.sleepHours ?? ''}',
    );
    final m2Ctrl = TextEditingController(
      text: entry.kind == EntryKinds.meal
          ? '${entry.proteinG}'
          : entry.kind == EntryKinds.workout
              ? '${entry.distanceKm ?? ''}'
              : '',
    );
    final hintCtrl = TextEditingController();
    var editDate = entry.occurredDate;
    var editTime = entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '08:00';
    var highSodium = entry.isHighSodium;
    var recalcBusy = false;
    String? err;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('编辑记录',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kInk)),
                    const Spacer(),
                    TextButton(
                      onPressed: () async {
                        final p = await showDatePicker(
                          context: ctx,
                          initialDate: DateTime.tryParse(editDate) ?? DateTime.now(),
                          firstDate: DateTime(2024),
                          lastDate: DateTime.now().add(const Duration(days: 7)),
                        );
                        if (p != null) {
                          setModalState(() {
                            editDate = '${p.year}-${p.month.toString().padLeft(2, '0')}-${p.day.toString().padLeft(2, '0')}';
                          });
                        }
                      },
                      child: Text(editDate, style: const TextStyle(fontSize: 12)),
                    ),
                    TextButton(
                      onPressed: () async {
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
                            editTime = '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}';
                          });
                        }
                      },
                      child: Text(editTime, style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: summaryCtrl,
                  decoration: const InputDecoration(labelText: '标题摘要', isDense: true),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: m1Ctrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: entry.kind == EntryKinds.meal
                              ? '热量 (kcal)'
                              : entry.kind == EntryKinds.workout
                                  ? '消耗 (kcal)'
                                  : entry.kind == EntryKinds.weight
                                      ? '体重 (斤)'
                                      : '睡眠 (小时)',
                        ),
                      ),
                    ),
                    if (entry.kind == EntryKinds.meal || entry.kind == EntryKinds.workout) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: m2Ctrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: entry.kind == EntryKinds.meal ? '蛋白 (g)' : '距离 (km)',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (entry.kind == EntryKinds.meal)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: highSodium,
                    onChanged: (v) => setModalState(() => highSodium = v ?? false),
                    title: const Text('偏咸 / 高钠餐食', style: TextStyle(fontSize: 12.5)),
                  ),
                TextField(
                  controller: rawCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: '原始描述', isDense: true),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: hintCtrl,
                        style: const TextStyle(fontSize: 12),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'AI 重算补充说明（如：米饭只吃一半）',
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
                                final snap = await widget.db.buildDynamicContextSnapshot(localTodayIso());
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
                                widget.onToast('已用 AI 重新估算热量与明细。');
                              } catch (e) {
                                setModalState(() => err = '$e');
                              } finally {
                                setModalState(() => recalcBusy = false);
                              }
                            },
                      child: recalcBusy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('AI 重算', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                if (err != null) ...[
                  const SizedBox(height: 6),
                  Text(err!, style: const TextStyle(fontSize: 11.5, color: Color(0xFFE11D48))),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      final nextPayload = Map<String, dynamic>.from(entry.payload);
                      if (entry.kind == EntryKinds.meal) {
                        if (m1Ctrl.text.trim().isNotEmpty) {
                          nextPayload['kcal'] = double.tryParse(m1Ctrl.text.trim())?.round() ?? 0;
                        }
                        if (m2Ctrl.text.trim().isNotEmpty) {
                          nextPayload['protein_g'] = double.tryParse(m2Ctrl.text.trim()) ?? 0;
                        }
                        nextPayload['is_high_sodium'] = highSodium;
                      } else if (entry.kind == EntryKinds.workout) {
                        if (m1Ctrl.text.trim().isNotEmpty) {
                          nextPayload['active_kcal'] = double.tryParse(m1Ctrl.text.trim())?.round() ?? 0;
                        }
                        if (m2Ctrl.text.trim().isNotEmpty) {
                          nextPayload['distance_km'] = double.tryParse(m2Ctrl.text.trim()) ?? 0;
                        }
                      } else if (entry.kind == EntryKinds.weight) {
                        final j = double.tryParse(m1Ctrl.text.trim());
                        if (j != null && j > 0) {
                          nextPayload['jin'] = double.parse(j.toStringAsFixed(2));
                          nextPayload['kg'] = double.parse((j / 2).toStringAsFixed(2));
                        }
                      } else if (m1Ctrl.text.trim().isNotEmpty) {
                        nextPayload['sleep_hours'] = double.tryParse(m1Ctrl.text.trim());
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
                    },
                    style: FilledButton.styleFrom(backgroundColor: kInk),
                    child: const Text('保存修改'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetricChip(EntryItem entry) {
    if (entry.kind == EntryKinds.meal) {
      return Text(
        '${entry.kcal} kcal${entry.proteinG > 0 ? ' · 蛋白 ${entry.proteinG}g' : ''}',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kInk),
      );
    }
    if (entry.kind == EntryKinds.workout) {
      final parts = <String>[
        if (entry.distanceKm != null && entry.distanceKm! > 0) '${entry.distanceKm} km',
        if (entry.durationMin != null && entry.durationMin! > 0) '${entry.durationMin} min',
        if (entry.activeKcal > 0) '${entry.activeKcal} kcal',
      ];
      return Text(
        parts.join(' · '),
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0369A1)),
      );
    }
    if (entry.kind == EntryKinds.weight && entry.jin != null) {
      return Text(
        '${entry.jin} 斤',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF6D28D9)),
      );
    }
    if (entry.sleepHours != null && entry.sleepHours! > 0) {
      return Text('睡眠 ${entry.sleepHours}h', style: const TextStyle(fontSize: 12, color: kMuted));
    }
    return const SizedBox.shrink();
  }

  String _kindLabel(String kind) => switch (kind) {
        EntryKinds.meal => '饮食',
        EntryKinds.workout => '运动',
        EntryKinds.weight => '体重',
        _ => '随记',
      };

  Widget _kindBadge(String kind) {
    final (label, bg, fg) = switch (kind) {
      EntryKinds.meal => ('饮食', const Color(0xFFFFFBEB), const Color(0xFFB45309)),
      EntryKinds.workout => ('运动', const Color(0xFFF0F9FF), const Color(0xFF0369A1)),
      EntryKinds.weight => ('体重', const Color(0xFFF5F3FF), const Color(0xFF6D28D9)),
      _ => ('随记', const Color(0xFFF4F4F5), kInk),
    };
    return _tagPill(label, bg, fg);
  }

  Widget _tagPill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
    );
  }

  Widget _modeChip(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 32,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: active
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 4)]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? kInk : kMuted,
          ),
        ),
      ),
    );
  }

  bool _hasMetricChip(EntryItem entry) {
    if (entry.kind == EntryKinds.meal) return true;
    if (entry.kind == EntryKinds.workout) {
      return (entry.distanceKm ?? 0) > 0 || (entry.durationMin ?? 0) > 0 || entry.activeKcal > 0;
    }
    if (entry.kind == EntryKinds.weight) return entry.jin != null;
    return (entry.sleepHours ?? 0) > 0;
  }

  Widget _smallIconBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kBorder),
            color: Colors.white,
          ),
          child: Icon(icon, size: 21, color: kInk),
        ),
      ),
    );
  }

  Widget _cardActionBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool danger = false,
  }) {
    final fg = danger ? const Color(0xFFE11D48) : kInk;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: danger ? const Color(0xFFFFF1F2) : const Color(0xFFF4F4F5),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: fg)),
          ],
        ),
      ),
    );
  }

  Widget _filterChip({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 36,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: active ? kInk : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: active ? kInk : kBorder),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? Colors.white : kInk,
          ),
        ),
      ),
    );
  }
}
