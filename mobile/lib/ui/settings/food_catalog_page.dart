import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/app_db.dart';
import '../../data/food_catalog.dart';
import '../widgets/shared_widgets.dart';
import 'food_calibration_page.dart';
import 'settings_shared.dart';

const Map<String, String> _kShortFoodCategoryLabels = {
  '乳类及其制品': '乳品',
  '谷类及其制品': '谷物',
  '薯类淀粉及其制品': '薯类',
  '蛋类及其制品': '蛋类',
  '蔬菜类及其制品': '蔬菜',
  '水果类及其制品': '水果',
  '畜肉类及其制品': '畜肉',
  '禽肉类及其制品': '禽肉',
  '鱼虾蟹贝类': '水产',
  '干豆类及其制品': '豆类',
  '坚果种子类': '坚果',
  '动物油脂类': '动物油',
  '植物油': '植物油',
  '菌藻类': '菌藻',
  '其他类': '其他',
};

String shortFoodCategoryLabel(String raw) =>
    _kShortFoodCategoryLabels[raw] ??
    raw.replaceFirst('及其制品', '').replaceFirst('类', '');

/// Reusable horizontal category filter chips for the offline food catalog.
class FoodCatalogCategoryBar extends StatelessWidget {
  final List<String> categories;
  final String? selectedCategory;
  final ValueChanged<String?> onSelected;

  const FoodCatalogCategoryBar({
    super.key,
    required this.categories,
    required this.selectedCategory,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final orderedCats = FoodCatalog.sortedCategories(categories);
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _chip(
            palette: palette,
            label: '全部',
            selected: selectedCategory == null,
            onTap: () => onSelected(null),
          ),
          for (final cat in orderedCats) ...[
            const SizedBox(width: 6),
            _chip(
              palette: palette,
              label: shortFoodCategoryLabel(cat),
              selected: selectedCategory == cat,
              onTap: () => onSelected(cat),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip({
    required DeltaPalette palette,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? palette.ink : palette.canvas,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? palette.ink : palette.hairline),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? palette.onInk : palette.sub,
          ),
        ),
      ),
    );
  }
}

/// Result returned when picking a catalog food with resolved grams & human-readable label.
typedef FoodCatalogPick = ({FoodCatalogItem item, double grams, String amountLabel});

/// Reusable grouped row tile for a single food catalog entry.
class FoodCatalogRowTile extends StatelessWidget {
  final FoodCatalogItem item;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onTap;
  final Widget? trailing;

