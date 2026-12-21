import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';
import 'settings_shared.dart';

class PersonalGoalSubPage extends StatefulWidget {
  final AppDb db;
  final UserProfile initialProfile;
  final double? latestWeightJin;
  final VoidCallback onSaved;

  const PersonalGoalSubPage({
    super.key,
    required this.db,
    required this.initialProfile,
    this.latestWeightJin,
    required this.onSaved,
  });

  @override
  State<PersonalGoalSubPage> createState() => _PersonalGoalSubPageState();
}

class _PersonalGoalSubPageState extends State<PersonalGoalSubPage> {
  late UserProfile _profile;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile;
  }

  Future<void> _saveField(
    UserProfile Function(UserProfile current) transform,
    String toastMessage,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final current = await widget.db.getProfile();
      final next = transform(current);
      await widget.db.saveProfile(next);
      widget.onSaved();
      if (mounted) {
        setState(() => _profile = next);
        showAppToast(context, toastMessage);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickHeight() async {
    final picked = await showIosIntWheelPicker(
      context,
      title: '选择身高',
      initialValue: _profile.heightCm.round(),
      min: 120,
      max: 220,
      step: 1,
      unit: 'cm',
    );
    if (picked != null && picked.toDouble() != _profile.heightCm && mounted) {
      await _saveField(
        (cur) {
          final updated = cur.copyWith(heightCm: picked.toDouble());
          return updated.copyWith(
            bmrKcal: updated.estimateBmr(currentWeightJin: widget.latestWeightJin),
            sedentaryTdeeKcal: updated.estimateSedentaryTdee(currentWeightJin: widget.latestWeightJin),
          );
        },
        '已更新身高 $picked cm',
      );
    }
  }

  Future<void> _pickAge() async {
    final picked = await showIosIntWheelPicker(
      context,
      title: '选择年龄',
      initialValue: _profile.age,
      min: 14,
      max: 90,
      step: 1,
      unit: '岁',
    );
    if (picked != null && picked != _profile.age && mounted) {
      await _saveField(
        (cur) {
          final updated = cur.copyWith(age: picked);
          return updated.copyWith(
            bmrKcal: updated.estimateBmr(currentWeightJin: widget.latestWeightJin),
            sedentaryTdeeKcal: updated.estimateSedentaryTdee(currentWeightJin: widget.latestWeightJin),
          );
        },
        '已更新年龄 $picked 岁',
      );
    }
  }

  Future<void> _pickTargetWeight() async {
    final picked = await showIosDecimalWheelPicker(
      context,
      title: '选择目标体重',
      initialValue: _profile.targetWeightJin,
      minWhole: 60,
      maxWhole: 300,
      unit: '斤',
    );
    if (picked != null && picked != _profile.targetWeightJin && mounted) {
      await _saveField(
        (cur) {
          final updated = cur.copyWith(targetWeightJin: picked);
          return updated.copyWith(
            bmrKcal: updated.estimateBmr(currentWeightJin: widget.latestWeightJin),
            sedentaryTdeeKcal: updated.estimateSedentaryTdee(currentWeightJin: widget.latestWeightJin),
          );
        },
        '已更新目标体重 ${picked.toStringAsFixed(1)} 斤',
      );
    }
  }

  Future<void> _pickDailyBudget() async {
    final picked = await showIosIntWheelPicker(
      context,
      title: '选择每日热量预算',
      initialValue: _profile.dailyCalorieBudget,
      min: 800,
      max: 4500,
      step: 50,
      unit: 'kcal',
    );
    if (picked != null && picked != _profile.dailyCalorieBudget && mounted) {
      await _saveField(
        (cur) => cur.copyWith(dailyCalorieBudget: picked),
        '已更新每日预算 ${formatCommaInt(picked)} kcal',
      );
    }
  }

  Future<void> _pickMacroGoal({
    required String title,
    required int current,
    required int min,
    required int max,
    required UserProfile Function(UserProfile cur, int val) apply,
  }) async {
    final picked = await showIosIntWheelPicker(
      context,
      title: title,
      initialValue: current,
      min: min,
      max: max,
      step: 5,
      unit: 'g',
    );
    if (picked != null && picked != current && mounted) {
      await _saveField(
        (cur) => apply(cur, picked),
        '已更新$title $picked g',
      );
    }
  }

  Future<void> _resetAutoMacros() async {
    await _saveField(
      (cur) => cur.copyWith(
        clearProteinGoal: true,
        clearCarbsGoal: true,
        clearFatGoal: true,
      ),
      '已恢复按每日预算自动推导三大营养素',
    );
  }

  Future<void> _editPreferences() async {
    final next = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => _TextEditSubPage(
          title: '编辑 AI 上下文偏好',
          label: '自动注入每次复盘对话与餐饮拆解',
          initialText: _profile.preferences,
          hint: '输入作息、饮食忌口或训练偏好…',
        ),
      ),
    );
    if (next != null && next != _profile.preferences && mounted) {
      await _saveField(
        (cur) => cur.copyWith(preferences: next),
        'AI 上下文偏好已保存',
      );
    }
  }

  Widget _pickerItemRow({
    required IconData icon,
    required Color iconBg,
    required String label,
    required String valueText,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: _busy ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        child: Row(
          children: [
            settingsIosIconTile(icon, iconBg),
            const SizedBox(width: 12),
            Text(
              label,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w500,
                color: kInk,
              ),
            ),
            const Spacer(),
            Text(
              valueText,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: kSub,
                fontFeatures: kTabularFigures,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, size: 19, color: kMuted),
          ],
        ),
      ),
    );
  }

  String _exerciseRatioLabel(double ratio) {
    if (ratio <= 0.05) return '0% 不吃回';
    if ((ratio - 0.5).abs() <= 0.05) return '50% 稳健';
    if (ratio >= 0.95) return '100% 全吃回';
    return '${(ratio * 100).round()}%';
  }

  Widget _exerciseRatioRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              settingsIosIconTile(Icons.directions_bike_rounded, kEmeraldAccent),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  '运动消耗折算额度',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    color: kInk,
                  ),
                ),
              ),
              Text(
                _exerciseRatioLabel(_profile.exerciseBonusRatio),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: kCobaltAccent,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                for (final opt in const [
                  (0.0, '0% 不吃回'),
                  (0.5, '50% 稳健'),
                  (1.0, '100% 全吃回'),
                ])
                  Expanded(
                    child: InkWell(
                      onTap: _busy
                          ? null
                          : () {
                              if ((_profile.exerciseBonusRatio - opt.$1).abs() >= 0.01) {
                                _saveField(
                                  (cur) => cur.copyWith(exerciseBonusRatio: opt.$1),
                                  '已切换运动折算：${opt.$2}',
                                );
                              }
                            },
                      borderRadius: BorderRadius.circular(8),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: (_profile.exerciseBonusRatio - opt.$1).abs() < 0.01
                              ? kCanvas
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: (_profile.exerciseBonusRatio - opt.$1).abs() < 0.01
                              ? const [
                                  BoxShadow(
                                    color: Color(0x14000000),
                                    blurRadius: 3,
                                    offset: Offset(0, 1),
                                  ),
                                ]
                              : null,
                        ),
                        child: Text(
                          opt.$2,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: (_profile.exerciseBonusRatio - opt.$1).abs() < 0.01
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: (_profile.exerciseBonusRatio - opt.$1).abs() < 0.01
                                ? kInk
                                : kSub,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _genderRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      child: Row(
        children: [
          settingsIosIconTile(Icons.person_outline_rounded, kSub),
          const SizedBox(width: 12),
          const Text(
            '性别',
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: kInk),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final g in const ['男', '女'])
                  InkWell(
                    onTap: _busy || _profile.gender == g
                        ? null
                        : () => _saveField(
                              (cur) {
                                final updated = cur.copyWith(gender: g);
                                return updated.copyWith(
                                  bmrKcal: updated.estimateBmr(
                                    currentWeightJin: widget.latestWeightJin,
                                  ),
                                  sedentaryTdeeKcal: updated.estimateSedentaryTdee(
                                    currentWeightJin: widget.latestWeightJin,
                                  ),
                                );
                              },
                              '已更新性别为 $g 并重新估算代谢',
                            ),
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                      decoration: BoxDecoration(
                        color: _profile.gender == g ? kCanvas : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        g,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: _profile.gender == g ? FontWeight.w600 : FontWeight.w500,
                          color: _profile.gender == g ? kInk : kSub,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final estBmr = _profile.estimateBmr(currentWeightJin: widget.latestWeightJin);
    final estTdee = _profile.estimateSedentaryTdee(currentWeightJin: widget.latestWeightJin);
    final hasCustomMacros = _profile.proteinGoalG != null ||
        _profile.carbsGoalG != null ||
        _profile.fatGoalG != null;

    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsSubPageAppBar(context, title: '个人目标与偏好'),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          settingsGroupHeader('核心指标（选定即保存）'),
          settingsGroupedContainer(
            children: [
              _pickerItemRow(
                icon: Icons.height_rounded,
                iconBg: kCobaltAccent,
                label: '身高',
                valueText: '${_profile.heightCm.round()} cm',
                onTap: _pickHeight,
              ),
              const Divider(height: 1, indent: 56, color: kHairline),
              _pickerItemRow(
                icon: Icons.monitor_weight_outlined,
                iconBg: kIndigoAccent,
                label: '目标体重',
                valueText: '${_profile.targetWeightJin.toStringAsFixed(1)} 斤',
                onTap: _pickTargetWeight,
              ),
              const Divider(height: 1, indent: 56, color: kHairline),
              _pickerItemRow(
                icon: Icons.local_fire_department_outlined,
                iconBg: kAmberAccent,
                label: '每日热量预算',
                valueText: '${formatCommaInt(_profile.dailyCalorieBudget)} kcal',
                onTap: _pickDailyBudget,
              ),
              const Divider(height: 1, indent: 56, color: kHairline),
              _exerciseRatioRow(),
            ],
          ),

          settingsGroupHeader('基础档案与代谢参考'),
          settingsGroupedContainer(
            children: [
              _genderRow(),
              const Divider(height: 1, indent: 56, color: kHairline),
              _pickerItemRow(
                icon: Icons.cake_outlined,
                iconBg: kSub,
                label: '年龄',
                valueText: '${_profile.age} 岁',
                onTap: _pickAge,
              ),
              const Divider(height: 1, indent: 20, color: kHairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '参考 BMR $estBmr · 久坐 TDEE $estTdee kcal',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: kInk,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            '基于 Mifflin-St Jeor 公式推算，已自动注入 AI 复盘',
                            style: TextStyle(fontSize: 11.5, color: kMuted),
                          ),
                        ],
                      ),
                    ),
                    if ((_profile.dailyCalorieBudget - (estTdee - 300).clamp(1200, 3000)).abs() >= 50)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () {
                                final suggested = (((estTdee - 300).clamp(1200, 3000)) / 50).round() * 50;
                                _saveField(
                                  (cur) => cur.copyWith(
                                    bmrKcal: estBmr,
                                    sedentaryTdeeKcal: estTdee,
                                    dailyCalorieBudget: suggested,
                                  ),
                                  '已采纳稳健减脂预算 ${formatCommaInt(suggested)} kcal',
                                );
                              },
                        child: const Text('采纳建议', style: TextStyle(fontSize: 12.5, color: kCobaltAccent)),
                      ),
                  ],
                ),
              ),
            ],
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(32, 18, 20, 7),
            child: Row(
              children: [
                Text(
                  hasCustomMacros ? '三大营养素目标（自定义）' : '三大营养素目标（随预算自动推导）',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: kSub,
                  ),
                ),
                const Spacer(),
                if (hasCustomMacros)
                  GestureDetector(
                    onTap: _busy ? null : _resetAutoMacros,
                    child: const Text(
                      '恢复自动',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: kCobaltAccent,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          settingsGroupedContainer(
            children: [
              settingsReadOnlyKvRow(
                label: '蛋白质目标',
                value: '${_profile.effectiveProteinGoalG} g',
                boldValue: true,
                onTap: _busy
                    ? null
                    : () => _pickMacroGoal(
                          title: '蛋白质日目标',
                          current: _profile.effectiveProteinGoalG,
                          min: 40,
                          max: 300,
                          apply: (cur, v) => cur.copyWith(proteinGoalG: v),
                        ),
              ),
              const Divider(height: 1, indent: 20, color: kHairline),
              settingsReadOnlyKvRow(
                label: '碳水目标',
                value: '${_profile.effectiveCarbsGoalG} g',
                onTap: _busy
                    ? null
                    : () => _pickMacroGoal(
                          title: '碳水日目标',
                          current: _profile.effectiveCarbsGoalG,
                          min: 50,
                          max: 500,
                          apply: (cur, v) => cur.copyWith(carbsGoalG: v),
                        ),
              ),
              const Divider(height: 1, indent: 20, color: kHairline),
              settingsReadOnlyKvRow(
                label: '脂肪目标',
                value: '${_profile.effectiveFatGoalG} g',
                onTap: _busy
                    ? null
                    : () => _pickMacroGoal(
                          title: '脂肪日目标',
                          current: _profile.effectiveFatGoalG,
                          min: 20,
                          max: 180,
                          apply: (cur, v) => cur.copyWith(fatGoalG: v),
                        ),
              ),
            ],
          ),

          settingsGroupHeader('AI 上下文偏好'),
          settingsGroupedContainer(
            children: [
              InkWell(
                onTap: _busy ? null : _editPreferences,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '自动注入每次复盘对话与餐饮拆解',
                              style: TextStyle(fontSize: 12, color: kMuted),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _profile.preferences.trim().isEmpty
                                  ? '点击填写作息、饮食忌口或训练偏好…'
                                  : _profile.preferences.trim(),
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.5,
                                color: _profile.preferences.trim().isEmpty ? kMuted : kInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Padding(
                        padding: EdgeInsets.only(top: 16),
                        child: Icon(Icons.chevron_right_rounded, size: 19, color: kMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TextEditSubPage extends StatefulWidget {
  final String title;
  final String label;
  final String initialText;
  final String hint;

  const _TextEditSubPage({
    required this.title,
    required this.label,
    required this.initialText,
    required this.hint,
  });

  @override
  State<_TextEditSubPage> createState() => _TextEditSubPageState();
}

class _TextEditSubPageState extends State<_TextEditSubPage> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsEditSubPageAppBar(
        context,
        title: widget.title,
        busy: false,
        onSave: () => Navigator.of(context).pop(_ctrl.text.trim()),
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 14, bottom: 36),
        children: [
          settingsGroupedContainer(
            children: [
              settingsSingleLineCell(
                widget.label,
                _ctrl,
                hint: widget.hint,
                maxLines: 6,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
