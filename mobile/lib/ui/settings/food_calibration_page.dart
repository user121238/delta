import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';
import 'food_catalog_page.dart';
import 'settings_shared.dart';

/// Prompts the user once after 3 consecutive identical corrections to the same
/// food + brand/spec + portion. Returns true only when explicitly confirmed.
Future<bool> showCalibrationSuggestionDialog({
  required BuildContext context,
  required String name,
  String brandOrSpec = '',
  required String portion,
  required int kcal,
  double? proteinG,
  double? carbsG,
  double? fatG,
}) async {
  String fmtMacro(String label, double? v) =>
      v == null ? '$label 待补充' : '$label ${formatQtyNumber(v)}g';
  final specLine = [
    if (brandOrSpec.trim().isNotEmpty) brandOrSpec.trim(),
    portion.trim().isEmpty ? '1份' : portion.trim(),
  ].join(' · ');
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('以后都按这个数值记录吗？'),
      content: Text(
        '你已连续 3 次将「$name」${specLine.isNotEmpty ? '（$specLine）' : ''}修正为：\n'
        '$kcal kcal\n'
        '${fmtMacro('蛋白', proteinG)} · ${fmtMacro('碳水', carbsG)} · ${fmtMacro('脂肪', fatG)}\n\n'
        '仅对相同品牌与规格生效，不会修改历史记录。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('暂不记住'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('确认保存'),
        ),
      ],
    ),
  );
  return res ?? false;
}

/// Shared lightweight bottom sheet for adding/editing a calibrated food item.
/// Returns saved item metadata or `null` if cancelled.
Future<({CalibratedFood saved, bool updatedExisting})?> showCalibrateFoodSheet({
  required BuildContext context,
  required AppDb db,
  CalibratedFood? initialFood,
  String? prefillName,
  String? prefillBrandOrSpec,
  String? prefillPortion,
  double? prefillKcal,
  double? prefillProtein,
  double? prefillCarbs,
  double? prefillFat,
  String? prefillSource,
  String? prefillNote,
}) {
  return showModalBottomSheet<({CalibratedFood saved, bool updatedExisting})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kCanvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _CalibrateFoodSheet(
      db: db,
      initialFood: initialFood,
      prefillName: prefillName,
      prefillBrandOrSpec: prefillBrandOrSpec,
      prefillPortion: prefillPortion,
      prefillKcal: prefillKcal,
      prefillProtein: prefillProtein,
      prefillCarbs: prefillCarbs,
      prefillFat: prefillFat,
      prefillSource: prefillSource,
      prefillNote: prefillNote,
    ),
  );
}

class _CalibrateFoodSheet extends StatefulWidget {
  final AppDb db;
  final CalibratedFood? initialFood;
  final String? prefillName;
  final String? prefillBrandOrSpec;
  final String? prefillPortion;
  final double? prefillKcal;
  final double? prefillProtein;
  final double? prefillCarbs;
  final double? prefillFat;
  final String? prefillSource;
  final String? prefillNote;

  const _CalibrateFoodSheet({
    required this.db,
    this.initialFood,
    this.prefillName,
    this.prefillBrandOrSpec,
    this.prefillPortion,
    this.prefillKcal,
    this.prefillProtein,
    this.prefillCarbs,
    this.prefillFat,
    this.prefillSource,
    this.prefillNote,
  });

  @override
  State<_CalibrateFoodSheet> createState() => _CalibrateFoodSheetState();
}

