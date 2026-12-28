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
    final pickedDisplay = await showIosDecimalWheelPicker(
      context,
      title: '选择目标体重',
      initialValue: jinToDisplayWeight(_profile.targetWeightJin),
      minWhole: isWeightUnitKg ? 30 : 60,
      maxWhole: isWeightUnitKg ? 150 : 300,
      unit: weightUnitLabel,
    );
    if (pickedDisplay == null || !mounted) return;
    final picked = displayWeightToJin(pickedDisplay);
    if ((picked - _profile.targetWeightJin).abs() > 0.01 || !_profile.targetWeightConfirmed) {
      await _saveField(
        (cur) {
          final updated = cur.copyWith(
            targetWeightJin: picked,
            targetWeightConfirmed: true,
          );
          return updated.copyWith(
            bmrKcal: updated.estimateBmr(currentWeightJin: widget.latestWeightJin),
            sedentaryTdeeKcal: updated.estimateSedentaryTdee(currentWeightJin: widget.latestWeightJin),
          );
        },
        '已更新目标体重 ${formatWeight(picked)}',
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
    if (picked != null && mounted) {
      await _saveField(
        (cur) => cur.copyWith(
          dailyCalorieBudget: picked,
          budgetConfirmed: true,
          budgetNeedsReview: false,
        ),
        '已更新每日预算 ${formatCommaInt(picked)} kcal',
      );
    }
  }

  Future<void> _confirmCurrentBudget() async {
    final budget = _profile.dailyCalorieBudget;
    await _saveField(
      (cur) => cur.copyWith(
        dailyCalorieBudget: budget,
        budgetConfirmed: true,
        budgetNeedsReview: false,
      ),
      '已确认每日预算 ${formatCommaInt(budget)} kcal',
    );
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
          title: '饮食与运动习惯',
          label: 'AI 提问和估算时会参考这些习惯',
          initialText: _profile.preferences,
          hint: '输入作息、饮食忌口或训练偏好…',
        ),
      ),
    );
    if (next != null && next != _profile.preferences && mounted) {
      await _saveField(
        (cur) => cur.copyWith(preferences: next),
        '已保存',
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
    final palette = DeltaPalette.of(context);
    return InkWell(
      onTap: _busy ? null : onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              settingsIosIconTile(icon, iconBg),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w500,
                  color: palette.ink,
                ),
              ),
              const Spacer(),
              Text(
                valueText,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: palette.sub,
                  fontFeatures: kTabularFigures,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 19, color: palette.muted),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickExerciseBonusRatio() async {
    final currentPct = (_profile.exerciseBonusRatio * 100).round().clamp(0, 100);
    final picked = await showIosIntWheelPicker(
      context,
      title: '运动消耗折算额度',
      initialValue: currentPct,
      min: 0,
      max: 100,
      step: 5,
      unit: '%',
    );
    if (picked == null || !mounted) return;
    final nextRatio = picked / 100.0;
    if ((nextRatio - _profile.exerciseBonusRatio).abs() >= 0.005) {
      await _saveField(
        (cur) => cur.copyWith(exerciseBonusRatio: nextRatio),
        '已更新运动折算 $picked%',
      );
    }
  }

  Widget _genderRow() {
    final palette = DeltaPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      child: Row(
        children: [
          settingsIosIconTile(Icons.person_outline_rounded, palette.sub),
          const SizedBox(width: 12),
          Text(
            '性别',
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: palette.ink),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              color: palette.surface,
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
                              '已更新性别为 $g',
                            ),
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                      decoration: BoxDecoration(
                        color: _profile.gender == g ? palette.canvas : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        g,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: _profile.gender == g ? FontWeight.w600 : FontWeight.w500,
                          color: _profile.gender == g ? palette.ink : palette.sub,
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
    final palette = DeltaPalette.of(context);
    final estBmr = _profile.estimateBmr(currentWeightJin: widget.latestWeightJin);
    final estTdee = _profile.estimateSedentaryTdee(currentWeightJin: widget.latestWeightJin);
    final hasCustomMacros = _profile.proteinGoalG != null ||
        _profile.carbsGoalG != null ||
        _profile.fatGoalG != null;

    return Scaffold(
      backgroundColor: palette.backdrop,
      appBar: settingsSubPageAppBar(context, title: '个人目标与偏好'),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          if (!_profile.budgetConfirmed || !_profile.targetWeightConfirmed) ...[
            Container(
              key: const ValueKey('personal-goal-pending-banner'),
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: palette.amberSoftBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.draftBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    !_profile.budgetConfirmed && !_profile.targetWeightConfirmed
                        ? '目标体重与预算待确认'
                        : !_profile.budgetConfirmed
                            ? (_profile.budgetNeedsReview
                                ? '旧版预算待核对'
                                : '每日预算待确认')
                            : '目标体重尚未设置',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    !_profile.budgetConfirmed && !_profile.targetWeightConfirmed
                        ? '确认后才能计算剩余额度与减脂进度。'
                        : !_profile.budgetConfirmed
                            ? '当前原值 ${formatCommaInt(_profile.dailyCalorieBudget)} kcal。'
                            : '设置后可在趋势页查看目标线与差距。',
                    style: TextStyle(fontSize: 12, height: 1.4, color: palette.sub),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!_profile.budgetConfirmed)
                        FilledButton(
                          onPressed: _busy ? null : _confirmCurrentBudget,
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.primaryCtaBg,
                            foregroundColor: palette.onMainButton,
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          child: Text(
                            '确认 ${formatCommaInt(_profile.dailyCalorieBudget)} kcal',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      if (!_profile.targetWeightConfirmed)
                        OutlinedButton(
                          onPressed: _busy ? null : _pickTargetWeight,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.ink,
                            side: BorderSide(color: palette.hairline),
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          child: const Text(
                            '设置目标体重',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          settingsGroupHeader('核心指标'),
          settingsGroupedContainer(
            children: [
              _pickerItemRow(
                icon: Icons.height_rounded,
                iconBg: palette.cobaltAccent,
                label: '身高',
                valueText: '${_profile.heightCm.round()} cm',
                onTap: _pickHeight,
              ),
              Divider(height: 1, indent: 56, color: palette.hairline),
              _pickerItemRow(
                icon: Icons.monitor_weight_outlined,
                iconBg: palette.indigoAccent,
                label: '目标体重',
                valueText: _profile.targetWeightConfirmed
                    ? formatWeight(_profile.targetWeightJin)
                    : '未设置',
                onTap: _pickTargetWeight,
              ),
              Divider(height: 1, indent: 56, color: palette.hairline),
              _pickerItemRow(
                icon: Icons.local_fire_department_outlined,
                iconBg: palette.amberAccent,
                label: '每日热量预算',
                valueText: _profile.budgetConfirmed
                    ? '${formatCommaInt(_profile.dailyCalorieBudget)} kcal'
                    : '待确认（${formatCommaInt(_profile.dailyCalorieBudget)}）',
                onTap: _pickDailyBudget,
              ),
              Divider(height: 1, indent: 56, color: palette.hairline),
              _pickerItemRow(
                icon: Icons.directions_bike_rounded,
                iconBg: palette.positive,
                label: '运动消耗折算额度',
                valueText: '${(_profile.exerciseBonusRatio * 100).round()}%',
                onTap: _pickExerciseBonusRatio,
              ),
            ],
          ),

          settingsGroupHeader('基础档案'),
          settingsGroupedContainer(
            children: [
              _genderRow(),
              Divider(height: 1, indent: 56, color: palette.hairline),
              _pickerItemRow(
                icon: Icons.cake_outlined,
                iconBg: palette.sub,
                label: '年龄',
                valueText: '${_profile.age} 岁',
                onTap: _pickAge,
              ),
              Divider(height: 1, indent: 20, color: palette.hairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'BMR $estBmr · TDEE $estTdee kcal',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: palette.ink,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '按档案估算',
                            style: TextStyle(fontSize: 11.5, color: palette.muted),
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
                                    budgetConfirmed: true,
                                    budgetNeedsReview: false,
                                  ),
                                  '已采纳并确认稳健减脂预算 ${formatCommaInt(suggested)} kcal',
                                );
                              },
                        child: Text('采纳建议', style: TextStyle(fontSize: 12.5, color: palette.accent)),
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
                Expanded(
                  child: Text(
                    hasCustomMacros
                        ? '三大营养素目标'
                        : (_profile.budgetConfirmed
                            ? '三大营养素目标（自动）'
                            : '三大营养素目标（确认预算后生效）'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: palette.sub,
                    ),
                  ),
                ),
                if (hasCustomMacros)
                  GestureDetector(
                    onTap: _busy ? null : _resetAutoMacros,
                    child: Text(
                      '恢复自动',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: palette.accent,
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
                value: _profile.confirmedProteinGoalG != null
                    ? '${_profile.confirmedProteinGoalG} g'
                    : '待确认（约 ${_profile.effectiveProteinGoalG} g）',
                boldValue: _profile.confirmedProteinGoalG != null,
                placeholder: _profile.confirmedProteinGoalG == null,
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
              Divider(height: 1, indent: 20, color: palette.hairline),
              settingsReadOnlyKvRow(
                label: '碳水目标',
                value: _profile.confirmedCarbsGoalG != null
                    ? '${_profile.confirmedCarbsGoalG} g'
                    : '待确认（约 ${_profile.effectiveCarbsGoalG} g）',
                placeholder: _profile.confirmedCarbsGoalG == null,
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
              Divider(height: 1, indent: 20, color: palette.hairline),
              settingsReadOnlyKvRow(
                label: '脂肪目标',
                value: _profile.confirmedFatGoalG != null
                    ? '${_profile.confirmedFatGoalG} g'
                    : '待确认（约 ${_profile.effectiveFatGoalG} g）',
                placeholder: _profile.confirmedFatGoalG == null,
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

          settingsGroupHeader('饮食与运动习惯'),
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
                        child: Text(
                          _profile.preferences.trim().isEmpty
                              ? '填写作息、忌口或训练习惯…'
                              : _profile.preferences.trim(),
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.5,
                            color: _profile.preferences.trim().isEmpty ? palette.muted : palette.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Icon(Icons.chevron_right_rounded, size: 19, color: palette.muted),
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
    final palette = DeltaPalette.of(context);
    return Scaffold(
      backgroundColor: palette.backdrop,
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
