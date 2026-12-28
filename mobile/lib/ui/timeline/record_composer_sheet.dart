import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../data/app_db.dart';
import '../../data/food_catalog.dart';
import '../../data/media_store.dart';
import '../../models/delta_models.dart';
import '../../services/ai_client.dart';
import '../saved_meals_page.dart';
import '../settings/food_catalog_page.dart';
import '../widgets/delta_scene_backdrop.dart';
import '../widgets/network_consent.dart';
import '../widgets/offline_food_sheet.dart';
import '../widgets/shared_widgets.dart';

/// Both quick-entry surfaces confirm a numeric weight before any write or AI call.
/// The original text remains untouched; only the interpretation changes.
Future<bool> confirmQuickWeight(
  BuildContext context,
  Map<String, dynamic> payload,
) async {
  final jin = (payload['jin'] as num).toDouble();
  final kg = jin / 2;
  String label(double v) =>
      v == v.truncateToDouble() ? v.toInt().toString() : v.toString();
  final value = isWeightUnitKg
      ? '${label(kg)} kg（${label(jin)} 斤）'
      : '${label(jin)} 斤（${label(kg)} kg）';
  return await showDialog<bool>(
        context: context,
        builder: (ctx) {
          final palette = DeltaPalette.of(ctx);
          return AlertDialog(
            backgroundColor: palette.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(palette.cardRadius),
            ),
            title: Text(
              '确认体重',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: palette.ink,
              ),
            ),
            content: Text(
              '将记录 $value',
              style: TextStyle(
                fontSize: 15,
                height: 1.45,
                color: palette.sub,
                fontFeatures: kTabularFigures,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                style: TextButton.styleFrom(
                  foregroundColor: palette.sub,
                  minimumSize: const Size(64, 44),
                ),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: FilledButton.styleFrom(
                  backgroundColor: palette.primaryCtaBg,
                  foregroundColor: palette.onMainButton,
                  minimumSize: const Size(88, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: const Text('确认记录'),
              ),
            ],
          );
        },
      ) ??
      false;
}

