import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../data/app_db.dart';
import '../../data/media_store.dart';
import '../../models/delta_models.dart';
import '../../services/ai_client.dart';
import '../widgets/shared_widgets.dart';

Future<void> showRecordComposerSheet({
  required BuildContext context,
  required AppDb db,
  required MediaStore media,
  required String initialDate,
  required double initialWeightJin,
  required Future<void> Function() onRefresh,
  required void Function(String message) onToast,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kCanvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _RecordComposerSheet(
      db: db,
      media: media,
      initialDate: initialDate,
      initialWeightJin: initialWeightJin,
      onRefresh: onRefresh,
      onToast: onToast,
    ),
  );
}

class _RecordComposerSheet extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final String initialDate;
  final double initialWeightJin;
  final Future<void> Function() onRefresh;
  final void Function(String message) onToast;

  const _RecordComposerSheet({
    required this.db,
    required this.media,
    required this.initialDate,
    required this.initialWeightJin,
    required this.onRefresh,
    required this.onToast,
  });

  @override
  State<_RecordComposerSheet> createState() => _RecordComposerSheetState();
}

class _RecordComposerSheetState extends State<_RecordComposerSheet> {
  final _picker = ImagePicker();
  final _aiTextCtrl = TextEditingController();
  final _manualTitleCtrl = TextEditingController();
  final _manualNoteCtrl = TextEditingController();

  bool _isAiMode = true;
  String _manualKind = EntryKinds.meal;
  late String _composerDate;
  int _manualMealKcal = 500;
  int _manualWorkoutKcal = 300;
  double? _manualProteinG;
  double? _manualDistanceKm;
  late double _manualWeightJin;
  double? _manualSleepHours;

  final List<File> _pickedImages = [];
  List<FrequentEntryTemplate> _templates = const [];
  bool _busy = false;
  String? _statusText;
  String? _error;

  @override
  void initState() {
    super.initState();
    _composerDate = widget.initialDate;
    _manualWeightJin = widget.initialWeightJin;
    _loadTemplates();
  }

  Future<void> _loadTemplates() async {
    final list = await widget.db.getFrequentEntryTemplates(limit: 5);
    if (mounted) {
      setState(() => _templates = list);
    }
  }

  @override
  void dispose() {
    _aiTextCtrl.dispose();
    _manualTitleCtrl.dispose();
    _manualNoteCtrl.dispose();
    super.dispose();
  }

