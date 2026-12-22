import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'settings/food_calibration_page.dart';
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
  final _picker = ImagePicker();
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
  late List<MealItem> _editMealItems;
  double? _editDistanceKm;
  int? _editDurationMin;
  int? _editAvgHr;
  late double _editWeightJin;
  double? _editSleepHours;
  late List<String> _editMediaUrls;
  final List<File> _newPickedFiles = [];
  bool _includeExistingPhotosOnRecalc = true;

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
    _editMealItems = List<MealItem>.from(_entry.mealItems);
    _editDistanceKm = _entry.distanceKm;
    _editDurationMin = _entry.durationMin;
    _editAvgHr = _entry.avgHr;
    _editWeightJin = _entry.jin ?? widget.fallbackWeightJin ?? 140.0;
    _editSleepHours = _entry.sleepHours;
    _editMediaUrls = List<String>.from(_entry.mediaUrls);
    _newPickedFiles.clear();
    _hintCtrl.clear();
    _includeExistingPhotosOnRecalc = true;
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
    if (_busy || _recalcBusy) return;
    setState(() => _busy = true);
    try {
      final updated =
          await widget.db.updateEntry(_entry.id, status: EntryStatuses.confirmed);
      if (updated == null) {
        if (mounted) showAppToast(context, '记录已不存在', isError: true);
        return;
      }
      _entry = updated;
      await widget.onChanged();
      if (mounted) {
        setState(() {});
        showAppToast(context, '已确认');
      }
    } catch (e) {
      if (mounted) showAppToast(context, '确认失败: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleHalve() async {
    if (_busy || _recalcBusy) return;
    setState(() => _busy = true);
    try {
      final updated = await widget.db.toggleHalveMeal(_entry.id);
      if (updated == null) {
        if (mounted) showAppToast(context, '记录已不存在', isError: true);
        return;
      }
      _entry = updated;
      _resetEditStateFromEntry();
      await widget.onChanged();
      if (mounted) {
        setState(() {});
        showAppToast(
          context,
          updated.isHalved ? '已按半份计算' : '已恢复整份',
        );
      }
    } catch (e) {
      if (mounted) showAppToast(context, '操作失败: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _duplicateToToday() async {
    if (_busy || _recalcBusy) return;
    setState(() => _busy = true);
    try {
      final dup = await widget.db.duplicateEntryToDate(
        _entry.id,
        targetDate: localTodayIso(),
      );
      if (dup != null) {
        await widget.onChanged();
        if (mounted) {
          showAppToast(context, '已复制「${dup.summary}」到今天');
        }
      } else if (mounted) {
        showAppToast(context, '原记录已不存在', isError: true);
      }
    } catch (e) {
      if (mounted) showAppToast(context, '复制失败: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickAdditionalPhotos({required bool camera}) async {
    final total = _editMediaUrls.length + _newPickedFiles.length;
    if (total >= 9 || _busy) return;
    try {
      if (camera) {
        final photo = await _picker.pickImage(
          source: ImageSource.camera,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 80,
        );
        if (photo != null && mounted) {
          setState(() => _newPickedFiles.add(File(photo.path)));
        }
      } else {
        final photos = await _picker.pickMultiImage(
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 80,
          limit: 9 - total,
        );
        if (photos.isNotEmpty && mounted) {
          setState(() {
            for (final f in photos) {
              if (_editMediaUrls.length + _newPickedFiles.length < 9) {
                _newPickedFiles.add(File(f.path));
              }
            }
          });
        }
      }
    } catch (e) {
      if (mounted) showAppToast(context, '选图失败: $e', isError: true);
    }
  }

  Future<void> _calibrateMealItem(MealItem item) async {
    final res = await showCalibrateFoodSheet(
      context: context,
      db: widget.db,
      prefillName: item.name,
      prefillPortion: (item.amount != null && item.amount!.trim().isNotEmpty)
          ? item.amount!.trim()
          : '1份',
      prefillKcal: item.kcal.toDouble(),
    );
    if (res == null || !mounted) return;
    showAppToast(
      context,
      res.updatedExisting ? '已更新「${res.saved.name}」的热量基准' : '已存为常用基准',
    );
  }

  Future<void> _calibrateWholeMeal() async {
    final res = await showCalibrateFoodSheet(
      context: context,
      db: widget.db,
      prefillName: _entry.summary,
      prefillPortion: '单人份',
      prefillKcal: _entry.kcal.toDouble(),
      prefillProtein: _entry.proteinG,
      prefillCarbs: _entry.carbsG,
      prefillFat: _entry.fatG,
    );
    if (res == null || !mounted) return;
    showAppToast(
      context,
      res.updatedExisting ? '已更新「${res.saved.name}」的热量基准' : '已存为常用基准',
    );
  }

  Future<void> _editOrAddMealItem({int? index}) async {
    final existing = index != null ? _editMealItems[index] : null;
    final result = await showModalBottomSheet<MealItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _MealItemEditSheet(existing: existing),
    );

    if (result != null && mounted) {
      setState(() {
        if (index != null) {
          _editMealItems[index] = result;
        } else {
          _editMealItems.add(result);
        }
      });
    }
  }

  Map<String, dynamic> _buildEditedPayload() {
    final nextPayload = Map<String, dynamic>.from(_entry.payload);
    if (_entry.kind == EntryKinds.meal) {
      nextPayload['kcal'] = _editKcal;
      nextPayload['protein_g'] = _editProtein;
      nextPayload['carbs_g'] = _editCarbs;
      nextPayload['fat_g'] = _editFat;
      nextPayload['is_high_sodium'] = _editHighSodium;
      if (_editMealItems.isNotEmpty) {
        nextPayload['items'] = _editMealItems.map((m) => m.toJson()).toList();
      } else {
        nextPayload.remove('items');
      }
    } else if (_entry.kind == EntryKinds.workout) {
      nextPayload['active_kcal'] = _editKcal;
      if (_editDistanceKm != null && _editDistanceKm! > 0) {
        nextPayload['distance_km'] = _editDistanceKm;
      } else {
        nextPayload.remove('distance_km');
      }
      if (_editDurationMin != null && _editDurationMin! > 0) {
        nextPayload['duration_min'] = _editDurationMin;
      } else {
        nextPayload.remove('duration_min');
      }
      if (_editAvgHr != null && _editAvgHr! > 0) {
        nextPayload['avg_hr'] = _editAvgHr;
      } else {
        nextPayload.remove('avg_hr');
      }
    } else if (_entry.kind == EntryKinds.weight) {
      nextPayload['jin'] = double.parse(_editWeightJin.toStringAsFixed(2));
      nextPayload['kg'] = double.parse((_editWeightJin / 2).toStringAsFixed(2));
    } else if (_editSleepHours != null && _editSleepHours! > 0) {
      nextPayload['sleep_hours'] = _editSleepHours;
    } else {
      nextPayload.remove('sleep_hours');
    }
    return nextPayload;
  }

  String _formatMealItemsBrief(List<MealItem> items) {
    if (items.isEmpty) return '空';
    return items.map((m) {
      final amt = (m.amount != null && m.amount!.trim().isNotEmpty) ? ' ${m.amount!.trim()}' : '';
      return '${m.name}$amt(${m.kcal}kcal)';
    }).join('、');
  }

  List<String> _collectUserEdits(String editedSummary) {
    final diffs = <String>[];
    if (_editDate != _entry.occurredDate) {
      diffs.add('日期: ${_entry.occurredDate} → $_editDate');
    }
    if (editedSummary != _entry.summary.trim()) {
      diffs.add('标题摘要: 「${_entry.summary}」→「$editedSummary」');
    }
    if (_rawCtrl.text.trim() != _entry.rawText.trim()) {
      diffs.add('原始描述已修改为: 「${_rawCtrl.text.trim()}」');
    }
    if (_entry.kind == EntryKinds.meal) {
      final oldItems = _formatMealItemsBrief(_entry.mealItems);
      final newItems = _formatMealItemsBrief(_editMealItems);
      if (oldItems != newItems) {
        diffs.add('食物明细: [$oldItems] → [$newItems]');
      }
      if (_editKcal != _entry.kcal) {
        diffs.add('总热量: ${_entry.kcal} kcal → $_editKcal kcal');
      }
      if ((_editProtein - _entry.proteinG).abs() > 0.05) {
        diffs.add('蛋白质: ${_entry.proteinG.toStringAsFixed(1)}g → ${_editProtein.toStringAsFixed(1)}g');
      }
      if ((_editCarbs - _entry.carbsG).abs() > 0.05) {
        diffs.add('碳水: ${_entry.carbsG.toStringAsFixed(1)}g → ${_editCarbs.toStringAsFixed(1)}g');
      }
      if ((_editFat - _entry.fatG).abs() > 0.05) {
        diffs.add('脂肪: ${_entry.fatG.toStringAsFixed(1)}g → ${_editFat.toStringAsFixed(1)}g');
      }
      if (_editHighSodium != _entry.isHighSodium) {
        diffs.add('高钠标记: ${_entry.isHighSodium ? '是' : '否'} → ${_editHighSodium ? '是' : '否'}');
      }
    } else if (_entry.kind == EntryKinds.workout) {
      if (_editKcal != _entry.activeKcal) {
        diffs.add('活动消耗: ${_entry.activeKcal} kcal → $_editKcal kcal');
      }
      if (_editDistanceKm != _entry.distanceKm) {
        diffs.add('距离: ${_entry.distanceKm ?? '无'} → ${_editDistanceKm ?? '已清空'} km');
      }
      if (_editDurationMin != _entry.durationMin) {
        diffs.add('时长: ${_entry.durationMin ?? '无'} → ${_editDurationMin ?? '已清空'} 分钟');
      }
      if (_editAvgHr != _entry.avgHr) {
        diffs.add('平均心率: ${_entry.avgHr ?? '无'} → ${_editAvgHr ?? '已清空'} BPM');
      }
    } else if (_entry.kind == EntryKinds.weight) {
      final origJin = _entry.jin ?? widget.fallbackWeightJin ?? 140.0;
      if ((_editWeightJin - origJin).abs() > 0.05) {
        diffs.add('体重: ${formatWeight(origJin)} → ${formatWeight(_editWeightJin)}');
      }
    } else if (_editSleepHours != _entry.sleepHours) {
      diffs.add('睡眠时长: ${_entry.sleepHours ?? '无'} → ${_editSleepHours ?? '已清空'} h');
    }
    if (_newPickedFiles.isNotEmpty) {
      diffs.add('新补充了 ${_newPickedFiles.length} 张图片');
    }
    if (_editMediaUrls.length < _entry.mediaUrls.length) {
      diffs.add('移除了 ${_entry.mediaUrls.length - _editMediaUrls.length} 张原图');
    }
    return diffs;
  }

  Future<void> _saveEdits() async {
    if (_busy || _recalcBusy) return;
    setState(() => _busy = true);
    try {
      final nextPayload = _buildEditedPayload();

      final remainingSlots = (9 - _editMediaUrls.length).clamp(0, 9);
      final newlySavedUrls = (_newPickedFiles.isNotEmpty && remainingSlots > 0)
          ? await widget.media.saveImageFiles(_newPickedFiles, maxCount: remainingSlots)
          : const <String>[];
      final combinedMedia = [..._editMediaUrls, ...newlySavedUrls];
      final trimmedSummary = _summaryCtrl.text.trim();
      final finalSummary = trimmedSummary.isNotEmpty ? trimmedSummary : _entry.summary;

      final updated = await widget.db.updateEntry(
        _entry.id,
        occurredDate: _editDate,
        occurredAt: '${_editDate}T$_editTime:00',
        summary: finalSummary,
        rawText: _rawCtrl.text,
        payload: nextPayload,
        mediaUrls: combinedMedia,
      );
      if (updated == null) {
        if (mounted) showAppToast(context, '记录已不存在', isError: true);
        return;
      }
      _entry = updated;
      await widget.onChanged();
      if (mounted) {
        setState(() {
          _editing = false;
          _resetEditStateFromEntry();
        });
        showAppToast(context, '已保存');
      }
    } catch (e) {
      if (mounted) showAppToast(context, '保存失败: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recalculateWithAi() async {
    if (_recalcBusy || _busy) return;
    setState(() {
      _recalcBusy = true;
      _busy = true;
    });
    try {
      final aiConfig = await widget.db.getAiConfig();
      final editedPayload = _buildEditedPayload();
      final trimmedSummary = _summaryCtrl.text.trim();
      final editedSummary = trimmedSummary.isNotEmpty ? trimmedSummary : _entry.summary;
      final editedEntry = EntryItem(
        id: _entry.id,
        occurredDate: _editDate,
        occurredAt: '${_editDate}T$_editTime:00',
        kind: _entry.kind,
        rawText: _rawCtrl.text,
        mediaUrls: _editMediaUrls,
        summary: editedSummary,
        payload: editedPayload,
        aiComment: _entry.aiComment,
        status: _entry.status,
        createdAt: _entry.createdAt,
      );
      final userEdits = _collectUserEdits(editedSummary);
      final itemNames = _editMealItems.map((m) => m.name).join(' ');
      final snap = await widget.db.buildDynamicContextSnapshot(
        localTodayIso(),
        queryHint: '$editedSummary $itemNames ${_rawCtrl.text} ${_hintCtrl.text}',
      );
      final imgs = _includeExistingPhotosOnRecalc
          ? await widget.media.loadAsDataUrls(_editMediaUrls)
          : <String>[];
      for (final f in _newPickedFiles) {
        final du = await widget.media.fileToDataUrl(f);
        if (du != null) imgs.add(du);
      }
      final rec = await AiClient.recalculateEntry(
        config: aiConfig,
        snapshot: snap,
        existing: editedEntry,
        rawTextOverride: _rawCtrl.text,
        hint: _hintCtrl.text,
        userEdits: userEdits,
        imageDataUrls: imgs,
      );

      final remainingSlots = (9 - _editMediaUrls.length).clamp(0, 9);
      final newlySavedUrls = (_newPickedFiles.isNotEmpty && remainingSlots > 0)
          ? await widget.media.saveImageFiles(_newPickedFiles, maxCount: remainingSlots)
          : const <String>[];
      final combinedMedia = [..._editMediaUrls, ...newlySavedUrls];

      // Start from the user's edited payload so manual edits and deletions aren't reverted by stale _entry.payload.
      final mergedPayload = Map<String, dynamic>.from(editedPayload);
      rec.payload.forEach((k, v) {
        if (v != null) mergedPayload[k] = v;
      });
      final nextSummary = rec.summary.trim().isNotEmpty ? rec.summary.trim() : editedSummary;

      final updated = await widget.db.updateEntry(
        _entry.id,
        occurredDate: _editDate,
        occurredAt: '${_editDate}T$_editTime:00',
        summary: nextSummary,
        payload: mergedPayload,
        aiComment: rec.aiComment,
        rawText: _rawCtrl.text,
        mediaUrls: combinedMedia,
      );
      if (updated == null) {
        if (mounted) showAppToast(context, '记录已不存在', isError: true);
        return;
      }
      _entry = updated;
      await widget.onChanged();
      if (mounted) {
        setState(() {
          _editing = false;
          _resetEditStateFromEntry();
        });
        showAppToast(context, '已按新内容重新估算');
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'AI 重算失败: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _recalcBusy = false;
          _busy = false;
        });
      }
    }
  }

  Future<void> _pickPrimaryMetric() async {
    if (_entry.kind == EntryKinds.weight) {
      final picked = await showIosDecimalWheelPicker(
        context,
        title: '选择体重',
        initialValue: jinToDisplayWeight(_editWeightJin),
        minWhole: isWeightUnitKg ? 30 : 60,
        maxWhole: isWeightUnitKg ? 150 : 300,
        unit: weightUnitLabel,
      );
      if (picked != null && mounted) {
        setState(() => _editWeightJin = displayWeightToJin(picked));
      }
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
          child: Text('取消', style: TextStyle(fontSize: 15, color: kSub)),
        ),
        centerTitle: true,
        title: Text(
          '编辑记录',
          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: kInk),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : _saveEdits,
            child: Text(
              '保存',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: kCobaltAccent,
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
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
        icon: Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: kInk),
      ),
      title: Text(
        _titleForKind(_entry.kind),
        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: kInk),
      ),
      actions: [
        IconButton(
          tooltip: '再记一次',
          onPressed: _busy ? null : _duplicateToToday,
          icon: Icon(Icons.copy_outlined, size: 19, color: kSub),
        ),
        TextButton(
          onPressed: () => setState(() => _editing = true),
          child: Text(
            '编辑',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w500,
              color: kCobaltAccent,
            ),
          ),
        ),
      ],
      bottom: PreferredSize(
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
          _entry.jin != null ? formatWeightNum(_entry.jin!) : '--',
          weightUnitLabel,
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
            label: const Text('确认记录',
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
                    style: TextStyle(
                      fontSize: 12.5,
                      color: kMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  const Spacer(),
                  if (_entry.status == EntryStatuses.draft)
                    _pill('草稿', kDraftBg, kDraftFg)
                  else if (_entry.isHalved)
                    _pill('÷2 折算', kSurface, kSub),
                  if (_entry.isHighSodium) ...[
                    const SizedBox(width: 6),
                    _pill('高钠', kHighSodiumBg, kDanger),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _entry.summary,
                style: TextStyle(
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
                      style: TextStyle(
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
                  Text(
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
                    Divider(height: 1, color: kHairline),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      Text(
                        '食物明细',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kInk),
                      ),
                      const Spacer(),
                      InkWell(
                        onTap: () => _calibrateWholeMeal(),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.bookmark_add_outlined, size: 14, color: kSub),
                              const SizedBox(width: 4),
                              Text(
                                '存整餐为校准',
                                style: TextStyle(fontSize: 12, color: kSub),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final item in _entry.mealItems)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.amount != null && item.amount!.isNotEmpty
                                  ? '${item.name} · ${item.amount}'
                                  : item.name,
                              style: TextStyle(fontSize: 14, color: kInk),
                            ),
                          ),
                          Text(
                            '${item.kcal} kcal',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: kSub,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            onPressed: () => _calibrateMealItem(item),
                            tooltip: '存为校准',
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            padding: EdgeInsets.zero,
                            icon: Icon(Icons.bookmark_add_outlined, size: 16.5, color: kMuted),
                          ),
                        ],
                      ),
                    ),
                ] else if (_entry.kcal > 0) ...[
                  if (totalMacros > 0) ...[
                    const SizedBox(height: 12),
                    Divider(height: 1, color: kHairline),
                    const SizedBox(height: 8),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: InkWell(
                      onTap: () => _calibrateWholeMeal(),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.bookmark_add_outlined, size: 15, color: kSub),
                            const SizedBox(width: 4),
                            Text('存整餐为校准', style: TextStyle(fontSize: 12, color: kSub)),
                          ],
                        ),
                      ),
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

        // Photos (supports multi-image swipeable lightbox)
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
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kInk),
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
                        galleryUrls: _entry.mediaUrls,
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
                Text(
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
                        Text(
                          '原始录入留档',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: kSub),
                        ),
                        const Spacer(),
                        AnimatedRotation(
                          turns: _rawExpanded ? 0.5 : 0.0,
                          duration: const Duration(milliseconds: 180),
                          child: Icon(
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
                  Divider(height: 1, indent: 16, color: kHairline),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Text(
                      _entry.rawText.trim(),
                      style: TextStyle(
                        fontFamily: kProseFontFamily,
                        fontFamilyFallback: kProseFontFallback,
                        fontSize: 14,
                        height: 1.55,
                        color: kSub,
                      ),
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
      EntryKinds.weight => formatWeight(_editWeightJin),
      EntryKinds.note => _editSleepHours != null
          ? '${_editSleepHours!.toStringAsFixed(1)} h'
          : '未记录',
      _ => '$_editKcal kcal',
    };

    final itemsKcalSum = _editMealItems.fold<int>(0, (acc, e) => acc + e.kcal);
    final totalPhotoCount = _editMediaUrls.length + _newPickedFiles.length;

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
                title: Text('记录日期', style: TextStyle(fontSize: 15, color: kInk)),
                trailing: Text(
                  _editDate,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: kCobaltAccent,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                onTap: () async {
                  final now = DateTime.now();
                  final firstDate = DateTime(2020);
                  final rawInitial = DateTime.tryParse(_editDate) ?? now;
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
                    setState(() => _editDate = fmtIsoDate(picked));
                  }
                },
              ),
              Divider(height: 1, indent: 16, color: kHairline),
              ListTile(
                title: Text('记录时间', style: TextStyle(fontSize: 15, color: kInk)),
                trailing: Text(
                  _editTime,
                  style: TextStyle(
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
                  style: TextStyle(fontSize: 15, color: kInk),
                ),
                trailing: Text(
                  primaryText,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: kInk,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                onTap: _pickPrimaryMetric,
              ),
              if (_entry.kind == EntryKinds.meal) ...[
                Divider(height: 1, indent: 16, color: kHairline),
                _macroEditTile(
                  label: '蛋白质',
                  value: _editProtein,
                  maxWhole: 250,
                  onChanged: (v) => setState(() => _editProtein = v),
                ),
                Divider(height: 1, indent: 16, color: kHairline),
                _macroEditTile(
                  label: '碳水化合物',
                  value: _editCarbs,
                  maxWhole: 400,
                  onChanged: (v) => setState(() => _editCarbs = v),
                ),
                Divider(height: 1, indent: 16, color: kHairline),
                _macroEditTile(
                  label: '脂肪',
                  value: _editFat,
                  maxWhole: 200,
                  onChanged: (v) => setState(() => _editFat = v),
                ),
                Divider(height: 1, indent: 16, color: kHairline),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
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
                Divider(height: 1, indent: 16, color: kHairline),
                ListTile(
                  title: Text('运动距离', style: TextStyle(fontSize: 15, color: kInk)),
                  trailing: Text(
                    _editDistanceKm != null && _editDistanceKm! > 0
                        ? '${_editDistanceKm!.toStringAsFixed(1)} km'
                        : '未记录',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _editDistanceKm != null && _editDistanceKm! > 0 ? kInk : kMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  onTap: () async {
                    final picked = await showIosDecimalWheelPicker(
                      context,
                      title: '输入运动距离',
                      initialValue: _editDistanceKm ?? 5.0,
                      minWhole: 0,
                      maxWhole: 200,
                      unit: 'km',
                      initialKeyboardMode: true,
                    );
                    if (picked != null && mounted) {
                      setState(() => _editDistanceKm = picked);
                    }
                  },
                ),
                Divider(height: 1, indent: 16, color: kHairline),
                ListTile(
                  title: Text('运动时长', style: TextStyle(fontSize: 15, color: kInk)),
                  trailing: Text(
                    _editDurationMin != null && _editDurationMin! > 0
                        ? '$_editDurationMin 分钟'
                        : '未记录',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _editDurationMin != null && _editDurationMin! > 0 ? kInk : kMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  onTap: () async {
                    final picked = await showIosIntWheelPicker(
                      context,
                      title: '输入运动时长',
                      initialValue: _editDurationMin ?? 30,
                      min: 0,
                      max: 600,
                      step: 5,
                      unit: '分钟',
                      initialKeyboardMode: true,
                    );
                    if (picked != null && mounted) {
                      setState(() => _editDurationMin = picked > 0 ? picked : null);
                    }
                  },
                ),
                Divider(height: 1, indent: 16, color: kHairline),
                ListTile(
                  title: Text('平均心率', style: TextStyle(fontSize: 15, color: kInk)),
                  trailing: Text(
                    _editAvgHr != null && _editAvgHr! > 0 ? '$_editAvgHr BPM' : '未记录',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _editAvgHr != null && _editAvgHr! > 0 ? kInk : kMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  onTap: () async {
                    final picked = await showIosIntWheelPicker(
                      context,
                      title: '输入平均心率',
                      initialValue: _editAvgHr ?? 135,
                      min: 0,
                      max: 220,
                      step: 1,
                      unit: 'BPM',
                      initialKeyboardMode: true,
                    );
                    if (picked != null && mounted) {
                      setState(() => _editAvgHr = picked > 0 ? picked : null);
                    }
                  },
                ),
              ],
            ],
          ),
        ),

        // Meal Food Items Editor (Meal only)
        if (_entry.kind == EntryKinds.meal) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kCanvas,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '食物明细 (${_editMealItems.length})',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kInk),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => _editOrAddMealItem(),
                      style: TextButton.styleFrom(
                        foregroundColor: kCobaltAccent,
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('添加明细', style: TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
                if (_editMealItems.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '暂无单品明细，可点击右上角「添加明细」拆分食物热量',
                      style: TextStyle(fontSize: 12.5, color: kMuted),
                    ),
                  )
                else ...[
                  for (var i = 0; i < _editMealItems.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: kHairline),
                    InkWell(
                      onTap: () => _editOrAddMealItem(index: i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _editMealItems[i].amount != null &&
                                        _editMealItems[i].amount!.isNotEmpty
                                    ? '${_editMealItems[i].name} · ${_editMealItems[i].amount}'
                                    : _editMealItems[i].name,
                                style: TextStyle(fontSize: 14, color: kInk),
                              ),
                            ),
                            Text(
                              '${_editMealItems[i].kcal} kcal',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: kSub,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              onTap: () => setState(() => _editMealItems.removeAt(i)),
                              borderRadius: BorderRadius.circular(999),
                              child: Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(Icons.close_rounded, size: 16, color: kMuted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (itemsKcalSum > 0 && itemsKcalSum != _editKcal) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => setState(() => _editKcal = itemsKcalSum),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kCobaltAccent,
                        side: BorderSide(color: kCobaltAccent.withValues(alpha: 0.4)),
                        minimumSize: const Size(double.infinity, 36),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text(
                        '更新总热量为 $itemsKcalSum kcal',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],

        // Photos Editor
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCanvas,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '关联图片 ($totalPhotoCount/9)',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kInk),
                  ),
                  const Spacer(),
                  if (totalPhotoCount < 9) ...[
                    TextButton.icon(
                      onPressed: () => _pickAdditionalPhotos(camera: true),
                      style: TextButton.styleFrom(
                        foregroundColor: kSub,
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.photo_camera_outlined, size: 15),
                      label: const Text('拍照', style: TextStyle(fontSize: 12.5)),
                    ),
                    TextButton.icon(
                      onPressed: () => _pickAdditionalPhotos(camera: false),
                      style: TextButton.styleFrom(
                        foregroundColor: kCobaltAccent,
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.photo_library_outlined, size: 15),
                      label: const Text('选图', style: TextStyle(fontSize: 12.5)),
                    ),
                  ],
                ],
              ),
              if (totalPhotoCount == 0)
                Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('暂无图片，可拍照或从相册补传', style: TextStyle(fontSize: 12.5, color: kMuted)),
                )
              else ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (var i = 0; i < _editMediaUrls.length; i++)
                      _editablePhotoTile(
                        child: LocalMediaThumb(
                          media: widget.media,
                          relativeUrl: _editMediaUrls[i],
                          galleryUrls: _editMediaUrls,
                          size: 72,
                          borderRadius: 10,
                        ),
                        onRemove: () => setState(() => _editMediaUrls.removeAt(i)),
                      ),
                    for (var i = 0; i < _newPickedFiles.length; i++)
                      _editablePhotoTile(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.file(
                            _newPickedFiles[i],
                            width: 72,
                            height: 72,
                            fit: BoxFit.cover,
                            cacheWidth: 180,
                            cacheHeight: 180,
                          ),
                        ),
                        onRemove: () => setState(() => _newPickedFiles.removeAt(i)),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Text Fields + AI Recalc
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCanvas,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('标题摘要', style: TextStyle(fontSize: 12, color: kMuted)),
              const SizedBox(height: 6),
              TextField(
                controller: _summaryCtrl,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: kInk),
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
              Text('原始录入留档', style: TextStyle(fontSize: 12, color: kMuted)),
              const SizedBox(height: 6),
              TextField(
                controller: _rawCtrl,
                maxLines: 3,
                style: TextStyle(fontSize: 15, height: 1.45, color: kInk),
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
              Text('AI 重新估算（可选）', style: TextStyle(fontSize: 12, color: kMuted)),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _hintCtrl,
                      style: TextStyle(fontSize: 13.5, color: kInk),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '补充一句，如：米饭只吃一半',
                        hintStyle: TextStyle(fontSize: 12.5, color: kMuted),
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
                      side: BorderSide(color: kHairline),
                      minimumSize: const Size(78, 40),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: _recalcBusy
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: kInk),
                          )
                        : const Text('AI 重算', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
              if (_editMediaUrls.isNotEmpty) ...[
                const SizedBox(height: 8),
                InkWell(
                  onTap: _recalcBusy
                      ? null
                      : () => setState(
                            () => _includeExistingPhotosOnRecalc = !_includeExistingPhotosOnRecalc,
                          ),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: _includeExistingPhotosOnRecalc ? kSurface : kInk,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: _includeExistingPhotosOnRecalc ? kHairline : kInk,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _includeExistingPhotosOnRecalc
                              ? Icons.image_outlined
                              : Icons.text_fields_rounded,
                          size: 13.5,
                          color: _includeExistingPhotosOnRecalc ? kSub : kOnInk,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _includeExistingPhotosOnRecalc
                              ? '附带原图 (${_editMediaUrls.length})'
                              : '只按文字重算',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: _includeExistingPhotosOnRecalc ? kSub : kOnInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _editablePhotoTile({
    required Widget child,
    required VoidCallback onRemove,
  }) {
    return SizedBox(
      width: 78,
      height: 78,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: 0, top: 6, child: child),
          Positioned(
            right: 0,
            top: 0,
            child: InkWell(
              onTap: onRemove,
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: kInk,
                  shape: BoxShape.circle,
                  border: Border.all(color: kCanvas, width: 1.5),
                ),
                child: Icon(Icons.close_rounded, size: 12, color: kOnInk),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _macroEditTile({
    required String label,
    required double value,
    required int maxWhole,
    required ValueChanged<double> onChanged,
  }) {
    return ListTile(
      title: Text(label, style: TextStyle(fontSize: 15, color: kInk)),
      trailing: Text(
        '${value.toStringAsFixed(1)} g',
        style: TextStyle(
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
              Text(label, style: TextStyle(fontSize: 12, color: kMuted)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${grams.toStringAsFixed(1)} g',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: kInk,
              fontFeatures: kTabularFigures,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            '占 $pct%',
            style: TextStyle(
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
        Text(label, style: TextStyle(fontSize: 11.5, color: kMuted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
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

class _MealItemEditSheet extends StatefulWidget {
  final MealItem? existing;

  const _MealItemEditSheet({this.existing});

  @override
  State<_MealItemEditSheet> createState() => _MealItemEditSheetState();
}

class _MealItemEditSheetState extends State<_MealItemEditSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _kcalCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _amountCtrl = TextEditingController(text: widget.existing?.amount ?? '');
    _kcalCtrl = TextEditingController(
      text: widget.existing != null && widget.existing!.kcal > 0 ? '${widget.existing!.kcal}' : '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _kcalCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final kcal = int.tryParse(_kcalCtrl.text.trim()) ?? 0;
    final amt = _amountCtrl.text.trim();
    Navigator.pop(
      context,
      MealItem(
        name: name,
        amount: amt.isEmpty ? null : amt,
        kcal: kcal.clamp(0, 10000),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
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
            widget.existing == null ? '添加食物明细' : '编辑食物明细',
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: kInk),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            style: TextStyle(fontSize: 15, color: kInk),
            decoration: InputDecoration(
              labelText: '食物名称',
              hintText: '例如：烤鸡腿 / 米饭',
              filled: true,
              fillColor: kSurface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _amountCtrl,
                  style: TextStyle(fontSize: 15, color: kInk),
                  decoration: InputDecoration(
                    labelText: '分量（可选）',
                    hintText: '例如：1个 / 150g',
                    filled: true,
                    fillColor: kSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _kcalCtrl,
                  keyboardType: TextInputType.number,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: kInk,
                    fontFeatures: kTabularFigures,
                  ),
                  decoration: InputDecoration(
                    labelText: '热量 (kcal)',
                    hintText: '例如：240',
                    filled: true,
                    fillColor: kSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                backgroundColor: kInk,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('确定', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
    );
  }
}
