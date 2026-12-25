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
import '../widgets/network_consent.dart';
import '../widgets/offline_food_sheet.dart';
import '../widgets/shared_widgets.dart';

/// Both quick-entry surfaces confirm a numeric weight before any write or AI call.
/// The original text remains untouched; only the interpretation changes.
Future<bool> confirmQuickWeight(BuildContext context, Map<String, dynamic> payload) async {
  final jin = payload['jin'] as double;
  final kg = jin / 2;
  String label(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();
  final value = isWeightUnitKg
      ? '${label(kg)} kg（${label(jin)} 斤）'
      : '${label(jin)} 斤（${label(kg)} kg）';
  return await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('确认体重'),
      content: Text('将记录 $value'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认记录')),
      ],
    ),
  ) ?? false;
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
  final _manualTitleCtrl = TextEditingController();
  final _manualNoteCtrl = TextEditingController();

  bool _isAiMode = true;
  bool _detailsExpanded = false;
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
  String? _statusText;
  String? _error;

  @override
  void initState() {
    super.initState();
    _composerDate = widget.initialDate;
    _manualWeightJin = widget.initialWeightJin;
    _manualTitleCtrl.addListener(_updateCatalogSuggestions);
    _loadTemplates();
    _loadSavedMeals();
    _loadFoodCatalog();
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
        _manualTitleCtrl.text.trim() != _catalogPickedTitle) {
      _manualMealItems = const [];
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
    final q = _manualTitleCtrl.text.trim();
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
      _manualTitleCtrl.text = title;
      _manualTitleCtrl.selection = TextSelection.collapsed(
        offset: _manualTitleCtrl.text.length,
      );
      _suppressTitleListener = false;
      _catalogPickedTitle = title;
      _manualMealKcal = totalKcal.round().clamp(1, 9999);
      _manualProteinG = round1(totalP);
      _manualCarbsG = round1(totalC);
      _manualFatG = round1(totalF);
      _manualMealItems = items;
      if (_manualNoteCtrl.text.trim().isEmpty || picks.length > 1) {
        _manualNoteCtrl.text = picks.length == 1
            ? '参考成分表 · 蛋白质 ${round1(totalP)}g / 碳水 ${round1(totalC)}g / 脂肪 ${round1(totalF)}g'
            : picks.map((p) => '${p.item.name} ${p.amountLabel}').join(' · ');
      }
      _catalogSuggestions = const [];
      _error = null;
    });
  }

  Future<void> _openSavedMealsPicker() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final created = await showSavedMealPickerSheet(
      context: context,
      db: widget.db,
      targetDate: _composerDate,
      onRefresh: widget.onRefresh,
    );
    if (!mounted) return;
    if (created != null) {
      Navigator.pop(context);
      widget.onToast('已记入常用餐「${created.summary}」');
    } else {
      await _loadSavedMeals();
    }
  }

  Future<void> _reuseSavedMeal(SavedMeal meal) async {
    if (_busy) return;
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
      Navigator.pop(context);
      widget.onToast('已记入常用餐「${created.summary}」');
    }
  }

  Future<void> _openCatalogPicker() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final picks = await showFoodCatalogMultiPickerPage(
      context,
      confirmLabel: '填入这餐',
    );
    if (picks != null && picks.isNotEmpty && mounted) {
      _applyCatalogPicks(picks);
      if (mounted) {
        setState(() {
          _isAiMode = false;
          _manualKind = EntryKinds.meal;
          _detailsExpanded = true;
        });
      }
    }
  }

  Future<void> _pickSuggestionGrams(FoodCatalogItem item) async {
    if (_busy) return;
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
    _manualTitleCtrl.removeListener(_updateCatalogSuggestions);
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
        if (_manualCarbsG != null && _manualCarbsG! > 0) {
          payload['carbs_g'] = _manualCarbsG;
        }
        if (_manualFatG != null && _manualFatG! > 0) {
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

    final guessed = AiClient.guessSimpleEntry(raw, weightUnit: weightUnitLabel);
    final isWeight = guessed.kind == EntryKinds.weight;
    if (isWeight && !await confirmQuickWeight(context, guessed.payload)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _statusText = isWeight ? '正在保存体重…' : _pickedImages.isNotEmpty ? '正在准备图片并调用 AI…' : '正在调用 AI 拆解…';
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
        await widget.onRefresh();
        if (mounted) Navigator.pop(context);
        widget.onToast('体重已保存');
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
              await widget.onRefresh();
              if (mounted) Navigator.pop(context);
              widget.onToast('已保存为随记，未计入热量');
              return;
            }
            if (decision is OfflineFoodConfirmed) {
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
              await widget.onRefresh();
              if (mounted) Navigator.pop(context);
              widget.onToast('已记入「${decision.summary}」（${decision.candidate.sourceLabel}）');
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
        await widget.onRefresh();
        if (mounted) Navigator.pop(context);
        widget.onToast('已保存为随记，未计入热量');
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
        if (mounted) setState(() => _busy = false);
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
        await widget.onRefresh();
        if (mounted) Navigator.pop(context);
        widget.onToast('AI 暂时没整理出来，已先存好原话');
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
    final isBackfill = _composerDate != localTodayIso();
    final hasSelectedFoods = _manualMealItems.isNotEmpty || _catalogPickedTitle != null;
    return Scaffold(
      backgroundColor: kBackdrop,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: kCanvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leadingWidth: 68,
        leading: TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text('取消', style: TextStyle(fontSize: 15, color: kSub)),
        ),
        title: Text(
          '记一笔',
          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: kInk),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: InkWell(
                onTap: _busy ? null : _openComposerDatePicker,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: isBackfill ? kAmberAccent.withValues(alpha: 0.14) : kSurface,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isBackfill
                            ? '补记 ${_formatComposerDateLabel(_composerDate)}'
                            : _formatComposerDateLabel(_composerDate),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isBackfill ? kAmberAccent : kInk,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 16,
                        color: isBackfill ? kAmberAccent : kMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: kHairline),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              children: [
                // D15-02 Primary 3 entries visible above the fold on small screens
                Row(
                  children: [
                    Expanded(
                      child: _primaryActionTile(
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
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _primaryActionTile(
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
                        key: const ValueKey('composer-entry-saved-meal'),
                        icon: Icons.restaurant_menu_rounded,
                        label: '常用餐',
                        active: false,
                        onTap: _openSavedMealsPicker,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),
                // Active draft text/food area (never clears on mode switch, camera cancel, or expand/collapse)
                Container(
                  decoration: BoxDecoration(
                    color: kCanvas,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: kHairline),
                  ),
                  child: _buildAiModeBody(),
                ),

                if (hasSelectedFoods) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: kHairline),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.check_circle_outline_rounded, size: 15, color: kEmeraldAccent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '已选食物：${_catalogPickedTitle ?? _manualMealItems.map((e) => e.name).join(' + ')}（$_manualMealKcal kcal）',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: kInk),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Compact secondary entries strip (album / food catalog / manual)
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _secondaryChip(
                        icon: Icons.photo_library_outlined,
                        label: '相册',
                        onTap: _busy ? null : () => _pickFrom(camera: false),
                      ),
                      const SizedBox(width: 8),
                      _secondaryChip(
                        icon: Icons.menu_book_outlined,
                        label: '食物库',
                        onTap: _busy ? null : _openCatalogPicker,
                      ),
                      const SizedBox(width: 8),
                      _secondaryChip(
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
                ),

                // Collapsible detailed nutrition/portion/manual form (collapsed by default)
                if (_detailsExpanded) ...[
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: kCanvas,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: kHairline),
                    ),
                    child: _buildManualModeBody(),
                  ),
                ],

                // Quick saved meals & frequent entries row
                if (_savedMeals.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 6),
                    child: Text(
                      '推荐常用餐（离线即用）',
                      style: TextStyle(fontSize: 12, color: kMuted),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final meal in _savedMeals)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              avatar: Icon(Icons.restaurant_menu_rounded, size: 14, color: kAmberAccent),
                              label: Text(
                                '${meal.name}${meal.totalKnownKcal != null ? ' · ${meal.totalKnownKcal}' : ''}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              onPressed: _busy ? null : () => _reuseSavedMeal(meal),
                            ),
                          ),
                      ],
                    ),
                  ),
                ] else if (_templates.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 6),
                    child: Text(
                      '常记一键复记',
                      style: TextStyle(fontSize: 12, color: kMuted),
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
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                decoration: BoxDecoration(
                                  color: kCanvas,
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
                                    const SizedBox(width: 6),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 140),
                                      child: Text(
                                        tpl.sample.summary,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: kInk,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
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
                ],
              ],
            ),
          ),
          _buildBottomActionBar(),
        ],
      ),
    );
  }

  Widget _primaryActionTile({
    Key? key,
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: _busy ? null : onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: active ? kInk : kCanvas,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: active ? kInk : kHairline),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: active ? kOnInk : kInk),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: active ? kOnInk : kInk,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _secondaryChip({
    required IconData icon,
    required String label,
    bool active = false,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active ? kInk.withValues(alpha: 0.08) : kCanvas,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? kInk : kHairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? kInk : kSub),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? kInk : kSub,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomActionBar() {
    return Container(
      decoration: BoxDecoration(
        color: kCanvas,
        border: Border(top: BorderSide(color: kHairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: _buildPhotoButtons(),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: _busy ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: kInk,
                  minimumSize: const Size(112, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: _busy
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: kMuted),
                      )
                    : Text(
                        _isAiMode ? '拆解并记录' : '保存记录',
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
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
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _aiTextCtrl,
            minLines: 2,
            maxLines: 5,
            style: TextStyle(fontSize: 15.5, height: 1.45, color: kInk),
            decoration: InputDecoration(
              hintText: '吃了什么、做了什么，直接写下来…',
              hintStyle: TextStyle(fontSize: 14.5, color: kMuted),
              filled: true,
              fillColor: kSurface,
              contentPadding: const EdgeInsets.all(12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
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
        ],
      ),
    );
  }

  Widget _buildManualModeBody() {
    return Padding(
      padding: const EdgeInsets.all(16),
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
                      onTap: _busy
                          ? null
                          : () {
                              setState(() {
                                if (_manualKind != k.$1 && k.$1 != EntryKinds.meal) {
                                  _manualMealItems = const [];
                                  _manualCarbsG = null;
                                  _manualFatG = null;
                                  _catalogPickedTitle = null;
                                }
                                _manualKind = k.$1;
                              });
                              _updateCatalogSuggestions();
                            },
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
                      if (picked != null && mounted) {
                        setState(() {
                          _manualMealKcal = picked;
                          _manualMealItems = const [];
                          _manualCarbsG = null;
                          _manualFatG = null;
                          _catalogPickedTitle = null;
                        });
                      }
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
          const SizedBox(height: 14),
          if (_manualKind == EntryKinds.meal) ...[
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  GestureDetector(
                    onTap: _busy ? null : _openCatalogPicker,
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: kSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: kHairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.menu_book_outlined, size: 14, color: kCobaltAccent),
                          const SizedBox(width: 5),
                          Text(
                            '查热量表',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: kCobaltAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  for (final item in _catalogSuggestions) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _busy ? null : () => _pickSuggestionGrams(item),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: kCanvas,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: kHairline),
                        ),
                        child: Text(
                          () {
                            final u = FoodCatalog.defaultUnit(item);
                            if (u == null) return '${item.name} · ${item.kcal}/100g';
                            final k = item.scaleToGrams(u.grams).kcal.round();
                            return '${item.name} · $k/${u.label}';
                          }(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: kSub,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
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
                  if (picked != null && mounted) {
                    setState(() {
                      _manualProteinG = picked;
                      _manualMealItems = const [];
                      _catalogPickedTitle = null;
                    });
                  }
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
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(fontSize: 12.5, color: kDanger)),
          ],
        ],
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