  Future<void> _applyTemplate(FrequentEntryTemplate tpl) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _statusText = '正在快捷复记…';
    });
    try {
      final created = await widget.db.duplicateEntryToDate(
        tpl.sample.id,
        targetDate: _composerDate,
      );
      if (created != null) {
        await widget.onRefresh();
        if (mounted) Navigator.pop(context);
        widget.onToast('已一键复记「${created.summary}」');
      } else if (mounted) {
        setState(() {
          _busy = false;
          _statusText = null;
          _error = '原记录已不存在，请刷新后重试';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = null;
          _error = '复记失败: $e';
        });
      }
    }
  }

  Future<void> _pickFrom({required bool camera}) async {
    if (_pickedImages.length >= 9 || _busy) return;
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
      if (mounted) setState(() => _error = '选图失败: $e');
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final now = DateTime.now();
    final occurredAt =
        '${_composerDate}T${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

    if (!_isAiMode) {
      final payload = <String, dynamic>{};
      var summary = _manualTitleCtrl.text.trim();
      final note = _manualNoteCtrl.text.trim();

      if (_manualKind == EntryKinds.weight) {
        final rounded = double.parse(_manualWeightJin.toStringAsFixed(2));
        payload['jin'] = rounded;
        payload['kg'] = double.parse((rounded / 2).toStringAsFixed(2));
        if (summary.isEmpty) summary = '空腹晨重';
      } else if (_manualKind == EntryKinds.meal) {
        if (_manualMealKcal <= 0) {
          setState(() => _error = '请选择有效热量 (kcal)');
          return;
        }
        payload['kcal'] = _manualMealKcal;
        if (_manualProteinG != null && _manualProteinG! > 0) {
          payload['protein_g'] = _manualProteinG;
        }
        if (summary.isEmpty) summary = '饮食记录';
      } else if (_manualKind == EntryKinds.workout) {
        if (_manualWorkoutKcal <= 0) {
          setState(() => _error = '请选择有效活动消耗 (kcal)');
          return;
        }
        payload['active_kcal'] = _manualWorkoutKcal;
        if (_manualDistanceKm != null && _manualDistanceKm! > 0) {
          payload['distance_km'] = _manualDistanceKm;
        }
        if (summary.isEmpty) summary = '运动记录';
      } else {
        if (summary.isEmpty &&
            note.isEmpty &&
            _pickedImages.isEmpty &&
            (_manualSleepHours == null || _manualSleepHours! <= 0)) {
          setState(() => _error = '请输入随记内容、选择睡眠时长或附加图片');
          return;
        }
        if (_manualSleepHours != null && _manualSleepHours! > 0) {
          payload['sleep_hours'] = _manualSleepHours;
        }
        if (summary.isEmpty) {
          summary = note.isNotEmpty
              ? note
              : (_manualSleepHours != null && _manualSleepHours! > 0
                  ? '睡眠 ${_manualSleepHours!.toStringAsFixed(1)}h'
                  : '图片随记');
        }
      }

      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        final mediaUrls = await widget.media.saveImageFiles(_pickedImages);
        await widget.db.insertEntry(
          occurredDate: _composerDate,
          occurredAt: occurredAt,
          kind: _manualKind,
          rawText: note.isNotEmpty ? note : summary,
          mediaUrls: mediaUrls,
          summary: summary,
          payload: payload,
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
        await widget.onRefresh();
        if (mounted) Navigator.pop(context);
        widget.onToast('已记录并更新当日账本');
      } catch (e) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = '保存失败: $e';
          });
        }
      }
      return;
    }

    final raw = _aiTextCtrl.text.trim();
    if (raw.isEmpty && _pickedImages.isEmpty) {
      setState(() => _error = '请先输入内容或附加图片');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _statusText = _pickedImages.isNotEmpty ? '正在准备图片并调用 AI…' : '正在调用 AI 拆解…';
    });

    try {
      final aiConfig = await widget.db.getAiConfig();
      final route = aiConfig.resolveRoute(_pickedImages.isNotEmpty);
      if (route.apiKey.isEmpty) {
        final mediaUrls = await widget.media.saveImageFiles(_pickedImages);
        final guessed = AiClient.guessSimpleEntry(raw);
        await widget.db.insertEntry(
          occurredDate: _composerDate,
          occurredAt: occurredAt,
          kind: guessed.kind,
          rawText: raw,
          mediaUrls: mediaUrls,
          summary: guessed.summary,
          payload: guessed.payload,
          aiComment: '未配置 AI，已直接记下。',
          status: EntryStatuses.confirmed,
        );
        await widget.onRefresh();
        if (mounted) Navigator.pop(context);
        widget.onToast('未配置 AI，已直接保存');
        return;
      }

      final dataUrls = <String>[];
      for (final f in _pickedImages) {
        final du = await widget.media.fileToDataUrl(f);
        if (du != null) dataUrls.add(du);
      }

      final pickedSnapshot = List<File>.from(_pickedImages);
      AiParseResult parsed;
      try {
        final snapshot = await widget.db.buildDynamicContextSnapshot(
          localTodayIso(),
          queryHint: raw,
        );
        parsed = await AiClient.parseTimelineLog(
          config: aiConfig,
          snapshot: snapshot,
          defaultDate: _composerDate,
          rawText: raw,
          imageDataUrls: dataUrls,
          onProgress: (msg) {
            if (mounted) setState(() => _statusText = msg);
          },
        );
      } catch (_) {
        final mediaUrls = await widget.media.saveImageFiles(pickedSnapshot);
        final guessed = AiClient.guessSimpleEntry(raw);
        await widget.db.insertEntry(
          occurredDate: _composerDate,
          occurredAt: occurredAt,
          kind: guessed.kind,
          rawText: raw,
          mediaUrls: mediaUrls,
          summary: guessed.summary,
          payload: guessed.payload,
          aiComment: '暂时连不上 AI，已先帮你存下，联网后可重试。',
          status: EntryStatuses.pendingAi,
        );
        await widget.onRefresh();
        if (mounted) Navigator.pop(context);
        widget.onToast('暂时连不上 AI，已先存好，联网后可重试');
        return;
      }

      final mediaUrls = await widget.media.saveImageFiles(pickedSnapshot);
      await AiClient.applyParsedEntries(
        db: widget.db,
        items: parsed.entries,
        rawText: raw,
        mediaUrls: mediaUrls,
      );
      await widget.onRefresh();
      if (mounted) Navigator.pop(context);
      widget.onToast(parsed.reply.isNotEmpty ? parsed.reply : '已记下，请核对一下');
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = null;
          _error = '保存失败: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: kHairline,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              // Header with Segmented Switch + Date + Cancel
              Container(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: kHairline)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: kSurface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _sheetSegment(
                            'AI 智能拆解',
                            _isAiMode,
                            () {
                              if (_busy) return;
                              setState(() {
                                _isAiMode = true;
                                _error = null;
                              });
                            },
                          ),
                          _sheetSegment(
                            '快捷手记',
                            !_isAiMode,
                            () {
                              if (_busy) return;
                              setState(() {
                                _isAiMode = false;
                                _error = null;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: _busy ? null : _openComposerDatePicker,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: kSurface,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _formatComposerDateLabel(_composerDate),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: kInk,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: Text('取消', style: TextStyle(fontSize: 14, color: kMuted)),
                    ),
                  ],
                ),
              ),

              // Frequent Quick-Repeat Templates Bar
              if (_templates.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 10, 0, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '常记一键复记',
                        style: TextStyle(fontSize: 12, color: kMuted),
                      ),
                      const SizedBox(height: 6),
                      ShaderMask(
                        shaderCallback: (bounds) => const LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Colors.white,
                            Colors.white,
                            Colors.transparent,
                          ],
                          stops: [0.0, 0.90, 1.0],
                        ).createShader(bounds),
                        blendMode: BlendMode.dstIn,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(right: 28),
                          child: Row(
                            children: [
                              for (final tpl in _templates)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: InkWell(
                                    onTap: _busy ? null : () => _applyTemplate(tpl),
                                    borderRadius: BorderRadius.circular(999),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: kSurface,
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(color: kHairline),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 5,
                                            height: 5,
                                            decoration: BoxDecoration(
                                              color: tpl.sample.kind == EntryKinds.workout
                                                  ? kCobaltAccent
                                                  : kAmberAccent,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(maxWidth: 130),
                                            child: Text(
                                              tpl.sample.summary,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                                color: kInk,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '${tpl.sample.kind == EntryKinds.workout ? tpl.sample.activeKcal : tpl.sample.kcal}',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: kMuted,
                                              fontFeatures: kTabularFigures,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              if (_isAiMode) _buildAiModeBody() else _buildManualModeBody(),
            ],
          ),
        ),
      ),
    );
  }

  String _formatComposerDateLabel(String isoDate) {
    final short = isoDate.length >= 10 ? isoDate.substring(5) : isoDate;
    if (isoDate == localTodayIso()) return '今天 $short';
    if (isoDate == localOffsetIso(-1)) return '昨天 $short';
    return short;
  }

  Future<void> _openComposerDatePicker() async {
    final today = localTodayIso();
    final yesterday = localOffsetIso(-1);
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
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
              const SizedBox(height: 14),
              Text(
                '记录日期',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: kInk),
              ),
              const SizedBox(height: 8),
              for (final opt in [
                (today, '今天（${today.substring(5)}）'),
                (yesterday, '昨天（${yesterday.substring(5)}）'),
                ('__custom__', '选择更早日期…'),
              ])
                InkWell(
                  onTap: () => Navigator.pop(ctx, opt.$1),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            opt.$2,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: _composerDate == opt.$1
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: kInk,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ),
                        if (_composerDate == opt.$1)
                          Icon(Icons.check_rounded, size: 18, color: kCobaltAccent),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice != '__custom__') {
      setState(() => _composerDate = choice);
      return;
    }
    final now = DateTime.now();
    final firstDate = DateTime(2020);
    final rawInitial = DateTime.tryParse(_composerDate) ?? now;
    final safeInitial = rawInitial.isAfter(now)
        ? now
        : (rawInitial.isBefore(firstDate) ? firstDate : rawInitial);
    final picked = await showDatePicker(
      context: context,
      initialDate: safeInitial,
      firstDate: firstDate,
      lastDate: now,
    );
    if (picked != null && mounted) {
      setState(() => _composerDate = fmtIsoDate(picked));
    }
  }

  Widget _buildImageStrip({required bool showIndexBadge}) {
    if (_pickedImages.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        SizedBox(
          height: 70,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _pickedImages.length < 9 ? _pickedImages.length + 1 : _pickedImages.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, idx) {
              if (idx >= _pickedImages.length) {
                return InkWell(
                  onTap: _busy ? null : () => _pickFrom(camera: false),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 64,
                    height: 64,
                    margin: const EdgeInsets.only(top: 4),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: kHairline),
                    ),
                    alignment: Alignment.center,
                    child: Icon(Icons.add_rounded, size: 22, color: kMuted),
                  ),
                );
              }
              return SizedBox(
                width: 68,
                height: 68,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 0,
                      top: 4,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: kHairline),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: Image.file(
                            _pickedImages[idx],
                            width: 64,
                            height: 64,
                            fit: BoxFit.cover,
                            cacheWidth: 160,
                            cacheHeight: 160,
                          ),
                        ),
                      ),
                    ),
                    if (showIndexBadge)
                      Positioned(
                        left: 4,
                        top: 8,
                        child: Container(
                          width: 18,
                          height: 18,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: kInk,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${idx + 1}',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: kOnInk,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: InkWell(
                        onTap: _busy ? null : () => setState(() => _pickedImages.removeAt(idx)),
                        child: Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: kSurface,
                            shape: BoxShape.circle,
                            border: Border.all(color: kHairline),
                          ),
                          child: Icon(Icons.close_rounded, size: 12, color: kSub),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        if (showIndexBadge) ...[
          const SizedBox(height: 6),
          Text(
            '已选 ${_pickedImages.length} 张 · 提交将按序编号【图0】~【图${_pickedImages.length - 1}】防串图（最多 9 张）',
            style: TextStyle(
              fontSize: 11.5,
              color: kMuted,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPhotoButtons() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _pickFrom(camera: true),
          style: OutlinedButton.styleFrom(
            foregroundColor: kSub,
            side: BorderSide(color: kHairline),
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: const Icon(Icons.photo_camera_outlined, size: 16),
          label: const Text('拍照', style: TextStyle(fontSize: 14)),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _pickFrom(camera: false),
          style: OutlinedButton.styleFrom(
            foregroundColor: kSub,
            side: BorderSide(color: kHairline),
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: const Icon(Icons.photo_library_outlined, size: 16),
          label: const Text('选图', style: TextStyle(fontSize: 14)),
        ),
      ],
    );
  }

  Widget _buildAiModeBody() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _aiTextCtrl,
            maxLines: 3,
            style: TextStyle(fontSize: 16, height: 1.5, color: kInk),
            decoration: InputDecoration(
              hintText: '吃了什么、做了什么，直接写下来…',
              hintStyle: TextStyle(fontSize: 15, color: kMuted),
              filled: true,
              fillColor: kSurface,
              contentPadding: const EdgeInsets.all(14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          _buildImageStrip(showIndexBadge: true),
          if (_statusText != null && _busy) ...[
            const SizedBox(height: 8),
            Text(_statusText!, style: TextStyle(fontSize: 12, color: kSub)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(fontSize: 12, color: kDanger)),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              _buildPhotoButtons(),
              const Spacer(),
              FilledButton(
                onPressed: _busy ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: kInk,
                  minimumSize: const Size(112, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: _busy
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: kOnInk),
                      )
                    : const Text(
                        '拆解并记录',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildManualModeBody() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (final k in const [
                (EntryKinds.meal, '饮食'),
                (EntryKinds.workout, '运动'),
                (EntryKinds.weight, '体重'),
                (EntryKinds.note, '随记'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: InkWell(
                      onTap: _busy ? null : () => setState(() => _manualKind = k.$1),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _manualKind == k.$1 ? kInk : kCanvas,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _manualKind == k.$1 ? kInk : kHairline,
                          ),
                        ),
                        child: Text(
                          k.$2,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _manualKind == k.$1 ? kOnInk : kSub,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _sheetField(
                  label: '标题',
                  ctrl: _manualTitleCtrl,
                  hint: _manualKind == EntryKinds.meal
                      ? '例如 午餐 · 食堂简餐'
                      : _manualKind == EntryKinds.workout
                          ? '例如 晚高峰骑行'
                          : _manualKind == EntryKinds.weight
                              ? '空腹晨重'
                              : '今日随记',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _wheelFormField(
                  label: switch (_manualKind) {
                    EntryKinds.meal => '热量 (kcal)',
                    EntryKinds.workout => '活动消耗 (kcal)',
                    EntryKinds.weight => '体重 ($weightUnitLabel)',
                    _ => '睡眠小时 (可选)',
                  },
                  valueText: switch (_manualKind) {
                    EntryKinds.meal => '$_manualMealKcal kcal',
                    EntryKinds.workout => '$_manualWorkoutKcal kcal',
                    EntryKinds.weight => formatWeight(_manualWeightJin),
                    _ => _manualSleepHours != null
                        ? '${_manualSleepHours!.toStringAsFixed(1)} h'
                        : '选择时长',
                  },
                  isPlaceholder: _manualKind == EntryKinds.note && _manualSleepHours == null,
                  onTap: () async {
                    if (_manualKind == EntryKinds.meal) {
                      final picked = await showIosIntWheelPicker(
                        context,
                        title: '输入饮食热量',
                        initialValue: _manualMealKcal,
                        min: 10,
                        max: 4000,
                        step: 10,
                        unit: 'kcal',
                        initialKeyboardMode: true,
                      );
                      if (picked != null && mounted) setState(() => _manualMealKcal = picked);
                    } else if (_manualKind == EntryKinds.workout) {
                      final picked = await showIosIntWheelPicker(
                        context,
                        title: '输入运动消耗',
                        initialValue: _manualWorkoutKcal,
                        min: 10,
                        max: 4000,
                        step: 10,
                        unit: 'kcal',
                        initialKeyboardMode: true,
                      );
                      if (picked != null && mounted) setState(() => _manualWorkoutKcal = picked);
                    } else if (_manualKind == EntryKinds.weight) {
                      final picked = await showIosDecimalWheelPicker(
                        context,
                        title: '选择体重',
                        initialValue: jinToDisplayWeight(_manualWeightJin),
                        minWhole: isWeightUnitKg ? 30 : 60,
                        maxWhole: isWeightUnitKg ? 150 : 300,
                        unit: weightUnitLabel,
                      );
                      if (picked != null && mounted) {
                        setState(() => _manualWeightJin = displayWeightToJin(picked));
                      }
                    } else {
                      final picked = await showIosDecimalWheelPicker(
                        context,
                        title: '选择睡眠时长',
                        initialValue: _manualSleepHours ?? 7.5,
                        minWhole: 1,
                        maxWhole: 16,
                        unit: 'h',
                        decimals: const [0, 5],
                      );
                      if (picked != null && mounted) setState(() => _manualSleepHours = picked);
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_manualKind == EntryKinds.meal || _manualKind == EntryKinds.workout) ...[
            _wheelFormField(
              label: _manualKind == EntryKinds.meal ? '蛋白质 g（可选）' : '距离 km（可选）',
              valueText: _manualKind == EntryKinds.meal
                  ? (_manualProteinG != null
                      ? '${_manualProteinG!.toStringAsFixed(1)} g'
                      : '选择蛋白质克数')
                  : (_manualDistanceKm != null
                      ? '${_manualDistanceKm!.toStringAsFixed(1)} km'
                      : '选择运动距离'),
              isPlaceholder: _manualKind == EntryKinds.meal
                  ? _manualProteinG == null
                  : _manualDistanceKm == null,
              onTap: () async {
                if (_manualKind == EntryKinds.meal) {
                  final picked = await showIosDecimalWheelPicker(
                    context,
                    title: '输入蛋白质',
                    initialValue: _manualProteinG ?? 25.0,
                    minWhole: 0,
                    maxWhole: 250,
                    unit: 'g',
                    initialKeyboardMode: true,
                  );
                  if (picked != null && mounted) setState(() => _manualProteinG = picked);
                } else {
                  final picked = await showIosDecimalWheelPicker(
                    context,
                    title: '输入运动距离',
                    initialValue: _manualDistanceKm ?? 5.0,
                    minWhole: 0,
                    maxWhole: 150,
                    unit: 'km',
                    initialKeyboardMode: true,
                  );
                  if (picked != null && mounted) setState(() => _manualDistanceKm = picked);
                }
              },
            ),
            const SizedBox(height: 12),
          ],
          _sheetField(
            label: '简短备注（可选）',
            ctrl: _manualNoteCtrl,
            hint: '鸡腿、炒青菜、米饭 120g',
          ),
          _buildImageStrip(showIndexBadge: false),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(fontSize: 12, color: kDanger)),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              _buildPhotoButtons(),
              const Spacer(),
              FilledButton(
                onPressed: _busy ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: kInk,
                  minimumSize: const Size(112, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text(
                  '保存记录',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sheetSegment(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? kCanvas : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: active
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 3)]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? kInk : kSub,
          ),
        ),
      ),
    );
  }

  Widget _wheelFormField({
    required String label,
    required String valueText,
    required VoidCallback onTap,
    bool isPlaceholder = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: kMuted)),
        const SizedBox(height: 5),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    valueText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isPlaceholder ? kMuted : kInk,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                Icon(Icons.unfold_more_rounded, size: 15, color: kMuted),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _sheetField({
    required String label,
    required TextEditingController ctrl,
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: kMuted)),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w400, color: kInk),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: TextStyle(fontSize: 14.5, color: kMuted),
            filled: true,
            fillColor: kSurface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    );
  }
}
