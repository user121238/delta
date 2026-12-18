import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'widgets/shared_widgets.dart';

class EntryDetailPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final EntryItem initialEntry;
  final double? fallbackWeightJin;
  final Future<void> Function() onChanged;
  final bool initialEditing;

  const EntryDetailPage({
    super.key,
    required this.db,
    required this.media,
    required this.initialEntry,
    this.fallbackWeightJin,
    required this.onChanged,
    this.initialEditing = false,
  });

  @override
  State<EntryDetailPage> createState() => _EntryDetailPageState();
}

class _EntryDetailPageState extends State<EntryDetailPage> {
  late EntryItem _entry;
  late bool _editing;
  bool _rawExpanded = false;
  bool _busy = false;
  bool _recalcBusy = false;

  late TextEditingController _summaryCtrl;
  late TextEditingController _rawCtrl;
  final _hintCtrl = TextEditingController();

  late String _editDate;
  late String _editTime;
  late int _editKcal;
  late double _editProtein;
  late double _editCarbs;
  late double _editFat;
  late bool _editHighSodium;
  double? _editDistanceKm;
  late double _editWeightJin;
  double? _editSleepHours;

  @override
  void initState() {
    super.initState();
    _entry = widget.initialEntry;
    _editing = widget.initialEditing;
    _summaryCtrl = TextEditingController();
    _rawCtrl = TextEditingController();
    _resetEditStateFromEntry();
  }

  void _resetEditStateFromEntry() {
    _summaryCtrl.text = _entry.summary;
    _rawCtrl.text = _entry.rawText;
    _editDate = _entry.occurredDate;
    _editTime =
        _entry.occurredAt.length >= 16 ? _entry.occurredAt.substring(11, 16) : '08:00';
    _editKcal = _entry.kind == EntryKinds.workout ? _entry.activeKcal : _entry.kcal;
    _editProtein = _entry.proteinG;
    _editCarbs = _entry.carbsG;
    _editFat = _entry.fatG;
    _editHighSodium = _entry.isHighSodium;
    _editDistanceKm = _entry.distanceKm;
    _editWeightJin = _entry.jin ?? widget.fallbackWeightJin ?? 140.0;
    _editSleepHours = _entry.sleepHours;
    _hintCtrl.clear();
  }

  @override
  void dispose() {
    _summaryCtrl.dispose();
    _rawCtrl.dispose();
    _hintCtrl.dispose();
    super.dispose();
  }

  String _titleForKind(String kind) => switch (kind) {
        EntryKinds.meal => '饮食详情',
        EntryKinds.workout => '运动详情',
        EntryKinds.weight => '体重详情',
        _ => '随记详情',
      };

  Color _accentForKind(String kind) => switch (kind) {
        EntryKinds.meal => kAmberAccent,
        EntryKinds.workout => kCobaltAccent,
        EntryKinds.weight => kIndigoAccent,
        _ => kInk,
      };