Future<void> showRecordComposerSheet({
  required BuildContext context,
  required AppDb db,
  required MediaStore media,
  required String initialDate,
  required double initialWeightJin,
  required Future<void> Function() onRefresh,
  required void Function(String message) onToast,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) => _RecordComposerSheet(
        db: db,
        media: media,
        initialDate: initialDate,
        initialWeightJin: initialWeightJin,
        onRefresh: onRefresh,
        onToast: onToast,
      ),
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
  final _aiFocusNode = FocusNode();
  late final Map<String, TextEditingController> _manualTitleCtrls;
  late final Map<String, TextEditingController> _manualNoteCtrls;
  final _manualTitleFocusNode = FocusNode();
  final _manualNoteFocusNode = FocusNode();

  TextEditingController get _manualTitleCtrl => _manualTitleCtrls[_manualKind]!;
  TextEditingController get _manualNoteCtrl => _manualNoteCtrls[_manualKind]!;
  TextEditingController get _mealTitleCtrl => _manualTitleCtrls[EntryKinds.meal]!;
  TextEditingController get _mealNoteCtrl => _manualNoteCtrls[EntryKinds.meal]!;

  bool _isAiMode = true;
  bool _detailsExpanded = false;
  bool _nutritionExpanded = false;
  String _manualKind = EntryKinds.meal;
  late String _composerDate;
  int _manualMealKcal = 500;
  int _manualWorkoutKcal = 300;
  double? _manualProteinG;
  double? _manualCarbsG;
  double? _manualFatG;
  List<MealItem> _manualMealItems = const [];
  String? _catalogPickedTitle;
  bool _suppressTitleListener = false;
  double? _manualDistanceKm;
  late double _manualWeightJin;
  double? _manualSleepHours;
  FoodCatalogData? _foodCatalog;
  List<FoodCatalogItem> _catalogSuggestions = const [];
  List<SavedMeal> _savedMeals = const [];

  final List<File> _pickedImages = [];
  List<FrequentEntryTemplate> _templates = const [];
  bool _busy = false;
  bool _persisted = false;
  String? _statusText;
  String? _error;

  @override
  void initState() {
    super.initState();
    _manualTitleCtrls = {
      for (final kind in EntryKinds.all) kind: TextEditingController(),
    };
    _manualNoteCtrls = {
      for (final kind in EntryKinds.all) kind: TextEditingController(),
    };
    _composerDate = widget.initialDate;
    _manualWeightJin = widget.initialWeightJin;
    _mealTitleCtrl.addListener(_updateCatalogSuggestions);
    _aiFocusNode.addListener(_handleAiFocus);
    _manualTitleFocusNode.addListener(_handleManualFocus);
    _manualNoteFocusNode.addListener(_handleManualFocus);
    _loadTemplates();
    _loadSavedMeals();
    _loadFoodCatalog();
  }

  void _handleAiFocus() {
    if (_aiFocusNode.hasFocus) _activateAiMode();
  }

  void _handleManualFocus() {
    if (_manualTitleFocusNode.hasFocus || _manualNoteFocusNode.hasFocus) {
      _activateManualMode();
    }
  }

  void _activateAiMode() {
    if (!_isAiMode && mounted) {
      setState(() {
        _isAiMode = true;
        _error = null;
      });
    }
  }

  void _activateManualMode() {
    if (_isAiMode && mounted) {
      setState(() {
        _isAiMode = false;
        _error = null;
      });
    }
  }

  Future<void> _openManualPicker<T>({
    required Future<T?> Function() open,
    required void Function(T value) apply,
  }) async {
    if (_busy || _persisted) return;
    // Release focus before pushing the modal picker so closing it never
    // restores stale focus back onto the quick-entry TextField.
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await open();
    if (picked == null || !mounted) return;
    setState(() {
      apply(picked);
      _isAiMode = false;
      _error = null;
    });
    _aiFocusNode.unfocus();
  }

  Future<void> _loadSavedMeals() async {
    final list = await widget.db.getRecommendedSavedMeals(limit: 5);
    if (mounted) {
      setState(() => _savedMeals = list);
    }
  }

  Future<void> _loadFoodCatalog() async {
    try {
      final data = await FoodCatalog.load();
      if (!mounted) return;
      _foodCatalog = data;
      _updateCatalogSuggestions();
    } catch (_) {
      // Ignore asset load failure in bare widget test environments.
    }
  }

  void _updateCatalogSuggestions() {
    if (_suppressTitleListener) return;
    final data = _foodCatalog;
    if (_catalogPickedTitle != null &&
        _mealTitleCtrl.text.trim() != _catalogPickedTitle) {
      _manualMealItems = const [];
      _manualProteinG = null;
      _manualCarbsG = null;
      _manualFatG = null;
      _catalogPickedTitle = null;
    }
    if (data == null || _manualKind != EntryKinds.meal) {
      if (_catalogSuggestions.isNotEmpty) {
        setState(() => _catalogSuggestions = const []);
      }
      return;
    }
    final q = _mealTitleCtrl.text.trim();
    final next = q.isEmpty
        ? const <FoodCatalogItem>[]
        : FoodCatalog.search(data, q, limit: 5, fuzzy: true);
    setState(() => _catalogSuggestions = next);
  }

  void _applyCatalogPicks(List<FoodCatalogPick> picks) {
    if (picks.isEmpty) return;
    var totalKcal = 0.0;
    var totalP = 0.0;
    var totalC = 0.0;
    var totalF = 0.0;
    final items = <MealItem>[];
    for (final p in picks) {
      final scaled = p.item.scaleToGrams(p.grams);
      totalKcal += scaled.kcal;
      totalP += scaled.protein;
      totalC += scaled.carbs;
      totalF += scaled.fat;
      items.add(
        MealItem(
          name: p.item.name,
          quantity: double.parse(p.grams.toStringAsFixed(1)),
          unit: 'g',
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
    double round1(double v) => double.parse(v.toStringAsFixed(1));
    final title = picks.length == 1
        ? '${picks.first.item.name} ${picks.first.amountLabel}'
        : picks.map((p) => p.item.name.split('（').first).take(3).join(' + ') +
            (picks.length > 3 ? ' 等${picks.length}项' : '');
    setState(() {
      _suppressTitleListener = true;
      _mealTitleCtrl.text = title;
      _mealTitleCtrl.selection = TextSelection.collapsed(
        offset: _mealTitleCtrl.text.length,
      );
      _suppressTitleListener = false;
      _catalogPickedTitle = title;
      _manualMealKcal = totalKcal.round().clamp(1, 9999);
      _manualProteinG = round1(totalP);
      _manualCarbsG = round1(totalC);
      _manualFatG = round1(totalF);
      _manualMealItems = items;
      if (_mealNoteCtrl.text.trim().isEmpty || picks.length > 1) {
        _mealNoteCtrl.text = picks.length == 1
            ? '参考成分表 · 蛋白质 ${round1(totalP)}g / 碳水 ${round1(totalC)}g / 脂肪 ${round1(totalF)}g'
            : picks.map((p) => '${p.item.name} ${p.amountLabel}').join(' · ');
      }
      _catalogSuggestions = const [];
      _isAiMode = false;
      _error = null;
    });
  }

  Future<void> _openSavedMealsPicker() async {
    if (_busy || _persisted) return;
    FocusScope.of(context).unfocus();
    final created = await showSavedMealPickerSheet(
      context: context,
      db: widget.db,
      targetDate: _composerDate,
      onRefresh: widget.onRefresh,
    );
    if (!mounted) return;
    if (created != null) {
      _persisted = true;
      Navigator.pop(context);
      widget.onToast('已记入「${created.summary}」');
    } else {
      await _loadSavedMeals();
    }
  }

  Future<void> _createFirstSavedMeal() async {
    if (_busy || _persisted) return;
    FocusScope.of(context).unfocus();
    final saved = await showSavedMealEditorSheet(
      context: context,
      db: widget.db,
    );
    if (!mounted || saved == null) return;
    await _loadSavedMeals();
    widget.onToast('已创建「${saved.name}」');
  }

  Future<void> _reuseSavedMeal(SavedMeal meal) async {
    if (_busy || _persisted) return;
    FocusScope.of(context).unfocus();
    final created = await showSavedMealReuseSheet(
      context: context,
      db: widget.db,
      meal: meal,
      targetDate: _composerDate,
      onRefresh: widget.onRefresh,
    );
    if (!mounted) return;
    if (created != null) {
      _persisted = true;
      Navigator.pop(context);
      widget.onToast('已记入「${created.summary}」');
    }
  }

  Future<void> _openCatalogPicker() async {
    if (_busy || _persisted) return;
    FocusScope.of(context).unfocus();
    final picks = await showFoodCatalogMultiPickerPage(
      context,
      confirmLabel: '填入这餐',
    );
    if (picks != null && picks.isNotEmpty && mounted) {
      _applyCatalogPicks(picks);
      setState(() {
        _isAiMode = false;
        _manualKind = EntryKinds.meal;
        _detailsExpanded = true;
      });
    }
  }

  Future<void> _pickSuggestionGrams(FoodCatalogItem item) async {
    if (_busy || _persisted) return;
    FocusScope.of(context).unfocus();
    final picked = await showFoodCatalogDetailSheet(
      context,
      item,
      confirmLabel: '填入这餐',
    );
    if (picked != null && mounted) {
      _applyCatalogPicks([picked]);
    }
  }

  Future<void> _loadTemplates() async {
    final list = await widget.db.getFrequentEntryTemplates(limit: 5);
    if (mounted) {
      setState(() => _templates = list);
    }
  }

  @override
  void dispose() {
    _mealTitleCtrl.removeListener(_updateCatalogSuggestions);
    _aiFocusNode.removeListener(_handleAiFocus);
    _manualTitleFocusNode.removeListener(_handleManualFocus);
    _manualNoteFocusNode.removeListener(_handleManualFocus);
    _aiTextCtrl.dispose();
    _aiFocusNode.dispose();
    for (final c in _manualTitleCtrls.values) {
      c.dispose();
    }
    for (final c in _manualNoteCtrls.values) {
      c.dispose();
    }
    _manualTitleFocusNode.dispose();
    _manualNoteFocusNode.dispose();
    super.dispose();
  }

  Future<void> _finishAfterPersist(String message) async {
    _persisted = true;
    try {
      await widget.onRefresh();
    } catch (_) {
      // Entry is already committed; never let refresh errors unlock duplicate saves.
      if (mounted) Navigator.pop(context);
      widget.onToast('$message（列表稍后刷新）');
      return;
    }
    if (mounted) Navigator.pop(context);
    widget.onToast(message);
  }

  Future<void> _applyTemplate(FrequentEntryTemplate tpl) async {
    if (_busy || _persisted) return;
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
        await _finishAfterPersist('已一键复记「${created.summary}」');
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
    if (_pickedImages.length >= 9 || _busy || _persisted) return;
    try {
      if (camera) {
        final photo = await _picker.pickImage(
          source: ImageSource.camera,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 80,
        );
        if (photo != null && mounted) {
          setState(() {
            _pickedImages.add(File(photo.path));
            _error = null;
          });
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
            _error = null;
          });
        }
      }
    } catch (e) {
      if (!mounted) return;
      final raw = e.toString().toLowerCase();
      final isPermission = raw.contains('denied') ||
          raw.contains('permission') ||
          raw.contains('access');
      setState(() {
        _error = isPermission
            ? (camera ? '未获相机权限，草稿已保留，可在系统设置中开启' : '未获相册权限，草稿已保留，可在系统设置中开启')
            : '选图失败: $e';
      });
    }
  }

  Future<void> _submit() async {
    if (_busy || _persisted) return;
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
        if (_manualProteinG != null) {
          payload['protein_g'] = _manualProteinG;
        }
        if (_manualCarbsG != null) {
          payload['carbs_g'] = _manualCarbsG;
        }
        if (_manualFatG != null) {
          payload['fat_g'] = _manualFatG;
        }
        if (_manualMealItems.isNotEmpty) {
          payload['items'] = _manualMealItems.map((m) => m.toJson()).toList();
          payload['base_items'] = _manualMealItems.map((m) => m.toJson()).toList();
          payload['source'] = FoodSourceLabels.offlineReference;
        } else {
          payload['source'] = FoodSourceLabels.manual;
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
        await _finishAfterPersist('已记录并更新当日账本');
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

    final guessed = AiClient.guessSimpleEntry(raw, weightUnit: weightUnitLabel);
    final isWeight = guessed.kind == EntryKinds.weight;
    if (isWeight && !await confirmQuickWeight(context, guessed.payload)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _statusText = isWeight
          ? '正在保存体重…'
          : _pickedImages.isNotEmpty
              ? '正在准备图片并调用 AI…'
              : '正在调用 AI 拆解…';
    });

    try {
      final aiConfig = await widget.db.getAiConfig();
      final route = aiConfig.resolveRoute(_pickedImages.isNotEmpty);
      if (isWeight) {
        final mediaUrls = await widget.media.saveImageFiles(_pickedImages);
        await widget.db.insertEntry(
          occurredDate: _composerDate,
          occurredAt: occurredAt,
          kind: guessed.kind,
          rawText: raw,
          mediaUrls: mediaUrls,
          summary: guessed.summary,
          payload: guessed.payload,
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
        await _finishAfterPersist('体重已保存');
        return;
      }

      if (route.apiKey.isEmpty) {
        if (_pickedImages.isEmpty && raw.isNotEmpty) {
          final calibrated = await widget.db.listCalibratedFoods();
          final candidates = FoodCatalog.matchOfflineCandidates(
            rawText: raw,
            calibratedFoods: calibrated,
            catalog: _foodCatalog,
          );
          if (candidates.isNotEmpty) {
            if (mounted) setState(() => _busy = false);
            if (!mounted) return;
            final decision = await showOfflineFoodCandidateSheet(
              context,
              rawText: raw,
              targetDate: _composerDate,
              candidates: candidates,
            );
            if (decision == null || !mounted) return;
            if (decision is OfflineFoodKeepNoteOnly) {
              setState(() => _busy = true);
              await widget.db.insertEntry(
                occurredDate: _composerDate,
                occurredAt: occurredAt,
                kind: EntryKinds.note,
                rawText: raw,
                mediaUrls: const [],
                summary: guessed.summary,
                payload: const {},
                aiComment: '仅存原话，未计入热量。',
                status: EntryStatuses.confirmed,
              );
              await _finishAfterPersist('已保存为随记，未计入热量');
              return;
            }
            if (decision is OfflineFoodConfirmed) {
              setState(() => _busy = true);
              await widget.db.insertEntry(
                occurredDate: _composerDate,
                occurredAt: occurredAt,
                kind: EntryKinds.meal,
                rawText: raw,
                mediaUrls: const [],
                summary: decision.summary,
                payload: decision.payload,
                aiComment: decision.aiComment,
                status: EntryStatuses.confirmed,
              );
              await _finishAfterPersist(
                '已记入「${decision.summary}」（${decision.candidate.sourceLabel}）',
              );
              return;
            }
          }
        }
        final mediaUrls = await widget.media.saveImageFiles(_pickedImages);
        await widget.db.insertEntry(
          occurredDate: _composerDate,
          occurredAt: occurredAt,
          kind: guessed.kind,
          rawText: raw,
          mediaUrls: mediaUrls,
          summary: guessed.summary,
          payload: guessed.payload,
          aiComment: '未配置 AI，已保存为随记，未计入热量。',
          status: EntryStatuses.confirmed,
        );
        await _finishAfterPersist('已保存为随记，未计入热量');
        return;
      }

      if (!mounted) return;
      final consentOk = await ensureAiNetworkConsent(
        context,
        db: widget.db,
        config: aiConfig,
        imageCount: _pickedImages.length,
        textDataCategories: '输入的文字、当前画像与近期记录摘要',
        imageDataCategories: '输入的文字、附加图片与近期记录摘要',
      );
      if (!consentOk) {
        if (mounted) {
          setState(() {
            _busy = false;
            _statusText = null;
          });
        }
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
        await widget.db.insertEntry(
          occurredDate: _composerDate,
          occurredAt: occurredAt,
          kind: guessed.kind,
          rawText: raw,
          mediaUrls: mediaUrls,
          summary: guessed.summary,
          payload: guessed.payload,
          aiComment: 'AI 暂时没整理出来，已先存下原话，稍后可以重新整理。',
          status: EntryStatuses.pendingAi,
        );
        await _finishAfterPersist('AI 暂时没整理出来，已先存好原话');
        return;
      }

      final mediaUrls = await widget.media.saveImageFiles(pickedSnapshot);
      await AiClient.applyParsedEntries(
        db: widget.db,
        items: parsed.entries,
        rawText: raw,
        mediaUrls: mediaUrls,
      );
      await _finishAfterPersist(
        parsed.reply.isNotEmpty ? parsed.reply : '已记下，请核对一下',
      );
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

  String _periodWord() {
    final h = DateTime.now().hour;
    if (h < 6) return '凌晨';
    if (h < 11) return '早晨';
    if (h < 14) return '午间';
    if (h < 18) return '午后';
    if (h < 22) return '傍晚';
    return '夜晚';
  }

  String _manualKindLabel() => switch (_manualKind) {
        EntryKinds.meal => '饮食',
        EntryKinds.workout => '运动',
        EntryKinds.weight => '体重',
        _ => '随记',
      };

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final mq = MediaQuery.of(context);
    final isBackfill = _composerDate != localTodayIso();
    final hasSelectedFoods =
        _manualMealItems.isNotEmpty || _catalogPickedTitle != null;
    final textScale = mq.textScaler.scale(1.0);
    final keyboardOpen = mq.viewInsets.bottom > 0;
    final showBanner = !keyboardOpen &&
        mq.size.height >= 640 &&
        !(textScale > 1.25 && mq.size.height < 720);

    return Scaffold(
      backgroundColor: palette.card,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leadingWidth: 64,
        toolbarHeight: 56,
        leading: Center(
          child: TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            style: TextButton.styleFrom(
              foregroundColor: palette.sub,
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 6),
            ),
            child: const Text(
              '取消',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
            ),
          ),
        ),
        title: Text(
          '记一笔',
          maxLines: 1,
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
            color: palette.ink,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Center(
              child: InkWell(
                key: const ValueKey('composer-date-pill'),
                onTap: _busy ? null : _openComposerDatePicker,
                borderRadius: BorderRadius.circular(999),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isBackfill ? palette.amberSoftBg : palette.fill,
                        borderRadius: BorderRadius.circular(999),
                        border: isBackfill
                            ? Border.all(
                                color: palette.amberAccent.withValues(alpha: 0.45),
                              )
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isBackfill
                                ? '补记 ${_composerDate.length >= 10 ? _composerDate.substring(5) : _composerDate}'
                                : _formatComposerDateLabel(_composerDate),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: isBackfill ? palette.amberAccent : palette.ink,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.arrow_drop_down_rounded,
                            size: 16,
                            color: isBackfill ? palette.amberAccent : palette.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: palette.hairline),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: [
                if (showBanner) ...[
                  _buildScenicBanner(palette),
                  const SizedBox(height: 12),
                ],
                // Direct multi-line draft text card (always visible above the fold)
                _buildAiModeBody(palette),
                const SizedBox(height: 10),
                // Primary 3 entries: 文字输入 / 拍照记录 / 常用餐
                Row(
                  children: [
                    Expanded(
                      child: _primaryActionTile(
                        palette: palette,
                        key: const ValueKey('composer-entry-text'),
                        icon: Icons.edit_note_rounded,
                        label: '文字输入',
                        active: _isAiMode,
                        onTap: () {
                          if (_busy) return;
                          setState(() {
                            _isAiMode = true;
                            _error = null;
                          });
                          _aiFocusNode.requestFocus();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _primaryActionTile(
                        palette: palette,
                        key: const ValueKey('composer-entry-camera'),
                        icon: Icons.photo_camera_outlined,
                        label: '拍照记录',
                        active: false,
                        onTap: () => _pickFrom(camera: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _primaryActionTile(
                        palette: palette,
                        key: const ValueKey('composer-entry-saved-meal'),
                        icon: Icons.restaurant_menu_rounded,
                        label: '常用餐',
                        active: false,
                        onTap: _openSavedMealsPicker,
                      ),
                    ),
                  ],
                ),

                if (hasSelectedFoods) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: palette.fill,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: palette.hairline),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          size: 16,
                          color: palette.positive,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '已选食物：${_catalogPickedTitle ?? _manualMealItems.map((e) => e.name).join(' + ')}（$_manualMealKcal kcal）',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: palette.ink,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Compact secondary entries strip (album / food catalog / manual details)
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _secondaryChip(
                      palette: palette,
                      icon: Icons.photo_library_outlined,
                      label: '相册',
                      onTap: _busy ? null : () => _pickFrom(camera: false),
                    ),
                    _secondaryChip(
                      palette: palette,
                      icon: Icons.menu_book_outlined,
                      label: '食物库',
                      onTap: _busy ? null : _openCatalogPicker,
                    ),
                    _secondaryChip(
                      palette: palette,
                      icon: Icons.tune_rounded,
                      label: _detailsExpanded ? '收起详细字段' : '手动填写 / 详细',
                      active: !_isAiMode || _detailsExpanded,
                      onTap: _busy
                          ? null
                          : () {
                              setState(() {
                                _detailsExpanded = !_detailsExpanded;
                                if (_detailsExpanded) {
                                  _isAiMode = false;
                                } else if (!hasSelectedFoods &&
                                    _manualTitleCtrl.text.trim().isEmpty) {
                                  _isAiMode = true;
                                }
                                _error = null;
                              });
                            },
                    ),
                  ],
                ),

                // Collapsible detailed nutrition/portion/manual form (collapsed by default)
                if (_detailsExpanded) ...[
                  const SizedBox(height: 10),
                  _buildManualModeBody(palette),
                ],

                // Recommended saved meals / empty create prompt / frequent duplicate templates
                if (_savedMeals.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 6),
                    child: Text(
                      '推荐常用餐（离线即用）',
                      style: TextStyle(fontSize: 12, color: palette.muted),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final meal in _savedMeals)
                        ActionChip(
                          backgroundColor: palette.tint,
                          side: BorderSide.none,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 8,
                          ),
                          avatar: Icon(
                            Icons.restaurant_menu_rounded,
                            size: 15,
                            color: palette.accent,
                          ),
                          label: Text(
                            '${meal.name}${meal.totalKnownKcal != null ? ' · ${meal.totalKnownKcal}' : ''}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: palette.accent,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          onPressed:
                              _busy ? null : () => _reuseSavedMeal(meal),
                        ),
                    ],
                  ),
                ] else if (_templates.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 6),
                    child: Row(
                      children: [
                        Text(
                          '常记一键复记',
                          style: TextStyle(fontSize: 12, color: palette.muted),
                        ),
                        const Spacer(),
                        InkWell(
                          onTap: _busy ? null : _createFirstSavedMeal,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Text(
                              '创建第一份常用餐',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: palette.accent,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final tpl in _templates)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: InkWell(
                              onTap: _busy ? null : () => _applyTemplate(tpl),
                              borderRadius: BorderRadius.circular(999),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 44),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.fill,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: palette.hairline),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: tpl.sample.kind ==
                                                  EntryKinds.workout
                                              ? palette.cobaltAccent
                                              : palette.amberAccent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 140,
                                        ),
                                        child: Text(
                                          tpl.sample.summary,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                            color: palette.ink,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        '${tpl.sample.kind == EntryKinds.workout ? tpl.sample.activeKcal : tpl.sample.kcal}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: palette.muted,
                                          fontFeatures: kTabularFigures,
                                        ),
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
                ] else ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      onTap: _busy ? null : _createFirstSavedMeal,
                      borderRadius: BorderRadius.circular(999),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: palette.tint,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.add_rounded,
                                size: 16,
                                color: palette.accent,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '创建第一份常用餐',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: palette.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _buildBottomActionBar(palette),
        ],
      ),
    );
  }

  Widget _buildScenicBanner(DeltaPalette palette) {
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final dateShort =
        _composerDate.length >= 10 ? _composerDate.substring(5) : _composerDate;
    final titleColor = palette.isDark ? palette.ink : (isChestnut ? const Color(0xFF472F23) : const Color(0xFF172943));
    final subColor = palette.isDark ? palette.sub : (isChestnut ? const Color(0xFF7B5A44) : const Color(0xFF4A5D73));

    return ClipRRect(
      key: const ValueKey('composer-scene-banner'),
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: 92,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DeltaSceneBackdrop(
              style: palette.style,
              isDark: palette.isDark,
              banner: true,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    palette.card.withValues(alpha: palette.isDark ? 0.62 : 0.86),
                    palette.card.withValues(alpha: palette.isDark ? 0.24 : 0.42),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 0.58, 1.0],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '随手记下这一刻',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$dateShort · ${_periodWord()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: subColor,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _primaryActionTile({
    required DeltaPalette palette,
    Key? key,
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    final bg = active ? palette.tint : palette.fill;
    final fg = active ? palette.accent : palette.ink;
    final border = active
        ? palette.accent.withValues(alpha: 0.45)
        : palette.hairline;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: key,
        onTap: _busy ? null : onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: fg),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _secondaryChip({
    required DeltaPalette palette,
    required IconData icon,
    required String label,
    bool active = false,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: active ? palette.tint : palette.card,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active
                  ? palette.accent.withValues(alpha: 0.45)
                  : palette.hairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: active ? palette.accent : palette.sub,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? palette.accent : palette.sub,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomActionBar(DeltaPalette palette) {
    final modeHint = _isAiMode
        ? (_pickedImages.isNotEmpty
            ? '提交文字与 ${_pickedImages.length} 张图'
            : '提交文字 · 无 AI 可选离线/随记')
        : '提交手填 · ${_manualKindLabel()}';

    return Container(
      decoration: BoxDecoration(
        color: palette.card,
        border: Border(top: BorderSide(color: palette.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  modeHint,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: palette.sub,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                key: const ValueKey('composer-submit-btn'),
                onPressed: (_busy || _persisted) ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.primaryCtaBg,
                  foregroundColor: palette.onMainButton,
                  disabledBackgroundColor: palette.fill,
                  disabledForegroundColor: palette.muted,
                  minimumSize: const Size(124, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: _busy
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: palette.muted,
                        ),
                      )
                    : Text(
                        _isAiMode ? '拆解并记录' : '保存记录',
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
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
      backgroundColor: DeltaPalette.of(context).card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(DeltaPalette.of(context).cardRadius),
        ),
      ),
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        return SafeArea(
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
                      color: palette.hairline,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '记录日期',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 8),
                for (final opt in [
                  (today, '今天（${today.substring(5)}）'),
                  (yesterday, '昨天（${yesterday.substring(5)}）'),
                  ('__custom__', '选择更早日期…'),
                ])
                  InkWell(
                    onTap: () => Navigator.pop(ctx, opt.$1),
                    borderRadius: BorderRadius.circular(12),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 46),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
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
                                  color: palette.ink,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ),
                            if (_composerDate == opt.$1)
                              Icon(
                                Icons.check_rounded,
                                size: 19,
                                color: palette.accent,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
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

  Widget _buildImageStrip(
    DeltaPalette palette, {
    required bool showIndexBadge,
  }) {
    if (_pickedImages.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        SizedBox(
          height: 70,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _pickedImages.length < 9
                ? _pickedImages.length + 1
                : _pickedImages.length,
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
                      color: palette.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: palette.hairline),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.add_rounded,
                      size: 22,
                      color: palette.muted,
                    ),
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
                          border: Border.all(color: palette.hairline),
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
                            color: palette.ink,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${idx + 1}',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: palette.onInk,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: InkWell(
                        onTap: _busy
                            ? null
                            : () => setState(() => _pickedImages.removeAt(idx)),
                        child: Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: palette.card,
                            shape: BoxShape.circle,
                            border: Border.all(color: palette.hairline),
                          ),
                          child: Icon(
                            Icons.close_rounded,
                            size: 13,
                            color: palette.sub,
                          ),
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
            '已选 ${_pickedImages.length} 张 · 仅作草稿预览，提交时才会处理',
            style: TextStyle(
              fontSize: 11.5,
              color: palette.muted,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAiModeBody(DeltaPalette palette) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.fill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _isAiMode
              ? palette.accent.withValues(alpha: 0.55)
              : palette.hairline.withValues(alpha: 0.7),
          width: _isAiMode ? 1.2 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _aiTextCtrl,
            focusNode: _aiFocusNode,
            minLines: 2,
            maxLines: 5,
            scrollPadding: const EdgeInsets.only(bottom: 100),
            onTap: _activateAiMode,
            onChanged: (_) => _activateAiMode(),
            style: TextStyle(
              fontSize: 15,
              height: 1.45,
              color: palette.ink,
            ),
            decoration: InputDecoration(
              hintText: '吃了什么、做了什么，直接写下来…',
              hintStyle: TextStyle(fontSize: 14.5, color: palette.muted),
              filled: false,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 4,
              ),
              border: InputBorder.none,
            ),
          ),
          _buildImageStrip(palette, showIndexBadge: true),
          if (_statusText != null && _busy) ...[
            const SizedBox(height: 8),
            Text(
              _statusText!,
              style: TextStyle(fontSize: 12, color: palette.sub),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(fontSize: 12.5, color: palette.danger),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildManualModeBody(DeltaPalette palette) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.fill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: !_isAiMode
              ? palette.accent.withValues(alpha: 0.55)
              : palette.hairline,
          width: !_isAiMode ? 1.2 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Segmented control styled after compose.png
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: palette.backdrop,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                for (final k in const [
                  (EntryKinds.meal, '饮食'),
                  (EntryKinds.workout, '运动'),
                  (EntryKinds.weight, '体重'),
                  (EntryKinds.note, '随记'),
                ])
                  Expanded(
                    child: InkWell(
                      onTap: _busy
                          ? null
                          : () {
                              _aiFocusNode.unfocus();
                              setState(() {
                                _manualKind = k.$1;
                                _isAiMode = false;
                                _error = null;
                              });
                              _updateCatalogSuggestions();
                            },
                      borderRadius: BorderRadius.circular(11),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _manualKind == k.$1
                              ? palette.card
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(11),
                          boxShadow: _manualKind == k.$1
                              ? palette.cardShadow
                              : null,
                        ),
                        child: Text(
                          k.$2,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _manualKind == k.$1
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _manualKind == k.$1
                                ? palette.ink
                                : palette.sub,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _sheetField(
                  palette: palette,
                  label: '标题',
                  ctrl: _manualTitleCtrl,
                  focusNode: _manualTitleFocusNode,
                  onTap: _activateManualMode,
                  onChanged: (_) => _activateManualMode(),
                  hint: _manualKind == EntryKinds.meal
                      ? '如：午餐 · 简餐'
                      : _manualKind == EntryKinds.workout
                          ? '如：晚间骑行'
                          : _manualKind == EntryKinds.weight
                              ? '空腹晨重'
                              : '今日随记',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _wheelFormField(
                  palette: palette,
                  label: switch (_manualKind) {
                    EntryKinds.meal => '热量 (kcal)',
                    EntryKinds.workout => '消耗 (kcal)',
                    EntryKinds.weight => '体重 ($weightUnitLabel)',
                    _ => '睡眠 (可选)',
                  },
                  valueText: switch (_manualKind) {
                    EntryKinds.meal => '$_manualMealKcal kcal',
                    EntryKinds.workout => '$_manualWorkoutKcal kcal',
                    EntryKinds.weight => formatWeight(_manualWeightJin),
                    _ => _manualSleepHours != null
                        ? '${_manualSleepHours!.toStringAsFixed(1)} h'
                        : '选择时长',
                  },
                  isPlaceholder: _manualKind == EntryKinds.note &&
                      _manualSleepHours == null,
                  onTap: () async {
                    if (_manualKind == EntryKinds.meal) {
                      await _openManualPicker<int>(
                        open: () => showIosIntWheelPicker(
                          context,
                          title: '输入饮食热量',
                          initialValue: _manualMealKcal,
                          min: 10,
                          max: 4000,
                          step: 10,
                          unit: 'kcal',
                          initialKeyboardMode: true,
                        ),
                        apply: (picked) {
                          final wasCatalog = _catalogPickedTitle != null ||
                              _manualMealItems.isNotEmpty;
                          _manualMealKcal = picked;
                          _manualMealItems = const [];
                          if (wasCatalog) {
                            _manualProteinG = null;
                            _manualCarbsG = null;
                            _manualFatG = null;
                          }
                          _catalogPickedTitle = null;
                        },
                      );
                    } else if (_manualKind == EntryKinds.workout) {
                      await _openManualPicker<int>(
                        open: () => showIosIntWheelPicker(
                          context,
                          title: '输入运动消耗',
                          initialValue: _manualWorkoutKcal,
                          min: 10,
                          max: 4000,
                          step: 10,
                          unit: 'kcal',
                          initialKeyboardMode: true,
                        ),
                        apply: (picked) => _manualWorkoutKcal = picked,
                      );
                    } else if (_manualKind == EntryKinds.weight) {
                      await _openManualPicker<double>(
                        open: () => showIosDecimalWheelPicker(
                          context,
                          title: '选择体重',
                          initialValue: jinToDisplayWeight(_manualWeightJin),
                          minWhole: isWeightUnitKg ? 30 : 60,
                          maxWhole: isWeightUnitKg ? 150 : 300,
                          unit: weightUnitLabel,
                        ),
                        apply: (picked) =>
                            _manualWeightJin = displayWeightToJin(picked),
                      );
                    } else {
                      await _openManualPicker<double>(
                        open: () => showIosDecimalWheelPicker(
                          context,
                          title: '选择睡眠时长',
                          initialValue: _manualSleepHours ?? 7.5,
                          minWhole: 1,
                          maxWhole: 16,
                          unit: 'h',
                          decimals: const [0, 5],
                        ),
                        apply: (picked) => _manualSleepHours = picked,
                      );
                    }
                  },
                ),
              ),
            ],
          ),
          if (_manualKind == EntryKinds.meal) ...[
            if (_catalogSuggestions.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _catalogSuggestions.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final item = _catalogSuggestions[idx];
                    final u = FoodCatalog.defaultUnit(item);
                    final label = u == null
                        ? '${item.name} · ${item.kcal}/100g'
                        : '${item.name} · ${item.scaleToGrams(u.grams).kcal.round()}/${u.label}';
                    return InkWell(
                      onTap: _busy ? null : () => _pickSuggestionGrams(item),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: palette.card,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: palette.hairline),
                        ),
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.sub,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 10),
            InkWell(
              key: const ValueKey('composer-toggle-nutrition'),
              onTap: () => setState(() {
                _nutritionExpanded = !_nutritionExpanded;
                _isAiMode = false;
              }),
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _nutritionExpanded
                          ? Icons.arrow_drop_down_rounded
                          : Icons.arrow_right_rounded,
                      size: 20,
                      color: palette.accent,
                    ),
                    Text(
                      '营养明细（选填）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: palette.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_nutritionExpanded) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _macroPickerTile(
                      palette: palette,
                      label: '蛋白 g',
                      value: _manualProteinG,
                      onTap: () => _pickMacro(
                        title: '输入蛋白质',
                        current: _manualProteinG,
                        onPicked: (v) => _manualProteinG = v,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _macroPickerTile(
                      palette: palette,
                      label: '碳水 g',
                      value: _manualCarbsG,
                      onTap: () => _pickMacro(
                        title: '输入碳水',
                        current: _manualCarbsG,
                        onPicked: (v) => _manualCarbsG = v,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _macroPickerTile(
                      palette: palette,
                      label: '脂肪 g',
                      value: _manualFatG,
                      onTap: () => _pickMacro(
                        title: '输入脂肪',
                        current: _manualFatG,
                        onPicked: (v) => _manualFatG = v,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ] else if (_manualKind == EntryKinds.workout) ...[
            const SizedBox(height: 10),
            _wheelFormField(
              palette: palette,
              label: '距离 km（可选）',
              valueText: _manualDistanceKm != null
                  ? '${_manualDistanceKm!.toStringAsFixed(1)} km'
                  : '选择运动距离',
              isPlaceholder: _manualDistanceKm == null,
              onTap: () => _openManualPicker<double>(
                open: () => showIosDecimalWheelPicker(
                  context,
                  title: '输入运动距离',
                  initialValue: _manualDistanceKm ?? 5.0,
                  minWhole: 0,
                  maxWhole: 150,
                  unit: 'km',
                  initialKeyboardMode: true,
                ),
                apply: (picked) => _manualDistanceKm = picked,
              ),
            ),
          ],
          const SizedBox(height: 10),
          _sheetField(
            palette: palette,
            label: '简短备注（可选）',
            ctrl: _manualNoteCtrl,
            focusNode: _manualNoteFocusNode,
            onTap: _activateManualMode,
            onChanged: (_) => _activateManualMode(),
            hint: '补充份量或感受',
          ),
          _buildImageStrip(palette, showIndexBadge: false),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: TextStyle(fontSize: 12.5, color: palette.danger),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _pickMacro({
    required String title,
    required double? current,
    required void Function(double) onPicked,
  }) async {
    await _openManualPicker<double>(
      open: () => showIosDecimalWheelPicker(
        context,
        title: title,
        initialValue: current ?? 0.0,
        minWhole: 0,
        maxWhole: 300,
        unit: 'g',
        initialKeyboardMode: true,
      ),
      apply: (picked) {
        final wasCatalog = _catalogPickedTitle != null ||
            _manualMealItems.isNotEmpty;
        if (wasCatalog) {
          _manualProteinG = null;
          _manualCarbsG = null;
          _manualFatG = null;
        }
        onPicked(picked);
        _manualMealItems = const [];
        _catalogPickedTitle = null;
      },
    );
  }

  Widget _macroPickerTile({
    required DeltaPalette palette,
    required String label,
    required double? value,
    required VoidCallback onTap,
  }) {
    return _wheelFormField(
      palette: palette,
      label: label,
      valueText: value == null ? '待补充' : '${value.toStringAsFixed(1)} g',
      isPlaceholder: value == null,
      onTap: onTap,
    );
  }

  Widget _wheelFormField({
    required DeltaPalette palette,
    required String label,
    required String valueText,
    required VoidCallback onTap,
    bool isPlaceholder = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: palette.sub)),
        const SizedBox(height: 5),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: palette.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.hairline),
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
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: isPlaceholder ? palette.muted : palette.ink,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                Icon(Icons.unfold_more_rounded, size: 15, color: palette.muted),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _sheetField({
    required DeltaPalette palette,
    required String label,
    required TextEditingController ctrl,
    FocusNode? focusNode,
    VoidCallback? onTap,
    ValueChanged<String>? onChanged,
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: palette.sub)),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          focusNode: focusNode,
          onTap: onTap,
          onChanged: onChanged,
          scrollPadding: const EdgeInsets.only(bottom: 100),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w400,
            color: palette.ink,
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: TextStyle(fontSize: 14, color: palette.muted),
            filled: true,
            fillColor: palette.card,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: palette.hairline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: palette.hairline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: palette.accent.withValues(alpha: 0.65),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
