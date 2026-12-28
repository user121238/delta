import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../data/app_db.dart';
import '../data/food_catalog.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'saved_meals_page.dart';
import 'settings/food_calibration_page.dart';
import 'settings/food_catalog_page.dart';
import 'settings/settings_shared.dart';
import 'widgets/network_consent.dart';
import 'widgets/shared_widgets.dart';

class EntryDetailPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final EntryItem initialEntry;
  final double? fallbackWeightJin;
  final Future<void> Function() onChanged;
  final bool initialEditing;
  final Future<void> Function(EntryItem entry)? onDuplicateToToday;
  final Future<void> Function(EntryItem entry)? onDelete;

  const EntryDetailPage({
    super.key,
    required this.db,
    required this.media,
    required this.initialEntry,
    this.fallbackWeightJin,
    required this.onChanged,
    this.initialEditing = false,
    this.onDuplicateToToday,
    this.onDelete,
  });

  @override
  State<EntryDetailPage> createState() => _EntryDetailPageState();
}

class _EntryDetailPageState extends State<EntryDetailPage> {
  final _picker = ImagePicker();
  late EntryItem _entry;
  late bool _editing;
  bool _rawExpanded = false;
  bool _aiExpanded = false;
  bool _editNutritionExpanded = false;
  String? _nutritionError;
  bool _busy = false;
  bool _recalcBusy = false;

  late TextEditingController _summaryCtrl;
  late TextEditingController _rawCtrl;
  late TextEditingController _kcalCtrl;
  late TextEditingController _proteinCtrl;
  late TextEditingController _carbsCtrl;
  late TextEditingController _fatCtrl;
  final _hintCtrl = TextEditingController();

