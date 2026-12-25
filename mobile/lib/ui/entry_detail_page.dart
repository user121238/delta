import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../data/app_db.dart';
import '../data/food_catalog.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'settings/food_calibration_page.dart';
import 'settings/food_catalog_page.dart';
import 'settings/settings_shared.dart';
import 'saved_meals_page.dart';
import 'widgets/network_consent.dart';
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
  int? _editKcal;
  double? _editProtein;
  double? _editCarbs;
  double? _editFat;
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
    _editKcal = _entry.kind == EntryKinds.workout ? _entry.activeKcal : _entry.knownKcal;
    _editProtein = _entry.knownProteinG;
    _editCarbs = _entry.knownCarbsG;
    _editFat = _entry.knownFatG;
    _editHighSodium = _entry.isHighSodium;
    _editMealItems = List<MealItem>.from(_entry.mealItems);
    _hadAnyItemMacros = _editMealItems.any((e) => e.hasMacros);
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
      prefillBrandOrSpec: item.brandOrSpec,
      prefillPortion: (item.displayAmount != null && item.displayAmount!.trim().isNotEmpty)
          ? item.displayAmount!.trim()
          : '1份',
      prefillKcal: item.kcalKnown ? item.kcal.toDouble() : null,
      prefillProtein: item.proteinG,
      prefillCarbs: item.carbsG,
      prefillFat: item.fatG,
      prefillSource: FoodSourceLabels.personalCalibration,
    );
    if (res == null || !mounted) return;
    showAppToast(
      context,
      res.updatedExisting ? '已更新「${res.saved.name}」的热量基准' : '已存为常用基准',
    );
  }

  Future<void> _saveAsSavedMeal() async {
    final saved = await showSaveAsSavedMealSheet(
      context: context,
      db: widget.db,
      entry: _entry,
    );
    if (saved == null || !mounted) return;
    showAppToast(context, '已保存为常用餐「${saved.name}」');
  }

  Future<void> _calibrateWholeMeal() async {
    final res = await showCalibrateFoodSheet(
      context: context,
      db: widget.db,
      prefillName: _entry.summary,
      prefillPortion: '单人份',
      prefillKcal: _entry.knownKcal?.toDouble(),
      prefillProtein: _entry.knownProteinG,
      prefillCarbs: _entry.knownCarbsG,
      prefillFat: _entry.knownFatG,
    );
    if (res == null || !mounted) return;
    showAppToast(
      context,
      res.updatedExisting ? '已更新「${res.saved.name}」的热量基准' : '已存为常用基准',
    );
  }

  bool _hadAnyItemMacros = false;

  void _syncMealTotalsFromItems() {
    if (_entry.kind != EntryKinds.meal) return;
    double round1(double v) => double.parse(v.toStringAsFixed(1));
    if (_editMealItems.isEmpty) {
      _editKcal = null;
      _editProtein = null;
      _editCarbs = null;
      _editFat = null;
      _hadAnyItemMacros = false;
      return;
    }
    _editKcal = _editMealItems.any((e) => !e.kcalKnown)
        ? null
        : _editMealItems.fold<int>(0, (acc, e) => acc + e.kcal);
    final anyP = _editMealItems.any((e) => e.proteinG != null);
    final anyC = _editMealItems.any((e) => e.carbsG != null);
    final anyF = _editMealItems.any((e) => e.fatG != null);
    final anyMacros = anyP || anyC || anyF;
    if (anyMacros || _hadAnyItemMacros) {
      _editProtein = anyP
          ? round1(_editMealItems.fold<double>(0, (acc, e) => acc + (e.proteinG ?? 0)))
          : null;
      _editCarbs = anyC
          ? round1(_editMealItems.fold<double>(0, (acc, e) => acc + (e.carbsG ?? 0)))
          : null;
      _editFat = anyF
          ? round1(_editMealItems.fold<double>(0, (acc, e) => acc + (e.fatG ?? 0)))
          : null;
      _hadAnyItemMacros = anyMacros;
    }
  }

  Future<void> _editOrAddMealItem({int? index}) async {
    final existing = index != null ? _editMealItems[index] : null;
    final result = await Navigator.of(context).push<MealItem>(
      MaterialPageRoute(
        builder: (_) => _MealItemEditPage(existing: existing),
      ),
    );

    if (result != null && mounted) {
      setState(() {
        if (index != null) {
          _editMealItems[index] = result;
        } else {
          _editMealItems.add(result);
        }
        _syncMealTotalsFromItems();
      });
    }
  }

  Future<void> _addMealItemFromCatalog() async {
    final picks = await showFoodCatalogMultiPickerPage(context);
    if (picks == null || picks.isEmpty || !mounted) return;
    setState(() {
      for (final p in picks) {
        final scaled = p.item.scaleToGrams(p.grams);
        _editMealItems.add(
          MealItem(
            name: p.item.name,
            amount: p.amountLabel,
            kcal: scaled.kcal.round().clamp(0, 10000),
            proteinG: scaled.protein,
            carbsG: scaled.carbs,
            fatG: scaled.fat,
          ),
        );
      }
      _syncMealTotalsFromItems();
    });
    if (picks.length == 1) {
      showAppToast(context, '已添加「${picks.first.item.name} ${picks.first.amountLabel}」');
    } else {
      showAppToast(context, '已批量添加 ${picks.length} 项食材');
    }
  }

  void _openFoodCatalogReference() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FoodCatalogSubPage(
          db: widget.db,
          onCalibrated: widget.onChanged,
        ),
      ),
    );
  }

  Map<String, dynamic> _buildEditedPayload() {
    final nextPayload = Map<String, dynamic>.from(_entry.payload);
    if (_entry.kind == EntryKinds.meal) {
      if (_editKcal != null) {
        nextPayload['kcal'] = _editKcal;
      } else {
        nextPayload.remove('kcal');
      }
      if (_editProtein != null) {
        nextPayload['protein_g'] = _editProtein;
      } else {
        nextPayload.remove('protein_g');
      }
      if (_editCarbs != null) {
        nextPayload['carbs_g'] = _editCarbs;
      } else {
        nextPayload.remove('carbs_g');
      }
      if (_editFat != null) {
        nextPayload['fat_g'] = _editFat;
      } else {
        nextPayload.remove('fat_g');
      }
      nextPayload['is_high_sodium'] = _editHighSodium;
      if (_editMealItems.isNotEmpty) {
        nextPayload['items'] = _editMealItems.map((m) => m.toJson()).toList();
      } else {
        nextPayload.remove('items');
      }
    } else if (_entry.kind == EntryKinds.workout) {
      nextPayload['active_kcal'] = _editKcal ?? 0;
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
      if (_editKcal != _entry.knownKcal) {
        diffs.add('总热量: ${_entry.knownKcal ?? '待补充'} → ${_editKcal ?? '待补充'} kcal');
      }
      if (_editProtein != _entry.knownProteinG &&
          (_editProtein == null ||
              _entry.knownProteinG == null ||
              (_editProtein! - _entry.knownProteinG!).abs() > 0.05)) {
        diffs.add('蛋白质: ${_entry.knownProteinG?.toStringAsFixed(1) ?? '待补充'} → ${_editProtein?.toStringAsFixed(1) ?? '待补充'}');
      }
      if (_editCarbs != _entry.knownCarbsG &&
          (_editCarbs == null ||
              _entry.knownCarbsG == null ||
              (_editCarbs! - _entry.knownCarbsG!).abs() > 0.05)) {
        diffs.add('碳水: ${_entry.knownCarbsG?.toStringAsFixed(1) ?? '待补充'} → ${_editCarbs?.toStringAsFixed(1) ?? '待补充'}');
      }
      if (_editFat != _entry.knownFatG &&
          (_editFat == null ||
              _entry.knownFatG == null ||
              (_editFat! - _entry.knownFatG!).abs() > 0.05)) {
        diffs.add('脂肪: ${_entry.knownFatG?.toStringAsFixed(1) ?? '待补充'} → ${_editFat?.toStringAsFixed(1) ?? '待补充'}');
      }
      if (_editHighSodium != _entry.isHighSodium) {
        diffs.add('高钠标记: ${_entry.isHighSodium ? '是' : '否'} → ${_editHighSodium ? '是' : '否'}');
      }
    } else if (_entry.kind == EntryKinds.workout) {
      if ((_editKcal ?? 0) != _entry.activeKcal) {
        diffs.add('活动消耗: ${_entry.activeKcal} kcal → ${_editKcal ?? 0} kcal');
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

      final oldItemsSnapshot = List<MealItem>.from(_entry.mealItems);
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
      if (_entry.kind == EntryKinds.meal && mounted) {
        await _checkThreeStrikeCalibration(oldItemsSnapshot, updated.mealItems);
      }
    } catch (e) {
      if (mounted) showAppToast(context, '保存失败: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkThreeStrikeCalibration(
    List<MealItem> oldItems,
    List<MealItem> newItems,
  ) async {
    for (final nextItem in newItems) {
      if (!nextItem.kcalKnown) continue;
      final prevMatch = oldItems
          .where((o) => o.specKey == nextItem.specKey)
          .firstOrNull;
      final changed = prevMatch == null ||
          prevMatch.kcal != nextItem.kcal ||
          prevMatch.proteinG != nextItem.proteinG ||
          prevMatch.carbsG != nextItem.carbsG ||
          prevMatch.fatG != nextItem.fatG;
      if (!changed) continue;
      final portion = nextItem.displayAmount ?? '1份';
      final tracker = await widget.db.recordFoodCorrection(
        name: nextItem.name,
        brandOrSpec: nextItem.brandOrSpec ?? '',
        portion: portion,
        kcal: nextItem.kcal,
        proteinG: nextItem.proteinG,
        carbsG: nextItem.carbsG,
        fatG: nextItem.fatG,
      );
      if (!tracker.shouldPrompt || !mounted) continue;
      final accepted = await showCalibrationSuggestionDialog(
        context: context,
        name: nextItem.name,
        brandOrSpec: nextItem.brandOrSpec ?? '',
        portion: portion,
        kcal: nextItem.kcal,
        proteinG: nextItem.proteinG,
        carbsG: nextItem.carbsG,
        fatG: nextItem.fatG,
      );
      if (accepted) {
        await widget.db.upsertCalibratedFood(
          CalibratedFood(
            id: '',
            name: nextItem.name,
            brandOrSpec: nextItem.brandOrSpec ?? '',
            portion: portion,
            kcal: nextItem.kcal.toDouble(),
            protein: nextItem.proteinG ?? 0,
            carbs: nextItem.carbsG ?? 0,
            fat: nextItem.fatG ?? 0,
            proteinKnown: nextItem.proteinG != null,
            carbsKnown: nextItem.carbsG != null,
            fatKnown: nextItem.fatG != null,
            source: FoodSourceLabels.personalCalibration,
            updatedAt: DateTime.now().toIso8601String(),
          ),
          mergeByNamePortion: true,
        );
        await widget.db.clearFoodCorrectionState(tracker.specKey);
        if (mounted) showAppToast(context, '已保存「${nextItem.name}」为个人校准');
      } else {
        await widget.db.declineFoodCorrectionPrompt(
          specKey: tracker.specKey,
          valueKey: tracker.valueKey,
        );
      }
      break;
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
      final route = aiConfig.resolveRoute(imgs.isNotEmpty);
      if (route.apiKey.trim().isEmpty) {
        if (mounted) showAppToast(context, '请先去设置里配置 AI 服务', isError: true);
        return;
      }
      if (!mounted) return;
      final consentOk = await ensureAiNetworkConsent(
        context,
        db: widget.db,
        config: aiConfig,
        imageCount: imgs.length,
        textDataCategories: '当前记录明细与修正要求',
        imageDataCategories: '当前记录明细、附加图片与修正要求',
      );
      if (!consentOk) return;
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
        initialValue: _editKcal ?? 0,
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
          Row(
            children: [
              if (_entry.kind == EntryKinds.meal) ...[
                OutlinedButton.icon(
                  onPressed: _openFoodCatalogReference,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kInk,
                    side: BorderSide(color: kHairline),
                    backgroundColor: kCanvas,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: Icon(Icons.menu_book_outlined, size: 17, color: kCobaltAccent),
                  label: const Text('查热量表', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _confirmDraft,
                  style: FilledButton.styleFrom(
                    backgroundColor: kEmeraldAccent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: const Text('确认记录',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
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
          _buildMealNutritionCard(
            editable: false,
            kcal: _entry.kcal,
            proteinG: _entry.proteinG,
            carbsG: _entry.carbsG,
            fatG: _entry.fatG,
            items: _entry.mealItems,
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
      _ => '${_editKcal ?? 0} kcal',
    };

    final totalPhotoCount = _editMediaUrls.length + _newPickedFiles.length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
      children: [
        // Core Values Card (meal shares exact same card style as read-only detail view)
        if (_entry.kind == EntryKinds.meal)
          _buildMealNutritionCard(
            editable: true,
            kcal: _editKcal,
            proteinG: _editProtein,
            carbsG: _editCarbs,
            fatG: _editFat,
            items: _editMealItems,
          )
        else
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
                      _ => '活动消耗',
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
                if (_entry.kind == EntryKinds.workout) ...[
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

        // Photos Editor
        const SizedBox(height: 12),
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

  Widget _buildMealNutritionCard({
    required bool editable,
    required int? kcal,
    required double? proteinG,
    required double? carbsG,
    required double? fatG,
    required List<MealItem> items,
  }) {
    final pSafe = proteinG ?? 0;
    final cSafe = carbsG ?? 0;
    final fSafe = fatG ?? 0;
    final totalMacros = pSafe + cSafe + fSafe;
    final showMacros = editable || totalMacros > 0;
    final showItemsSection = editable || items.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kCanvas,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (editable) ...[
            Row(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      kcal == null ? '待补充' : '$kcal',
                      style: TextStyle(
                        fontSize: kcal == null ? 20 : 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: kcal == null ? kMuted : kInk,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    if (kcal != null) ...[
                      const SizedBox(width: 5),
                      Text(
                        'kcal',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: kMuted),
                      ),
                    ],
                  ],
                ),
                const Spacer(),
                Text('高钠', style: TextStyle(fontSize: 13, color: kSub)),
                const SizedBox(width: 6),
                Transform.scale(
                  scale: 0.85,
                  alignment: Alignment.centerRight,
                  child: CupertinoSwitch(
                    value: _editHighSodium,
                    activeTrackColor: kEmeraldAccent,
                    onChanged: (v) => setState(() => _editHighSodium = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ] else if (totalMacros > 0) ...[
            Text(
              '三大营养素与占比',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kInk),
            ),
            const SizedBox(height: 10),
          ],
          if (showMacros) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 7,
                child: totalMacros > 0
                    ? Row(
                        children: [
                          if (pSafe > 0)
                            Expanded(
                              flex: (pSafe * 10).round().clamp(1, 10000),
                              child: Container(color: kIndigoAccent),
                            ),
                          if (cSafe > 0)
                            Expanded(
                              flex: (cSafe * 10).round().clamp(1, 10000),
                              child: Container(color: kAmberAccent),
                            ),
                          if (fSafe > 0)
                            Expanded(
                              flex: (fSafe * 10).round().clamp(1, 10000),
                              child: Container(color: kSub.withValues(alpha: 0.7)),
                            ),
                        ],
                      )
                    : Container(color: kSurface),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _macroStat('蛋白质', proteinG, totalMacros, kIndigoAccent),
                _macroStat('碳水化合物', carbsG, totalMacros, kAmberAccent),
                _macroStat('脂肪', fatG, totalMacros, kSub),
              ],
            ),
          ],
          if (showItemsSection) ...[
            if (showMacros) ...[
              const SizedBox(height: 14),
              Divider(height: 1, color: kHairline),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                Text(
                  editable ? '食物明细 (${items.length})' : '食物明细',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kInk),
                ),
                const Spacer(),
                if (!editable) ...[
                  if (_entry.status == EntryStatuses.confirmed)
                    InkWell(
                      onTap: _saveAsSavedMeal,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.restaurant_menu_rounded, size: 13.5, color: kAmberAccent),
                            const SizedBox(width: 4),
                            Text('存为常用餐', style: TextStyle(fontSize: 12, color: kAmberAccent)),
                          ],
                        ),
                      ),
                    ),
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
                          Text('存整餐为校准', style: TextStyle(fontSize: 12, color: kSub)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            if (items.isEmpty && editable)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '暂无单品明细',
                  style: TextStyle(fontSize: 13, color: kMuted),
                ),
              )
            else
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) Divider(height: 1, color: kHairline),
                _mealItemRow(
                  item: items[i],
                  editable: editable,
                  onTap: editable ? () => _editOrAddMealItem(index: i) : null,
                  onDelete: editable
                      ? () => setState(() {
                            _editMealItems.removeAt(i);
                            _syncMealTotalsFromItems();
                          })
                      : null,
                  onCalibrate: !editable ? () => _calibrateMealItem(items[i]) : null,
                ),
              ],
            if (editable) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _addMealItemFromCatalog,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kInk,
                        side: BorderSide(color: kHairline),
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: Icon(Icons.menu_book_outlined, size: 16, color: kCobaltAccent),
                      label: const Text('查热量参考表', style: TextStyle(fontSize: 13)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _editOrAddMealItem(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kCobaltAccent,
                        side: BorderSide(color: kCobaltAccent.withValues(alpha: 0.35)),
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('添加明细', style: TextStyle(fontSize: 13)),
                    ),
                  ),
                ],
              ),
            ],
          ] else if (kcal != null && kcal > 0) ...[
            if (totalMacros > 0) ...[
              const SizedBox(height: 12),
              Divider(height: 1, color: kHairline),
              const SizedBox(height: 8),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                children: [
                  if (_entry.status == EntryStatuses.confirmed)
                    InkWell(
                      onTap: _saveAsSavedMeal,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.restaurant_menu_rounded, size: 14.5, color: kAmberAccent),
                            const SizedBox(width: 4),
                            Text('存为常用餐', style: TextStyle(fontSize: 12, color: kAmberAccent)),
                          ],
                        ),
                      ),
                    ),
                  InkWell(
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
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _mealItemRow({
    required MealItem item,
    required bool editable,
    VoidCallback? onTap,
    VoidCallback? onDelete,
    VoidCallback? onCalibrate,
  }) {
    final row = Padding(
      padding: EdgeInsets.symmetric(vertical: editable ? 10 : 7),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    item.name,
                    if (item.brandOrSpec != null && item.brandOrSpec!.isNotEmpty)
                      item.brandOrSpec!,
                    if (item.displayAmount != null && item.displayAmount!.isNotEmpty)
                      item.displayAmount!,
                  ].join(' · '),
                  style: TextStyle(fontSize: 14, color: kInk),
                ),
                const SizedBox(height: 2),
                Text(
                  '${item.displaySource}'
                  '${item.hasMacros ? ' · 蛋白 ${item.proteinG != null ? '${item.proteinG!.toStringAsFixed(1)}g' : '待补充'} · 碳水 ${item.carbsG != null ? '${item.carbsG!.toStringAsFixed(1)}g' : '待补充'} · 脂肪 ${item.fatG != null ? '${item.fatG!.toStringAsFixed(1)}g' : '待补充'}' : ' · 营养待补充'}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: kMuted,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            item.kcalKnown ? '${item.kcal} kcal' : '待补充',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: kSub,
              fontFeatures: kTabularFigures,
            ),
          ),
          const SizedBox(width: 4),
          if (editable)
            IconButton(
              onPressed: onDelete,
              tooltip: '移除',
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              padding: EdgeInsets.zero,
              icon: Icon(Icons.close_rounded, size: 16, color: kMuted),
            )
          else
            IconButton(
              onPressed: onCalibrate,
              tooltip: '存为校准',
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              padding: EdgeInsets.zero,
              icon: Icon(Icons.bookmark_add_outlined, size: 16.5, color: kMuted),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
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

  Widget _macroStat(String label, double? grams, double total, Color dot) {
    final pct = (grams != null && total > 0) ? (grams / total * 100).round() : 0;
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
            grams == null ? '待补充' : '${grams.toStringAsFixed(1)} g',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: grams == null ? kMuted : kInk,
              fontFeatures: kTabularFigures,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            grams == null ? '未知' : '占 $pct%',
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

class _MealItemEditPage extends StatefulWidget {
  final MealItem? existing;

  const _MealItemEditPage({this.existing});

  @override
  State<_MealItemEditPage> createState() => _MealItemEditPageState();
}

class _MealItemEditPageState extends State<_MealItemEditPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _brandCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _kcalCtrl;
  double? _proteinG;
  double? _carbsG;
  double? _fatG;
  late String _source;
  FoodCatalogData? _catalog;
  String? _selectedCategory;
  bool _loadingCatalog = true;
  bool _followNameSearch = true;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _brandCtrl = TextEditingController(text: widget.existing?.brandOrSpec ?? '');
    _amountCtrl = TextEditingController(text: widget.existing?.displayAmount ?? '');
    _kcalCtrl = TextEditingController(
      text: widget.existing != null && widget.existing!.kcalKnown
          ? '${widget.existing!.kcal}'
          : '',
    );
    _proteinG = widget.existing?.proteinG;
    _carbsG = widget.existing?.carbsG;
    _fatG = widget.existing?.fatG;
    _source = FoodSourceLabels.normalize(
      widget.existing?.source,
      fallback: FoodSourceLabels.manual,
    );
    // Opening an existing long item should browse cleanly unless user edits the name.
    _followNameSearch = widget.existing == null;
    _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    try {
      final data = await FoodCatalog.load();
      if (!mounted) return;
      setState(() {
        _catalog = data;
        _loadingCatalog = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingCatalog = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _brandCtrl.dispose();
    _amountCtrl.dispose();
    _kcalCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showAppToast(context, '请先输入或选择食物名称', isError: true);
      return;
    }
    final kcalRaw = _kcalCtrl.text.trim();
    final kcalKnown = kcalRaw.isNotEmpty;
    final kcal = kcalKnown ? (int.tryParse(kcalRaw) ?? 0) : 0;
    final amt = _amountCtrl.text.trim();
    final brand = _brandCtrl.text.trim();
    Navigator.pop(
      context,
      MealItem(
        name: name,
        brandOrSpec: brand.isEmpty ? null : brand,
        quantity: widget.existing?.quantity,
        unit: widget.existing?.unit,
        amount: amt.isEmpty ? null : amt,
        kcal: kcal.clamp(0, 10000),
        kcalKnown: kcalKnown,
        proteinG: _proteinG,
        carbsG: _carbsG,
        fatG: _fatG,
        source: kcalKnown ? _source : FoodSourceLabels.pending,
      ),
    );
  }

  Future<void> _pickCatalogItem(FoodCatalogItem item) async {
    FocusScope.of(context).unfocus();
    final picked = await showFoodCatalogDetailSheet(
      context,
      item,
      confirmLabel: '填入这餐',
    );
    if (picked == null || !mounted) return;
    final scaled = item.scaleToGrams(picked.grams);
    setState(() {
      _nameCtrl.text = item.name;
      _brandCtrl.clear();
      _amountCtrl.text = picked.amountLabel;
      _kcalCtrl.text = '${scaled.kcal.round()}';
      _proteinG = scaled.protein;
      _carbsG = scaled.carbs;
      _fatG = scaled.fat;
      _source = FoodSourceLabels.offlineReference;
      _selectedCategory = item.category;
      _followNameSearch = false;
    });
  }

  void _clearMacros() {
    _proteinG = null;
    _carbsG = null;
    _fatG = null;
  }

  InputDecoration _plainFieldDecoration(
    DeltaPalette palette, {
    required String hintText,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      isDense: true,
      hintText: hintText,
      hintStyle: TextStyle(fontSize: 14, color: palette.muted),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: palette.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(color: palette.ink.withValues(alpha: 0.35), width: 1),
      ),
    );
  }

  Widget _labeledField({
    required DeltaPalette palette,
    required String label,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: palette.sub,
            ),
          ),
        ),
        child,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final data = _catalog;
    final query = _followNameSearch ? _nameCtrl.text.trim() : '';
    final matches = data == null
        ? const <FoodCatalogItem>[]
        : FoodCatalog.search(
            data,
            query,
            category: _selectedCategory,
            limit: 60,
            fuzzy: true,
          );

    return Scaffold(
      backgroundColor: palette.backdrop,
      appBar: settingsEditSubPageAppBar(
        context,
        title: widget.existing == null ? '添加食物明细' : '编辑食物明细',
        busy: false,
        onSave: _submit,
      ),
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  decoration: BoxDecoration(
                    color: palette.canvas,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: palette.hairline),
                  ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _labeledField(
                  palette: palette,
                  label: '食物名称',
                  child: TextField(
                    controller: _nameCtrl,
                    minLines: 1,
                    maxLines: 2,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() {
                      _followNameSearch = true;
                      _selectedCategory = null;
                      _clearMacros();
                    }),
                    style: TextStyle(fontSize: 15, height: 1.35, color: palette.ink),
                    decoration: _plainFieldDecoration(
                      palette,
                      hintText: '输入即可搜下方参考表，如「鸡胸」「米饭」',
                      suffixIcon: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _nameCtrl,
                        builder: (_, val, _) => val.text.isEmpty
                            ? const SizedBox.shrink()
                            : IconButton(
                                icon: Icon(Icons.close_rounded, size: 17, color: palette.muted),
                                onPressed: () {
                                  _nameCtrl.clear();
                                  setState(() {
                                    _followNameSearch = true;
                                    _clearMacros();
                                  });
                                },
                                visualDensity: VisualDensity.compact,
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _labeledField(
                  palette: palette,
                  label: '品牌或规格（可选）',
                  child: TextField(
                    controller: _brandCtrl,
                    style: TextStyle(fontSize: 14.5, color: palette.ink),
                    decoration: _plainFieldDecoration(
                      palette,
                      hintText: '区分同名不同款，如：低脂 250ml',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _labeledField(
                        palette: palette,
                        label: '分量',
                        child: TextField(
                          controller: _amountCtrl,
                          onChanged: (_) {
                            if (_proteinG != null || _carbsG != null || _fatG != null) {
                              setState(_clearMacros);
                            }
                          },
                          style: TextStyle(fontSize: 14.5, color: palette.ink),
                          decoration: _plainFieldDecoration(
                            palette,
                            hintText: '如：1碗 / 150g',
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _labeledField(
                        palette: palette,
                        label: '热量 (kcal)',
                        child: TextField(
                          controller: _kcalCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) {
                            if (_proteinG != null || _carbsG != null || _fatG != null) {
                              setState(_clearMacros);
                            }
                          },
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                            fontFeatures: kTabularFigures,
                          ),
                          decoration: _plainFieldDecoration(
                            palette,
                            hintText: '如：240',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_proteinG != null || _carbsG != null || _fatG != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '营养素：蛋白质 ${(_proteinG ?? 0).toStringAsFixed(1)}g · '
                    '碳水 ${(_carbsG ?? 0).toStringAsFixed(1)}g · '
                    '脂肪 ${(_fatG ?? 0).toStringAsFixed(1)}g',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.sub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _labeledField(
                  palette: palette,
                  label: '数据来源',
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final src in FoodSourceLabels.all)
                        ChoiceChip(
                          label: Text(src, style: const TextStyle(fontSize: 11.5)),
                          selected: _source == src,
                          onSelected: (_) => setState(() => _source = src),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Row(
              children: [
                Icon(Icons.menu_book_outlined, size: 15, color: palette.cobaltAccent),
                const SizedBox(width: 6),
                Text(
                  '参考表',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  query.isNotEmpty ? '模糊匹配' : '轻点替换上方数值',
                  style: TextStyle(fontSize: 11.5, color: palette.muted),
                ),
                const Spacer(),
                if (data != null)
                  Text(
                    query.isEmpty && _selectedCategory == null
                        ? '${data.items.length} 种'
                        : '${matches.length} 项',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: palette.muted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
              ],
            ),
          ),
          if (data != null && data.categories.isNotEmpty) ...[
            FoodCatalogCategoryBar(
              categories: data.categories,
              selectedCategory: _selectedCategory,
              onSelected: (cat) {
                setState(() {
                  _selectedCategory = cat;
                  _followNameSearch = false;
                });
              },
            ),
            const SizedBox(height: 10),
          ],
              ],
            ),
          ),
          if (_loadingCatalog)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: CircularProgressIndicator(color: palette.ink, strokeWidth: 2),
              ),
            )
          else if (matches.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                  child: Text(
                    '没有找到「$query」，可直接保存上方手动填写',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13.5, color: palette.muted),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              sliver: SliverList.builder(
                itemCount: matches.length,
                itemBuilder: (_, idx) => FoodCatalogRowTile(
                  item: matches[idx],
                  isFirst: idx == 0,
                  isLast: idx == matches.length - 1,
                  onTap: () => _pickCatalogItem(matches[idx]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