class _CalibrateFoodSheetState extends State<_CalibrateFoodSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _brandCtrl;
  late final TextEditingController _portionCtrl;
  late final TextEditingController _kcalCtrl;
  late final TextEditingController _proteinCtrl;
  late final TextEditingController _carbsCtrl;
  late final TextEditingController _fatCtrl;
  late final TextEditingController _noteCtrl;
  late String _source;
  bool _saving = false;
  String? _error;

  String _fmtNum(double? v, {bool known = true}) {
    if (!known || v == null) return '';
    return (v - v.round()).abs() < 0.05 ? v.round().toString() : v.toStringAsFixed(1);
  }

  @override
  void initState() {
    super.initState();
    final f = widget.initialFood;
    _nameCtrl = TextEditingController(text: f?.name ?? widget.prefillName ?? '');
    _brandCtrl = TextEditingController(text: f?.brandOrSpec ?? widget.prefillBrandOrSpec ?? '');
    _portionCtrl = TextEditingController(text: f?.portion ?? widget.prefillPortion ?? '1份');
    _kcalCtrl = TextEditingController(text: _fmtNum(f?.kcal ?? widget.prefillKcal));
    _proteinCtrl = TextEditingController(
      text: f != null ? _fmtNum(f.protein, known: f.proteinKnown) : _fmtNum(widget.prefillProtein),
    );
    _carbsCtrl = TextEditingController(
      text: f != null ? _fmtNum(f.carbs, known: f.carbsKnown) : _fmtNum(widget.prefillCarbs),
    );
    _fatCtrl = TextEditingController(
      text: f != null ? _fmtNum(f.fat, known: f.fatKnown) : _fmtNum(widget.prefillFat),
    );
    _noteCtrl = TextEditingController(text: f?.note ?? widget.prefillNote ?? '');
    _source = FoodSourceLabels.normalize(
      f?.source ?? widget.prefillSource,
      fallback: FoodSourceLabels.personalCalibration,
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _brandCtrl.dispose();
    _portionCtrl.dispose();
    _kcalCtrl.dispose();
    _proteinCtrl.dispose();
    _carbsCtrl.dispose();
    _fatCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    final portion = _portionCtrl.text.trim().isEmpty ? '1份' : _portionCtrl.text.trim();
    final kcal = double.tryParse(_kcalCtrl.text.trim());
    if (name.isEmpty) {
      setState(() => _error = '请填写食物名称');
      return;
    }
    if (kcal == null || kcal < 0) {
      setState(() => _error = '请填写有效的热量数值');
      return;
    }
    double? parseOpt(TextEditingController ctrl) {
      final t = ctrl.text.trim();
      if (t.isEmpty) return null;
      final v = double.tryParse(t);
      return (v != null && v.isFinite && v >= 0) ? v : null;
    }
    final pVal = parseOpt(_proteinCtrl);
    final cVal = parseOpt(_carbsCtrl);
    final fVal = parseOpt(_fatCtrl);

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await widget.db.upsertCalibratedFood(
        CalibratedFood(
          id: widget.initialFood?.id ?? '',
          name: name,
          brandOrSpec: _brandCtrl.text.trim(),
          portion: portion,
          kcal: kcal,
          protein: pVal ?? 0,
          carbs: cVal ?? 0,
          fat: fVal ?? 0,
          proteinKnown: pVal != null,
          carbsKnown: cVal != null,
          fatKnown: fVal != null,
          source: _source,
          note: _noteCtrl.text.trim(),
          updatedAt: DateTime.now().toIso8601String(),
        ),
        mergeByNamePortion: true,
      );
      if (mounted) Navigator.pop(context, res);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '保存失败: $e';
        });
      }
    }
  }

  Widget _fieldBox(
    String label,
    TextEditingController ctrl, {
    String? hint,
    bool numeric = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: kMuted)),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          style: TextStyle(
            fontSize: 14.5,
            color: kInk,
            fontFeatures: numeric ? kTabularFigures : null,
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: TextStyle(fontSize: 13.5, color: kMuted),
            filled: true,
            fillColor: kSurface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: kHairline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: kHairline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: kInk),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final isEdit = widget.initialFood != null;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 18 + bottomInset),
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
              isEdit ? '编辑食物校准基准' : '存为食物热量校准',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: kInk),
            ),
            const SizedBox(height: 4),
            Text(
              'AI 拆解或重算出现同名/相近食物时，将优先按此基准换算',
              style: TextStyle(
                fontFamily: kProseFontFamily,
                fontFamilyFallback: kProseFontFallback,
                fontSize: 12,
                color: kMuted,
              ),
            ),
            const SizedBox(height: 14),
            _fieldBox('食物名称', _nameCtrl, hint: '如：纯牛奶 / 食堂琵琶腿'),
            const SizedBox(height: 10),
            _fieldBox('品牌或规格（区分同名不同款）', _brandCtrl, hint: '如：天润浓缩 / 低脂 250ml'),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _fieldBox('标准份量', _portionCtrl, hint: '如：1盒 200g')),
                const SizedBox(width: 10),
                Expanded(child: _fieldBox('热量 (kcal)', _kcalCtrl, hint: '0', numeric: true)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _fieldBox('蛋白 (g)', _proteinCtrl, hint: '留空待补充', numeric: true)),
                const SizedBox(width: 8),
                Expanded(child: _fieldBox('碳水 (g)', _carbsCtrl, hint: '留空待补充', numeric: true)),
                const SizedBox(width: 8),
                Expanded(child: _fieldBox('脂肪 (g)', _fatCtrl, hint: '留空待补充', numeric: true)),
              ],
            ),
            const SizedBox(height: 10),
            Text('数据来源', style: TextStyle(fontSize: 12, color: kMuted)),
            const SizedBox(height: 5),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final src in const [
                  FoodSourceLabels.personalCalibration,
                  FoodSourceLabels.packaging,
                  FoodSourceLabels.manual,
                  FoodSourceLabels.offlineReference,
                ])
                  ChoiceChip(
                    label: Text(src, style: const TextStyle(fontSize: 11.5)),
                    selected: _source == src,
                    onSelected: (_) => setState(() => _source = src),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            _fieldBox('备注（可选）', _noteCtrl, hint: '如：家里常备 / 公司食堂'),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(fontSize: 12.5, color: kDanger)),
            ],
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: Text('取消', style: TextStyle(fontSize: 13.5, color: kSub)),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: kInk,
                    foregroundColor: kOnInk,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(
                    isEdit ? '保存修改' : '保存校准',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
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

class FoodCalibrationSubPage extends StatefulWidget {
  final AppDb db;
  final VoidCallback onChanged;

  const FoodCalibrationSubPage({
    super.key,
    required this.db,
    required this.onChanged,
  });

  @override
  State<FoodCalibrationSubPage> createState() => _FoodCalibrationSubPageState();
}

class _FoodCalibrationSubPageState extends State<FoodCalibrationSubPage> {
  final _searchCtrl = TextEditingController();
  List<CalibratedFood> _foods = const [];
  bool _loading = true;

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
    final list = await widget.db.listCalibratedFoods();
    if (!mounted) return;
    setState(() {
      _foods = list;
      _loading = false;
    });
  }

  Future<void> _openEditor([CalibratedFood? existing]) async {
    final res = await showCalibrateFoodSheet(
      context: context,
      db: widget.db,
      initialFood: existing,
    );
    if (res == null || !mounted) return;
    await _load();
    widget.onChanged();
    if (mounted) {
      showAppToast(
        context,
        res.updatedExisting ? '已更新校准基准「${res.saved.name}」' : '已加入食物热量校准库',
      );
    }
  }

  Future<void> _deleteWithUndo(CalibratedFood food) async {
    setState(() => _foods.removeWhere((f) => f.id == food.id));
    await widget.db.deleteCalibratedFood(food.id);
    await _load();
    widget.onChanged();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '已移除「${food.name}」',
              style: TextStyle(fontSize: 13, color: kOnInk),
            ),
            backgroundColor: kInk,
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: '撤销',
              textColor: kSelectedSubAccent,
              onPressed: () async {
                await widget.db.upsertCalibratedFood(food, mergeByNamePortion: false);
                await _load();
                widget.onChanged();
              },
            ),
          ),
        );
    }
  }

  String _fmtNum(double v) =>
      (v - v.round()).abs() < 0.05 ? v.round().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? _foods
        : _foods
            .where((f) =>
                f.name.toLowerCase().contains(q) ||
                f.brandOrSpec.toLowerCase().contains(q) ||
                f.portion.toLowerCase().contains(q) ||
                f.source.toLowerCase().contains(q) ||
                f.note.toLowerCase().contains(q))
            .toList();

    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsSubPageAppBar(
        context,
        title: '食物热量校准库',
        actions: [
          IconButton(
            onPressed: () => _openEditor(),
            tooltip: '新增校准食物',
            icon: Icon(Icons.add_rounded, size: 22, color: kInk),
          ),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: kInk, strokeWidth: 2))
          : ListView(
              padding: const EdgeInsets.only(top: 12, bottom: 36),
              children: [
                settingsGroupedContainer(
                  children: [
                    settingsNavRow(
                      title: '食物热量参考表',
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '内置 · 每 100g',
                            style: TextStyle(fontSize: 13, color: kMuted),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.chevron_right_rounded, size: 18, color: kMuted),
                        ],
                      ),
                      onTap: () async {
                        await Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => FoodCatalogSubPage(
                              db: widget.db,
                              onCalibrated: () {
                                _load();
                                widget.onChanged();
                              },
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_foods.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(fontSize: 14.5, color: kInk),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '搜索食物名、份量或备注…',
                        hintStyle: TextStyle(fontSize: 14, color: kMuted),
                        prefixIcon: Icon(Icons.search_rounded, size: 19, color: kMuted),
                        suffixIcon: q.isNotEmpty
                            ? IconButton(
                                icon: Icon(Icons.close_rounded, size: 17, color: kMuted),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: kCanvas,
                        contentPadding: const EdgeInsets.symmetric(vertical: 11),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 48, 24, 0),
                    child: Column(
                      children: [
                        Icon(Icons.bookmark_border_rounded, size: 32, color: kMuted),
                        const SizedBox(height: 10),
                        Text(
                          _foods.isEmpty ? '暂无校准食物' : '没有匹配的校准记录',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: kSub),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _foods.isEmpty
                              ? '点右上角 + 新增，或在饮食详情页一键「存为校准」'
                              : '换个关键词试试',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: kProseFontFamily,
                            fontFamilyFallback: kProseFontFallback,
                            fontSize: 13,
                            color: kMuted,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  settingsGroupHeader('已保存的食物（${filtered.length}）'),
                  settingsGroupedContainer(
                    children: [
                      for (var i = 0; i < filtered.length; i++) ...[
                        if (i > 0) Divider(height: 1, indent: 16, color: kHairline),
                        Dismissible(
                          key: ValueKey('cal_food_${filtered[i].id}'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            color: kDanger,
                            child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                          ),
                          onDismissed: (_) => _deleteWithUndo(filtered[i]),
                          child: InkWell(
                            onTap: () => _openEditor(filtered[i]),
                            onLongPress: () => _deleteWithUndo(filtered[i]),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          filtered[i].displayLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w500,
                                            color: kInk,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '${FoodSourceLabels.normalize(filtered[i].source)} · '
                                          '蛋白 ${filtered[i].proteinKnown ? '${_fmtNum(filtered[i].protein)}g' : '待补充'} · '
                                          '碳水 ${filtered[i].carbsKnown ? '${_fmtNum(filtered[i].carbs)}g' : '待补充'} · '
                                          '脂肪 ${filtered[i].fatKnown ? '${_fmtNum(filtered[i].fat)}g' : '待补充'}'
                                          '${filtered[i].note.isNotEmpty ? ' · ${filtered[i].note}' : ''}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: kMuted,
                                            fontFeatures: kTabularFigures,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    '${_fmtNum(filtered[i].kcal)} kcal',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: kInk,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                  child: Text(
                    '常吃的食物存这里，AI 估算热量时会优先按你的数字来算。',
                    style: TextStyle(
                      fontFamily: kProseFontFamily,
                      fontFamilyFallback: kProseFontFallback,
                      fontSize: 12,
                      height: 1.55,
                      color: kMuted,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
