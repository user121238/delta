import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../data/app_db.dart';
import '../data/backup_service.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'widgets/shared_widgets.dart';

class SettingsPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final VoidCallback onChanged;
  final VoidCallback? onLockNow;
  final int refreshSignal;

  const SettingsPage({
    super.key,
    required this.db,
    required this.media,
    required this.onChanged,
    this.onLockNow,
    this.refreshSignal = 0,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  UserProfile _profile = const UserProfile();
  AiConfig _ai = const AiConfig();
  SyncConfig _sync = const SyncConfig();
  bool _hasPin = false;
  int _trashCount = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshSignal != oldWidget.refreshSignal) {
      _load();
    }
  }

  Future<void> _load() async {
    final results = await Future.wait([
      widget.db.getProfile(),
      widget.db.getAiConfig(),
      widget.db.getLocalPinHash(),
      widget.db.getSyncConfig(),
      widget.db.getDeletedEntries(limit: 100),
    ]);
    if (!mounted) return;
    final pinHash = results[2] as String?;
    final trash = results[4] as List<EntryItem>;
    setState(() {
      _profile = results[0] as UserProfile;
      _ai = results[1] as AiConfig;
      _hasPin = pinHash != null && pinHash.isNotEmpty;
      _sync = results[3] as SyncConfig;
      _trashCount = trash.length;
      _loading = false;
    });
  }

  Future<void> _pushSubPage(Widget page) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => page),
    );
    await _load();
  }

  String _syncHostSummary() {
    final raw = _sync.serverUrl.trim();
    if (raw.isEmpty) return '仅离线 zip 备份';
    final uri = Uri.tryParse(raw);
    final host = (uri != null && uri.host.isNotEmpty) ? uri.host : raw;
    return '$host · zip 备份';
  }

  @override
  Widget build(BuildContext context) {
    final hasKey = _ai.apiKey.trim().isNotEmpty;
    final aiModelTitle = _ai.model.trim().isEmpty ? '未选择模型' : _ai.model.trim();

    return Container(
      color: kBackdrop,
      child: Column(
        children: [
          // Sticky Top Header
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
            decoration: const BoxDecoration(
              color: kCanvas,
              border: Border(bottom: BorderSide(color: kHairline)),
            ),
            child: Row(
              children: [
                const Text(
                  '设置',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: kInk,
                  ),
                ),
                const Spacer(),
                if (_hasPin && widget.onLockNow != null)
                  IconButton(
                    onPressed: widget.onLockNow,
                    tooltip: '立即锁定',
                    icon: const Icon(Icons.lock_outline_rounded, size: 20, color: kSub),
                  ),
              ],
            ),
          ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: kInk, strokeWidth: 2))
                : ListView(
                    padding: const EdgeInsets.only(top: 4, bottom: 36),
                    children: [
                      _groupHeader('档案与智能'),
                      _groupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.track_changes_outlined,
                            iconBg: kCobaltAccent,
                            title: '个人目标与偏好',
                            subtitle:
                                '目标 ${_profile.targetWeightJin.toStringAsFixed(1)} 斤 · 日预算 ${_profile.dailyCalorieBudget} kcal',
                            onTap: () => _pushSubPage(
                              _PersonalGoalSubPage(
                                db: widget.db,
                                initialProfile: _profile,
                                onSaved: widget.onChanged,
                              ),
                            ),
                          ),
                          const Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.auto_awesome_outlined,
                            iconBg: kIndigoAccent,
                            title: 'AI 模型设置',
                            subtitle: aiModelTitle,
                            trailingBadge: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: hasKey ? kEmeraldAccent : kAmberAccent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  hasKey ? '已配 Key' : '未配 Key',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: hasKey ? kEmeraldAccent : kAmberAccent,
                                  ),
                                ),
                              ],
                            ),
                            onTap: () => _pushSubPage(
                              _AiModelSubPage(
                                db: widget.db,
                                initialAi: _ai,
                                onSaved: widget.onChanged,
                              ),
                            ),
                          ),
                        ],
                      ),

                      _groupHeader('数据与恢复'),
                      _groupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.cloud_sync_outlined,
                            iconBg: kEmeraldAccent,
                            title: '数据同步与备份',
                            subtitle: _syncHostSummary(),
                            onTap: () => _pushSubPage(
                              _DataSyncBackupSubPage(
                                db: widget.db,
                                media: widget.media,
                                initialSync: _sync,
                                onDataChanged: widget.onChanged,
                              ),
                            ),
                          ),
                          const Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.delete_outline_rounded,
                            iconBg: kSub,
                            title: '回收站',
                            subtitle: '最近删除的时间线记录，支持恢复',
                            trailingText: '$_trashCount 条',
                            onTap: () => _pushSubPage(
                              _TrashSubPage(
                                db: widget.db,
                                media: widget.media,
                                onDataChanged: widget.onChanged,
                              ),
                            ),
                          ),
                        ],
                      ),

                      _groupHeader('安全与隐私'),
                      _groupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.lock_outline_rounded,
                            iconBg: kInk,
                            title: '隐私锁与安全',
                            subtitle: '进入应用时验证 4 位数字 PIN 码',
                            trailingText: _hasPin ? '已开启' : '未开启',
                            onTap: () => _pushSubPage(
                              _SecuritySubPage(
                                db: widget.db,
                                initialHasPin: _hasPin,
                                onPinChanged: widget.onChanged,
                                onLockNow: widget.onLockNow,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _categoryRow({
    required IconData icon,
    required Color iconBg,
    required String title,
    required String subtitle,
    String? trailingText,
    Widget? trailingBadge,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        child: Row(
          children: [
            _iosIconTile(icon, iconBg),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w500,
                      color: kInk,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: kMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            if (trailingBadge != null) ...[
              const SizedBox(width: 8),
              trailingBadge,
            ] else if (trailingText != null) ...[
              const SizedBox(width: 8),
              Text(
                trailingText,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: kMuted,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, size: 19, color: kMuted),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Shared Settings Visual Helpers (iOS Inset Grouped Card Style)
// ═══════════════════════════════════════════════════════════════════════════

Widget _iosIconTile(IconData icon, Color bgColor) {
  return Container(
    width: 28,
    height: 28,
    decoration: BoxDecoration(
      color: bgColor,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Icon(icon, size: 16, color: Colors.white),
  );
}

Widget _groupHeader(String title) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(32, 18, 20, 7),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        color: kSub,
        letterSpacing: 0.2,
      ),
    ),
  );
}

Widget _groupedContainer({required List<Widget> children}) {
  return Container(
    margin: const EdgeInsets.symmetric(horizontal: 16),
    decoration: BoxDecoration(
      color: kCanvas,
      borderRadius: BorderRadius.circular(14),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

Widget _singleLineCell(
  String label,
  TextEditingController ctrl, {
  String? hint,
  bool boldValue = false,
  bool obscure = false,
}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
        const SizedBox(height: 4),
        TextField(
          controller: ctrl,
          obscureText: obscure,
          style: TextStyle(
            fontSize: 16,
            fontWeight: boldValue ? FontWeight.w500 : FontWeight.w400,
            color: kInk,
            fontFeatures: kTabularFigures,
          ),
          decoration: InputDecoration.collapsed(
            hintText: hint ?? '',
            hintStyle: const TextStyle(fontSize: 14.5, color: kMuted),
          ),
        ),
      ],
    ),
  );
}

Widget _navRow({
  required String title,
  required Widget trailing,
  required VoidCallback? onTap,
}) {
  return InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: const TextStyle(fontSize: 15, color: kInk)),
          trailing,
        ],
      ),
    ),
  );
}

