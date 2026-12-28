import 'package:flutter/material.dart';
import '../data/app_db.dart';
import '../models/delta_models.dart';
import 'settings/food_catalog_page.dart';
import 'settings/settings_shared.dart';
import 'widgets/shared_widgets.dart';

/// Opens a sheet to save a confirmed meal [entry] as an independent [SavedMeal] template.
Future<SavedMeal?> showSaveAsSavedMealSheet({
  required BuildContext context,
  required AppDb db,
  required EntryItem entry,
}) {
  final defaultSlot = MealSlots.inferFromOccurredAt(entry.occurredAt);
  final suggested = SavedMeal.fromEntry(
    entry,
    id: '',
    name: entry.summary.trim().isNotEmpty ? entry.summary.trim() : '常用餐',
    mealSlot: defaultSlot,
  );
  return showSavedMealEditorSheet(
    context: context,
    db: db,
    initialMeal: suggested,
    isCreateFromEntry: true,
  );
}

/// Opens a bottom sheet to create or edit a [SavedMeal] template.
/// Modifying a template never changes historical diary entries.
Future<SavedMeal?> showSavedMealEditorSheet({
  required BuildContext context,
  required AppDb db,
  SavedMeal? initialMeal,
  bool isCreateFromEntry = false,
}) {
  final palette = DeltaPalette.of(context);
  return showModalBottomSheet<SavedMeal>(
    context: context,
    isScrollControlled: true,
    backgroundColor: palette.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(palette.cardRadius + 4),
      ),
    ),
    builder: (_) => _SavedMealEditorSheet(
      db: db,
      initialMeal: initialMeal,
      isCreateFromEntry: isCreateFromEntry,
    ),
  );
}

/// Opens the reusable saved-meal reuse sheet.
/// Users can select 0.5× / 1× / 1.5× (always computed from immutable base items),
/// replace/edit/add/remove items temporarily for THIS meal only, and save once.
Future<EntryItem?> showSavedMealReuseSheet({
  required BuildContext context,
  required AppDb db,
  required SavedMeal meal,
  required String targetDate,
  Future<void> Function()? onRefresh,
}) {
  final palette = DeltaPalette.of(context);
  return showModalBottomSheet<EntryItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: palette.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(palette.cardRadius + 4),
      ),
    ),
    builder: (_) => _SavedMealReuseSheet(
      db: db,
      meal: meal,
      targetDate: targetDate,
      onRefresh: onRefresh,
    ),
  );
}

/// Opens a quick picker listing recommended saved meals for [targetDate] and opens
/// the reuse sheet upon selection.
Future<EntryItem?> showSavedMealPickerSheet({
  required BuildContext context,
  required AppDb db,
  required String targetDate,
  Future<void> Function()? onRefresh,
}) {
  final palette = DeltaPalette.of(context);
  return showModalBottomSheet<EntryItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: palette.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(palette.cardRadius + 4),
      ),
    ),
    builder: (_) => _SavedMealPickerSheet(
      db: db,
      targetDate: targetDate,
      onRefresh: onRefresh,
    ),
  );
}

/// Opens a single-item editor for saved-meal templates or temporary reuse copies.
/// Supports picking from personal calibrations / offline catalog or manual entry,
/// preserving unknown macros as `null` rather than coercing to `0`.
Future<MealItem?> showMealItemDraftEditorSheet({
  required BuildContext context,
  required AppDb db,
  MealItem? existing,
  String title = '编辑食物单品',
}) {
  final palette = DeltaPalette.of(context);
  return showModalBottomSheet<MealItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: palette.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(palette.cardRadius + 4),
      ),
    ),
    builder: (_) => _MealItemDraftEditorSheet(
      db: db,
      existing: existing,
      title: title,
    ),
  );
}

String _formatMacroOrPending(double? v, {required bool hasUnknown}) {
  if (v == null) return '待补充';
  final numText = formatQtyNumber(v);
  return hasUnknown ? '${numText}g(部分待补充)' : '${numText}g';
}

String _formatMealKcalSummary(SavedMeal meal) {
  final total = meal.totalKnownKcal;
  if (total != null) return '$total kcal';
  if (meal.knownKcalSubtotal > 0) return '${meal.knownKcalSubtotal} kcal+（部分待补充）';
  return '热量待补充';
}

Widget _sourceBadge(DeltaPalette palette, String rawSource) {
  final label = FoodSourceLabels.normalize(rawSource);
  final isCal = label == FoodSourceLabels.personalCalibration;
  final isPack = label == FoodSourceLabels.packaging;
  final fg = isCal
      ? palette.amberAccent
      : isPack
          ? palette.positive
          : palette.sub;
  final bg = isCal
      ? palette.amberSoftBg
      : isPack
          ? palette.positive.withValues(alpha: 0.12)
          : palette.card;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(
        color: isCal
            ? palette.amberAccent.withValues(alpha: 0.35)
            : isPack
                ? palette.positive.withValues(alpha: 0.35)
                : palette.hairline,
      ),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg),
    ),
  );
}

