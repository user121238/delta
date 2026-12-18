part of 'settings_page.dart';

typedef _AiEndpointResult = ({
  String baseUrl,
  String model,
  String apiKey,
  String visionBaseUrl,
  String visionModel,
  String visionKey,
});

typedef _ServerConfigResult = ({String url, String pin});

// ═══════════════════════════════════════════════════════════════════════════
// Sub-Page 1: 个人目标与偏好（即选即存 + 长文本独立编辑页）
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
  late String _preferences;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _heightCm = widget.initialProfile.heightCm;
    _targetWeightJin = widget.initialProfile.targetWeightJin;
    _dailyBudgetKcal = widget.initialProfile.dailyCalorieBudget;
    _exerciseBonusRatio = widget.initialProfile.exerciseBonusRatio;
    _preferences = widget.initialProfile.preferences;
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
        setState(() {
          _heightCm = next.heightCm;
          _targetWeightJin = next.targetWeightJin;
          _dailyBudgetKcal = next.dailyCalorieBudget;
          _exerciseBonusRatio = next.exerciseBonusRatio;
          _preferences = next.preferences;
        });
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
      initialValue: _heightCm.round(),
      min: 120,
      max: 220,
      step: 1,
      unit: 'cm',
    );
    if (picked != null && picked.toDouble() != _heightCm && mounted) {
      await _saveField(
        (cur) => cur.copyWith(heightCm: picked.toDouble()),
        '已更新身高 $picked cm',
      );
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
    if (picked != null && picked != _targetWeightJin && mounted) {
      await _saveField(
        (cur) => cur.copyWith(targetWeightJin: picked),
        '已更新目标体重 ${picked.toStringAsFixed(1)} 斤',
      );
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
    if (picked != null && picked != _dailyBudgetKcal && mounted) {
      await _saveField(
        (cur) => cur.copyWith(dailyCalorieBudget: picked),
        '已更新每日预算 ${formatCommaInt(picked)} kcal',
      );
    }
  }

  Future<void> _editPreferences() async {
    final next = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => _TextEditSubPage(
          title: '编辑 AI 上下文偏好',
          label: '自动注入每次复盘对话与餐饮拆解',
          initialText: _preferences,
          hint: '输入作息、饮食忌口或训练偏好…',
        ),
      ),
    );
    if (next != null && next != _preferences && mounted) {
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
                      onTap: _busy
                          ? null
                          : () {
                              if ((_exerciseBonusRatio - opt.$1).abs() >= 0.01) {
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
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          _groupHeader('核心指标（选定即保存）'),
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
                              _preferences.trim().isEmpty
                                  ? '点击填写作息、饮食忌口或训练偏好…'
                                  : _preferences.trim(),
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.5,
                                color: _preferences.trim().isEmpty ? kMuted : kInk,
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
      appBar: _editSubPageAppBar(
        context,
        title: widget.title,
        busy: false,
        onSave: () => Navigator.of(context).pop(_ctrl.text.trim()),
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 14, bottom: 36),
        children: [
          _groupedContainer(
            children: [
              _singleLineCell(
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

// ═══════════════════════════════════════════════════════════════════════════
// Sub-Page 2: AI 模型设置（预设即点即存 + 独立 Push 编辑页）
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
  late String _baseUrl;
  late String _model;
  late String _apiKey;
  late String _visionBaseUrl;
  late String _visionModel;
  late String _visionKey;
  late Map<String, String> _providerKeys;
  late List<AiPreset> _customProviders;
  late List<String> _hiddenPresetIds;

  bool _busy = false;
  bool _testingConn = false;
  bool? _connOk;
  String? _connMessage;

  List<AiPreset> get _visibleDefaultPresets =>
      kAiPresets.where((p) => !_hiddenPresetIds.contains(p.id)).toList();

  @override
  void initState() {
    super.initState();
    _baseUrl = widget.initialAi.baseUrl;
    _model = widget.initialAi.model;
    _apiKey = widget.initialAi.apiKey;
    _visionBaseUrl = widget.initialAi.visionBaseUrl;
    _visionModel = widget.initialAi.visionModel;
    _visionKey = widget.initialAi.visionApiKey;
    _providerKeys = Map<String, String>.from(widget.initialAi.providerKeys);
    _customProviders = List<AiPreset>.from(widget.initialAi.customProviders);
    _hiddenPresetIds = List<String>.from(widget.initialAi.hiddenPresetIds);
  }

  void _stashCurrentKeys() {
    final curNorm = AiConfig.normalizeEndpoint(_baseUrl);
    if (curNorm.isNotEmpty && _apiKey.trim().isNotEmpty) {
      _providerKeys[curNorm] = _apiKey.trim();
    }
    final curVNorm = AiConfig.normalizeEndpoint(_visionBaseUrl);
    if (curVNorm.isNotEmpty && _visionKey.trim().isNotEmpty) {
      _providerKeys[curVNorm] = _visionKey.trim();
    }
  }

  Future<void> _selectAndSavePreset(AiPreset preset) async {
    if (_busy) return;
    _stashCurrentKeys();
    final nextNorm = AiConfig.normalizeEndpoint(preset.baseUrl);
    final nextVNorm = AiConfig.normalizeEndpoint(preset.visionBaseUrl);
    final nextKey =
        preset.apiKey.trim().isNotEmpty ? preset.apiKey.trim() : (_providerKeys[nextNorm] ?? '');

    setState(() {
      _baseUrl = preset.baseUrl;
      _model = preset.model;
      _apiKey = nextKey;
      _visionBaseUrl = preset.visionBaseUrl;
      _visionModel = preset.visionModel;
      _visionKey = nextVNorm.isNotEmpty ? (_providerKeys[nextVNorm] ?? '') : '';
      _connOk = null;
      _connMessage = null;
    });
    await _persistConfig(statusMessage: '已切换至「${_shortPresetTitle(preset)}」');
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
        baseUrl: _baseUrl,
        apiKey: _apiKey,
        model: _model,
      );
      if (!mounted) return;
      setState(() {
        _testingConn = false;
        _connOk = true;
        _connMessage = res.detail;
      });
      showAppToast(context, res.detail);
    } catch (e) {
      if (!mounted) return;
      final clean = e.toString().replaceFirst(RegExp(r'^(Exception|FormatException):\s*'), '');
      setState(() {
        _testingConn = false;
        _connOk = false;
        _connMessage = '连接失败 · $clean';
      });
      showAppToast(context, '连接失败 · $clean', isError: true);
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
    return AiConfig.normalizeEndpoint(_baseUrl) ==
            AiConfig.normalizeEndpoint(preset.baseUrl) &&
        _model.trim() == preset.model;
  }

  bool _hasKeyForPreset(AiPreset preset) {
    if (_isPresetActive(preset)) {
      return _apiKey.trim().isNotEmpty;
    }
    if (preset.apiKey.trim().isNotEmpty) return true;
    final norm = AiConfig.normalizeEndpoint(preset.baseUrl);
    return (_providerKeys[norm] ?? '').trim().isNotEmpty;
  }

  Future<void> _persistConfig({String? statusMessage}) async {
    setState(() => _busy = true);
    try {
      _stashCurrentKeys();
      final activeNorm = AiConfig.normalizeEndpoint(_baseUrl);
      final activeModel = _model.trim();
      final activeKey = _apiKey.trim();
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
          baseUrl: _baseUrl.trim(),
          apiKey: activeKey,
          model: activeModel,
          visionBaseUrl: _visionBaseUrl.trim(),
          visionApiKey: _visionKey.trim(),
          visionModel: _visionModel.trim(),
          providerKeys: Map<String, String>.from(_providerKeys),
          customProviders: List<AiPreset>.from(updatedCustom),
          hiddenPresetIds: List<String>.from(_hiddenPresetIds),
        ),
      );
      widget.onSaved();
      if (mounted) {
        showAppToast(context, statusMessage ?? 'AI 模型配置已保存并生效');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openProviderEditPage({AiPreset? existing}) async {
    final existingNorm = existing != null ? AiConfig.normalizeEndpoint(existing.baseUrl) : '';
    final initialKey = existing != null && existing.apiKey.trim().isNotEmpty
        ? existing.apiKey
        : (existingNorm.isNotEmpty ? (_providerKeys[existingNorm] ?? '') : '');

    final result = await Navigator.of(context).push<AiPreset>(
      MaterialPageRoute(
        builder: (_) => _ProviderEditSubPage(
          existing: existing,
          initialKey: initialKey,
        ),
      ),
    );
    if (result == null || !mounted) return;

    final norm = AiConfig.normalizeEndpoint(result.baseUrl);
    if (norm.isNotEmpty && result.apiKey.trim().isNotEmpty) {
      _providerKeys[norm] = result.apiKey.trim();
    }
    setState(() {
      final idx = _customProviders.indexWhere((p) => p.id == result.id);
      if (idx >= 0) {
        _customProviders[idx] = result;
      } else {
        _customProviders.add(result);
      }
      _baseUrl = result.baseUrl;
      _model = result.model;
      _apiKey = result.apiKey;
      _visionBaseUrl = result.visionBaseUrl;
      _visionModel = result.visionModel;
      _visionKey = '';
      _connOk = null;
      _connMessage = null;
    });
    await _persistConfig(statusMessage: '已保存并启用「${result.title}」');
  }

  Future<void> _openEndpointEditPage() async {
    final result = await Navigator.of(context).push<_AiEndpointResult>(
      MaterialPageRoute(
        builder: (_) => _AiEndpointEditSubPage(
          baseUrl: _baseUrl,
          model: _model,
          apiKey: _apiKey,
          visionBaseUrl: _visionBaseUrl,
          visionModel: _visionModel,
          visionKey: _visionKey,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _baseUrl = result.baseUrl;
      _model = result.model;
      _apiKey = result.apiKey;
      _visionBaseUrl = result.visionBaseUrl;
      _visionModel = result.visionModel;
      _visionKey = result.visionKey;
      _connOk = null;
      _connMessage = null;
    });
    await _persistConfig(statusMessage: 'AI 模型配置已保存并生效');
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
          _baseUrl = next.baseUrl;
          _model = next.model;
          _apiKey =
              next.apiKey.trim().isNotEmpty ? next.apiKey.trim() : (_providerKeys[nextNorm] ?? '');
          _visionBaseUrl = next.visionBaseUrl;
          _visionModel = next.visionModel;
          _visionKey = nextVNorm.isNotEmpty ? (_providerKeys[nextVNorm] ?? '') : '';
        } else {
          _baseUrl = '';
          _model = '';
          _apiKey = '';
          _visionBaseUrl = '';
          _visionModel = '';
          _visionKey = '';
        }
        _connOk = null;
        _connMessage = null;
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
    final iconColor = isCustom
        ? kIndigoAccent
        : switch (preset.id) {
            'sensenova-6.9-flash' => kInk,
            'sensenova-kimi-k3' => kCobaltAccent,
            'zhipu-free' => kEmeraldAccent,
            _ => kAmberAccent,
          };

    return InkWell(
      onTap: _busy ? null : () => _selectAndSavePreset(preset),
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
              isCustom ? Icons.tune_rounded : Icons.hub_outlined,
              iconColor,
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
                onPressed: _busy ? null : () => _openProviderEditPage(existing: preset),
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
    final visionSummary = _visionModel.trim().isEmpty
        ? (_visionBaseUrl.trim().isEmpty ? '复用主模型' : '复用主模型 · ${_visionBaseUrl.trim()}')
        : _visionModel.trim();

    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: _subPageAppBar(context, title: 'AI 模型设置'),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 18, 20, 7),
            child: Row(
              children: [
                const Text(
                  '供应商与预设（点选即切换）',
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
                onTap: _busy ? null : () => _openProviderEditPage(),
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
          _groupHeader('当前启用配置（点击进入编辑页）'),
          _groupedContainer(
            children: [
              _readOnlyKvRow(
                label: '主端点 URL',
                value: _baseUrl.trim().isEmpty ? '未配置' : _baseUrl.trim(),
                placeholder: _baseUrl.trim().isEmpty,
                onTap: _busy ? null : _openEndpointEditPage,
              ),
              const Divider(height: 1, indent: 20, color: kHairline),
              _readOnlyKvRow(
                label: '主模型 ID',
                value: _model.trim().isEmpty ? '未配置' : _model.trim(),
                boldValue: true,
                placeholder: _model.trim().isEmpty,
                onTap: _busy ? null : _openEndpointEditPage,
              ),
              const Divider(height: 1, indent: 20, color: kHairline),
              _readOnlyKvRow(
                label: '主 API Key',
                value: _maskSecret(_apiKey),
                placeholder: _apiKey.trim().isEmpty,
                onTap: _busy ? null : _openEndpointEditPage,
              ),
              const Divider(height: 1, indent: 20, color: kHairline),
              _readOnlyKvRow(
                label: '视觉识图路由',
                value: visionSummary,
                placeholder: _visionModel.trim().isEmpty,
                onTap: _busy ? null : _openEndpointEditPage,
              ),
              const Divider(height: 1, indent: 20, color: kHairline),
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
        ],
      ),
    );
  }
}

class _ProviderEditSubPage extends StatefulWidget {
  final AiPreset? existing;
  final String initialKey;

  const _ProviderEditSubPage({
    this.existing,
    required this.initialKey,
  });

  @override
  State<_ProviderEditSubPage> createState() => _ProviderEditSubPageState();
}

class _ProviderEditSubPageState extends State<_ProviderEditSubPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _keyCtrl;
  late final TextEditingController _visionModelCtrl;
  bool _obscureKey = true;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.title ?? '');
    _urlCtrl = TextEditingController(text: widget.existing?.baseUrl ?? '');
    _modelCtrl = TextEditingController(text: widget.existing?.model ?? '');
    _keyCtrl = TextEditingController(text: widget.initialKey);
    _visionModelCtrl = TextEditingController(text: widget.existing?.visionModel ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _modelCtrl.dispose();
    _keyCtrl.dispose();
    _visionModelCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final title = _nameCtrl.text.trim();
    final url = _urlCtrl.text.trim();
    final model = _modelCtrl.text.trim();
    if (title.isEmpty || url.isEmpty || model.isEmpty) {
      showAppToast(context, '请填写供应商名称、Base URL 和主模型 ID', isError: true);
      return;
    }
    final vModel = _visionModelCtrl.text.trim();
    Navigator.of(context).pop(
      AiPreset(
        id: widget.existing?.id ?? 'custom_${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        baseUrl: url,
        model: model,
        visionBaseUrl: vModel.isNotEmpty ? url : '',
        visionModel: vModel,
        note: '自定义供应商',
        apiKey: _keyCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: _editSubPageAppBar(
        context,
        title: widget.existing == null ? '添加自定义供应商' : '编辑自定义供应商',
        busy: false,
        onSave: _save,
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 14, bottom: 36),
        children: [
          _groupedContainer(
            children: [
              _singleLineCell('供应商名称', _nameCtrl, hint: '例如：硅基流动 / OpenAI / 中转站'),
              const Divider(height: 1, indent: 16, color: kHairline),
              _singleLineCell('Base URL', _urlCtrl, hint: '例如：https://api.openai.com/v1'),
              const Divider(height: 1, indent: 16, color: kHairline),
              _singleLineCell(
                '主模型 ID',
                _modelCtrl,
                hint: '例如：gpt-4o-mini / Qwen2.5-72B',
                boldValue: true,
              ),
              const Divider(height: 1, indent: 16, color: kHairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('API Key', style: TextStyle(fontSize: 12, color: kMuted)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _keyCtrl,
                            obscureText: _obscureKey,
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
                      onPressed: () => setState(() => _obscureKey = !_obscureKey),
                      icon: Icon(
                        _obscureKey ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        size: 18,
                        color: kMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, indent: 16, color: kHairline),
              _singleLineCell('视觉模型 ID（可选）', _visionModelCtrl, hint: '留空默认复用主模型'),
            ],
          ),
        ],
      ),
    );
  }
}

class _AiEndpointEditSubPage extends StatefulWidget {
  final String baseUrl;
  final String model;
  final String apiKey;
  final String visionBaseUrl;
  final String visionModel;
  final String visionKey;

  const _AiEndpointEditSubPage({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    required this.visionBaseUrl,
    required this.visionModel,
    required this.visionKey,
  });

  @override
  State<_AiEndpointEditSubPage> createState() => _AiEndpointEditSubPageState();
}

class _AiEndpointEditSubPageState extends State<_AiEndpointEditSubPage> {
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _visionBaseUrlCtrl;
  late final TextEditingController _visionModelCtrl;
  late final TextEditingController _visionKeyCtrl;
  bool _obscureKey = true;

  @override
  void initState() {
    super.initState();
    _baseUrlCtrl = TextEditingController(text: widget.baseUrl);
    _modelCtrl = TextEditingController(text: widget.model);
    _apiKeyCtrl = TextEditingController(text: widget.apiKey);
    _visionBaseUrlCtrl = TextEditingController(text: widget.visionBaseUrl);
    _visionModelCtrl = TextEditingController(text: widget.visionModel);
    _visionKeyCtrl = TextEditingController(text: widget.visionKey);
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

  void _save() {
    Navigator.of(context).pop<_AiEndpointResult>((
      baseUrl: _baseUrlCtrl.text.trim(),
      model: _modelCtrl.text.trim(),
      apiKey: _apiKeyCtrl.text.trim(),
      visionBaseUrl: _visionBaseUrlCtrl.text.trim(),
      visionModel: _visionModelCtrl.text.trim(),
      visionKey: _visionKeyCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: _editSubPageAppBar(
        context,
        title: '编辑当前端点配置',
        busy: false,
        onSave: _save,
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          _groupHeader('主端点（OpenAI 兼容）'),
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
                          const SizedBox(height: 6),
                          TextField(
                            controller: _apiKeyCtrl,
                            obscureText: _obscureKey,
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
                      onPressed: () => setState(() => _obscureKey = !_obscureKey),
                      icon: Icon(
                        _obscureKey ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        size: 18,
                        color: kMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          _groupHeader('视觉识图独立路由（可选）'),
          _groupedContainer(
            children: [
              _singleLineCell('视觉模型 ID', _visionModelCtrl, hint: '例如 sensenova-6.9-flash'),
              const Divider(height: 1, indent: 16, color: kHairline),
              _singleLineCell('视觉端点 Endpoint', _visionBaseUrlCtrl, hint: '留空复用主端点'),
              const Divider(height: 1, indent: 16, color: kHairline),
              _singleLineCell(
                '视觉 API Key',
                _visionKeyCtrl,
                hint: '留空自动复用对应 Key',
                obscure: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Sub-Page 3: 数据同步与备份（只读状态 + 独立编辑页 + BottomSheet/Dialog）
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
  late String _serverUrl;
  late String _serverPin;
  late String _lastSyncAt;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _serverUrl = widget.initialSync.serverUrl;
    _serverPin = widget.initialSync.pin;
    _lastSyncAt = widget.initialSync.lastSyncAt;
  }

  String _serverHostLabel() {
    final raw = _serverUrl.trim();
    if (raw.isEmpty) return '未配置';
    final uri = Uri.tryParse(raw);
    if (uri != null && uri.host.isNotEmpty) return uri.host;
    return raw;
  }

  Future<void> _editServerConfig() async {
    final result = await Navigator.of(context).push<_ServerConfigResult>(
      MaterialPageRoute(
        builder: (_) => _ServerConfigEditSubPage(
          initialUrl: _serverUrl,
          initialPin: _serverPin,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.db.saveSyncConfig(
        SyncConfig(
          serverUrl: result.url,
          pin: result.pin,
          lastSyncAt: _lastSyncAt,
        ),
      );
      widget.onDataChanged();
      if (mounted) {
        setState(() {
          _serverUrl = result.url;
          _serverPin = result.pin;
        });
        showAppToast(context, '同步服务器配置已保存');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncServer({required bool pull}) async {
    setState(() => _busy = true);
    showAppToast(context, pull ? '正在从 PBEM00 拉取并合并…' : '正在打包上传至 PBEM00 合并…');
    try {
      final url = _serverUrl.trim();
      final pin = _serverPin.trim();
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
          setState(() {});
          showAppToast(
            context,
            '已从服务器合并：新增 ${res.importedEntries} 条记录、${res.importedMessages} 条对话、${res.importedMediaFiles} 张图',
          );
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
          setState(() {});
          showAppToast(
            context,
            '已推送至家庭服务器：新增 ${res['importedEntries'] ?? 0} 条记录、${res['importedMediaFiles'] ?? 0} 张图',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, '同步失败: $e', isError: true);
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
    setState(() => _busy = true);
    showAppToast(
      context,
      includeAiConfig ? '正在打包完整备份（含图片与 AI 配置）…' : '正在打包离线备份（含图片，不含 AI 密钥）…',
    );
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
        showAppToast(context, '已生成 $name（${(zipBytes.length / 1024).round()} KB）');
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, '导出失败: $e', isError: true);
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

    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['zip', 'json'],
      );
      if (picked == null) {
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
        showAppToast(
          context,
          '导入完成：新增 ${res.importedEntries} 条记录、${res.importedMessages} 条对话、${res.importedMediaFiles} 张图$aiMsg'
          '${res.skippedDuplicates > 0 ? '（跳过重复 ${res.skippedDuplicates} 条）' : ''}',
        );
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, '导入失败: $e', isError: true);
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
      body: ListView(
        padding: const EdgeInsets.only(bottom: 36),
        children: [
          _groupHeader('PBEM00 家庭服务器'),
          _groupedContainer(
            children: [
              _readOnlyKvRow(
                label: '服务器端点',
                value: _serverHostLabel(),
                placeholder: _serverUrl.trim().isEmpty,
                onTap: _busy ? null : _editServerConfig,
              ),
              const Divider(height: 1, indent: 20, color: kHairline),
              _readOnlyKvRow(
                label: '访问 PIN',
                value: _serverPin.trim().isNotEmpty ? '已设置' : '未设置',
                placeholder: _serverPin.trim().isEmpty,
                onTap: _busy ? null : _editServerConfig,
              ),
              const Divider(height: 1, indent: 20, color: kHairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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

class _ServerConfigEditSubPage extends StatefulWidget {
  final String initialUrl;
  final String initialPin;

  const _ServerConfigEditSubPage({
    required this.initialUrl,
    required this.initialPin,
  });

  @override
  State<_ServerConfigEditSubPage> createState() => _ServerConfigEditSubPageState();
}

class _ServerConfigEditSubPageState extends State<_ServerConfigEditSubPage> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _pinCtrl;
  bool _obscurePin = true;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: widget.initialUrl);
    _pinCtrl = TextEditingController(text: widget.initialPin);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  void _save() {
    Navigator.of(context).pop<_ServerConfigResult>((
      url: _urlCtrl.text.trim(),
      pin: _pinCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: _editSubPageAppBar(
        context,
        title: '编辑服务器配置',
        busy: false,
        onSave: _save,
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 14, bottom: 36),
        children: [
          _groupedContainer(
            children: [
              _singleLineCell('服务器地址', _urlCtrl, hint: '例如：http://10.126.126.1'),
              const Divider(height: 1, indent: 16, color: kHairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('访问 PIN', style: TextStyle(fontSize: 12, color: kMuted)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _pinCtrl,
                            obscureText: _obscurePin,
                            style: const TextStyle(
                              fontSize: 16,
                              color: kInk,
                              fontFeatures: kTabularFigures,
                            ),
                            decoration: const InputDecoration.collapsed(
                              hintText: '留空则无需 PIN',
                              hintStyle: TextStyle(color: kMuted),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(() => _obscurePin = !_obscurePin),
                      icon: Icon(
                        _obscurePin ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        size: 18,
                        color: kMuted,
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
      if (mounted) {
        showAppToast(context, '已清空回收站');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreItem(EntryItem item) async {
    setState(() => _busy = true);
    try {
      await widget.db.restoreEntry(item.id);
      widget.onDataChanged();
      await _reload();
      if (mounted) {
        showAppToast(context, '已恢复记录');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _purgeItem(EntryItem item) async {
    setState(() => _busy = true);
    try {
      await widget.db.purgeEntry(item.id);
      widget.media.cleanupOrphanFiles(
        await widget.db.getAllReferencedMediaUrls(),
      );
      widget.onDataChanged();
      await _reload();
      if (mounted) {
        showAppToast(context, '已彻底删除');
      }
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
                                  onPressed: _busy ? null : () => _restoreItem(item),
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
                                  onPressed: _busy ? null : () => _purgeItem(item),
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

  @override
  void initState() {
    super.initState();
    _hasPin = widget.initialHasPin;
  }

  Future<void> _promptSetPin({String title = '设置本机隐私锁 PIN'}) async {
    final ctrl = TextEditingController();
    final savedPin = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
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
            Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: kInk)),
            const SizedBox(height: 4),
            const Text('输入 4 位数字密码', style: TextStyle(fontSize: 12, color: kSub)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              style: const TextStyle(fontSize: 16, color: kInk, fontFeatures: kTabularFigures),
              decoration: InputDecoration(
                hintText: '输入 4 位数字密码',
                counterText: '',
                filled: true,
                fillColor: kSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                style: FilledButton.styleFrom(
                  backgroundColor: kInk,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text(
                  '确认保存',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
    if (savedPin != null && savedPin.isNotEmpty) {
      setState(() => _busy = true);
      try {
        await widget.db.saveLocalPin(savedPin);
        widget.onPinChanged();
        if (mounted) {
          setState(() => _hasPin = true);
          showAppToast(context, '本机 PIN 隐私锁已更新');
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
            setState(() => _hasPin = false);
            showAppToast(context, '已关闭本机 PIN 隐私锁');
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