Widget _statusBanner(String message, {bool isError = false}) {
  return Container(
    margin: const EdgeInsets.fromLTRB(20, 14, 20, 0),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: kCanvas,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: isError ? kDanger.withValues(alpha: 0.35) : kHairline),
    ),
    child: Row(
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: isError ? kDanger : kEmeraldAccent,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: TextStyle(fontSize: 12.5, color: isError ? kDanger : kInk),
          ),
        ),
      ],
    ),
  );
}

Widget _subPageBottomSaveBar({
  required bool busy,
  required VoidCallback onTap,
  String label = '保存',
}) {
  return Builder(
    builder: (ctx) {
      // Yield space to the soft keyboard while typing inside secondary setting fields.
      if (MediaQuery.viewInsetsOf(ctx).bottom > 20) {
        return const SizedBox.shrink();
      }
      return Container(
        decoration: const BoxDecoration(
          color: kCanvas,
          border: Border(top: BorderSide(color: kHairline)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: busy ? null : onTap,
                style: FilledButton.styleFrom(
                  backgroundColor: kInk,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text(
                        label,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

PreferredSizeWidget _subPageAppBar(
  BuildContext context, {
  required String title,
  List<Widget>? actions,
}) {
  return AppBar(
    backgroundColor: kCanvas,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    titleSpacing: 0,
    leading: IconButton(
      onPressed: () => Navigator.of(context).pop(),
      icon: const Icon(Icons.chevron_left_rounded, size: 26, color: kInk),
      tooltip: '返回',
    ),
    title: Text(
      title,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: kInk,
      ),
    ),
    actions: actions,
    bottom: const PreferredSize(
      preferredSize: Size.fromHeight(1),
      child: Divider(height: 1, color: kHairline),
    ),
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// Sub-Page 1: 个人目标与偏好
// ═══════════════════════════════════════════════════════════════════════════

class _PersonalGoalSubPage extends StatefulWidget {
  final AppDb db;
  final UserProfile initialProfile;
  final VoidCallback onSaved;

  const _PersonalGoalSubPage({
    required this.db,
    required this.initialProfile,
    required this.onSaved,
  });

  @override
  State<_PersonalGoalSubPage> createState() => _PersonalGoalSubPageState();
}

class _PersonalGoalSubPageState extends State<_PersonalGoalSubPage> {
  late double _heightCm;
  late double _targetWeightJin;
  late int _dailyBudgetKcal;
  late double _exerciseBonusRatio;
  late final TextEditingController _prefCtrl;
  bool _busy = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _heightCm = widget.initialProfile.heightCm;
    _targetWeightJin = widget.initialProfile.targetWeightJin;
    _dailyBudgetKcal = widget.initialProfile.dailyCalorieBudget;
    _exerciseBonusRatio = widget.initialProfile.exerciseBonusRatio;
    _prefCtrl = TextEditingController(text: widget.initialProfile.preferences);
  }

  @override
  void dispose() {
    _prefCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final current = await widget.db.getProfile();
      await widget.db.saveProfile(
        current.copyWith(
          heightCm: _heightCm,
          targetWeightJin: _targetWeightJin,
          dailyCalorieBudget: _dailyBudgetKcal,
          exerciseBonusRatio: _exerciseBonusRatio,
          preferences: _prefCtrl.text.trim(),
        ),
      );
      widget.onSaved();
      if (mounted) {
        setState(() => _statusMsg = '个人目标与偏好已保存');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickHeight() async {
    final picked = await showIosIntWheelPicker(
      context,
      title: '选择身高',
      initialValue: _heightCm.round(),
      min: 120,
      max: 220,
      step: 1,
      unit: 'cm',
    );
    if (picked != null && mounted) {
      setState(() => _heightCm = picked.toDouble());
    }
  }

  Future<void> _pickTargetWeight() async {
    final picked = await showIosDecimalWheelPicker(
      context,
      title: '选择目标体重',
      initialValue: _targetWeightJin,
      minWhole: 60,
      maxWhole: 300,
      unit: '斤',
    );
    if (picked != null && mounted) {
      setState(() => _targetWeightJin = picked);
    }
  }

  Future<void> _pickDailyBudget() async {
    final picked = await showIosIntWheelPicker(
      context,
      title: '选择每日热量预算',
      initialValue: _dailyBudgetKcal,
      min: 800,
      max: 4500,
      step: 50,
      unit: 'kcal',
    );
    if (picked != null && mounted) {
      setState(() => _dailyBudgetKcal = picked);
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
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        child: Row(
          children: [
            _iosIconTile(icon, iconBg),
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
              _iosIconTile(Icons.directions_bike_rounded, kEmeraldAccent),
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
                _exerciseRatioLabel(_exerciseBonusRatio),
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
                      onTap: () => setState(() => _exerciseBonusRatio = opt.$1),
                      borderRadius: BorderRadius.circular(8),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: (_exerciseBonusRatio - opt.$1).abs() < 0.01
                              ? kCanvas
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: (_exerciseBonusRatio - opt.$1).abs() < 0.01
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
                            fontWeight: (_exerciseBonusRatio - opt.$1).abs() < 0.01
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: (_exerciseBonusRatio - opt.$1).abs() < 0.01 ? kInk : kSub,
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: _subPageAppBar(context, title: '个人目标与偏好'),
      bottomNavigationBar: _subPageBottomSaveBar(busy: _busy, onTap: _save),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          if (_statusMsg != null) _statusBanner(_statusMsg!),
          _groupHeader('核心指标（点击滚轮选择）'),
          _groupedContainer(
            children: [
              _pickerItemRow(
                icon: Icons.height_rounded,
                iconBg: kCobaltAccent,
                label: '身高',
                valueText: '${_heightCm.round()} cm',
                onTap: _pickHeight,
              ),
              const Divider(height: 1, indent: 56, color: kHairline),
              _pickerItemRow(
                icon: Icons.monitor_weight_outlined,
                iconBg: kIndigoAccent,
                label: '目标体重',
                valueText: '${_targetWeightJin.toStringAsFixed(1)} 斤',
                onTap: _pickTargetWeight,
              ),
              const Divider(height: 1, indent: 56, color: kHairline),
              _pickerItemRow(
                icon: Icons.local_fire_department_outlined,
                iconBg: kAmberAccent,
                label: '每日热量预算',
                valueText: '${formatCommaInt(_dailyBudgetKcal)} kcal',
                onTap: _pickDailyBudget,
              ),
              const Divider(height: 1, indent: 56, color: kHairline),
              _exerciseRatioRow(),
            ],
          ),
          _groupHeader('AI 上下文偏好'),
          _groupedContainer(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '自动注入每次复盘对话与餐饮拆解',
                      style: TextStyle(fontSize: 12, color: kMuted),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _prefCtrl,
                      maxLines: 4,
                      style: const TextStyle(fontSize: 15.5, height: 1.5, color: kInk),
                      decoration: const InputDecoration.collapsed(
                        hintText: '输入作息、饮食忌口或训练偏好…',
                        hintStyle: TextStyle(color: kMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Sub-Page 2: AI 模型设置
// ═══════════════════════════════════════════════════════════════════════════

class _AiModelSubPage extends StatefulWidget {
  final AppDb db;
  final AiConfig initialAi;
  final VoidCallback onSaved;

  const _AiModelSubPage({
    required this.db,
    required this.initialAi,
    required this.onSaved,
  });

  @override
  State<_AiModelSubPage> createState() => _AiModelSubPageState();
}

class _AiModelSubPageState extends State<_AiModelSubPage> {
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _visionBaseUrlCtrl;
  late final TextEditingController _visionModelCtrl;
  late final TextEditingController _visionKeyCtrl;
  late Map<String, String> _providerKeys;
  late List<AiPreset> _customProviders;
  late List<String> _hiddenPresetIds;

  bool _obscureApiKey = true;
  bool _visionExpanded = false;
  bool _busy = false;
  bool _testingConn = false;
  bool? _connOk;
  String? _connMessage;
  String? _statusMsg;

  List<AiPreset> get _visibleDefaultPresets =>
      kAiPresets.where((p) => !_hiddenPresetIds.contains(p.id)).toList();

  @override
  void initState() {
    super.initState();
    _baseUrlCtrl = TextEditingController(text: widget.initialAi.baseUrl);
    _modelCtrl = TextEditingController(text: widget.initialAi.model);
    _apiKeyCtrl = TextEditingController(text: widget.initialAi.apiKey);
    _visionBaseUrlCtrl = TextEditingController(text: widget.initialAi.visionBaseUrl);
    _visionModelCtrl = TextEditingController(text: widget.initialAi.visionModel);
    _visionKeyCtrl = TextEditingController(text: widget.initialAi.visionApiKey);
    _providerKeys = Map<String, String>.from(widget.initialAi.providerKeys);
    _customProviders = List<AiPreset>.from(widget.initialAi.customProviders);
    _hiddenPresetIds = List<String>.from(widget.initialAi.hiddenPresetIds);
    _visionExpanded = widget.initialAi.visionModel.trim().isNotEmpty;
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    _visionBaseUrlCtrl.dispose();
    _visionModelCtrl.dispose();
    _visionKeyCtrl.dispose();
    super.dispose();
  }

  void _stashCurrentKeys() {
    final curNorm = AiConfig.normalizeEndpoint(_baseUrlCtrl.text);
    if (curNorm.isNotEmpty && _apiKeyCtrl.text.trim().isNotEmpty) {
      _providerKeys[curNorm] = _apiKeyCtrl.text.trim();
    }
    final curVNorm = AiConfig.normalizeEndpoint(_visionBaseUrlCtrl.text);
    if (curVNorm.isNotEmpty && _visionKeyCtrl.text.trim().isNotEmpty) {
      _providerKeys[curVNorm] = _visionKeyCtrl.text.trim();
    }
  }

  void _applyPreset(AiPreset preset) {
    _stashCurrentKeys();
    final nextNorm = AiConfig.normalizeEndpoint(preset.baseUrl);
    final nextVNorm = AiConfig.normalizeEndpoint(preset.visionBaseUrl);
    final nextKey =
        preset.apiKey.trim().isNotEmpty ? preset.apiKey.trim() : (_providerKeys[nextNorm] ?? '');

    setState(() {
      _baseUrlCtrl.text = preset.baseUrl;
      _modelCtrl.text = preset.model;
      _apiKeyCtrl.text = nextKey;
      _visionBaseUrlCtrl.text = preset.visionBaseUrl;
      _visionModelCtrl.text = preset.visionModel;
      _visionKeyCtrl.text = nextVNorm.isNotEmpty ? (_providerKeys[nextVNorm] ?? '') : '';
      if (preset.visionModel.isNotEmpty) _visionExpanded = true;
      _connOk = null;
      _connMessage = null;
    });
  }

  Future<void> _testConnection() async {
    if (_testingConn || _busy) return;
    setState(() {
      _testingConn = true;
      _connOk = null;
      _connMessage = '正在检测端点与鉴权…';
    });
    try {
      final res = await AiClient.testConnection(
        baseUrl: _baseUrlCtrl.text,
        apiKey: _apiKeyCtrl.text,
        model: _modelCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _testingConn = false;
        _connOk = true;
        _connMessage = res.detail;
      });
    } catch (e) {
      if (!mounted) return;
      final clean = e.toString().replaceFirst(RegExp(r'^(Exception|FormatException):\s*'), '');
      setState(() {
        _testingConn = false;
        _connOk = false;
        _connMessage = '连接失败 · $clean';
      });
    }
  }

  String _shortPresetTitle(AiPreset preset) {
    return switch (preset.id) {
      'sensenova-6.9-flash' => '商汤 · SenseNova 6.9',
      'sensenova-kimi-k3' => '商汤 · Kimi K3 + 识图',
      'zhipu-free' => '智谱 · GLM-4 + 4V',
      'deepseek-chat' => 'DeepSeek · Chat',
      _ => preset.title,
    };
  }

  bool _isPresetActive(AiPreset preset) {
    return AiConfig.normalizeEndpoint(_baseUrlCtrl.text) ==
            AiConfig.normalizeEndpoint(preset.baseUrl) &&
        _modelCtrl.text.trim() == preset.model;
  }

  bool _hasKeyForPreset(AiPreset preset) {
    if (_isPresetActive(preset)) {
      return _apiKeyCtrl.text.trim().isNotEmpty;
    }
    if (preset.apiKey.trim().isNotEmpty) return true;
    final norm = AiConfig.normalizeEndpoint(preset.baseUrl);
    return (_providerKeys[norm] ?? '').trim().isNotEmpty;
  }

  Future<void> _persistConfig({String? statusMessage}) async {
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      _stashCurrentKeys();
      final activeNorm = AiConfig.normalizeEndpoint(_baseUrlCtrl.text);
      final activeModel = _modelCtrl.text.trim();
      final activeKey = _apiKeyCtrl.text.trim();
      final updatedCustom = _customProviders.map((p) {
        if (AiConfig.normalizeEndpoint(p.baseUrl) == activeNorm &&
            p.model.trim() == activeModel &&
            activeKey.isNotEmpty) {
          return AiPreset(
            id: p.id,
            title: p.title,
            baseUrl: p.baseUrl,
            model: p.model,
            visionBaseUrl: p.visionBaseUrl,
            visionModel: p.visionModel,
            note: p.note,
            apiKey: activeKey,
          );
        }
        return p;
      }).toList();
      _customProviders = updatedCustom;
      await widget.db.saveAiConfig(
        AiConfig(
          baseUrl: _baseUrlCtrl.text.trim(),
          apiKey: activeKey,
          model: activeModel,
          visionBaseUrl: _visionBaseUrlCtrl.text.trim(),
          visionApiKey: _visionKeyCtrl.text.trim(),
          visionModel: _visionModelCtrl.text.trim(),
          providerKeys: Map<String, String>.from(_providerKeys),
          customProviders: List<AiPreset>.from(updatedCustom),
          hiddenPresetIds: List<String>.from(_hiddenPresetIds),
        ),
      );
      widget.onSaved();
      if (mounted) {
        setState(() => _statusMsg = statusMessage ?? 'AI 模型配置已保存并生效');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openCustomProviderSheet({AiPreset? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.title ?? '');
    final urlCtrl = TextEditingController(text: existing?.baseUrl ?? '');
    final modelCtrl = TextEditingController(text: existing?.model ?? '');
    final existingNorm = existing != null ? AiConfig.normalizeEndpoint(existing.baseUrl) : '';
    final keyCtrl = TextEditingController(
      text: existing != null && existing.apiKey.trim().isNotEmpty
          ? existing.apiKey
          : (existingNorm.isNotEmpty ? (_providerKeys[existingNorm] ?? '') : ''),
    );
    final visionModelCtrl = TextEditingController(text: existing?.visionModel ?? '');

    var obscureKey = true;
    String? errorMsg;

    final result = await showModalBottomSheet<AiPreset>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
            child: SingleChildScrollView(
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
                    existing == null ? '添加自定义 AI 供应商' : '编辑自定义 AI 供应商',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '兼容任意 OpenAI Chat Completions 接口与 API Key',
                    style: TextStyle(fontSize: 12.5, color: kSub),
                  ),
                  const SizedBox(height: 14),
                  if (errorMsg != null) ...[
                    Text(
                      errorMsg!,
                      style: const TextStyle(fontSize: 12.5, color: kDanger),
                    ),
                    const SizedBox(height: 10),
                  ],
                  _sheetField('供应商名称', nameCtrl, hint: '例如：硅基流动 / OpenAI / 中转站'),
                  const SizedBox(height: 10),
                  _sheetField('Base URL', urlCtrl, hint: '例如：https://api.openai.com/v1'),
                  const SizedBox(height: 10),
                  _sheetField('主模型 ID', modelCtrl, hint: '例如：gpt-4o-mini / Qwen2.5-72B'),
                  const SizedBox(height: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('API Key', style: TextStyle(fontSize: 12, color: kSub)),
                      const SizedBox(height: 5),
                      Container(
                        decoration: BoxDecoration(
                          color: kSurface,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: keyCtrl,
                                obscureText: obscureKey,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  color: kInk,
                                  fontFeatures: kTabularFigures,
                                ),
                                decoration: const InputDecoration(
                                  hintText: 'sk-...',
                                  hintStyle: TextStyle(color: kMuted),
                                  border: InputBorder.none,
                                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => setSheetState(() => obscureKey = !obscureKey),
                              icon: Icon(
                                obscureKey
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                size: 18,
                                color: kMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _sheetField('视觉模型 ID（可选）', visionModelCtrl, hint: '留空默认复用主模型'),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      onPressed: () {
                        final title = nameCtrl.text.trim();
                        final url = urlCtrl.text.trim();
                        final model = modelCtrl.text.trim();
                        if (title.isEmpty || url.isEmpty || model.isEmpty) {
                          setSheetState(() {
                            errorMsg = '请填写供应商名称、Base URL 和主模型 ID';
                          });
                          return;
                        }
                        final key = keyCtrl.text.trim();
                        final norm = AiConfig.normalizeEndpoint(url);
                        if (norm.isNotEmpty && key.isNotEmpty) {
                          _providerKeys[norm] = key;
                        }
                        final vModel = visionModelCtrl.text.trim();
                        Navigator.pop(
                          ctx,
                          AiPreset(
                            id: existing?.id ??
                                'custom_${DateTime.now().millisecondsSinceEpoch}',
                            title: title,
                            baseUrl: url,
                            model: model,
                            visionBaseUrl: vModel.isNotEmpty ? url : '',
                            visionModel: vModel,
                            note: '自定义供应商',
                            apiKey: key,
                          ),
                        );
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: kInk,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        existing == null ? '添加并启用' : '保存修改并启用',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    Future<void>.delayed(const Duration(milliseconds: 350), () {
      nameCtrl.dispose();
      urlCtrl.dispose();
      modelCtrl.dispose();
      keyCtrl.dispose();
      visionModelCtrl.dispose();
    });

    if (result == null) return;
    setState(() {
      final idx = _customProviders.indexWhere((p) => p.id == result.id);
      if (idx >= 0) {
        _customProviders[idx] = result;
      } else {
        _customProviders.add(result);
      }
    });
    _applyPreset(result);
    await _persistConfig(statusMessage: '已保存并启用「${result.title}」');
  }

  Widget _sheetField(String label, TextEditingController ctrl, {String? hint}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: kSub)),
        const SizedBox(height: 5),
        TextField(
          controller: ctrl,
          style: const TextStyle(fontSize: 14.5, color: kInk),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: kMuted, fontSize: 13.5),
            filled: true,
            fillColor: kSurface,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _deleteProvider(AiPreset preset, {required bool isCustom}) async {
    final wasActive = _isPresetActive(preset);
    final norm = AiConfig.normalizeEndpoint(preset.baseUrl);

    setState(() {
      if (isCustom) {
        _customProviders.removeWhere((p) => p.id == preset.id);
      } else if (!_hiddenPresetIds.contains(preset.id)) {
        _hiddenPresetIds.add(preset.id);
      }
      final remaining = [..._visibleDefaultPresets, ..._customProviders];
      if (wasActive) {
        if (remaining.isNotEmpty) {
          final next = remaining.first;
          final nextNorm = AiConfig.normalizeEndpoint(next.baseUrl);
          final nextVNorm = AiConfig.normalizeEndpoint(next.visionBaseUrl);
          _baseUrlCtrl.text = next.baseUrl;
          _modelCtrl.text = next.model;
          _apiKeyCtrl.text =
              next.apiKey.trim().isNotEmpty ? next.apiKey.trim() : (_providerKeys[nextNorm] ?? '');
          _visionBaseUrlCtrl.text = next.visionBaseUrl;
          _visionModelCtrl.text = next.visionModel;
          _visionKeyCtrl.text = nextVNorm.isNotEmpty ? (_providerKeys[nextVNorm] ?? '') : '';
          if (next.visionModel.isNotEmpty) _visionExpanded = true;
        } else {
          _baseUrlCtrl.clear();
          _modelCtrl.clear();
          _apiKeyCtrl.clear();
          _visionBaseUrlCtrl.clear();
          _visionModelCtrl.clear();
          _visionKeyCtrl.clear();
        }
      }
      final stillUsed = remaining.any(
        (p) => AiConfig.normalizeEndpoint(p.baseUrl) == norm,
      );
      if (!stillUsed && norm.isNotEmpty) {
        _providerKeys.remove(norm);
      }
    });
    await _persistConfig(statusMessage: '已删除供应商「${_shortPresetTitle(preset)}」');
  }

  Future<void> _confirmDeleteProvider(
    AiPreset preset, {
    required bool isCustom,
  }) async {
    final title = _shortPresetTitle(preset);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          '删除供应商？',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        content: Text(
          isCustom
              ? '确定要移除自定义供应商「$title」吗？'
              : '确定要移除默认供应商「$title」吗？后续可随时点击「恢复默认预设」找回。',
          style: const TextStyle(fontSize: 13.5, color: kSub),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: kDanger),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _deleteProvider(preset, isCustom: isCustom);
    }
  }

  Future<void> _restoreDefaultPresets() async {
    setState(() => _hiddenPresetIds.clear());
    await _persistConfig(statusMessage: '已恢复全部默认供应商');
  }

  Widget _providerRow(AiPreset preset, {required bool isCustom}) {
    final active = _isPresetActive(preset);
    final hasKey = _hasKeyForPreset(preset);
    return InkWell(
      onTap: () => _applyPreset(preset),
      onLongPress: _busy
          ? null
          : () {
              HapticFeedback.mediumImpact();
              _confirmDeleteProvider(preset, isCustom: isCustom);
            },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            _iosIconTile(
              isCustom ? Icons.tune_rounded : Icons.bolt_rounded,
              isCustom ? kEmeraldAccent : kIndigoAccent,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          _shortPresetTitle(preset),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: kInk,
                          ),
                        ),
                      ),
                      if (isCustom) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: kSurface,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            '自定义',
                            style: TextStyle(fontSize: 10.5, color: kSub),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${preset.model} · ${hasKey ? '已配 Key' : '未配 Key'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: hasKey ? kMuted : kAmberAccent,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            if (isCustom)
              IconButton(
                onPressed: () => _openCustomProviderSheet(existing: preset),
                tooltip: '编辑',
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.edit_outlined, size: 17, color: kSub),
              ),
            SizedBox(
              width: 24,
              child: active
                  ? const Icon(Icons.check_rounded, size: 19, color: kCobaltAccent)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleDefaults = _visibleDefaultPresets;
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: _subPageAppBar(context, title: 'AI 模型设置'),
      bottomNavigationBar: _subPageBottomSaveBar(busy: _busy, onTap: _persistConfig),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          if (_statusMsg != null) _statusBanner(_statusMsg!),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 18, 20, 7),
            child: Row(
              children: [
                const Text(
                  '供应商与预设',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: kSub,
                    letterSpacing: 0.2,
                  ),
                ),
                const Spacer(),
                if (_hiddenPresetIds.isNotEmpty)
                  GestureDetector(
                    onTap: _busy ? null : _restoreDefaultPresets,
                    child: const Text(
                      '恢复默认预设',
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
          _groupedContainer(
            children: [
              for (final preset in visibleDefaults) ...[
                _providerRow(preset, isCustom: false),
                const Divider(height: 1, indent: 56, color: kHairline),
              ],
              for (final custom in _customProviders) ...[
                _providerRow(custom, isCustom: true),
                const Divider(height: 1, indent: 56, color: kHairline),
              ],
              InkWell(
                onTap: _busy ? null : () => _openCustomProviderSheet(),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                  child: Row(
                    children: [
                      _iosIconTile(Icons.add_rounded, kCobaltAccent),
                      const SizedBox(width: 12),
                      const Text(
                        '添加自定义供应商与 Key',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: kCobaltAccent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          _groupHeader('当前启用配置'),
          _groupedContainer(
            children: [
              _singleLineCell('主端点 BaseURL', _baseUrlCtrl),
              const Divider(height: 1, indent: 16, color: kHairline),
              _singleLineCell('主模型 ID', _modelCtrl, boldValue: true),
              const Divider(height: 1, indent: 16, color: kHairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('主 API Key', style: TextStyle(fontSize: 12, color: kMuted)),
                          const SizedBox(height: 4),
                          TextField(
                            controller: _apiKeyCtrl,
                            obscureText: _obscureApiKey,
                            style: const TextStyle(
                              fontSize: 16,
                              color: kInk,
                              fontFeatures: kTabularFigures,
                            ),
                            decoration: const InputDecoration.collapsed(
                              hintText: 'sk-...',
                              hintStyle: TextStyle(color: kMuted),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(() => _obscureApiKey = !_obscureApiKey),
                      icon: Icon(
                        _obscureApiKey
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                        color: kMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, indent: 16, color: kHairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
                child: Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _testingConn
                            ? kAmberAccent
                            : _connOk == null
                                ? kMuted
                                : (_connOk! ? kEmeraldAccent : kDanger),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _connMessage ?? '尚未测试连通性',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: _connOk == false ? kDanger : kSub,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: (_testingConn || _busy) ? null : _testConnection,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kInk,
                        side: const BorderSide(color: kHairline),
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: Text(
                        _testingConn ? '测试中…' : '测试连接',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          _groupHeader('视觉识图独立路由'),
          _groupedContainer(
            children: [
              InkWell(
                onTap: () => setState(() => _visionExpanded = !_visionExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '视觉模型独立路由（留空默认复用）',
                        style: TextStyle(fontSize: 14.5, color: kInk),
                      ),
                      AnimatedRotation(
                        turns: _visionExpanded ? 0.5 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        child: const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: kSub),
                      ),
                    ],
                  ),
                ),
              ),
              if (_visionExpanded)
                Container(
                  color: kSurface.withValues(alpha: 0.55),
                  child: Column(
                    children: [
                      const Divider(height: 1, indent: 16, color: kHairline),
                      _singleLineCell('视觉模型 ID', _visionModelCtrl,
                          hint: '例如 sensenova-6.9-flash'),
                      const Divider(height: 1, indent: 16, color: kHairline),
                      _singleLineCell('视觉端点 Endpoint', _visionBaseUrlCtrl,
                          hint: '留空复用主端点'),
                      const Divider(height: 1, indent: 16, color: kHairline),
                      _singleLineCell('视觉 API Key', _visionKeyCtrl,
                          hint: '留空自动复用对应 Key', obscure: true),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Sub-Page 3: 数据同步与备份
// ═══════════════════════════════════════════════════════════════════════════

class _DataSyncBackupSubPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final SyncConfig initialSync;
  final VoidCallback onDataChanged;

  const _DataSyncBackupSubPage({
    required this.db,
    required this.media,
    required this.initialSync,
    required this.onDataChanged,
  });

  @override
  State<_DataSyncBackupSubPage> createState() => _DataSyncBackupSubPageState();
}

class _DataSyncBackupSubPageState extends State<_DataSyncBackupSubPage> {
  late final TextEditingController _serverUrlCtrl;
  late final TextEditingController _serverPinCtrl;
  late String _lastSyncAt;
  bool _serverConfigExpanded = true;
  bool _busy = false;
  String? _statusMsg;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _serverUrlCtrl = TextEditingController(text: widget.initialSync.serverUrl);
    _serverPinCtrl = TextEditingController(text: widget.initialSync.pin);
    _lastSyncAt = widget.initialSync.lastSyncAt;
  }

  @override
  void dispose() {
    _serverUrlCtrl.dispose();
    _serverPinCtrl.dispose();
    super.dispose();
  }

  String _serverHostLabel() {
    final raw = _serverUrlCtrl.text.trim();
    if (raw.isEmpty) return '未配置';
    final uri = Uri.tryParse(raw);
    if (uri != null && uri.host.isNotEmpty) return uri.host;
    return raw;
  }

  Future<void> _saveServerConfig() async {
    setState(() {
      _busy = true;
      _statusMsg = null;
      _statusIsError = false;
    });
    try {
      await widget.db.saveSyncConfig(
        SyncConfig(
          serverUrl: _serverUrlCtrl.text.trim(),
          pin: _serverPinCtrl.text.trim(),
          lastSyncAt: _lastSyncAt,
        ),
      );
      widget.onDataChanged();
      if (mounted) {
        setState(() => _statusMsg = '同步服务器配置已保存');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncServer({required bool pull}) async {
    setState(() {
      _busy = true;
      _statusIsError = false;
      _statusMsg = pull ? '正在从 PBEM00 拉取并合并…' : '正在打包上传至 PBEM00 合并…';
    });
    try {
      final url = _serverUrlCtrl.text.trim();
      final pin = _serverPinCtrl.text.trim();
      if (pull) {
        final res = await BackupService.pullFromServer(
          serverUrl: url,
          pin: pin,
          db: widget.db,
          media: widget.media,
        );
        _lastSyncAt = AppDb.nowSqlStamp();
        await widget.db.saveSyncConfig(
          SyncConfig(serverUrl: url, pin: pin, lastSyncAt: _lastSyncAt),
        );
        widget.onDataChanged();
        if (mounted) {
          setState(() => _statusMsg =
              '已从服务器合并：新增 ${res.importedEntries} 条记录、${res.importedMessages} 条对话、${res.importedMediaFiles} 张图');
        }
      } else {
        final res = await BackupService.pushToServer(
          serverUrl: url,
          pin: pin,
          db: widget.db,
          media: widget.media,
        );
        _lastSyncAt = AppDb.nowSqlStamp();
        await widget.db.saveSyncConfig(
          SyncConfig(serverUrl: url, pin: pin, lastSyncAt: _lastSyncAt),
        );
        widget.onDataChanged();
        if (mounted) {
          setState(() => _statusMsg =
              '已推送至家庭服务器：新增 ${res['importedEntries'] ?? 0} 条记录、${res['importedMediaFiles'] ?? 0} 张图');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusIsError = true;
          _statusMsg = '同步失败: $e';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openExportModeSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
              const Text(
                '导出离线备份 (.zip)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kInk),
              ),
              const SizedBox(height: 4),
              const Text(
                '可按需决定是否在备份中打包 AI 供应商与 API Key',
                style: TextStyle(fontSize: 12, color: kSub),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _exportZip(includeAiConfig: false);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: kInk,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text(
                    '仅导出记录与图片（不含 AI 密钥）',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _exportZip(includeAiConfig: true);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kInk,
                    side: const BorderSide(color: kHairline),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text(
                    '含 AI 配置与密钥一并导出',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _exportZip({required bool includeAiConfig}) async {
    setState(() {
      _busy = true;
      _statusIsError = false;
      _statusMsg = includeAiConfig
          ? '正在打包完整备份（含图片与 AI 配置）…'
          : '正在打包离线备份（含图片，不含 AI 密钥）…';
    });
    try {
      final zipBytes = await BackupService.exportZipBytes(
        widget.db,
        widget.media,
        includeAiConfig: includeAiConfig,
      );
      final tempDir = await getTemporaryDirectory();
      final name = 'delta-backup-${localTodayIso().replaceAll('-', '')}.zip';
      final outFile = File(p.join(tempDir.path, name));
      await outFile.writeAsBytes(zipBytes, flush: true);

      await SharePlus.instance.share(
        ShareParams(files: [XFile(outFile.path)], text: 'Delta 轻迹备份'),
      );
      if (mounted) {
        setState(() => _statusMsg = '已生成 $name（${(zipBytes.length / 1024).round()} KB）');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusIsError = true;
          _statusMsg = '导出失败: $e';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openImportModeSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
              const Text('导入离线备份（.zip / .json）',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kInk)),
              const SizedBox(height: 4),
              const Text('兼容桌面版、Docker Web 版与手机端相互迁移',
                  style: TextStyle(fontSize: 12, color: kSub)),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _importBackup(replaceExisting: false);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: kInk,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('增量合并导入（推荐）',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _importBackup(replaceExisting: true);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kDanger,
                    side: const BorderSide(color: kHairline),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('整库覆盖恢复（替换现有数据）',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _importBackup({required bool replaceExisting}) async {
    if (replaceExisting) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('整库覆盖恢复？', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          content: const Text(
            '覆盖导入会清空本机现有记录并替换为备份文件中的数据，确认继续？',
            style: TextStyle(fontSize: 13, color: kSub),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: kDanger),
              child: const Text('确认覆盖'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    setState(() {
      _busy = true;
      _statusIsError = false;
      _statusMsg = '等待选择 .zip 或 .json 备份文件…';
    });
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['zip', 'json'],
      );
      if (picked == null) {
        if (mounted) setState(() => _statusMsg = null);
        return;
      }
      final bytes = await picked.readAsBytes();

      final res = await BackupService.importBackupBytes(
        bytes: bytes,
        fileName: picked.name,
        db: widget.db,
        media: widget.media,
        replaceExisting: replaceExisting,
      );
      widget.onDataChanged();
      if (mounted) {
        final aiMsg = res.aiConfigImported
            ? '，含 AI 配置（新增 ${res.importedAiProviders} 项）'
            : '';
        setState(() => _statusMsg =
            '导入完成：新增 ${res.importedEntries} 条记录、${res.importedMessages} 条对话、${res.importedMediaFiles} 张图$aiMsg'
            '${res.skippedDuplicates > 0 ? '（跳过重复 ${res.skippedDuplicates} 条）' : ''}');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusIsError = true;
          _statusMsg = '导入失败: $e';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: _subPageAppBar(context, title: '数据同步与备份'),
      bottomNavigationBar: _subPageBottomSaveBar(
        busy: _busy,
        onTap: _saveServerConfig,
        label: '保存服务器地址',
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 36),
        children: [
          if (_statusMsg != null) _statusBanner(_statusMsg!, isError: _statusIsError),
          _groupHeader('PBEM00 家庭服务器'),
          _groupedContainer(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: () => setState(() => _serverConfigExpanded = !_serverConfigExpanded),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '服务器端点',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: kInk,
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  color: kEmeraldAccent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '${_serverHostLabel()} · 就绪',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: kEmeraldAccent,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (_serverConfigExpanded) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _serverUrlCtrl,
                              style: const TextStyle(
                                fontSize: 13,
                                color: kInk,
                                fontFeatures: kTabularFigures,
                              ),
                              decoration: InputDecoration(
                                labelText: '服务器地址',
                                labelStyle: const TextStyle(fontSize: 11.5, color: kMuted),
                                isDense: true,
                                filled: true,
                                fillColor: kSurface,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _serverPinCtrl,
                              obscureText: true,
                              style: const TextStyle(fontSize: 13, color: kInk),
                              decoration: InputDecoration(
                                labelText: '访问 PIN',
                                labelStyle: const TextStyle(fontSize: 11.5, color: kMuted),
                                isDense: true,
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
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _busy ? null : () => _syncServer(pull: true),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: kInk,
                              side: const BorderSide(color: kHairline),
                              minimumSize: const Size(0, 42),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('拉取合并',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: _busy ? null : () => _syncServer(pull: false),
                            style: FilledButton.styleFrom(
                              backgroundColor: kInk,
                              minimumSize: const Size(0, 42),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('推送服务器',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                          ),
                        ),
                      ],
                    ),
                    if (_lastSyncAt.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        '上次同步：$_lastSyncAt',
                        style: const TextStyle(
                          fontSize: 11,
                          color: kMuted,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          _groupHeader('本地离线备份 (.zip / .json)'),
          _groupedContainer(
            children: [
              _navRow(
                title: '导出 .zip 离线备份',
                trailing: const Icon(Icons.download_outlined, size: 18, color: kMuted),
                onTap: _busy ? null : _openExportModeSheet,
              ),
              const Divider(height: 1, indent: 16, color: kHairline),
              _navRow(
                title: '合并 / 覆盖导入',
                trailing: const Icon(Icons.upload_file_outlined, size: 18, color: kMuted),
                onTap: _busy ? null : _openImportModeSheet,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Sub-Page 4: 最近删除（回收站）
// ═══════════════════════════════════════════════════════════════════════════

class _TrashSubPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final VoidCallback onDataChanged;

  const _TrashSubPage({
    required this.db,
    required this.media,
    required this.onDataChanged,
  });

  @override
  State<_TrashSubPage> createState() => _TrashSubPageState();
}

class _TrashSubPageState extends State<_TrashSubPage> {
  List<EntryItem> _items = const [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await widget.db.getDeletedEntries(limit: 200);
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空回收站？', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        content: Text(
          '将彻底删除全部 ${_items.length} 条记录及其未被引用的本地图片，不可恢复。',
          style: const TextStyle(fontSize: 13, color: kSub),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: kDanger),
            child: const Text('彻底清空'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      for (final item in _items) {
        await widget.db.purgeEntry(item.id);
      }
      widget.media.cleanupOrphanFiles(
        await widget.db.getAllReferencedMediaUrls(),
      );
      widget.onDataChanged();
      await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _kindLabel(String kind) => switch (kind) {
        EntryKinds.meal => '饮食',
        EntryKinds.workout => '运动',
        EntryKinds.weight => '体重',
        _ => '随记',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: _subPageAppBar(
        context,
        title: '回收站 (${_items.length})',
        actions: [
          if (_items.isNotEmpty)
            TextButton(
              onPressed: _busy ? null : _clearAll,
              child: const Text(
                '清空',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: kDanger),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kInk, strokeWidth: 2))
          : _items.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.delete_outline_rounded, size: 36, color: kMuted),
                      SizedBox(height: 10),
                      Text(
                        '回收站为空',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: kSub),
                      ),
                      SizedBox(height: 4),
                      Text(
                        '在时间线删除的记录会暂存在这里',
                        style: TextStyle(fontSize: 12.5, color: kMuted),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final item = _items[idx];
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: kCanvas,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.summary,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: kInk,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${item.occurredDate} · ${_kindLabel(item.kind)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: kMuted,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          setState(() => _busy = true);
                                          try {
                                            await widget.db.restoreEntry(item.id);
                                            widget.onDataChanged();
                                            await _reload();
                                          } finally {
                                            if (mounted) setState(() => _busy = false);
                                          }
                                        },
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: kInk,
                                    backgroundColor: kSurface,
                                    side: const BorderSide(color: kHairline),
                                    minimumSize: const Size(0, 40),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('恢复记录', style: TextStyle(fontSize: 13)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton(
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          setState(() => _busy = true);
                                          try {
                                            await widget.db.purgeEntry(item.id);
                                            widget.media.cleanupOrphanFiles(
                                              await widget.db.getAllReferencedMediaUrls(),
                                            );
                                            widget.onDataChanged();
                                            await _reload();
                                          } finally {
                                            if (mounted) setState(() => _busy = false);
                                          }
                                        },
                                  style: FilledButton.styleFrom(
                                    backgroundColor: kDanger,
                                    minimumSize: const Size(0, 40),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('彻底删除', style: TextStyle(fontSize: 13)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Sub-Page 5: 隐私锁与安全
// ═══════════════════════════════════════════════════════════════════════════

class _SecuritySubPage extends StatefulWidget {
  final AppDb db;
  final bool initialHasPin;
  final VoidCallback onPinChanged;
  final VoidCallback? onLockNow;

  const _SecuritySubPage({
    required this.db,
    required this.initialHasPin,
    required this.onPinChanged,
    this.onLockNow,
  });

  @override
  State<_SecuritySubPage> createState() => _SecuritySubPageState();
}

class _SecuritySubPageState extends State<_SecuritySubPage> {
  late bool _hasPin;
  bool _busy = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _hasPin = widget.initialHasPin;
  }

  Future<void> _promptSetPin({String title = '设置本机隐私锁 PIN'}) async {
    final ctrl = TextEditingController();
    final savedPin = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            hintText: '输入 4 位数字密码',
            filled: true,
            fillColor: kSurface,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: FilledButton.styleFrom(backgroundColor: kInk),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    // Dispose after the dialog exit transition finishes so rebuilding frames never hit a disposed controller.
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
    if (savedPin != null && savedPin.isNotEmpty) {
      setState(() => _busy = true);
      try {
        await widget.db.saveLocalPin(savedPin);
        widget.onPinChanged();
        if (mounted) {
          setState(() {
            _hasPin = true;
            _statusMsg = '本机 PIN 隐私锁已更新';
          });
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _togglePin(bool nextVal) async {
    if (!nextVal) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('关闭本机 PIN 隐私锁？',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
          content: const Text('关闭后进入应用将不再验证密码。', style: TextStyle(fontSize: 13, color: kSub)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: kInk),
              child: const Text('确认关闭'),
            ),
          ],
        ),
      );
      if (ok == true) {
        setState(() => _busy = true);
        try {
          await widget.db.saveLocalPin('');
          widget.onPinChanged();
          if (mounted) {
            setState(() {
              _hasPin = false;
              _statusMsg = '已关闭本机 PIN 隐私锁';
            });
          }
        } finally {
          if (mounted) setState(() => _busy = false);
        }
      }
      return;
    }
    await _promptSetPin();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: _subPageAppBar(context, title: '隐私锁与安全'),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          if (_statusMsg != null) _statusBanner(_statusMsg!),
          _groupHeader('应用访问保护'),
          _groupedContainer(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
                child: Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('本机隐私锁 (PIN)', style: TextStyle(fontSize: 15, color: kInk)),
                          SizedBox(height: 2),
                          Text('进入应用时验证 4 位数字密码',
                              style: TextStyle(fontSize: 13, color: kMuted)),
                        ],
                      ),
                    ),
                    CupertinoSwitch(
                      value: _hasPin,
                      activeTrackColor: kInk,
                      onChanged: _busy ? null : _togglePin,
                    ),
                  ],
                ),
              ),
              if (_hasPin) ...[
                const Divider(height: 1, color: kHairline),
                _navRow(
                  title: '修改 PIN 密码',
                  trailing: const Icon(Icons.chevron_right_rounded, size: 18, color: kMuted),
                  onTap: _busy ? null : () => _promptSetPin(title: '修改 PIN 密码'),
                ),
                if (widget.onLockNow != null) ...[
                  const Divider(height: 1, color: kHairline),
                  _navRow(
                    title: '立即锁定应用',
                    trailing: const Icon(Icons.lock_outline_rounded, size: 18, color: kSub),
                    onTap: _busy
                        ? null
                        : () {
                            Navigator.of(context).pop();
                            widget.onLockNow?.call();
                          },
                  ),
                ],
              ],
            ],
          ),
        ],
      ),
    );
  }
}