Widget _sheetHandle(DeltaPalette palette) {
  return Center(
    child: Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(
        color: palette.hairline,
        borderRadius: BorderRadius.circular(999),
      ),
    ),
  );
}

InputDecoration _sheetInputDecoration(
  DeltaPalette palette, {
  String? labelText,
  String? hintText,
}) {
  return InputDecoration(
    isDense: true,
    labelText: labelText,
    labelStyle: TextStyle(fontSize: 13, color: palette.sub),
    hintText: hintText,
    hintStyle: TextStyle(fontSize: 13.5, color: palette.muted),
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

/// Management page under "我的 / 设置" for creating, renaming, editing, deleting,
/// filtering by meal slot, and reusing offline saved meals.
class SavedMealsManagePage extends StatefulWidget {
  final AppDb db;
  final VoidCallback onChanged;
  final String? defaultTargetDate;

  const SavedMealsManagePage({
    super.key,
    required this.db,
    required this.onChanged,
    this.defaultTargetDate,
  });

  @override
  State<SavedMealsManagePage> createState() => _SavedMealsManagePageState();
}

class _SavedMealsManagePageState extends State<SavedMealsManagePage> {
  List<SavedMeal> _meals = const [];
  String _slotFilter = 'all';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await widget.db.listSavedMeals(sortByRecent: true);
    if (!mounted) return;
    setState(() {
      _meals = list;
      _loading = false;
    });
  }

  Future<void> _createOrEdit([SavedMeal? existing]) async {
    final saved = await showSavedMealEditorSheet(
      context: context,
      db: widget.db,
      initialMeal: existing,
    );
    if (saved == null || !mounted) return;
    await _load();
    widget.onChanged();
    if (mounted) {
      showAppToast(
        context,
        existing == null ? '已保存常用餐「${saved.name}」' : '已更新常用餐「${saved.name}」',
      );
    }
  }

  Future<void> _rename(SavedMeal meal) async {
    final ctrl = TextEditingController(text: meal.name);
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        return AlertDialog(
          backgroundColor: palette.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(palette.cardRadius),
          ),
          title: Text(
            '重命名常用餐',
            style: TextStyle(color: palette.ink, fontWeight: FontWeight.w700),
          ),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            style: TextStyle(color: palette.ink),
            decoration: _sheetInputDecoration(palette, hintText: '输入新名称'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              style: TextButton.styleFrom(
                foregroundColor: palette.sub,
                minimumSize: const Size(64, 44),
              ),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              style: FilledButton.styleFrom(
                backgroundColor: palette.primaryCtaBg,
                foregroundColor: palette.onMainButton,
                minimumSize: const Size(76, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    ctrl.dispose();
    if (nextName == null || nextName.isEmpty || nextName == meal.name) return;
    await widget.db.renameSavedMeal(meal.id, nextName);
    await _load();
    widget.onChanged();
    if (mounted) showAppToast(context, '已重命名为「$nextName」');
  }

  Future<void> _deleteWithUndo(SavedMeal meal) async {
    await widget.db.deleteSavedMeal(meal.id);
    await _load();
    widget.onChanged();
    if (!mounted) return;
    final palette = DeltaPalette.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: palette.ink,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          content: Text(
            '已删除常用餐「${meal.name}」（历史记录不受影响）',
            style: TextStyle(color: palette.onInk),
          ),
          action: SnackBarAction(
            label: '撤销',
            textColor: palette.selectedSubAccent,
            onPressed: () async {
              await widget.db.upsertSavedMeal(meal);
              await _load();
              widget.onChanged();
            },
          ),
        ),
      );
  }

  Future<void> _reuse(SavedMeal meal) async {
    final targetDate = widget.defaultTargetDate ?? localTodayIso();
    final created = await showSavedMealReuseSheet(
      context: context,
      db: widget.db,
      meal: meal,
      targetDate: targetDate,
    );
    if (created == null || !mounted) return;
    await _load();
    widget.onChanged();
    if (mounted) showAppToast(context, '已记入「${created.summary}」');
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final filtered = _slotFilter == 'all'
        ? _meals
        : _meals.where((m) => m.mealSlot == _slotFilter).toList(growable: false);

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: settingsSubPageAppBar(
        context,
        title: '常用餐',
        actions: [
          IconButton(
            onPressed: () => _createOrEdit(),
            tooltip: '新建常用餐',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: Icon(Icons.add_rounded, size: 22, color: palette.ink),
          ),
        ],
      ),
      body: _loading
          ? Center(
              child: CircularProgressIndicator(
                color: palette.accent,
                strokeWidth: 2,
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final opt in const [
                        ('all', '全部'),
                        (MealSlots.breakfast, '早餐'),
                        (MealSlots.lunch, '午餐'),
                        (MealSlots.dinner, '晚餐'),
                        (MealSlots.snack, '加餐'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(opt.$2),
                            selected: _slotFilter == opt.$1,
                            selectedColor: palette.tint,
                            backgroundColor: palette.card,
                            side: BorderSide(
                              color: _slotFilter == opt.$1
                                  ? palette.accent.withValues(alpha: 0.45)
                                  : palette.hairline,
                            ),
                            labelStyle: TextStyle(
                              fontSize: 13,
                              fontWeight: _slotFilter == opt.$1
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: _slotFilter == opt.$1
                                  ? palette.accent
                                  : palette.sub,
                            ),
                            onSelected: (_) =>
                                setState(() => _slotFilter = opt.$1),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 56, 20, 0),
                    child: Column(
                      children: [
                        Icon(
                          Icons.restaurant_menu_rounded,
                          size: 36,
                          color: palette.muted,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _meals.isEmpty ? '还没有常用餐' : '该时段暂无常用餐',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: palette.sub,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '点右上角 + 新建组合，或在饮食详情页点击「存为常用餐」。修改或删除模板不会影响历史记录。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.5,
                            color: palette.muted,
                          ),
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: () => _createOrEdit(),
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.primaryCtaBg,
                            foregroundColor: palette.onMainButton,
                            minimumSize: const Size(150, 46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('新建常用餐'),
                        ),
                      ],
                    ),
                  )
                else
                  for (final meal in filtered) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(15),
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
                                child: Text(
                                  meal.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: palette.ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.fill,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  MealSlots.labelOf(meal.mealSlot),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: palette.sub,
                                  ),
                                ),
                              ),
                              PopupMenuButton<String>(
                                icon: Icon(
                                  Icons.more_horiz_rounded,
                                  size: 20,
                                  color: palette.muted,
                                ),
                                color: palette.card,
                                constraints: const BoxConstraints(
                                  minWidth: 44,
                                  minHeight: 44,
                                ),
                                onSelected: (action) {
                                  if (action == 'rename') _rename(meal);
                                  if (action == 'edit') _createOrEdit(meal);
                                  if (action == 'delete') _deleteWithUndo(meal);
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'rename',
                                    child: Text(
                                      '重命名',
                                      style: TextStyle(color: palette.ink),
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text(
                                      '编辑内容',
                                      style: TextStyle(color: palette.ink),
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text(
                                      '删除模板',
                                      style: TextStyle(color: palette.danger),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            meal.items.isEmpty
                                ? '单餐模板'
                                : meal.items
                                    .map(
                                      (e) => e.displayAmount != null
                                          ? '${e.name} ${e.displayAmount}'
                                          : e.name,
                                    )
                                    .join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: palette.sub,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 2,
                                children: [
                                  Text(
                                    _formatMealKcalSummary(meal),
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: palette.amberAccent,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                  if (meal.useCount > 0)
                                    Text(
                                      '已复用 ${meal.useCount} 次',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: palette.muted,
                                      ),
                                    ),
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton(
                                    onPressed: () => _createOrEdit(meal),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: palette.ink,
                                      side: BorderSide(color: palette.hairline),
                                      minimumSize: const Size(64, 44),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                    ),
                                    child: const Text(
                                      '编辑',
                                      style: TextStyle(fontSize: 13),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton(
                                    onPressed: () => _reuse(meal),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: palette.primaryCtaBg,
                                      foregroundColor: palette.onMainButton,
                                      minimumSize: const Size(84, 44),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                    ),
                                    child: const Text(
                                      '记这一餐',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
              ],
            ),
    );
  }
}

class _SavedMealPickerSheet extends StatefulWidget {
  final AppDb db;
  final String targetDate;
  final Future<void> Function()? onRefresh;

  const _SavedMealPickerSheet({
    required this.db,
    required this.targetDate,
    this.onRefresh,
  });

  @override
  State<_SavedMealPickerSheet> createState() => _SavedMealPickerSheetState();
}

class _SavedMealPickerSheetState extends State<_SavedMealPickerSheet> {
  List<SavedMeal> _meals = const [];
  String _slotFilter = 'recommended';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await widget.db.getRecommendedSavedMeals(limit: 50);
    if (!mounted) return;
    setState(() {
      _meals = list;
      _loading = false;
    });
  }

  Future<void> _pickAndReuse(SavedMeal meal) async {
    final created = await showSavedMealReuseSheet(
      context: context,
      db: widget.db,
      meal: meal,
      targetDate: widget.targetDate,
      onRefresh: widget.onRefresh,
    );
    if (created != null && mounted) {
      Navigator.pop(context, created);
    }
  }

  Future<void> _createNew() async {
    final saved = await showSavedMealEditorSheet(context: context, db: widget.db);
    if (saved == null || !mounted) return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final filtered = _slotFilter == 'recommended'
        ? _meals
        : _meals.where((m) => m.mealSlot == _slotFilter).toList(growable: false);
    final isBackfill = widget.targetDate != localTodayIso();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.84,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sheetHandle(palette),
              const SizedBox(height: 12),
              Row(
                children: [
                  Flexible(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          '常用餐',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: isBackfill
                                ? palette.amberSoftBg
                                : palette.fill,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            isBackfill
                                ? '补记 ${widget.targetDate}'
                                : '记入 ${widget.targetDate}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isBackfill
                                  ? palette.amberAccent
                                  : palette.sub,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _createNew,
                    style: TextButton.styleFrom(
                      foregroundColor: palette.accent,
                      minimumSize: const Size(64, 44),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('新建', style: TextStyle(fontSize: 13.5)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '选择一份模板进入份量与明细预览，确认后才写入记录',
                style: TextStyle(fontSize: 12, color: palette.muted),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final opt in const [
                      ('recommended', '推荐'),
                      (MealSlots.breakfast, '早餐'),
                      (MealSlots.lunch, '午餐'),
                      (MealSlots.dinner, '晚餐'),
                      (MealSlots.snack, '加餐'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(
                            opt.$2,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: _slotFilter == opt.$1
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: _slotFilter == opt.$1
                                  ? palette.accent
                                  : palette.sub,
                            ),
                          ),
                          selectedColor: palette.tint,
                          backgroundColor: palette.fill,
                          side: BorderSide(
                            color: _slotFilter == opt.$1
                                ? palette.accent.withValues(alpha: 0.45)
                                : palette.hairline,
                          ),
                          selected: _slotFilter == opt.$1,
                          onSelected: (_) =>
                              setState(() => _slotFilter = opt.$1),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (_loading)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: palette.accent,
                    ),
                  ),
                )
              else if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Column(
                      children: [
                        Text(
                          _meals.isEmpty
                              ? '还没有常用餐模板，离线也能随时创建'
                              : '该时段暂无常用餐',
                          style: TextStyle(fontSize: 13.5, color: palette.muted),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _createNew,
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.primaryCtaBg,
                            foregroundColor: palette.onMainButton,
                            minimumSize: const Size(156, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('创建第一份常用餐'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final meal = filtered[idx];
                      return Material(
                        color: palette.fill,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _pickAndReuse(meal),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 56),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: palette.hairline),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: 6,
                                        runSpacing: 2,
                                        children: [
                                          Text(
                                            meal.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w600,
                                              color: palette.ink,
                                            ),
                                          ),
                                          Text(
                                            MealSlots.labelOf(meal.mealSlot),
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: palette.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        meal.items
                                            .map(
                                              (e) => e.displayAmount != null
                                                  ? '${e.name} ${e.displayAmount}'
                                                  : e.name,
                                            )
                                            .join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: palette.sub,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _formatMealKcalSummary(meal),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: palette.amberAccent,
                                    fontFeatures: kTabularFigures,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: palette.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SavedMealReuseSheet extends StatefulWidget {
  final AppDb db;
  final SavedMeal meal;
  final String targetDate;
  final Future<void> Function()? onRefresh;

  const _SavedMealReuseSheet({
    required this.db,
    required this.meal,
    required this.targetDate,
    this.onRefresh,
  });

  @override
  State<_SavedMealReuseSheet> createState() => _SavedMealReuseSheetState();
}

class _SavedMealReuseSheetState extends State<_SavedMealReuseSheet> {
  double _multiplier = 1.0;
  // Immutable-per-change copy of base items (always 1.0x reference values).
  late List<MealItem> _workingBaseItems;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _workingBaseItems = List<MealItem>.from(widget.meal.items);
  }

  Future<void> _editItem(int index) async {
    if (_saving) return;
    final current = _workingBaseItems[index];
    final edited = await showMealItemDraftEditorSheet(
      context: context,
      db: widget.db,
      existing: current,
      title: '临时调整单品（仅本次）',
    );
    if (edited == null || !mounted) return;
    setState(() {
      _workingBaseItems[index] = edited;
      _error = null;
    });
  }

  Future<void> _replaceItem(int index) async {
    if (_saving) return;
    final replacement = await showMealItemDraftEditorSheet(
      context: context,
      db: widget.db,
      title: '替换食物（仅本次）',
    );
    if (replacement == null || !mounted) return;
    setState(() {
      _workingBaseItems[index] = replacement;
      _error = null;
    });
  }

  Future<void> _addItem() async {
    if (_saving) return;
    final added = await showMealItemDraftEditorSheet(
      context: context,
      db: widget.db,
      title: '临时添加食物（仅本次）',
    );
    if (added == null || !mounted) return;
    setState(() {
      _workingBaseItems.add(added);
      _error = null;
    });
  }

  Future<void> _confirmSave() async {
    if (_saving) return;
    if (_workingBaseItems.isEmpty && widget.meal.defaultKcal == null) {
      setState(() => _error = '请至少保留一项食物');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created = await widget.db.logSavedMeal(
        widget.meal,
        targetDate: widget.targetDate,
        multiplier: _multiplier,
        overrideBaseItems: _workingBaseItems,
      );
      try {
        await widget.onRefresh?.call();
      } catch (_) {
        // Already committed; do not unlock duplicate insert.
      }
      if (mounted) Navigator.pop(context, created);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '保存失败: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final scaled = _workingBaseItems
        .map((item) => item.scaleFromBase(_multiplier))
        .toList(growable: false);
    final anyUnknownKcal = scaled.any((e) => !e.kcalKnown);
    final totalKcal = scaled.isEmpty
        ? (widget.meal.defaultKcal != null
            ? (widget.meal.defaultKcal! * _multiplier).round()
            : null)
        : (anyUnknownKcal ? null : scaled.fold<int>(0, (s, e) => s + e.kcal));
    final knownKcalSub =
        scaled.fold<int>(0, (s, e) => s + (e.kcalKnown ? e.kcal : 0));

    final hasAnyP = scaled.any((e) => e.proteinG != null);
    final hasAnyC = scaled.any((e) => e.carbsG != null);
    final hasAnyF = scaled.any((e) => e.fatG != null);
    final pVal = hasAnyP
        ? roundMacro1(scaled.fold<double>(0, (s, e) => s + (e.proteinG ?? 0)))
        : null;
    final cVal = hasAnyC
        ? roundMacro1(scaled.fold<double>(0, (s, e) => s + (e.carbsG ?? 0)))
        : null;
    final fVal = hasAnyF
        ? roundMacro1(scaled.fold<double>(0, (s, e) => s + (e.fatG ?? 0)))
        : null;
    final hasUnknownP = scaled.any((e) => e.proteinG == null);
    final hasUnknownC = scaled.any((e) => e.carbsG == null);
    final hasUnknownF = scaled.any((e) => e.fatG == null);
    final isBackfill = widget.targetDate != localTodayIso();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.90,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            10,
            16,
            14 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sheetHandle(palette),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      widget.meal.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isBackfill ? palette.amberSoftBg : palette.fill,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      isBackfill
                          ? '补记 ${widget.targetDate}'
                          : '记入 ${widget.targetDate}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: isBackfill ? palette.amberAccent : palette.sub,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '临时调整仅影响本次新记录，不会修改原常用餐模板或历史记录',
                style: TextStyle(fontSize: 12, color: palette.muted),
              ),
              const SizedBox(height: 12),
              // Portion multiplier segmented selector (>= 44px height)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: palette.fill,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    for (final opt in const [
                      (0.5, '半份'),
                      (1.0, '正常份'),
                      (1.5, '1.5 份'),
                    ])
                      Expanded(
                        child: InkWell(
                          onTap: _saving
                              ? null
                              : () => setState(() => _multiplier = opt.$1),
                          borderRadius: BorderRadius.circular(11),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 40),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: (_multiplier - opt.$1).abs() < 0.01
                                  ? palette.card
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(11),
                              boxShadow: (_multiplier - opt.$1).abs() < 0.01
                                  ? palette.cardShadow
                                  : null,
                            ),
                            child: Text(
                              opt.$2,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: (_multiplier - opt.$1).abs() < 0.01
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: (_multiplier - opt.$1).abs() < 0.01
                                    ? palette.accent
                                    : palette.sub,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: palette.fill,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        Text(
                          totalKcal != null
                              ? '$totalKcal kcal'
                              : (knownKcalSub > 0
                                  ? '$knownKcalSub kcal+（部分待补充）'
                                  : '热量待补充'),
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            color: palette.amberAccent,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        Text(
                          '${formatQtyNumber(_multiplier)} 份（基于原份量计算）',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: palette.sub,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '蛋白 ${_formatMacroOrPending(pVal, hasUnknown: hasUnknownP && hasAnyP)} · '
                      '碳水 ${_formatMacroOrPending(cVal, hasUnknown: hasUnknownC && hasAnyC)} · '
                      '脂肪 ${_formatMacroOrPending(fVal, hasUnknown: hasUnknownF && hasAnyF)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.sub,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    '食物明细（${scaled.length}）',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _saving ? null : _addItem,
                    style: TextButton.styleFrom(
                      foregroundColor: palette.accent,
                      minimumSize: const Size(64, 44),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('临时加一项', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: scaled.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: palette.hairline),
                itemBuilder: (_, idx) {
                  final item = scaled[idx];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    item.name,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: palette.ink,
                                    ),
                                  ),
                                  if (item.brandOrSpec != null &&
                                      item.brandOrSpec!.isNotEmpty)
                                    Text(
                                      item.brandOrSpec!,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: palette.muted,
                                      ),
                                    ),
                                  _sourceBadge(palette, item.displaySource),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              item.kcalKnown
                                  ? '${item.kcal} kcal'
                                  : '待补充',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: palette.ink,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            Text(
                              item.displayAmount ?? '未标份量',
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.sub,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextButton(
                                  onPressed:
                                      _saving ? null : () => _editItem(idx),
                                  style: TextButton.styleFrom(
                                    foregroundColor: palette.sub,
                                    minimumSize: const Size(44, 40),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                  child: const Text(
                                    '调整',
                                    style: TextStyle(fontSize: 12.5),
                                  ),
                                ),
                                TextButton(
                                  onPressed: _saving
                                      ? null
                                      : () => _replaceItem(idx),
                                  style: TextButton.styleFrom(
                                    foregroundColor: palette.accent,
                                    minimumSize: const Size(44, 40),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                  child: const Text(
                                    '替换',
                                    style: TextStyle(fontSize: 12.5),
                                  ),
                                ),
                                IconButton(
                                  onPressed: _saving
                                      ? null
                                      : () => setState(
                                            () => _workingBaseItems
                                                .removeAt(idx),
                                          ),
                                  tooltip: '移除',
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 40,
                                  ),
                                  padding: EdgeInsets.zero,
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 17,
                                    color: palette.muted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
                    ],
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12.5, color: palette.danger),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _saving ? null : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.hairline),
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _saving ? null : _confirmSave,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.primaryCtaBg,
                        foregroundColor: palette.onMainButton,
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: _saving
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: palette.onMainButton,
                              ),
                            )
                          : const Text(
                              '确认记入这一餐',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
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

class _SavedMealEditorSheet extends StatefulWidget {
  final AppDb db;
  final SavedMeal? initialMeal;
  final bool isCreateFromEntry;

  const _SavedMealEditorSheet({
    required this.db,
    this.initialMeal,
    required this.isCreateFromEntry,
  });

  @override
  State<_SavedMealEditorSheet> createState() => _SavedMealEditorSheetState();
}

class _SavedMealEditorSheetState extends State<_SavedMealEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _noteCtrl;
  late String _mealSlot;
  late List<MealItem> _items;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final m = widget.initialMeal;
    _nameCtrl = TextEditingController(text: m?.name ?? '');
    _noteCtrl = TextEditingController(text: m?.note ?? '');
    _mealSlot = m?.mealSlot ?? MealSlots.recommendFor(DateTime.now());
    _items = List<MealItem>.from(m?.items ?? const <MealItem>[]);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _addOrEditItem([int? index]) async {
    final existing = index != null ? _items[index] : null;
    final res = await showMealItemDraftEditorSheet(
      context: context,
      db: widget.db,
      existing: existing,
      title: existing == null ? '添加食物' : '编辑食物',
    );
    if (res == null || !mounted) return;
    setState(() {
      if (index != null) {
        _items[index] = res;
      } else {
        _items.add(res);
      }
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请填写常用餐名称');
      return;
    }
    if (_items.isEmpty) {
      setState(() => _error = '请至少添加一项食物');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final existing = widget.initialMeal;
      final nowIso = DateTime.now().toIso8601String();
      final anyUnknownKcal = _items.any((e) => !e.kcalKnown);
      final totalKcal = anyUnknownKcal
          ? null
          : _items.fold<int>(0, (s, e) => s + e.kcal);
      final saved = await widget.db.upsertSavedMeal(
        SavedMeal(
          id: widget.isCreateFromEntry ? '' : (existing?.id ?? ''),
          name: name,
          mealSlot: _mealSlot,
          items: _items,
          defaultKcal: totalKcal,
          note: _noteCtrl.text.trim(),
          useCount: widget.isCreateFromEntry ? 0 : (existing?.useCount ?? 0),
          lastUsedAt: widget.isCreateFromEntry ? null : existing?.lastUsedAt,
          createdAt: widget.isCreateFromEntry
              ? nowIso
              : (existing?.createdAt ?? nowIso),
          updatedAt: nowIso,
        ),
      );
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '保存失败: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final isEdit = widget.initialMeal != null && !widget.isCreateFromEntry;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.90,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            10,
            16,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sheetHandle(palette),
              const SizedBox(height: 12),
              Text(
                isEdit ? '编辑常用餐' : '保存为常用餐',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                style: TextStyle(color: palette.ink),
                decoration: _sheetInputDecoration(
                  palette,
                  labelText: '常用餐名称',
                  hintText: '例如：工作日早餐',
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final slot in MealSlots.ordered)
                    ChoiceChip(
                      label: Text(
                        MealSlots.labelOf(slot),
                        style: TextStyle(
                          fontSize: 12,
                          color: _mealSlot == slot
                              ? palette.accent
                              : palette.sub,
                        ),
                      ),
                      selectedColor: palette.tint,
                      backgroundColor: palette.fill,
                      side: BorderSide(
                        color: _mealSlot == slot
                            ? palette.accent.withValues(alpha: 0.45)
                            : palette.hairline,
                      ),
                      selected: _mealSlot == slot,
                      onSelected: (_) => setState(() => _mealSlot = slot),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    '包含食物（${_items.length}）',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _saving ? null : () => _addOrEditItem(),
                    style: TextButton.styleFrom(
                      foregroundColor: palette.accent,
                      minimumSize: const Size(64, 44),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('添加食物', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
              Flexible(
                child: _items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Center(
                          child: Text(
                            '点击右上角「添加食物」组成套餐',
                            style: TextStyle(
                              fontSize: 13,
                              color: palette.muted,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: _items.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: palette.hairline),
                        itemBuilder: (_, idx) {
                          final item = _items[idx];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            onTap: () => _addOrEditItem(idx),
                            title: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              runSpacing: 2,
                              children: [
                                Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: palette.ink,
                                  ),
                                ),
                                _sourceBadge(palette, item.displaySource),
                              ],
                            ),
                            subtitle: Text(
                              '${item.brandOrSpec != null ? '${item.brandOrSpec} · ' : ''}'
                              '${item.displayAmount ?? '1份'} · '
                              '${item.kcalKnown ? '${item.kcal} kcal' : '热量待补充'}',
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.sub,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                            trailing: IconButton(
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              icon: Icon(
                                Icons.close_rounded,
                                size: 17,
                                color: palette.muted,
                              ),
                              onPressed: () =>
                                  setState(() => _items.removeAt(idx)),
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _noteCtrl,
                style: TextStyle(color: palette.ink),
                decoration: _sheetInputDecoration(
                  palette,
                  labelText: '备注（可选）',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12.5, color: palette.danger),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _saving ? null : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.hairline),
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.primaryCtaBg,
                        foregroundColor: palette.onMainButton,
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: Text(
                        isEdit ? '保存模板修改' : '保存常用餐',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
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

class _MealItemDraftEditorSheet extends StatefulWidget {
  final AppDb db;
  final MealItem? existing;
  final String title;

  const _MealItemDraftEditorSheet({
    required this.db,
    this.existing,
    required this.title,
  });

  @override
  State<_MealItemDraftEditorSheet> createState() =>
      _MealItemDraftEditorSheetState();
}

class _MealItemDraftEditorSheetState extends State<_MealItemDraftEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _brandCtrl;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _kcalCtrl;
  late final TextEditingController _pCtrl;
  late final TextEditingController _cCtrl;
  late final TextEditingController _fCtrl;
  late String _source;
  bool _showNutrition = false;
  List<CalibratedFood> _calibrated = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _brandCtrl = TextEditingController(text: e?.brandOrSpec ?? '');
    _qtyCtrl = TextEditingController(
      text: e?.quantity != null && e!.quantity! > 0
          ? formatQtyNumber(e.quantity!)
          : '1',
    );
    _unitCtrl = TextEditingController(text: e?.unit ?? (e?.amount ?? '份'));
    _kcalCtrl = TextEditingController(
      text: (e != null && e.kcalKnown) ? '${e.kcal}' : '',
    );
    _pCtrl = TextEditingController(
      text: e?.proteinG != null ? formatQtyNumber(e!.proteinG!) : '',
    );
    _cCtrl = TextEditingController(
      text: e?.carbsG != null ? formatQtyNumber(e!.carbsG!) : '',
    );
    _fCtrl = TextEditingController(
      text: e?.fatG != null ? formatQtyNumber(e!.fatG!) : '',
    );
    _source = FoodSourceLabels.normalize(
      e?.source,
      fallback: FoodSourceLabels.manual,
    );
    _showNutrition = e?.hasMacros ?? false;
    _loadCalibrated();
  }

  Future<void> _loadCalibrated() async {
    final list = await widget.db.listCalibratedFoods();
    if (mounted) setState(() => _calibrated = list);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _brandCtrl.dispose();
    _qtyCtrl.dispose();
    _unitCtrl.dispose();
    _kcalCtrl.dispose();
    _pCtrl.dispose();
    _cCtrl.dispose();
    _fCtrl.dispose();
    super.dispose();
  }

  void _applyCalibrated(CalibratedFood cal) {
    setState(() {
      _nameCtrl.text = cal.name;
      _brandCtrl.text = cal.brandOrSpec;
      _qtyCtrl.text = '1';
      _unitCtrl.text = cal.portion;
      _kcalCtrl.text = cal.kcal.round().toString();
      _pCtrl.text = cal.proteinKnown ? formatQtyNumber(cal.protein) : '';
      _cCtrl.text = cal.carbsKnown ? formatQtyNumber(cal.carbs) : '';
      _fCtrl.text = cal.fatKnown ? formatQtyNumber(cal.fat) : '';
      _source = FoodSourceLabels.normalize(
        cal.source,
        fallback: FoodSourceLabels.personalCalibration,
      );
      _error = null;
    });
  }

  Future<void> _pickFromCatalog() async {
    final picked =
        await showFoodCatalogMultiPickerPage(context, confirmLabel: '填入单品');
    if (picked == null || picked.isEmpty || !mounted) return;
    final p = picked.first;
    final scaled = p.item.scaleToGrams(p.grams);
    setState(() {
      _nameCtrl.text = p.item.name;
      _brandCtrl.text = '';
      _qtyCtrl.text = formatQtyNumber(p.grams);
      _unitCtrl.text = 'g';
      _kcalCtrl.text = '${scaled.kcal.round()}';
      _pCtrl.text = formatQtyNumber(scaled.protein);
      _cCtrl.text = formatQtyNumber(scaled.carbs);
      _fCtrl.text = formatQtyNumber(scaled.fat);
      _source = FoodSourceLabels.offlineReference;
      _error = null;
    });
  }

  void _confirm() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请填写食物名称');
      return;
    }
    final qty = double.tryParse(_qtyCtrl.text.trim());
    final unit = _unitCtrl.text.trim().isEmpty ? '份' : _unitCtrl.text.trim();
    final safeQty = (qty != null && qty.isFinite && qty > 0) ? qty : 1.0;
    final kcalRaw = _kcalCtrl.text.trim();
    final kcalKnown = kcalRaw.isNotEmpty;
    final kcalParsed = kcalKnown ? int.tryParse(kcalRaw) : null;
    if (kcalKnown && (kcalParsed == null || kcalParsed < 0)) {
      setState(() => _error = '请输入有效热量数值（留空表示待补充）');
      return;
    }
    double? parseOpt(TextEditingController ctrl) {
      final raw = ctrl.text.trim();
      if (raw.isEmpty) return null;
      final v = double.tryParse(raw);
      return (v != null && v.isFinite && v >= 0) ? v : null;
    }

    Navigator.pop(
      context,
      MealItem(
        name: name,
        brandOrSpec:
            _brandCtrl.text.trim().isEmpty ? null : _brandCtrl.text.trim(),
        quantity: safeQty,
        unit: unit,
        amount: '${formatQtyNumber(safeQty)}$unit',
        kcal: kcalKnown ? kcalParsed! : 0,
        kcalKnown: kcalKnown,
        proteinG: parseOpt(_pCtrl),
        carbsG: parseOpt(_cCtrl),
        fatG: parseOpt(_fCtrl),
        source: kcalKnown ? _source : FoodSourceLabels.pending,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final q = _nameCtrl.text.trim().toLowerCase();
    final calHits = _calibrated
        .where(
          (c) =>
              q.isEmpty ||
              c.name.toLowerCase().contains(q) ||
              c.brandOrSpec.toLowerCase().contains(q),
        )
        .take(4)
        .toList(growable: false);

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sheetHandle(palette),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _pickFromCatalog,
                  style: TextButton.styleFrom(
                    foregroundColor: palette.accent,
                    minimumSize: const Size(64, 44),
                  ),
                  icon: const Icon(Icons.menu_book_outlined, size: 15),
                  label: const Text('离线食物库', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
            if (calHits.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final cal in calHits)
                      Padding(
                        padding: const EdgeInsets.only(right: 6, bottom: 8),
                        child: ActionChip(
                          backgroundColor: palette.amberSoftBg,
                          side: BorderSide.none,
                          label: Text(
                            '${cal.name}${cal.brandOrSpec.isNotEmpty ? '(${cal.brandOrSpec})' : ''} · ${cal.kcal.round()}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: palette.amberAccent,
                            ),
                          ),
                          onPressed: () => _applyCalibrated(cal),
                        ),
                      ),
                  ],
                ),
              ),
            TextField(
              controller: _nameCtrl,
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: palette.ink),
              decoration: _sheetInputDecoration(palette, labelText: '食物名称'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _brandCtrl,
              style: TextStyle(color: palette.ink),
              decoration: _sheetInputDecoration(
                palette,
                labelText: '品牌或规格（可选）',
                hintText: '如：无糖 250ml',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(
                      color: palette.ink,
                      fontFeatures: kTabularFigures,
                    ),
                    decoration: _sheetInputDecoration(palette, labelText: '数量'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _unitCtrl,
                    style: TextStyle(color: palette.ink),
                    decoration: _sheetInputDecoration(
                      palette,
                      labelText: '单位/份量',
                      hintText: '个 / 片 / ml',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _kcalCtrl,
                    keyboardType: TextInputType.number,
                    style: TextStyle(
                      color: palette.ink,
                      fontFeatures: kTabularFigures,
                    ),
                    decoration: _sheetInputDecoration(
                      palette,
                      labelText: '热量 kcal',
                      hintText: '可留空',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            InkWell(
              onTap: () => setState(() => _showNutrition = !_showNutrition),
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Row(
                  children: [
                    Text(
                      _showNutrition
                          ? '收起营养明细（留空表示待补充）'
                          : '展开营养明细（选填，留空不转零）',
                      style: TextStyle(fontSize: 12.5, color: palette.sub),
                    ),
                    Icon(
                      _showNutrition
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: palette.muted,
                    ),
                  ],
                ),
              ),
            ),
            if (_showNutrition) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(
                        color: palette.ink,
                        fontFeatures: kTabularFigures,
                      ),
                      decoration: _sheetInputDecoration(
                        palette,
                        labelText: '蛋白 g',
                        hintText: '待补充',
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _cCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(
                        color: palette.ink,
                        fontFeatures: kTabularFigures,
                      ),
                      decoration: _sheetInputDecoration(
                        palette,
                        labelText: '碳水 g',
                        hintText: '待补充',
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _fCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(
                        color: palette.ink,
                        fontFeatures: kTabularFigures,
                      ),
                      decoration: _sheetInputDecoration(
                        palette,
                        labelText: '脂肪 g',
                        hintText: '待补充',
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Text('数据来源', style: TextStyle(fontSize: 12, color: palette.muted)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final src in FoodSourceLabels.all)
                  ChoiceChip(
                    label: Text(
                      src,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: _source == src ? palette.accent : palette.sub,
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
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: TextStyle(fontSize: 12.5, color: palette.danger),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.ink,
                      side: BorderSide(color: palette.hairline),
                      minimumSize: const Size(0, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _confirm,
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.primaryCtaBg,
                      foregroundColor: palette.onMainButton,
                      minimumSize: const Size(0, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    child: const Text(
                      '确认单品',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