  Future<void> _confirmDraft() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final updated =
          await widget.db.updateEntry(_entry.id, status: EntryStatuses.confirmed);
      if (updated != null) {
        _entry = updated;
      }
      await widget.onChanged();
      if (mounted) {
        setState(() {});
        showAppToast(context, '已确认记录并计入账本');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleHalve() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final updated = await widget.db.toggleHalveMeal(_entry.id);
      if (updated != null) {
        _entry = updated;
        _resetEditStateFromEntry();
      }
      await widget.onChanged();
      if (mounted) {
        setState(() {});
        showAppToast(
          context,
          _entry.isHalved ? '已按双人份 ÷2 折算' : '已恢复整份记录',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveEdits() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final nextPayload = Map<String, dynamic>.from(_entry.payload);
      if (_entry.kind == EntryKinds.meal) {
        nextPayload['kcal'] = _editKcal;
        nextPayload['protein_g'] = _editProtein;
        nextPayload['carbs_g'] = _editCarbs;
        nextPayload['fat_g'] = _editFat;
        nextPayload['is_high_sodium'] = _editHighSodium;
      } else if (_entry.kind == EntryKinds.workout) {
        nextPayload['active_kcal'] = _editKcal;
        if (_editDistanceKm != null) {
          nextPayload['distance_km'] = _editDistanceKm;
        }
      } else if (_entry.kind == EntryKinds.weight) {
        nextPayload['jin'] = double.parse(_editWeightJin.toStringAsFixed(2));
        nextPayload['kg'] = double.parse((_editWeightJin / 2).toStringAsFixed(2));
      } else if (_editSleepHours != null && _editSleepHours! > 0) {
        nextPayload['sleep_hours'] = _editSleepHours;
      }

      final updated = await widget.db.updateEntry(
        _entry.id,
        occurredDate: _editDate,
        occurredAt: '${_editDate}T$_editTime:00',
        summary: _summaryCtrl.text.trim(),
        rawText: _rawCtrl.text,
        payload: nextPayload,
      );
      if (updated != null) {
        _entry = updated;
      }
      await widget.onChanged();
      if (mounted) {
        setState(() {
          _editing = false;
          _resetEditStateFromEntry();
        });
        showAppToast(context, '已更新修改');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recalculateWithAi() async {
    if (_recalcBusy || _busy) return;
    setState(() => _recalcBusy = true);
    try {
      final aiConfig = await widget.db.getAiConfig();
      final snap = await widget.db.buildDynamicContextSnapshot(localTodayIso());
      final imgs = await widget.media.loadAsDataUrls(_entry.mediaUrls);
      final rec = await AiClient.recalculateEntry(
        config: aiConfig,
        snapshot: snap,
        existing: _entry,
        rawTextOverride: _rawCtrl.text,
        hint: _hintCtrl.text,
        imageDataUrls: imgs,
      );
      final updated = await widget.db.updateEntry(
        _entry.id,
        summary: rec.summary,
        payload: rec.payload,
        aiComment: rec.aiComment,
        rawText: _rawCtrl.text,
      );
      if (updated != null) {
        _entry = updated;
      }
      await widget.onChanged();
      if (mounted) {
        setState(() {
          _editing = false;
          _resetEditStateFromEntry();
        });
        showAppToast(context, '已用 AI 重新估算热量与明细');
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'AI 重算失败: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _recalcBusy = false);
    }
  }

  Future<void> _pickPrimaryMetric() async {
    if (_entry.kind == EntryKinds.weight) {
      final picked = await showIosDecimalWheelPicker(
        context,
        title: '选择体重',
        initialValue: _editWeightJin,
        minWhole: 60,
        maxWhole: 300,
        unit: '斤',
      );
      if (picked != null && mounted) setState(() => _editWeightJin = picked);
    } else if (_entry.kind == EntryKinds.note) {
      final picked = await showIosDecimalWheelPicker(
        context,
        title: '选择睡眠时长',
        initialValue: _editSleepHours ?? 7.5,
        minWhole: 1,
        maxWhole: 16,
        unit: 'h',
        decimals: const [0, 5],
      );
      if (picked != null && mounted) setState(() => _editSleepHours = picked);
    } else {
      final picked = await showIosIntWheelPicker(
        context,
        title: _entry.kind == EntryKinds.meal ? '输入饮食热量' : '输入运动消耗',
        initialValue: _editKcal,
        min: 0,
        max: 4000,
        step: 10,
        unit: 'kcal',
        initialKeyboardMode: true,
      );
      if (picked != null && mounted) setState(() => _editKcal = picked);
    }
  }

  PreferredSizeWidget _buildAppBar() {
    if (_editing) {
      return AppBar(
        backgroundColor: kCanvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leadingWidth: 68,
        leading: TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                    _editing = false;
                    _resetEditStateFromEntry();
                  }),
          child: const Text('取消', style: TextStyle(fontSize: 15, color: kSub)),
        ),
        centerTitle: true,
        title: const Text(
          '编辑记录',
          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: kInk),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : _saveEdits,
            child: const Text(
              '保存',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: kCobaltAccent,
              ),
            ),
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: kHairline),
        ),
      );
    }