  const FoodCatalogRowTile({
    super.key,
    required this.item,
    required this.isFirst,
    required this.isLast,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final defUnit = FoodCatalog.defaultUnit(item);
    final scaled = defUnit != null ? item.scaleToGrams(defUnit.grams) : null;
    final displayKcal = scaled != null ? scaled.kcal.round() : item.kcal;
    final displayP = scaled?.protein ?? item.proteinG;
    final displayC = scaled?.carbs ?? item.carbsG;
    final displayF = scaled?.fat ?? item.fatG;
    final displaySodium = defUnit != null ? item.sodiumMg * (defUnit.grams / 100.0) : item.sodiumMg;
    final unitCaption = defUnit != null ? '/ 1${defUnit.label}' : '/ 100g';
    final radius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(14) : Radius.zero,
      bottom: isLast ? const Radius.circular(14) : Radius.zero,
    );
    return Container(
      decoration: BoxDecoration(
        color: palette.canvas,
        borderRadius: radius,
        border: isFirst ? null : Border(top: BorderSide(color: palette.hairline)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 12, trailing != null ? 10 : 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '蛋白质 ${FoodCatalog.formatNumber(displayP)}g · 碳水 ${FoodCatalog.formatNumber(displayC)}g · 脂肪 ${FoodCatalog.formatNumber(displayF)}g'
                      '${displaySodium >= 400 ? ' · 高钠' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: displaySodium >= 400 ? palette.amberAccent : palette.muted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$displayKcal kcal',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  Text(
                    unitCaption,
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.muted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable bottom sheet for choosing household units or exact grams, returning full pick info.
Future<FoodCatalogPick?> showFoodCatalogDetailSheet(
  BuildContext context,
  FoodCatalogItem item, {
  String confirmLabel = '填入这餐',
  double? initialGrams,
}) {
  return showDeltaBottomSheet<FoodCatalogPick>(
    context: context,
    builder: (_) => _FoodCatalogDetailBody(
      item: item,
      confirmLabel: confirmLabel,
      initialGrams: initialGrams,
    ),
  );
}

/// Backward-compatible wrapper returning only the chosen edible grams.
Future<double?> showFoodCatalogGramsSheet(
  BuildContext context,
  FoodCatalogItem item, {
  String confirmLabel = '加入我的校准库',
}) async {
  final picked = await showFoodCatalogDetailSheet(
    context,
    item,
    confirmLabel: confirmLabel,
  );
  return picked?.grams;
}

/// Opens the offline food catalog in single-item picker mode.
Future<({FoodCatalogItem item, double grams})?> showFoodCatalogPickerSheet(
  BuildContext context,
) {
  return Navigator.of(context).push<({FoodCatalogItem item, double grams})>(
    MaterialPageRoute(
      builder: (_) => const _FoodCatalogPickerPage(),
    ),
  );
}

/// Opens the offline food catalog in multi-select tray mode so users can batch-add a whole meal.
Future<List<FoodCatalogPick>?> showFoodCatalogMultiPickerPage(
  BuildContext context, {
  String confirmLabel = '加入这餐',
}) {
  return Navigator.of(context).push<List<FoodCatalogPick>>(
    MaterialPageRoute(
      builder: (_) => FoodCatalogSubPage(
        multiSelect: true,
        multiConfirmLabel: confirmLabel,
      ),
    ),
  );
}

class _FoodCatalogPickerPage extends StatelessWidget {
  const _FoodCatalogPickerPage();

  @override
  Widget build(BuildContext context) {
    return FoodCatalogSubPage(
      pickMode: true,
      onPicked: (item, grams) => Navigator.of(context).pop((item: item, grams: grams)),
    );
  }
}

class FoodCatalogSubPage extends StatefulWidget {
  final AppDb? db;
  final VoidCallback? onCalibrated;
  final bool pickMode;
  final bool multiSelect;
  final String multiConfirmLabel;
  final void Function(FoodCatalogItem item, double grams)? onPicked;

  const FoodCatalogSubPage({
    super.key,
    this.db,
    this.onCalibrated,
    this.pickMode = false,
    this.multiSelect = false,
    this.multiConfirmLabel = '加入这餐',
    this.onPicked,
  });

  @override
  State<FoodCatalogSubPage> createState() => _FoodCatalogSubPageState();
}

class _FoodCatalogSubPageState extends State<FoodCatalogSubPage> {
  final _searchCtrl = TextEditingController();
  FoodCatalogData? _data;
  String? _selectedCategory;
  bool _loading = true;
  final List<FoodCatalogPick> _tray = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final loaded = await FoodCatalog.load();
      if (!mounted) return;
      setState(() {
        _data = loaded;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _data = const FoodCatalogData(categories: [], items: []);
        _loading = false;
      });
    }
  }

  int _trayIndexOf(FoodCatalogItem item) =>
      _tray.indexWhere((e) => e.item.name == item.name && e.item.category == item.category);

  int get _trayTotalKcal => _tray.fold<int>(
        0,
        (sum, e) => sum + e.item.scaleToGrams(e.grams).kcal.round(),
      );

  void _quickToggleTray(FoodCatalogItem item) {
    HapticFeedback.selectionClick();
    final idx = _trayIndexOf(item);
    setState(() {
      if (idx >= 0) {
        _tray.removeAt(idx);
      } else {
        final defUnit = FoodCatalog.defaultUnit(item);
        final grams = defUnit?.grams ?? 100.0;
        final label = FoodCatalog.formatPickAmount(
          grams,
          unit: defUnit,
          count: defUnit != null ? 1.0 : null,
        );
        _tray.add((item: item, grams: grams, amountLabel: label));
      }
    });
  }

  Future<void> _openTraySheet() async {
    if (_tray.isEmpty) return;
    await showDeltaBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final palette = DeltaPalette.of(ctx);
          final totalKcal = _tray.fold<int>(
            0,
            (sum, e) => sum + e.item.scaleToGrams(e.grams).kcal.round(),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '已选餐盘 (${_tray.length})',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.ink),
                  ),
                  const Spacer(),
                  Text(
                    '$totalKcal kcal',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      setState(_tray.clear);
                      Navigator.of(sheetCtx).pop();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: palette.muted,
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text('清空', style: TextStyle(fontSize: 13)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _tray.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: palette.hairline),
                  itemBuilder: (_, idx) {
                    final pick = _tray[idx];
                    final kcal = pick.item.scaleToGrams(pick.grams).kcal.round();
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pick.item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: palette.ink),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  pick.amountLabel,
                                  style: TextStyle(fontSize: 12, color: palette.muted, fontFeatures: kTabularFigures),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '$kcal kcal',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: () {
                              setState(() => _tray.removeAt(idx));
                              setSheetState(() {});
                              if (_tray.isEmpty) {
                                Navigator.of(sheetCtx).pop();
                              }
                            },
                            icon: Icon(Icons.remove_circle_outline, size: 19, color: palette.muted),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(sheetCtx).pop();
                    Navigator.of(context).pop(List<FoodCatalogPick>.from(_tray));
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.ink,
                    foregroundColor: palette.onInk,
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    '${widget.multiConfirmLabel} (${_tray.length})',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openItemSheet(FoodCatalogItem item) async {
    final existingIdx = widget.multiSelect ? _trayIndexOf(item) : -1;
    final picked = await showFoodCatalogDetailSheet(
      context,
      item,
      confirmLabel: widget.multiSelect
          ? (existingIdx >= 0 ? '更新餐盘分量' : '加入餐盘')
          : (widget.pickMode ? '填入这餐' : '加入我的校准库'),
      initialGrams: existingIdx >= 0 ? _tray[existingIdx].grams : null,
    );
    if (picked == null || !mounted) return;

    if (widget.multiSelect) {
      HapticFeedback.selectionClick();
      setState(() {
        if (existingIdx >= 0) {
          _tray[existingIdx] = picked;
        } else {
          _tray.add(picked);
        }
      });
      return;
    }

    if (widget.pickMode) {
      widget.onPicked?.call(item, picked.grams);
      return;
    }

    final db = widget.db;
    if (db == null) return;
    final scaled = item.scaleToGrams(picked.grams);
    final res = await showCalibrateFoodSheet(
      context: context,
      db: db,
      prefillName: item.name,
      prefillPortion: picked.amountLabel,
      prefillKcal: scaled.kcal,
      prefillProtein: scaled.protein,
      prefillCarbs: scaled.carbs,
      prefillFat: scaled.fat,
      prefillNote: '参考食物成分表',
    );
    if (res == null || !mounted) return;
    widget.onCalibrated?.call();
    showAppToast(
      context,
      res.updatedExisting ? '已更新校准基准「${res.saved.name}」' : '已加入我的校准库',
    );
  }

  Widget _buildMultiTrayBar(DeltaPalette palette) {
    final hasItems = _tray.isNotEmpty;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.of(context).padding.bottom + 10),
      decoration: BoxDecoration(
        color: palette.canvas,
        border: Border(top: BorderSide(color: palette.hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: hasItems ? _openTraySheet : null,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: hasItems ? palette.ink : palette.surface,
                        shape: BoxShape.circle,
                      ),
                      child: hasItems
                          ? Text(
                              '${_tray.length}',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: palette.onInk,
                                fontFeatures: kTabularFigures,
                              ),
                            )
                          : Icon(Icons.restaurant_menu_rounded, size: 17, color: palette.muted),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            hasItems ? '已选 ${_tray.length} 项 · $_trayTotalKcal kcal' : '轻点右侧 + 快速加菜',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: hasItems ? FontWeight.w600 : FontWeight.w400,
                              color: hasItems ? palette.ink : palette.muted,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          if (hasItems)
                            Text(
                              '轻点查看或移除',
                              style: TextStyle(fontSize: 11.5, color: palette.muted),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: hasItems
                ? () => Navigator.of(context).pop(List<FoodCatalogPick>.from(_tray))
                : null,
            style: FilledButton.styleFrom(
              backgroundColor: palette.ink,
              foregroundColor: palette.onInk,
              disabledBackgroundColor: palette.surface,
              disabledForegroundColor: palette.muted,
              minimumSize: const Size(104, 42),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
            ),
            child: Text(
              widget.multiConfirmLabel,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final data = _data;
    final query = _searchCtrl.text.trim();
    final matches = data == null
        ? const <FoodCatalogItem>[]
        : FoodCatalog.search(
            data,
            query,
            category: _selectedCategory,
            limit: 80,
            fuzzy: true,
          );

    return Scaffold(
      backgroundColor: palette.backdrop,
      appBar: settingsSubPageAppBar(
        context,
        title: widget.multiSelect ? '查表点选食材' : '食物热量参考表',
      ),
      bottomNavigationBar: widget.multiSelect ? _buildMultiTrayBar(palette) : null,
      body: _loading
          ? Center(child: CircularProgressIndicator(color: palette.ink, strokeWidth: 2))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 14.5, color: palette.ink),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '搜索食材，如「鸡胸」「米饭」「鸡蛋」',
                      hintStyle: TextStyle(fontSize: 14, color: palette.muted),
                      prefixIcon: Icon(Icons.search_rounded, size: 19, color: palette.muted),
                      suffixIcon: query.isNotEmpty
                          ? IconButton(
                              icon: Icon(Icons.close_rounded, size: 17, color: palette.muted),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() {});
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: palette.canvas,
                      contentPadding: const EdgeInsets.symmetric(vertical: 11),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                if (data != null && data.categories.isNotEmpty)
                  FoodCatalogCategoryBar(
                    categories: data.categories,
                    selectedCategory: _selectedCategory,
                    onSelected: (cat) => setState(() => _selectedCategory = cat),
                  ),
                const SizedBox(height: 8),
                Expanded(
                  child: matches.isEmpty
                      ? Center(
                          child: Text(
                            '没有匹配的食材，换个关键词试试',
                            style: TextStyle(fontSize: 14, color: palette.muted),
                          ),
                        )
                      : ListView.builder(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            4,
                            16,
                            widget.multiSelect ? 20 : 32,
                          ),
                          itemCount: matches.length + 1,
                          itemBuilder: (_, idx) {
                            if (idx == matches.length) {
                              return Padding(
                                padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                                child: Text(
                                  widget.multiSelect
                                      ? '共 ${data?.items.length ?? 0} 种常见食材。右侧 + 一键按常用份量加入餐盘，点行内可调整碗/个/克数。'
                                      : '共 ${data?.items.length ?? 0} 种常见食材（已内置常用份量估算，生重基准以 100g 可食部计）。',
                                  style: TextStyle(
                                    fontFamily: kProseFontFamily,
                                    fontFamilyFallback: kProseFontFallback,
                                    fontSize: 12,
                                    height: 1.5,
                                    color: palette.muted,
                                  ),
                                ),
                              );
                            }
                            final item = matches[idx];
                            final inTray = widget.multiSelect && _trayIndexOf(item) >= 0;
                            return FoodCatalogRowTile(
                              item: item,
                              isFirst: idx == 0,
                              isLast: idx == matches.length - 1,
                              onTap: () => _openItemSheet(item),
                              trailing: widget.multiSelect
                                  ? IconButton(
                                      onPressed: () => _quickToggleTray(item),
                                      tooltip: inTray ? '从餐盘移除' : '快速加入餐盘',
                                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                                      padding: EdgeInsets.zero,
                                      icon: Container(
                                        width: 28,
                                        height: 28,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: inTray ? palette.ink : palette.surface,
                                          shape: BoxShape.circle,
                                          border: inTray
                                              ? null
                                              : Border.all(color: palette.hairline),
                                        ),
                                        child: Icon(
                                          inTray ? Icons.check_rounded : Icons.add_rounded,
                                          size: 16,
                                          color: inTray ? palette.onInk : palette.ink,
                                        ),
                                      ),
                                    )
                                  : null,
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

class _FoodCatalogDetailBody extends StatefulWidget {
  final FoodCatalogItem item;
  final String confirmLabel;
  final double? initialGrams;

  const _FoodCatalogDetailBody({
    required this.item,
    this.confirmLabel = '加入我的校准库',
    this.initialGrams,
  });

  @override
  State<_FoodCatalogDetailBody> createState() => _FoodCatalogDetailBodyState();
}

class _FoodCatalogDetailBodyState extends State<_FoodCatalogDetailBody> {
  static const List<int> _presetGrams = [50, 100, 150, 200, 250];
  static const List<double> _unitPresets = [0.5, 1.0, 1.5, 2.0, 3.0];
  late final List<FoodUnit> _units;
  FoodUnit? _activeUnit; // null means raw grams mode
  double _unitCount = 1.0;
  late final TextEditingController _gramsCtrl;
  double _grams = 100;

  @override
  void initState() {
    super.initState();
    _units = FoodCatalog.unitsFor(widget.item);
    final defUnit = FoodCatalog.defaultUnit(widget.item);
    if (widget.initialGrams != null) {
      _grams = widget.initialGrams!.clamp(1.0, 2000.0);
      FoodUnit? matchedUnit;
      double matchedCount = 1.0;
      for (final u in _units) {
        final c = _grams / u.grams;
        final snapped = (c * 2).round() / 2.0;
        if (snapped >= 0.5 && ((snapped * u.grams) - _grams).abs() < 1.0) {
          matchedUnit = u;
          matchedCount = snapped;
          break;
        }
      }
      _activeUnit = matchedUnit;
      _unitCount = matchedCount;
    } else if (defUnit != null) {
      _activeUnit = defUnit;
      _unitCount = 1.0;
      _grams = defUnit.grams;
    } else {
      _activeUnit = null;
      _grams = 100.0;
    }
    _gramsCtrl = TextEditingController(text: _fmt(_grams));
  }

  @override
  void dispose() {
    _gramsCtrl.dispose();
    super.dispose();
  }

  void _setGrams(double g) {
    final clamped = g.clamp(1.0, 2000.0);
    setState(() {
      _grams = clamped;
      _gramsCtrl.text = _fmt(clamped);
    });
  }

  void _selectUnit(FoodUnit? unit) {
    setState(() {
      _activeUnit = unit;
      if (unit != null) {
        final nextCount = (_grams / unit.grams).clamp(0.5, 20.0);
        // Snap gently to half-step for natural portions.
        final snapped = (nextCount * 2).round() / 2.0;
        _unitCount = snapped <= 0 ? 1.0 : snapped;
        _grams = (_unitCount * unit.grams).clamp(1.0, 2000.0);
      }
      _gramsCtrl.text = _fmt(_grams);
    });
  }

  void _setUnitCount(double c) {
    final unit = _activeUnit;
    if (unit == null) return;
    final clamped = c.clamp(0.5, 20.0);
    setState(() {
      _unitCount = clamped;
      _grams = (clamped * unit.grams).clamp(1.0, 2000.0);
      _gramsCtrl.text = _fmt(_grams);
    });
  }

  String _fmt(double v) =>
      (v - v.round()).abs() < 0.05 ? v.round().toString() : v.toStringAsFixed(1);

  void _confirm() {
    final label = FoodCatalog.formatPickAmount(
      _grams,
      unit: _activeUnit,
      count: _activeUnit != null ? _unitCount : null,
    );
    Navigator.of(context).pop((
      item: widget.item,
      grams: _grams,
      amountLabel: label,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final scaled = widget.item.scaleToGrams(_grams);
    final ratio = _grams / 100.0;
    final kj = (scaled.kcal * 4.184).round();
    final activeUnit = _activeUnit;
    final unitStep = activeUnit != null && activeUnit.grams < 25 ? 1.0 : 0.5;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.item.name,
          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: palette.ink),
        ),
        const SizedBox(height: 3),
        Text(
          '${widget.item.category} · 每 100g ${widget.item.kcal} kcal',
          style: TextStyle(fontSize: 12, color: palette.muted, fontFeatures: kTabularFigures),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '${_fmt(scaled.kcal)} kcal',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '/ $kj kJ',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: palette.muted,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '可食部 ${_fmt(_grams)}g · 钠 ${_fmt(widget.item.sodiumMg * ratio)}mg',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: widget.item.sodiumMg * ratio >= 400
                            ? palette.amberAccent
                            : palette.sub,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '蛋白质 ${_fmt(scaled.protein)} g',
                    style: TextStyle(fontSize: 12.5, color: palette.ink, fontFeatures: kTabularFigures),
                  ),
                  Text(
                    '碳水 ${_fmt(scaled.carbs)} g',
                    style: TextStyle(fontSize: 12.5, color: palette.ink, fontFeatures: kTabularFigures),
                  ),
                  Text(
                    '脂肪 ${_fmt(scaled.fat)} g',
                    style: TextStyle(fontSize: 12.5, color: palette.ink, fontFeatures: kTabularFigures),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_units.isNotEmpty) ...[
          const SizedBox(height: 14),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final u in _units) ...[
                  _unitTab(
                    palette: palette,
                    label: '${u.label} (${_fmt(u.grams)}g)',
                    selected: activeUnit?.label == u.label,
                    onTap: () => _selectUnit(u),
                  ),
                  const SizedBox(width: 6),
                ],
                _unitTab(
                  palette: palette,
                  label: '克 (g)',
                  selected: activeUnit == null,
                  onTap: () => _selectUnit(null),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (activeUnit != null) ...[
          Row(
            children: [
              _stepBtn(
                palette: palette,
                icon: Icons.remove_rounded,
                onTap: () => _setUnitCount(_unitCount - unitStep),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${_fmt(_unitCount)} ${activeUnit.label}',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    Text(
                      '≈ ${_fmt(_grams)}g 可食部',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.muted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              _stepBtn(
                palette: palette,
                icon: Icons.add_rounded,
                onTap: () => _setUnitCount(_unitCount + unitStep),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _unitPresets)
                GestureDetector(
                  onTap: () => _setUnitCount(p),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: (_unitCount - p).abs() < 0.05 ? palette.ink : palette.surface,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_fmt(p)}${activeUnit.label}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: (_unitCount - p).abs() < 0.05
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: (_unitCount - p).abs() < 0.05 ? palette.onInk : palette.sub,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ] else ...[
          Row(
            children: [
              Text('克重 (g)', style: TextStyle(fontSize: 13.5, color: palette.sub)),
              const Spacer(),
              SizedBox(
                width: 84,
                child: TextField(
                  controller: _gramsCtrl,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d{0,4}(\.\d{0,1})?$')),
                  ],
                  onChanged: (txt) {
                    final parsed = double.tryParse(txt.trim());
                    if (parsed != null && parsed > 0) {
                      setState(() => _grams = parsed.clamp(1.0, 2000.0));
                    }
                  },
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: palette.ink,
                    fontFeatures: kTabularFigures,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                    filled: true,
                    fillColor: palette.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: palette.hairline),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: palette.hairline),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: palette.ink),
                    ),
                  ),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: palette.ink,
              inactiveTrackColor: palette.hairline,
              thumbColor: palette.ink,
              overlayColor: palette.ink.withValues(alpha: 0.1),
              trackHeight: 3,
            ),
            child: Slider(
              value: _grams.clamp(10.0, 500.0),
              min: 10,
              max: 500,
              divisions: 98,
              onChanged: (v) => _setGrams((v / 5).round() * 5.0),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final g in _presetGrams)
                GestureDetector(
                  onTap: () => _setGrams(g.toDouble()),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: (_grams - g).abs() < 0.05 ? palette.ink : palette.surface,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${g}g',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: (_grams - g).abs() < 0.05 ? FontWeight.w600 : FontWeight.w400,
                        color: (_grams - g).abs() < 0.05 ? palette.onInk : palette.sub,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.sub,
                  side: BorderSide(color: palette.hairline),
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
                  backgroundColor: palette.ink,
                  foregroundColor: palette.onInk,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  widget.confirmLabel,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _unitTab({
    required DeltaPalette palette,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? palette.ink : palette.surface,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? palette.onInk : palette.sub,
            fontFeatures: kTabularFigures,
          ),
        ),
      ),
    );
  }

  Widget _stepBtn({
    required DeltaPalette palette,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.hairline),
        ),
        child: Icon(icon, size: 20, color: palette.ink),
      ),
    );
  }
}