  late String _editDate;
  late String _editTime;
  int? _editKcal;
  double? _editProtein;
  double? _editCarbs;
  double? _editFat;
  late bool _editHighSodium;
  late List<MealItem> _editMealItems;
  bool _hadAnyItemMacros = false;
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
    _kcalCtrl = TextEditingController();
    _proteinCtrl = TextEditingController();
    _carbsCtrl = TextEditingController();
    _fatCtrl = TextEditingController();
    _resetEditStateFromEntry();
  }

  void _syncNutritionControllers() {
    _kcalCtrl.text = _editKcal == null ? '' : '$_editKcal';
    _proteinCtrl.text =
        _editProtein == null ? '' : formatQtyNumber(_editProtein!);
    _carbsCtrl.text = _editCarbs == null ? '' : formatQtyNumber(_editCarbs!);
    _fatCtrl.text = _editFat == null ? '' : formatQtyNumber(_editFat!);
  }

  void _resetEditStateFromEntry() {
    _summaryCtrl.text = _entry.summary;
    _rawCtrl.text = _entry.rawText;
    _editDate = _entry.occurredDate;
    _editTime = _entry.occurredAt.length >= 16
        ? _entry.occurredAt.substring(11, 16)
        : '08:00';
    _editKcal =
        _entry.kind == EntryKinds.workout ? _entry.activeKcal : _entry.knownKcal;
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
    _nutritionError = null;
    _includeExistingPhotosOnRecalc = true;
    _syncNutritionControllers();
  }

  @override
  void dispose() {
    _summaryCtrl.dispose();
    _rawCtrl.dispose();
    _kcalCtrl.dispose();
    _proteinCtrl.dispose();
    _carbsCtrl.dispose();
    _fatCtrl.dispose();
    _hintCtrl.dispose();
    super.dispose();
  }

  String _titleForKind(String kind) => switch (kind) {
        EntryKinds.meal => '饮食详情',
        EntryKinds.workout => '运动详情',
        EntryKinds.weight => '体重详情',
        _ => '随记详情',
      };

  Color _accentForKind(DeltaPalette palette, String kind) => switch (kind) {
        EntryKinds.meal => palette.amberAccent,
        EntryKinds.workout => palette.cobaltAccent,
        EntryKinds.weight => palette.accent,
        _ => palette.ink,
      };

  String? _entrySourceLabel() {
    final explicit = _entry.payload['source']?.toString().trim();
    if (explicit != null && explicit.isNotEmpty) {
      return FoodSourceLabels.normalize(explicit);
    }
    final itemSources = _entry.mealItems
        .map((e) => e.displaySource)
        .where((s) => s.isNotEmpty)
        .toSet();
    if (itemSources.length == 1) return itemSources.first;
    if (itemSources.length > 1) return '多来源混合';
    return null;
  }

  String? _mealPortionSummary() {
    if (_entry.kind != EntryKinds.meal) return null;
    if (_entry.isHalved) return '半份（÷2）';
    final mult = _entry.payload['portion_multiplier'];
    if (mult is num && mult.toDouble() != 1.0) {
      return '${formatQtyNumber(mult.toDouble())} 份';
    }
    if (_entry.mealItems.length == 1) {
      final amt = _entry.mealItems.first.displayAmount;
      if (amt != null && amt.isNotEmpty) return amt;
    }
    return null;
  }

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

  Future<void> _handleDuplicate() async {
    final cb = widget.onDuplicateToToday;
    if (cb == null || _busy || _recalcBusy) return;
    if (_entry.status != EntryStatuses.confirmed) {
      if (mounted) showAppToast(context, '请先确认或整理该记录后再复记', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await cb(_entry);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleDelete() async {
    final cb = widget.onDelete;
    if (cb == null || _busy || _recalcBusy) return;
    final target = _entry;
    Navigator.of(context).pop();
    await cb(target);
  }

  Future<void> _pickEditDate() async {
    final now = DateTime.now();
    final first = DateTime(2020);
    final raw = DateTime.tryParse(_editDate) ?? now;
    final initial = raw.isAfter(now) ? now : (raw.isBefore(first) ? first : raw);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: now,
    );
    if (picked != null && mounted) {
      setState(() => _editDate = fmtIsoDate(picked));
    }
  }

  Future<void> _pickEditTime() async {
    final parts = _editTime.split(':');
    final initH = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 8).clamp(0, 23) : 8;
    final initM = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0).clamp(0, 59) : 0;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initH, minute: initM),
    );
    if (picked != null && mounted) {
      setState(() {
        _editTime =
            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      });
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
      prefillPortion:
          (item.displayAmount != null && item.displayAmount!.trim().isNotEmpty)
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

  void _syncMealTotalsFromItems() {
    if (_entry.kind != EntryKinds.meal) return;
    double round1(double v) => double.parse(v.toStringAsFixed(1));
    if (_editMealItems.isEmpty) {
      _editKcal = null;
      _editProtein = null;
      _editCarbs = null;
      _editFat = null;
      _hadAnyItemMacros = false;
      _syncNutritionControllers();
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
    _syncNutritionControllers();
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
            kcalKnown: true,
            proteinG: scaled.protein,
            carbsG: scaled.carbs,
            fatG: scaled.fat,
            source: FoodSourceLabels.offlineReference,
          ),
        );
      }
      _syncMealTotalsFromItems();
    });
    if (picks.length == 1) {
      showAppToast(
        context,
        '已添加「${picks.first.item.name} ${picks.first.amountLabel}」',
      );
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

  (int?, String?) _validateOptionalInt(String raw, String label) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return (null, null);
    if (!RegExp(r'^\d+$').hasMatch(trimmed)) {
      return (null, '$label请输入非负整数，或留空表示待补充');
    }
    final v = int.tryParse(trimmed);
    if (v == null || v < 0) {
      return (null, '$label数值无效');
    }
    return (v, null);
  }

  (double?, String?) _validateOptionalDouble(String raw, String label) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return (null, null);
    if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(trimmed)) {
      return (null, '$label请输入有效非负数字，或留空表示待补充');
    }
    final v = double.tryParse(trimmed);
    if (v == null || !v.isFinite || v < 0) {
      return (null, '$label数值无效');
    }
    return (v, null);
  }

  String? _validateAndSyncMealNutritionFields() {
    if (_entry.kind != EntryKinds.meal) return null;
    final (kcalVal, kcalErr) = _validateOptionalInt(_kcalCtrl.text, '总热量');
    if (kcalErr != null) {
      setState(() => _nutritionError = kcalErr);
      return kcalErr;
    }
    final (pVal, pErr) = _validateOptionalDouble(_proteinCtrl.text, '蛋白质');
    if (pErr != null) {
      setState(() {
        _editNutritionExpanded = true;
        _nutritionError = pErr;
      });
      return pErr;
    }
    final (cVal, cErr) = _validateOptionalDouble(_carbsCtrl.text, '碳水');
    if (cErr != null) {
      setState(() {
        _editNutritionExpanded = true;
        _nutritionError = cErr;
      });
      return cErr;
    }
    final (fVal, fErr) = _validateOptionalDouble(_fatCtrl.text, '脂肪');
    if (fErr != null) {
      setState(() {
        _editNutritionExpanded = true;
        _nutritionError = fErr;
      });
      return fErr;
    }
    _editKcal = kcalVal;
    _editProtein = pVal;
    _editCarbs = cVal;
    _editFat = fVal;
    if (_nutritionError != null) {
      setState(() => _nutritionError = null);
    }
    return null;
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
      final amt = (m.amount != null && m.amount!.trim().isNotEmpty)
          ? ' ${m.amount!.trim()}'
          : '';
      return '${m.name}$amt(${m.kcalKnown ? '${m.kcal}kcal' : '待补充'})';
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
        diffs.add(
          '蛋白质: ${_entry.knownProteinG?.toStringAsFixed(1) ?? '待补充'} → ${_editProtein?.toStringAsFixed(1) ?? '待补充'}',
        );
      }
      if (_editCarbs != _entry.knownCarbsG &&
          (_editCarbs == null ||
              _entry.knownCarbsG == null ||
              (_editCarbs! - _entry.knownCarbsG!).abs() > 0.05)) {
        diffs.add(
          '碳水: ${_entry.knownCarbsG?.toStringAsFixed(1) ?? '待补充'} → ${_editCarbs?.toStringAsFixed(1) ?? '待补充'}',
        );
      }
      if (_editFat != _entry.knownFatG &&
          (_editFat == null ||
              _entry.knownFatG == null ||
              (_editFat! - _entry.knownFatG!).abs() > 0.05)) {
        diffs.add(
          '脂肪: ${_entry.knownFatG?.toStringAsFixed(1) ?? '待补充'} → ${_editFat?.toStringAsFixed(1) ?? '待补充'}',
        );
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
    final validationErr = _validateAndSyncMealNutritionFields();
    if (validationErr != null) {
      showAppToast(context, validationErr, isError: true);
      return;
    }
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
      final prevMatch =
          oldItems.where((o) => o.specKey == nextItem.specKey).firstOrNull;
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
    final validationErr = _validateAndSyncMealNutritionFields();
    if (validationErr != null) {
      showAppToast(context, validationErr, isError: true);
      return;
    }
    setState(() {
      _recalcBusy = true;
      _busy = true;
    });
    try {
      final aiConfig = await widget.db.getAiConfig();
      final editedPayload = _buildEditedPayload();
      final trimmedSummary = _summaryCtrl.text.trim();
      final editedSummary =
          trimmedSummary.isNotEmpty ? trimmedSummary : _entry.summary;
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

      final mergedPayload = Map<String, dynamic>.from(editedPayload);
      rec.payload.forEach((k, v) {
        if (v != null) mergedPayload[k] = v;
      });
      final nextSummary =
          rec.summary.trim().isNotEmpty ? rec.summary.trim() : editedSummary;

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
      if (picked != null && mounted) {
        setState(() {
          _editKcal = picked;
          _kcalCtrl.text = '$picked';
        });
      }
    }
  }

  PreferredSizeWidget _buildAppBar(DeltaPalette palette) {
    if (_editing) {
      return AppBar(
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leadingWidth: 72,
        toolbarHeight: 56,
        leading: Center(
          child: TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _editing = false;
                      _resetEditStateFromEntry();
                    }),
            style: TextButton.styleFrom(
              foregroundColor: palette.sub,
              minimumSize: const Size(48, 44),
            ),
            child: const Text('取消', style: TextStyle(fontSize: 15)),
          ),
        ),
        centerTitle: true,
        title: Text(
          '编辑记录',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: palette.ink,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Center(
              child: TextButton(
                onPressed: _busy ? null : _saveEdits,
                style: TextButton.styleFrom(
                  foregroundColor: palette.accent,
                  minimumSize: const Size(52, 44),
                ),
                child: const Text(
                  '保存',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: palette.hairline),
        ),
      );
    }

    return AppBar(
      backgroundColor: palette.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      toolbarHeight: 56,
      leading: IconButton(
        tooltip: '返回',
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        onPressed: () => Navigator.of(context).pop(),
        icon: Icon(
          Icons.arrow_back_ios_new_rounded,
          size: 18,
          color: palette.ink,
        ),
      ),
      title: Text(
        _titleForKind(_entry.kind),
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Divider(height: 1, color: palette.hairline),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final showPinnedDock = !_editing;
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: _buildAppBar(palette),
      body: _editing
          ? _buildEditBody(palette)
          : _buildReadOnlyBody(palette, pinnedDock: showPinnedDock),
      bottomNavigationBar: showPinnedDock ? _buildPinnedActionDock(palette) : null,
    );
  }

  Widget _buildReadOnlyBody(DeltaPalette palette, {required bool pinnedDock}) {
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 820;

    final draftBanner = _entry.status == EntryStatuses.draft
        ? _buildDraftBanner(palette)
        : const SizedBox.shrink();
    final photoSection =
        _entry.mediaUrls.isNotEmpty ? _buildPhotoHeroSection(palette) : null;
    final summaryCard = _buildSummaryCard(palette);
    final detailSection = _buildKindDetailSection(palette);
    final collapsibleSection = _buildCollapsibleSections(palette);
    final actionSection = _buildActionSection(
      palette,
      includePrimaryRow: !pinnedDock,
    );

    if (isWide) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
            children: [
              if (_entry.status == EntryStatuses.draft) ...[
                draftBanner,
                const SizedBox(height: 16),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 11,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (photoSection != null) ...[
                          photoSection,
                          const SizedBox(height: 14),
                        ],
                        summaryCard,
                      ],
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    flex: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (detailSection != null) ...[
                          detailSection,
                          const SizedBox(height: 14),
                        ],
                        if (collapsibleSection != null) ...[
                          collapsibleSection,
                          const SizedBox(height: 14),
                        ],
                        ?actionSection,
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        14,
        16,
        pinnedDock ? 24 : (24 + MediaQuery.paddingOf(context).bottom),
      ),
      children: [
        if (_entry.status == EntryStatuses.draft) ...[
          draftBanner,
          const SizedBox(height: 14),
        ],
        if (photoSection != null) ...[
          photoSection,
          const SizedBox(height: 12),
        ],
        summaryCard,
        if (detailSection != null) ...[
          const SizedBox(height: 12),
          detailSection,
        ],
        if (collapsibleSection != null) ...[
          const SizedBox(height: 12),
          collapsibleSection,
        ],
        if (actionSection != null) ...[
          const SizedBox(height: 14),
          actionSection,
        ],
      ],
    );
  }

  Widget _buildPinnedActionDock(DeltaPalette palette) {
    final isWide = MediaQuery.sizeOf(context).width >= 820;
    return Container(
      decoration: BoxDecoration(
        color: palette.card,
        border: Border(top: BorderSide(color: palette.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: isWide ? 960 : double.infinity),
            child: Padding(
              padding: EdgeInsets.fromLTRB(isWide ? 20 : 16, 10, isWide ? 20 : 16, 10),
              child: _buildPrimaryActionRow(palette),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPrimaryActionRow(DeltaPalette palette) {
    final canDuplicate = widget.onDuplicateToToday != null &&
        _entry.status == EntryStatuses.confirmed;
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            key: const ValueKey('detail-edit-btn'),
            onPressed: _busy ? null : () => setState(() => _editing = true),
            style: FilledButton.styleFrom(
              backgroundColor: palette.fill,
              foregroundColor: palette.ink,
              elevation: 0,
              minimumSize: const Size(0, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: BorderSide(color: palette.hairline),
              ),
            ),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text(
              '编辑',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        if (canDuplicate) ...[
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton.icon(
              key: const ValueKey('detail-duplicate-btn'),
              onPressed: _busy ? null : _handleDuplicate,
              style: FilledButton.styleFrom(
                backgroundColor: palette.primaryCtaBg,
                foregroundColor: palette.onMainButton,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              icon: const Icon(Icons.copy_outlined, size: 18),
              label: const Text(
                '再记一次',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDraftBanner(DeltaPalette palette) {
    return Row(
      children: [
        if (_entry.kind == EntryKinds.meal) ...[
          OutlinedButton.icon(
            onPressed: _openFoodCatalogReference,
            style: OutlinedButton.styleFrom(
              foregroundColor: palette.ink,
              side: BorderSide(color: palette.hairline),
              backgroundColor: palette.card,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            icon: Icon(
              Icons.menu_book_outlined,
              size: 17,
              color: palette.accent,
            ),
            label: const Text(
              '查热量表',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: FilledButton.icon(
            onPressed: _busy ? null : _confirmDraft,
            style: FilledButton.styleFrom(
              backgroundColor: palette.positive,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text(
              '确认记录',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPhotoHeroSection(DeltaPalette palette) {
    final urls = _entry.mediaUrls;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(palette.cardRadius - 8),
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: LocalMediaThumb(
                media: widget.media,
                relativeUrl: urls.first,
                galleryUrls: urls,
                size: 320,
                borderRadius: palette.cardRadius - 8,
              ),
            ),
          ),
          if (urls.length > 1) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 68,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: urls.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) => LocalMediaThumb(
                  media: widget.media,
                  relativeUrl: urls[idx],
                  galleryUrls: urls,
                  size: 68,
                  borderRadius: 12,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryCard(DeltaPalette palette) {
    final timeStr =
        _entry.occurredAt.length >= 16 ? _entry.occurredAt.substring(11, 16) : '--:--';
    final dotColor = _accentForKind(palette, _entry.kind);
    final sourceLabel = _entrySourceLabel();
    final portionLabel = _mealPortionSummary();

    final (metricVal, metricUnit, metricKnown) = switch (_entry.kind) {
      EntryKinds.meal => (
          _entry.knownKcal != null ? '${_entry.knownKcal}' : '待补充',
          _entry.knownKcal != null ? 'kcal' : '',
          _entry.knownKcal != null,
        ),
      EntryKinds.workout => ('${_entry.activeKcal}', 'kcal', true),
      EntryKinds.weight => (
          _entry.jin != null ? formatWeightNum(_entry.jin!) : '待补充',
          _entry.jin != null ? weightUnitLabel : '',
          _entry.jin != null,
        ),
      _ => (
          _entry.sleepHours != null ? _entry.sleepHours!.toStringAsFixed(1) : '--',
          _entry.sleepHours != null ? 'h' : '',
          _entry.sleepHours != null,
        ),
    };

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${_entry.occurredDate} · $timeStr',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.muted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
              if (_entry.status == EntryStatuses.draft)
                _pill('草稿', palette.draftBg, palette.draftFg)
              else if (_entry.status == EntryStatuses.pendingAi)
                _pill('待整理', palette.amberSoftBg, palette.amberAccent)
              else
                _pill('已确认', palette.positive.withValues(alpha: 0.12), palette.positive),
              if (_entry.isHalved)
                _pill('÷2 折算', palette.fill, palette.sub),
              if (_entry.isHighSodium)
                _pill('高钠', palette.highSodiumBg, palette.danger),
              if (sourceLabel != null)
                _pill(sourceLabel, palette.fill, palette.sub),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _entry.summary,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.3,
              color: palette.ink,
            ),
          ),
          if (portionLabel != null) ...[
            const SizedBox(height: 4),
            Text(
              '当前份量：$portionLabel',
              style: TextStyle(fontSize: 13, color: palette.sub),
            ),
          ],
          if (metricVal != '--') ...[
            const SizedBox(height: 14),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 6,
              runSpacing: 4,
              children: [
                Text(
                  metricVal,
                  style: TextStyle(
                    fontSize: metricKnown ? 36 : 24,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    letterSpacing: metricKnown ? -0.8 : 0,
                    color: metricKnown ? dotColor : palette.muted,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                if (metricUnit.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      metricUnit,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: palette.sub,
                      ),
                    ),
                  ),
                if (_entry.kind == EntryKinds.weight && _entry.jin != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 6, bottom: 4),
                    child: Text(
                      isWeightUnitKg
                          ? '（${formatQtyNumber(_entry.jin!)} 斤）'
                          : '（${formatQtyNumber(_entry.jin! / 2)} kg）',
                      style: TextStyle(
                        fontSize: 13,
                        color: palette.muted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget? _buildKindDetailSection(DeltaPalette palette) {
    if (_entry.kind == EntryKinds.meal) {
      return _buildMealDetailCard(palette);
    }
    if (_entry.kind == EntryKinds.workout) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(palette.cardRadius),
          border: palette.cardBorder,
          boxShadow: palette.cardShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 72,
              height: 48,
              decoration: BoxDecoration(
                color: palette.fill,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: WorkoutRouteThumb(seed: _entry.id, width: 54, height: 34),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  if (_entry.distanceKm != null && _entry.distanceKm! > 0)
                    _kvStat(palette, '距离', '${_entry.distanceKm!.toStringAsFixed(1)} km'),
                  if (_entry.durationMin != null && _entry.durationMin! > 0)
                    _kvStat(palette, '时长', '${_entry.durationMin} 分钟'),
                  if (_entry.avgHr != null && _entry.avgHr! > 0)
                    _kvStat(palette, '均心率', '${_entry.avgHr} BPM'),
                  if ((_entry.distanceKm == null || _entry.distanceKm! <= 0) &&
                      (_entry.durationMin == null || _entry.durationMin! <= 0) &&
                      (_entry.avgHr == null || _entry.avgHr! <= 0))
                    Text(
                      '暂无距离/时长/心率明细，点击编辑可补充',
                      style: TextStyle(fontSize: 12.5, color: palette.muted),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return null;
  }

  Widget _buildMealDetailCard(DeltaPalette palette) {
    final pVal = _entry.knownProteinG;
    final cVal = _entry.knownCarbsG;
    final fVal = _entry.knownFatG;
    final totalMacros = (pVal ?? 0) + (cVal ?? 0) + (fVal ?? 0);
    final items = _entry.mealItems;

    return Container(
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
          // Clean thin-divider nutrition list matching detail.png
          _detailKvRow(
            palette,
            '摄入热量',
            _entry.knownKcal == null ? '待补充' : '${_entry.knownKcal} kcal',
            isMissing: _entry.knownKcal == null,
          ),
          Divider(height: 1, color: palette.hairline),
          _detailKvRow(
            palette,
            '蛋白质',
            pVal == null ? '待补充' : '${formatQtyNumber(pVal)} g',
            isMissing: pVal == null,
          ),
          Divider(height: 1, color: palette.hairline),
          _detailKvRow(
            palette,
            '碳水',
            cVal == null ? '待补充' : '${formatQtyNumber(cVal)} g',
            isMissing: cVal == null,
          ),
          Divider(height: 1, color: palette.hairline),
          _detailKvRow(
            palette,
            '脂肪',
            fVal == null ? '待补充' : '${formatQtyNumber(fVal)} g',
            isMissing: fVal == null,
          ),
          if (totalMacros > 0) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 7,
                child: Row(
                  children: [
                    if ((pVal ?? 0) > 0)
                      Expanded(
                        flex: ((pVal ?? 0) * 10).round().clamp(1, 10000),
                        child: Container(color: palette.indigoAccent),
                      ),
                    if ((cVal ?? 0) > 0)
                      Expanded(
                        flex: ((cVal ?? 0) * 10).round().clamp(1, 10000),
                        child: Container(color: palette.amberAccent),
                      ),
                    if ((fVal ?? 0) > 0)
                      Expanded(
                        flex: ((fVal ?? 0) * 10).round().clamp(1, 10000),
                        child: Container(color: palette.sub.withValues(alpha: 0.7)),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (items.isNotEmpty) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: palette.hairline),
            const SizedBox(height: 8),
            Text(
              '食物明细 (${items.length})',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 4),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) Divider(height: 1, color: palette.hairline),
              _mealItemRow(
                palette: palette,
                item: items[i],
                editable: false,
                onCalibrate: () => _calibrateMealItem(items[i]),
              ),
            ],
          ],
          if (_entry.status == EntryStatuses.confirmed ||
              (_entry.knownKcal != null && _entry.knownKcal! > 0)) ...[
            const SizedBox(height: 6),
            Divider(height: 1, color: palette.hairline),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                if (_entry.status == EntryStatuses.confirmed)
                  TextButton.icon(
                    onPressed: _saveAsSavedMeal,
                    style: TextButton.styleFrom(
                      foregroundColor: palette.amberAccent,
                      minimumSize: const Size(64, 44),
                    ),
                    icon: const Icon(Icons.restaurant_menu_rounded, size: 15),
                    label: const Text('存为常用餐', style: TextStyle(fontSize: 12.5)),
                  ),
                TextButton.icon(
                  onPressed: _calibrateWholeMeal,
                  style: TextButton.styleFrom(
                    foregroundColor: palette.sub,
                    minimumSize: const Size(64, 44),
                  ),
                  icon: const Icon(Icons.bookmark_add_outlined, size: 15),
                  label: const Text('存整餐为校准', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailKvRow(
    DeltaPalette palette,
    String label,
    String value, {
    bool isMissing = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: 14, color: palette.sub)),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: isMissing ? FontWeight.w500 : FontWeight.w700,
              color: isMissing ? palette.muted : palette.ink,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }

  Widget? _buildCollapsibleSections(DeltaPalette palette) {
    final hasAi = _entry.aiComment.trim().isNotEmpty;
    final hasRaw = _entry.rawText.trim().isNotEmpty;
    if (!hasAi && !hasRaw) return null;

    return Column(
      children: [
        if (hasAi)
          _collapsibleCard(
            palette: palette,
            title: 'AI 点评与洞察',
            expanded: _aiExpanded,
            onToggle: () => setState(() => _aiExpanded = !_aiExpanded),
            child: MarkdownBubble(content: _entry.aiComment),
          ),
        if (hasAi && hasRaw) const SizedBox(height: 12),
        if (hasRaw)
          _collapsibleCard(
            palette: palette,
            title: '原始录入留档',
            expanded: _rawExpanded,
            onToggle: () => setState(() => _rawExpanded = !_rawExpanded),
            child: Text(
              _entry.rawText.trim(),
              style: TextStyle(
                fontFamily: kProseFontFamily,
                fontFamilyFallback: kProseFontFallback,
                fontSize: 14,
                height: 1.55,
                color: palette.sub,
              ),
            ),
          ),
      ],
    );
  }

  Widget _collapsibleCard({
    required DeltaPalette palette,
    required String title,
    required bool expanded,
    required VoidCallback onToggle,
    required Widget child,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius - 4),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onToggle,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.sub,
                      ),
                    ),
                    const Spacer(),
                    AnimatedRotation(
                      turns: expanded ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded) ...[
            Divider(height: 1, indent: 16, endIndent: 16, color: palette.hairline),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: child,
            ),
          ],
        ],
      ),
    );
  }

  Widget? _buildActionSection(
    DeltaPalette palette, {
    required bool includePrimaryRow,
  }) {
    final canDelete = widget.onDelete != null;
    final showHalve = _entry.kind == EntryKinds.meal &&
        (_entry.knownKcal != null ||
            _entry.knownProteinG != null ||
            _entry.mealItems.isNotEmpty);
    if (!includePrimaryRow && !showHalve && !canDelete) return null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (includePrimaryRow) _buildPrimaryActionRow(palette),
        if (showHalve) ...[
          if (includePrimaryRow) const SizedBox(height: 10),
          FilledButton(
            key: const ValueKey('detail-halve-btn'),
            onPressed: _busy ? null : _toggleHalve,
            style: FilledButton.styleFrom(
              backgroundColor: _entry.isHalved
                  ? palette.positive.withValues(alpha: 0.14)
                  : palette.fill,
              foregroundColor: _entry.isHalved ? palette.positive : palette.ink,
              elevation: 0,
              minimumSize: const Size(0, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: BorderSide(
                  color: _entry.isHalved
                      ? palette.positive.withValues(alpha: 0.45)
                      : palette.hairline,
                ),
              ),
            ),
            child: Text(
              _entry.isHalved ? '恢复整份' : '按半份计算',
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
        if (canDelete) ...[
          SizedBox(height: (includePrimaryRow || showHalve) ? 20 : 8),
          Center(
            child: TextButton.icon(
              key: const ValueKey('detail-delete-btn'),
              onPressed: _busy ? null : _handleDelete,
              style: TextButton.styleFrom(
                foregroundColor: palette.danger,
                minimumSize: const Size(140, 44),
              ),
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              label: const Text(
                '删除记录',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildEditBody(DeltaPalette palette) {
    final primaryText = switch (_entry.kind) {
      EntryKinds.weight => formatWeight(_editWeightJin),
      EntryKinds.note => _editSleepHours != null
          ? '${_editSleepHours!.toStringAsFixed(1)} h'
          : '未记录',
      _ => '${_editKcal ?? 0} kcal',
    };
    final totalPhotoCount = _editMediaUrls.length + _newPickedFiles.length;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        28 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        // 1. High-frequency date/time & core fields
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(palette.cardRadius - 4),
            border: palette.cardBorder,
            boxShadow: palette.cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      key: const ValueKey('detail-edit-date'),
                      onTap: _pickEditDate,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: palette.fill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.calendar_today_outlined,
                              size: 16,
                              color: palette.sub,
                            ),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                _editDate,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: palette.ink,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  InkWell(
                    key: const ValueKey('detail-edit-time'),
                    onTap: _pickEditTime,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: palette.fill,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 16,
                            color: palette.sub,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _editTime,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '标题摘要',
                style: TextStyle(fontSize: 12, color: palette.sub),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _summaryCtrl,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w500,
                  color: palette.ink,
                ),
                decoration: _editInputDecoration(palette),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Metric & nutrition card
        if (_entry.kind == EntryKinds.meal)
          _buildEditableMealCard(palette)
        else
          Container(
            decoration: BoxDecoration(
              color: palette.card,
              borderRadius: BorderRadius.circular(palette.cardRadius - 4),
              border: palette.cardBorder,
              boxShadow: palette.cardShadow,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  minTileHeight: 50,
                  title: Text(
                    switch (_entry.kind) {
                      EntryKinds.weight => '空腹体重',
                      EntryKinds.note => '睡眠时长',
                      _ => '活动消耗',
                    },
                    style: TextStyle(fontSize: 15, color: palette.ink),
                  ),
                  trailing: Text(
                    primaryText,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  onTap: _pickPrimaryMetric,
                ),
                if (_entry.kind == EntryKinds.workout) ...[
                  Divider(height: 1, indent: 16, color: palette.hairline),
                  ListTile(
                    minTileHeight: 50,
                    title: Text('运动距离', style: TextStyle(fontSize: 15, color: palette.ink)),
                    trailing: Text(
                      _editDistanceKm != null && _editDistanceKm! > 0
                          ? '${_editDistanceKm!.toStringAsFixed(1)} km'
                          : '未记录',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: _editDistanceKm != null && _editDistanceKm! > 0
                            ? palette.ink
                            : palette.muted,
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
                  Divider(height: 1, indent: 16, color: palette.hairline),
                  ListTile(
                    minTileHeight: 50,
                    title: Text('运动时长', style: TextStyle(fontSize: 15, color: palette.ink)),
                    trailing: Text(
                      _editDurationMin != null && _editDurationMin! > 0
                          ? '$_editDurationMin 分钟'
                          : '未记录',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: _editDurationMin != null && _editDurationMin! > 0
                            ? palette.ink
                            : palette.muted,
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
                  Divider(height: 1, indent: 16, color: palette.hairline),
                  ListTile(
                    minTileHeight: 50,
                    title: Text('平均心率', style: TextStyle(fontSize: 15, color: palette.ink)),
                    trailing: Text(
                      _editAvgHr != null && _editAvgHr! > 0
                          ? '$_editAvgHr BPM'
                          : '未记录',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: _editAvgHr != null && _editAvgHr! > 0
                            ? palette.ink
                            : palette.muted,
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

        // 3. Photos Editor
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(palette.cardRadius - 4),
            border: palette.cardBorder,
            boxShadow: palette.cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    '关联图片 ($totalPhotoCount/9)',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                  if (totalPhotoCount < 9)
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        TextButton.icon(
                          onPressed: () => _pickAdditionalPhotos(camera: true),
                          style: TextButton.styleFrom(
                            foregroundColor: palette.sub,
                            minimumSize: const Size(52, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          icon: const Icon(Icons.photo_camera_outlined, size: 16),
                          label: const Text('拍照', style: TextStyle(fontSize: 12.5)),
                        ),
                        TextButton.icon(
                          onPressed: () => _pickAdditionalPhotos(camera: false),
                          style: TextButton.styleFrom(
                            foregroundColor: palette.accent,
                            minimumSize: const Size(52, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          icon: const Icon(Icons.photo_library_outlined, size: 16),
                          label: const Text('选图', style: TextStyle(fontSize: 12.5)),
                        ),
                      ],
                    ),
                ],
              ),
              if (totalPhotoCount == 0)
                Text(
                  '暂无图片，可拍照或从相册补传',
                  style: TextStyle(fontSize: 12.5, color: palette.muted),
                )
              else ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (var i = 0; i < _editMediaUrls.length; i++)
                      _editablePhotoTile(
                        palette: palette,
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
                        palette: palette,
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

        // 4. Raw text & AI recalc
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(palette.cardRadius - 4),
            border: palette.cardBorder,
            boxShadow: palette.cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '原始录入留档',
                style: TextStyle(fontSize: 12, color: palette.sub),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _rawCtrl,
                maxLines: 3,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.45,
                  color: palette.ink,
                ),
                decoration: _editInputDecoration(palette),
              ),
              const SizedBox(height: 14),
              Text(
                'AI 重新估算（可选）',
                style: TextStyle(fontSize: 12, color: palette.sub),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _hintCtrl,
                      style: TextStyle(fontSize: 13.5, color: palette.ink),
                      decoration: _editInputDecoration(
                        palette,
                        hintText: '补充一句，如：米饭只吃一半',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _recalcBusy ? null : _recalculateWithAi,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.ink,
                      side: BorderSide(color: palette.hairline),
                      minimumSize: const Size(82, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _recalcBusy
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: palette.ink,
                            ),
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
                            () => _includeExistingPhotosOnRecalc =
                                !_includeExistingPhotosOnRecalc,
                          ),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: _includeExistingPhotosOnRecalc
                          ? palette.fill
                          : palette.tint,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: _includeExistingPhotosOnRecalc
                            ? palette.hairline
                            : palette.accent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _includeExistingPhotosOnRecalc
                              ? Icons.image_outlined
                              : Icons.text_fields_rounded,
                          size: 14,
                          color: _includeExistingPhotosOnRecalc
                              ? palette.sub
                              : palette.accent,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _includeExistingPhotosOnRecalc
                              ? '附带原图 (${_editMediaUrls.length})'
                              : '只按文字重算',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: _includeExistingPhotosOnRecalc
                                ? palette.sub
                                : palette.accent,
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

  Widget _buildEditableMealCard(DeltaPalette palette) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius - 4),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '总热量 (kcal)',
                      style: TextStyle(fontSize: 12, color: palette.sub),
                    ),
                    const SizedBox(height: 5),
                    TextField(
                      key: const ValueKey('detail-edit-kcal'),
                      controller: _kcalCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) {
                        if (_nutritionError != null) {
                          setState(() => _nutritionError = null);
                        }
                      },
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                        fontFeatures: kTabularFigures,
                      ),
                      decoration: _editInputDecoration(
                        palette,
                        hintText: '待补充（留空不转零）',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Column(
                children: [
                  Text('高钠', style: TextStyle(fontSize: 12, color: palette.sub)),
                  const SizedBox(height: 4),
                  Transform.scale(
                    scale: 0.85,
                    child: CupertinoSwitch(
                      value: _editHighSodium,
                      activeTrackColor: palette.positive,
                      onChanged: (v) => setState(() => _editHighSodium = v),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          InkWell(
            key: const ValueKey('detail-toggle-nutrition'),
            onTap: () => setState(
              () => _editNutritionExpanded = !_editNutritionExpanded,
            ),
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      _editNutritionExpanded
                          ? Icons.arrow_drop_down_rounded
                          : Icons.arrow_right_rounded,
                      size: 20,
                      color: palette.accent,
                    ),
                    Expanded(
                      child: Text(
                        '营养明细（选填，留空保留待补充）',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_nutritionError != null) ...[
            const SizedBox(height: 6),
            Text(
              _nutritionError!,
              style: TextStyle(fontSize: 12.5, color: palette.danger),
            ),
          ],
          if (_editNutritionExpanded) ...[
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (ctx, c) {
                final stackMacros = c.maxWidth < 290 ||
                    MediaQuery.textScalerOf(ctx).scale(1.0) >= 1.3;
                final fields = [
                  _macroEditField(
                    palette: palette,
                    fieldKey: const ValueKey('detail-edit-protein'),
                    label: '蛋白 g',
                    controller: _proteinCtrl,
                    onChanged: (_) {
                      if (_nutritionError != null) {
                        setState(() => _nutritionError = null);
                      }
                    },
                  ),
                  _macroEditField(
                    palette: palette,
                    fieldKey: const ValueKey('detail-edit-carbs'),
                    label: '碳水 g',
                    controller: _carbsCtrl,
                    onChanged: (_) {
                      if (_nutritionError != null) {
                        setState(() => _nutritionError = null);
                      }
                    },
                  ),
                  _macroEditField(
                    palette: palette,
                    fieldKey: const ValueKey('detail-edit-fat'),
                    label: '脂肪 g',
                    controller: _fatCtrl,
                    onChanged: (_) {
                      if (_nutritionError != null) {
                        setState(() => _nutritionError = null);
                      }
                    },
                  ),
                ];
                if (stackMacros) {
                  return Column(
                    children: [
                      fields[0],
                      const SizedBox(height: 8),
                      fields[1],
                      const SizedBox(height: 8),
                      fields[2],
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: fields[0]),
                    const SizedBox(width: 8),
                    Expanded(child: fields[1]),
                    const SizedBox(width: 8),
                    Expanded(child: fields[2]),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 12),
          Divider(height: 1, color: palette.hairline),
          const SizedBox(height: 10),
          Text(
            '食物明细 (${_editMealItems.length})',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 6),
          if (_editMealItems.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '暂无单品明细（旧记录也可直接保存上方总量）',
                style: TextStyle(fontSize: 12.5, color: palette.muted),
              ),
            )
          else
            for (var i = 0; i < _editMealItems.length; i++) ...[
              if (i > 0) Divider(height: 1, color: palette.hairline),
              _mealItemRow(
                palette: palette,
                item: _editMealItems[i],
                editable: true,
                onTap: () => _editOrAddMealItem(index: i),
                onDelete: () => setState(() {
                  _editMealItems.removeAt(i);
                  _syncMealTotalsFromItems();
                }),
              ),
            ],
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (ctx, c) {
              final stackBtns = c.maxWidth < 290 ||
                  MediaQuery.textScalerOf(ctx).scale(1.0) >= 1.3;
              final refBtn = OutlinedButton.icon(
                onPressed: _addMealItemFromCatalog,
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.ink,
                  side: BorderSide(color: palette.hairline),
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                icon: Icon(
                  Icons.menu_book_outlined,
                  size: 16,
                  color: palette.accent,
                ),
                label: const Text('查热量参考表', style: TextStyle(fontSize: 12.5)),
              );
              final addBtn = OutlinedButton.icon(
                onPressed: () => _editOrAddMealItem(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.accent,
                  side: BorderSide(
                    color: palette.accent.withValues(alpha: 0.45),
                  ),
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('添加明细', style: TextStyle(fontSize: 12.5)),
              );
              if (stackBtns) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [refBtn, const SizedBox(height: 8), addBtn],
                );
              }
              return Row(
                children: [
                  Expanded(child: refBtn),
                  const SizedBox(width: 10),
                  Expanded(child: addBtn),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _macroEditField({
    required DeltaPalette palette,
    required Key fieldKey,
    required String label,
    required TextEditingController controller,
    required ValueChanged<String> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: palette.sub)),
        const SizedBox(height: 4),
        TextField(
          key: fieldKey,
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: onChanged,
          style: TextStyle(
            fontSize: 14,
            color: palette.ink,
            fontFeatures: kTabularFigures,
          ),
          decoration: _editInputDecoration(palette, hintText: '待补充'),
        ),
      ],
    );
  }

  InputDecoration _editInputDecoration(
    DeltaPalette palette, {
    String? hintText,
  }) {
    return InputDecoration(
      isDense: true,
      hintText: hintText,
      hintStyle: TextStyle(fontSize: 13, color: palette.muted),
      filled: true,
      fillColor: palette.fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.accent.withValues(alpha: 0.6)),
      ),
    );
  }

  Widget _editablePhotoTile({
    required DeltaPalette palette,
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
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.ink,
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.card, width: 1.5),
                ),
                child: Icon(Icons.close_rounded, size: 13, color: palette.onInk),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mealItemRow({
    required DeltaPalette palette,
    required MealItem item,
    required bool editable,
    VoidCallback? onTap,
    VoidCallback? onDelete,
    VoidCallback? onCalibrate,
  }) {
    final row = Padding(
      padding: EdgeInsets.symmetric(vertical: editable ? 10 : 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    item.name,
                    if (item.brandOrSpec != null &&
                        item.brandOrSpec!.isNotEmpty)
                      item.brandOrSpec!,
                    if (item.displayAmount != null &&
                        item.displayAmount!.isNotEmpty)
                      item.displayAmount!,
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${item.displaySource}'
                  '${item.hasMacros ? ' · 蛋白 ${item.proteinG != null ? '${formatQtyNumber(item.proteinG!)}g' : '待补充'} · 碳水 ${item.carbsG != null ? '${formatQtyNumber(item.carbsG!)}g' : '待补充'} · 脂肪 ${item.fatG != null ? '${formatQtyNumber(item.fatG!)}g' : '待补充'}' : ' · 营养待补充'}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.muted,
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
              color: item.kcalKnown ? palette.sub : palette.muted,
              fontFeatures: kTabularFigures,
            ),
          ),
          if (editable)
            IconButton(
              onPressed: onDelete,
              tooltip: '移除',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              padding: EdgeInsets.zero,
              icon: Icon(Icons.close_rounded, size: 17, color: palette.muted),
            )
          else
            IconButton(
              onPressed: onCalibrate,
              tooltip: '存为校准',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              padding: EdgeInsets.zero,
              icon: Icon(
                Icons.bookmark_add_outlined,
                size: 17,
                color: palette.muted,
              ),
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
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }

  Widget _kvStat(DeltaPalette palette, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: palette.muted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: palette.ink,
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
    if (kcalKnown && !RegExp(r'^\d+$').hasMatch(kcalRaw)) {
      showAppToast(context, '热量请输入非负整数，或留空表示待补充', isError: true);
      return;
    }
    final kcal = kcalKnown ? int.tryParse(kcalRaw) : 0;
    if (kcalKnown && (kcal == null || kcal < 0)) {
      showAppToast(context, '热量数值无效', isError: true);
      return;
    }
    final safeKcal = kcalKnown ? kcal! : 0;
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
        kcal: safeKcal.clamp(0, 10000),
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
        borderSide: BorderSide(
          color: palette.ink.withValues(alpha: 0.35),
          width: 1,
        ),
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
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.35,
                            color: palette.ink,
                          ),
                          decoration: _plainFieldDecoration(
                            palette,
                            hintText: '输入即可搜下方参考表，如「鸡胸」「米饭」',
                            suffixIcon: ValueListenableBuilder<TextEditingValue>(
                              valueListenable: _nameCtrl,
                              builder: (_, val, _) => val.text.isEmpty
                                  ? const SizedBox.shrink()
                                  : IconButton(
                                      icon: Icon(
                                        Icons.close_rounded,
                                        size: 17,
                                        color: palette.muted,
                                      ),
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
                                  if (_proteinG != null ||
                                      _carbsG != null ||
                                      _fatG != null) {
                                    setState(_clearMacros);
                                  }
                                },
                                style: TextStyle(
                                  fontSize: 14.5,
                                  color: palette.ink,
                                ),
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
                                  if (_proteinG != null ||
                                      _carbsG != null ||
                                      _fatG != null) {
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
                      if (_proteinG != null ||
                          _carbsG != null ||
                          _fatG != null) ...[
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
                                label: Text(
                                  src,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: _source == src
                                        ? palette.accent
                                        : palette.sub,
                                  ),
                                ),
                                selectedColor: palette.tint,
                                backgroundColor: palette.fill,
                                side: BorderSide(
                                  color: _source == src
                                      ? palette.accent.withValues(alpha: 0.45)
                                      : palette.hairline,
                                ),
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
                      Icon(
                        Icons.menu_book_outlined,
                        size: 15,
                        color: palette.cobaltAccent,
                      ),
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
                child: CircularProgressIndicator(
                  color: palette.ink,
                  strokeWidth: 2,
                ),
              ),
            )
          else if (matches.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 32,
                  ),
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