    return AppBar(
      backgroundColor: kCanvas,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      leading: IconButton(
        tooltip: '返回',
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: kInk),
      ),
      title: Text(
        _titleForKind(_entry.kind),
        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: kInk),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _editing = true),
          child: const Text(
            '编辑',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w500,
              color: kCobaltAccent,
            ),
          ),
        ),
      ],
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(height: 1, color: kHairline),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: _buildAppBar(),
      body: _editing ? _buildEditBody() : _buildReadOnlyBody(),
    );
  }

  Widget _buildReadOnlyBody() {
    final timeStr =
        _entry.occurredAt.length >= 16 ? _entry.occurredAt.substring(11, 16) : '--:--';
    final dotColor = _accentForKind(_entry.kind);

    final (metricVal, metricUnit) = switch (_entry.kind) {
      EntryKinds.meal => ('${_entry.kcal}', 'kcal'),
      EntryKinds.workout => ('${_entry.activeKcal}', 'kcal'),
      EntryKinds.weight => (
          _entry.jin != null ? _entry.jin!.toStringAsFixed(1) : '--',
          '斤',
        ),
      _ => (
          _entry.sleepHours != null ? _entry.sleepHours!.toStringAsFixed(1) : '--',
          'h',
        ),
    };

    final totalMacros = _entry.proteinG + _entry.carbsG + _entry.fatG;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      children: [
        if (_entry.status == EntryStatuses.draft) ...[
          FilledButton.icon(
            onPressed: _busy ? null : _confirmDraft,
            style: FilledButton.styleFrom(
              backgroundColor: kEmeraldAccent,
              minimumSize: const Size(double.infinity, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.check_rounded, size: 17),
            label: const Text('确认记录并计入账本',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 12),
        ],

        // Primary Summary & Core Metric Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: kCanvas,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '${_entry.occurredDate} · $timeStr',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: kMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  const Spacer(),
                  if (_entry.status == EntryStatuses.draft)
                    _pill('草稿', const Color(0xFFFEF3C7), const Color(0xFF92400E))
                  else if (_entry.isHalved)
                    _pill('÷2 折算', kSurface, kSub),
                  if (_entry.isHighSodium) ...[
                    const SizedBox(width: 6),
                    _pill('高钠', const Color(0xFFFFF1F2), kDanger),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _entry.summary,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                  color: kInk,
                ),
              ),
              if (metricVal != '--') ...[
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      metricVal,
                      style: TextStyle(
                        fontSize: 36,
                        height: 1.0,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                        color: dotColor,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      metricUnit,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: kSub,
                      ),
                    ),
                    const Spacer(),
                    if (_entry.kind == EntryKinds.meal)
                      InkWell(
                        onTap: _busy ? null : _toggleHalve,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: _entry.isHalved
                                ? kEmeraldAccent.withValues(alpha: 0.1)
                                : kSurface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _entry.isHalved ? kEmeraldAccent : kHairline,
                            ),
                          ),
                          child: Text(
                            _entry.isHalved ? '已按 ÷2 折算' : '÷2 双人份折半',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _entry.isHalved ? kEmeraldAccent : kInk,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),

        // Macro Ratios / Workout Route Details
        if (_entry.kind == EntryKinds.meal && (totalMacros > 0 || _entry.mealItems.isNotEmpty)) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kCanvas,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (totalMacros > 0) ...[
                  const Text(
                    '三大营养素与占比',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kInk),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 7,
                      child: Row(
                        children: [
                          if (_entry.proteinG > 0)
                            Expanded(
                              flex: (_entry.proteinG * 10).round().clamp(1, 10000),
                              child: Container(color: kIndigoAccent),
                            ),
                          if (_entry.carbsG > 0)
                            Expanded(
                              flex: (_entry.carbsG * 10).round().clamp(1, 10000),
                              child: Container(color: kAmberAccent),
                            ),
                          if (_entry.fatG > 0)
                            Expanded(
                              flex: (_entry.fatG * 10).round().clamp(1, 10000),
                              child: Container(color: kSub.withValues(alpha: 0.7)),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _macroStat('蛋白质', _entry.proteinG, totalMacros, kIndigoAccent),
                      _macroStat('碳水化合物', _entry.carbsG, totalMacros, kAmberAccent),
                      _macroStat('脂肪', _entry.fatG, totalMacros, kSub),
                    ],
                  ),
                ],
                if (_entry.mealItems.isNotEmpty) ...[
                  if (totalMacros > 0) ...[
                    const SizedBox(height: 14),
                    const Divider(height: 1, color: kHairline),
                    const SizedBox(height: 12),
                  ],
                  const Text(
                    '食物明细',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kInk),
                  ),
                  const SizedBox(height: 8),
                  for (final item in _entry.mealItems)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.amount != null && item.amount!.isNotEmpty
                                  ? '${item.name} · ${item.amount}'
                                  : item.name,
                              style: const TextStyle(fontSize: 14, color: kInk),
                            ),
                          ),
                          Text(
                            '${item.kcal} kcal',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: kSub,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ] else if (_entry.kind == EntryKinds.workout) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kCanvas,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  width: 72,
                  height: 48,
                  decoration: BoxDecoration(
                    color: kSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: WorkoutRouteThumb(seed: _entry.id, width: 54, height: 34),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      if (_entry.distanceKm != null && _entry.distanceKm! > 0)
                        _kvStat('距离', '${_entry.distanceKm!.toStringAsFixed(1)} km'),
                      if (_entry.durationMin != null && _entry.durationMin! > 0)
                        _kvStat('时长', '${_entry.durationMin} 分钟'),
                      if (_entry.avgHr != null && _entry.avgHr! > 0)
                        _kvStat('均心率', '${_entry.avgHr} BPM'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],

        // Photos
        if (_entry.mediaUrls.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kCanvas,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '关联图片 (${_entry.mediaUrls.length})',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kInk),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final url in _entry.mediaUrls)
                      LocalMediaThumb(
                        media: widget.media,
                        relativeUrl: url,
                        size: 96,
                        borderRadius: 12,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],

        // AI Insight
        if (_entry.aiComment.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kCanvas,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'AI 点评与洞察',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kInk),
                ),
                const SizedBox(height: 8),
                MarkdownBubble(content: _entry.aiComment),
              ],
            ),
          ),
        ],

        // Collapsible Raw Input
        if (_entry.rawText.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: kCanvas,
              borderRadius: BorderRadius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () => setState(() => _rawExpanded = !_rawExpanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        const Text(
                          '原始录入留档',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: kSub),
                        ),
                        const Spacer(),
                        AnimatedRotation(
                          turns: _rawExpanded ? 0.5 : 0.0,
                          duration: const Duration(milliseconds: 180),
                          child: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: kMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_rawExpanded) ...[
                  const Divider(height: 1, indent: 16, color: kHairline),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Text(
                      _entry.rawText.trim(),
                      style: const TextStyle(fontSize: 14, height: 1.5, color: kSub),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildEditBody() {
    final primaryText = switch (_entry.kind) {
      EntryKinds.weight => '${_editWeightJin.toStringAsFixed(1)} 斤',
      EntryKinds.note => _editSleepHours != null
          ? '${_editSleepHours!.toStringAsFixed(1)} h'
          : '未记录',
      _ => '$_editKcal kcal',
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      children: [
        // Date & Time
        Material(
          color: kCanvas,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                title: const Text('记录日期', style: TextStyle(fontSize: 15, color: kInk)),
                trailing: Text(
                  _editDate,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: kCobaltAccent,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                onTap: () async {
                  final initial = DateTime.tryParse(_editDate) ?? DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: initial.isAfter(DateTime.now()) ? DateTime.now() : initial,
                    firstDate: DateTime(2024),
                    lastDate: DateTime.now(),
                  );
                  if (picked != null && mounted) {
                    setState(() => _editDate = fmtIsoDate(picked));
                  }
                },
              ),
              const Divider(height: 1, indent: 16, color: kHairline),
              ListTile(
                title: const Text('记录时间', style: TextStyle(fontSize: 15, color: kInk)),
                trailing: Text(
                  _editTime,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: kCobaltAccent,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                onTap: () async {
                  final parts = _editTime.split(':');
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(
                      hour: int.tryParse(parts[0]) ?? 8,
                      minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
                    ),
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _editTime =
                          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                    });
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Core Values Card
        Material(
          color: kCanvas,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                title: Text(
                  switch (_entry.kind) {
                    EntryKinds.weight => '空腹体重',
                    EntryKinds.note => '睡眠时长',
                    EntryKinds.workout => '活动消耗',
                    _ => '餐食热量',
                  },
                  style: const TextStyle(fontSize: 15, color: kInk),
                ),
                trailing: Text(
                  primaryText,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: kInk,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                onTap: _pickPrimaryMetric,
              ),
              if (_entry.kind == EntryKinds.meal) ...[
                const Divider(height: 1, indent: 16, color: kHairline),
                _macroEditTile(
                  label: '蛋白质',
                  value: _editProtein,
                  maxWhole: 250,
                  onChanged: (v) => setState(() => _editProtein = v),
                ),
                const Divider(height: 1, indent: 16, color: kHairline),
                _macroEditTile(
                  label: '碳水化合物',
                  value: _editCarbs,
                  maxWhole: 400,
                  onChanged: (v) => setState(() => _editCarbs = v),
                ),
                const Divider(height: 1, indent: 16, color: kHairline),
                _macroEditTile(
                  label: '脂肪',
                  value: _editFat,
                  maxWhole: 200,
                  onChanged: (v) => setState(() => _editFat = v),
                ),
                const Divider(height: 1, indent: 16, color: kHairline),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('偏咸 / 高钠餐食', style: TextStyle(fontSize: 15, color: kInk)),
                      ),
                      CupertinoSwitch(
                        value: _editHighSodium,
                        activeTrackColor: kInk,
                        onChanged: (v) => setState(() => _editHighSodium = v),
                      ),
                    ],
                  ),
                ),
              ] else if (_entry.kind == EntryKinds.workout) ...[
                const Divider(height: 1, indent: 16, color: kHairline),
                ListTile(
                  title: const Text('运动距离', style: TextStyle(fontSize: 15, color: kInk)),
                  trailing: Text(
                    _editDistanceKm != null ? '${_editDistanceKm!.toStringAsFixed(1)} km' : '未记录',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _editDistanceKm != null ? kInk : kMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  onTap: () async {
                    final picked = await showIosDecimalWheelPicker(
                      context,
                      title: '输入运动距离',
                      initialValue: _editDistanceKm ?? 5.0,
                      minWhole: 0,
                      maxWhole: 150,
                      unit: 'km',
                      initialKeyboardMode: true,
                    );
                    if (picked != null && mounted) {
                      setState(() => _editDistanceKm = picked);
                    }
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Text Fields
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCanvas,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('标题摘要', style: TextStyle(fontSize: 12, color: kMuted)),
              const SizedBox(height: 6),
              TextField(
                controller: _summaryCtrl,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: kInk),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: kSurface,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text('原始录入留档', style: TextStyle(fontSize: 12, color: kMuted)),
              const SizedBox(height: 6),
              TextField(
                controller: _rawCtrl,
                maxLines: 3,
                style: const TextStyle(fontSize: 15, height: 1.45, color: kInk),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: kSurface,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text('AI 重新估算（可选）', style: TextStyle(fontSize: 12, color: kMuted)),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _hintCtrl,
                      style: const TextStyle(fontSize: 13.5, color: kInk),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '补充说明，如：米饭只吃一半',
                        hintStyle: const TextStyle(fontSize: 12.5, color: kMuted),
                        filled: true,
                        fillColor: kSurface,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _recalcBusy ? null : _recalculateWithAi,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kInk,
                      side: const BorderSide(color: kHairline),
                      minimumSize: const Size(78, 40),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: _recalcBusy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: kInk),
                          )
                        : const Text('AI 重算', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _macroEditTile({
    required String label,
    required double value,
    required int maxWhole,
    required ValueChanged<double> onChanged,
  }) {
    return ListTile(
      title: Text(label, style: const TextStyle(fontSize: 15, color: kInk)),
      trailing: Text(
        '${value.toStringAsFixed(1)} g',
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: kInk,
          fontFeatures: kTabularFigures,
        ),
      ),
      onTap: () async {
        final picked = await showIosDecimalWheelPicker(
          context,
          title: '输入$label',
          initialValue: value,
          minWhole: 0,
          maxWhole: maxWhole,
          unit: 'g',
          initialKeyboardMode: true,
        );
        if (picked != null && mounted) onChanged(picked);
      },
    );
  }

  Widget _pill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }

  Widget _macroStat(String label, double grams, double total, Color dot) {
    final pct = total > 0 ? (grams / total * 100).round() : 0;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 5),
              Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${grams.toStringAsFixed(1)} g',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: kInk,
              fontFeatures: kTabularFigures,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            '占 $pct%',
            style: const TextStyle(
              fontSize: 11,
              color: kMuted,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }

  Widget _kvStat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 11.5, color: kMuted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: kInk,
            fontFeatures: kTabularFigures,
          ),
        ),
      ],
    );
  }
}
