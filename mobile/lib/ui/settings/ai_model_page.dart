import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../../data/app_db.dart';
import '../../models/delta_models.dart';
import '../../services/ai_client.dart';
import '../widgets/network_consent.dart';
import '../widgets/shared_widgets.dart';
import 'settings_shared.dart';

typedef _AiEndpointResult = ({
  String baseUrl,
  String model,
  String apiKey,
  String visionBaseUrl,
  String visionModel,
  String visionKey,
});

class AiModelSubPage extends StatefulWidget {
  final AppDb db;
  final AiConfig initialAi;
  final VoidCallback onSaved;
  final http.Client Function()? httpClientFactory;

  const AiModelSubPage({
    super.key,
    required this.db,
    required this.initialAi,
    required this.onSaved,
    this.httpClientFactory,
  });

  @override
  State<AiModelSubPage> createState() => _AiModelSubPageState();
}

class _AiModelSubPageState extends State<AiModelSubPage> {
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
  int _testSeq = 0;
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

  String _readKeyForPreset(AiPreset preset) {
    if (preset.apiKey.trim().isNotEmpty) return preset.apiKey.trim();
    final byId = (_providerKeys[AiConfig.keySlotForProviderId(preset.id)] ?? '').trim();
    if (byId.isNotEmpty) return byId;
    return (_providerKeys[AiConfig.normalizeEndpoint(preset.baseUrl)] ?? '').trim();
  }

  void _stashCurrentKeys() {
    final trimmedKey = _apiKey.trim();
    if (trimmedKey.isNotEmpty) {
      final activeId = AiConfig.findPresetId(
        baseUrl: _baseUrl,
        model: _model,
        customProviders: _customProviders,
      );
      if (activeId != null) {
        _providerKeys[AiConfig.keySlotForProviderId(activeId)] = trimmedKey;
      } else {
        final curNorm = AiConfig.normalizeEndpoint(_baseUrl);
        if (curNorm.isNotEmpty) {
          _providerKeys[curNorm] = trimmedKey;
        }
      }
    }
    final curVNorm = AiConfig.normalizeEndpoint(_visionBaseUrl);
    if (curVNorm.isNotEmpty && _visionKey.trim().isNotEmpty) {
      _providerKeys[curVNorm] = _visionKey.trim();
    }
  }

  Future<void> _selectAndSavePreset(AiPreset preset) async {
    if (_busy) return;
    _stashCurrentKeys();
    final nextVNorm = AiConfig.normalizeEndpoint(preset.visionBaseUrl);
    final nextKey = _readKeyForPreset(preset);

    setState(() {
      _baseUrl = preset.baseUrl;
      _model = preset.model;
      _apiKey = nextKey;
      _visionBaseUrl = preset.visionBaseUrl;
      _visionModel = preset.visionModel;
      _visionKey = nextVNorm.isNotEmpty ? (_providerKeys[nextVNorm] ?? '') : '';
      _testSeq++;
      _testingConn = false;
      _connOk = null;
      _connMessage = null;
    });
    await _persistConfig(statusMessage: '已切换至「${_shortPresetTitle(preset)}」');
  }

  Future<void> _testConnection() async {
    if (_testingConn || _busy) return;
    final cleanUrl = _baseUrl.trim();
    if (cleanUrl.isEmpty ||
        (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://'))) {
      setState(() {
        _connOk = false;
        _connMessage = '连接失败 · 请填写以 http:// 或 https:// 开头的 BaseURL';
      });
      showAppToast(context, '连接失败 · 请填写以 http:// 或 https:// 开头的 BaseURL', isError: true);
      return;
    }
    if (_apiKey.trim().isEmpty) {
      setState(() {
        _connOk = false;
        _connMessage = '连接失败 · 请先填写 API Key';
      });
      showAppToast(context, '连接失败 · 请先填写 API Key', isError: true);
      return;
    }
    if (_model.trim().isEmpty) {
      setState(() {
        _connOk = false;
        _connMessage = '连接失败 · 请先填写模型 ID';
      });
      showAppToast(context, '连接失败 · 请先填写模型 ID', isError: true);
      return;
    }
    final ok = await ensureNetworkConsent(
      context,
      db: widget.db,
      scope: NetworkConsentScopes.aiPing(cleanUrl),
      recipient: NetworkConsentScopes.hostOf(cleanUrl),
      dataCategories: '仅发送最小连通性测试消息（ping）与模型 ID',
    );
    if (!ok || !mounted) return;
    final seq = ++_testSeq;
    setState(() {
      _testingConn = true;
      _connOk = null;
      _connMessage = '正在测试连接…';
    });
    final client = widget.httpClientFactory?.call();
    try {
      final res = await AiClient.testConnection(
        baseUrl: _baseUrl,
        apiKey: _apiKey,
        model: _model,
        client: client,
      );
      if (!mounted || seq != _testSeq) return;
      setState(() {
        _testingConn = false;
        _connOk = true;
        _connMessage = res.detail;
      });
      showAppToast(context, res.detail);
    } catch (e) {
      if (!mounted || seq != _testSeq) return;
      final clean = e.toString().replaceFirst(RegExp(r'^(Exception|FormatException):\s*'), '');
      setState(() {
        _testingConn = false;
        _connOk = false;
        _connMessage = '连接失败 · $clean';
      });
      showAppToast(context, '连接失败 · $clean', isError: true);
    } finally {
      client?.close();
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
    return _readKeyForPreset(preset).isNotEmpty;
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
        showAppToast(context, statusMessage ?? '已保存');
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, '保存失败: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openProviderEditPage({AiPreset? existing}) async {
    final initialKey = existing != null ? _readKeyForPreset(existing) : '';

    final result = await Navigator.of(context).push<AiPreset>(
      MaterialPageRoute(
        builder: (_) => _ProviderEditSubPage(
          existing: existing,
          initialKey: initialKey,
        ),
      ),
    );
    if (result == null || !mounted) return;

    final idSlot = AiConfig.keySlotForProviderId(result.id);
    if (result.apiKey.trim().isNotEmpty) {
      _providerKeys[idSlot] = result.apiKey.trim();
    } else {
      _providerKeys.remove(idSlot);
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
      _testSeq++;
      _testingConn = false;
      _connOk = null;
      _connMessage = null;
    });
    await _persistConfig(statusMessage: '已保存并启用「${result.title}」');
  }

  Future<void> _openEndpointEditPage() async {
    final prevApiKey = _apiKey.trim();
    final prevVisionKey = _visionKey.trim();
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
    final normPrimary = AiConfig.normalizeEndpoint(result.baseUrl);
    final normVision = AiConfig.normalizeEndpoint(result.visionBaseUrl);
    final matchedId = AiConfig.findPresetId(
      baseUrl: result.baseUrl,
      model: result.model,
      customProviders: _customProviders,
    );
    setState(() {
      if (prevApiKey.isNotEmpty && result.apiKey.trim().isEmpty) {
        if (matchedId != null) {
          _providerKeys.remove(AiConfig.keySlotForProviderId(matchedId));
        } else if (normPrimary.isNotEmpty) {
          _providerKeys.remove(normPrimary);
        }
        _customProviders = _customProviders.map((p) {
          if (AiConfig.normalizeEndpoint(p.baseUrl) == normPrimary &&
              p.model.trim() == result.model.trim()) {
            return AiPreset(
              id: p.id,
              title: p.title,
              baseUrl: p.baseUrl,
              model: p.model,
              visionBaseUrl: p.visionBaseUrl,
              visionModel: p.visionModel,
              note: p.note,
              apiKey: '',
            );
          }
          return p;
        }).toList();
      }
      if (prevVisionKey.isNotEmpty && result.visionKey.trim().isEmpty && normVision.isNotEmpty) {
        _providerKeys.remove(normVision);
      }
      _baseUrl = result.baseUrl;
      _model = result.model;
      _apiKey = result.apiKey;
      _visionBaseUrl = result.visionBaseUrl;
      _visionModel = result.visionModel;
      _visionKey = result.visionKey;
      _testSeq++;
      _testingConn = false;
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
          final nextVNorm = AiConfig.normalizeEndpoint(next.visionBaseUrl);
          _baseUrl = next.baseUrl;
          _model = next.model;
          _apiKey = _readKeyForPreset(next);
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
      _providerKeys.remove(AiConfig.keySlotForProviderId(preset.id));
      final stillUsed = remaining.any(
        (p) =>
            AiConfig.normalizeEndpoint(p.baseUrl) == norm ||
            AiConfig.normalizeEndpoint(p.visionBaseUrl) == norm,
      );
      if (!stillUsed && norm.isNotEmpty) {
        _providerKeys.remove(norm);
      }
      _testSeq++;
      _testingConn = false;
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
          style: TextStyle(fontSize: 13.5, color: kSub),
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
    if (confirmed == true && mounted) {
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
            settingsIosIconTile(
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
                          style: TextStyle(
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
                          child: Text(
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
                icon: Icon(Icons.edit_outlined, size: 17, color: kSub),
              ),
            SizedBox(
              width: 24,
              child: active
                  ? Icon(Icons.check_rounded, size: 19, color: kCobaltAccent)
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
        ? '复用主模型'
        : _visionModel.trim();

    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsSubPageAppBar(context, title: 'AI 模型设置'),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 18, 20, 7),
            child: Row(
              children: [
                Text(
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
                    child: Text(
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
          settingsGroupedContainer(
            children: [
              for (final preset in visibleDefaults) ...[
                _providerRow(preset, isCustom: false),
                Divider(height: 1, indent: 56, color: kHairline),
              ],
              for (final custom in _customProviders) ...[
                _providerRow(custom, isCustom: true),
                Divider(height: 1, indent: 56, color: kHairline),
              ],
              InkWell(
                onTap: _busy ? null : () => _openProviderEditPage(),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                  child: Row(
                    children: [
                      settingsIosIconTile(Icons.add_rounded, kCobaltAccent),
                      const SizedBox(width: 12),
                      Text(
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
          settingsGroupHeader('当前配置'),
          settingsGroupedContainer(
            children: [
              settingsReadOnlyKvRow(
                label: '主端点 URL',
                value: _baseUrl.trim().isEmpty ? '未配置' : _baseUrl.trim(),
                placeholder: _baseUrl.trim().isEmpty,
                onTap: _busy ? null : _openEndpointEditPage,
              ),
              Divider(height: 1, indent: 20, color: kHairline),
              settingsReadOnlyKvRow(
                label: '主模型 ID',
                value: _model.trim().isEmpty ? '未配置' : _model.trim(),
                boldValue: true,
                placeholder: _model.trim().isEmpty,
                onTap: _busy ? null : _openEndpointEditPage,
              ),
              Divider(height: 1, indent: 20, color: kHairline),
              settingsReadOnlyKvRow(
                label: '主 API Key',
                value: maskSecret(_apiKey),
                placeholder: _apiKey.trim().isEmpty,
                onTap: _busy ? null : _openEndpointEditPage,
              ),
              Divider(height: 1, indent: 20, color: kHairline),
              settingsReadOnlyKvRow(
                label: '视觉识图路由',
                value: visionSummary,
                placeholder: _visionModel.trim().isEmpty,
                onTap: _busy ? null : _openEndpointEditPage,
              ),
              Divider(height: 1, indent: 20, color: kHairline),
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
                        side: BorderSide(color: kHairline),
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

  static bool _isValidHttpUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
  }

  void _save() {
    final title = _nameCtrl.text.trim();
    final url = _urlCtrl.text.trim();
    final model = _modelCtrl.text.trim();
    if (title.isEmpty || url.isEmpty || model.isEmpty) {
      showAppToast(context, '请填写供应商名称、Base URL 和主模型 ID', isError: true);
      return;
    }
    if (!_isValidHttpUrl(url)) {
      showAppToast(context, 'Base URL 须为合法的 http(s) 地址', isError: true);
      return;
    }
    final vModel = _visionModelCtrl.text.trim();
    final existing = widget.existing;
    final existingVUrl = existing?.visionBaseUrl.trim() ?? '';
    final keepDistinctVisionUrl = existing != null &&
        existingVUrl.isNotEmpty &&
        AiConfig.normalizeEndpoint(existingVUrl) != AiConfig.normalizeEndpoint(existing.baseUrl);
    final nextVisionUrl = vModel.isNotEmpty ? (keepDistinctVisionUrl ? existingVUrl : url) : '';
    Navigator.of(context).pop(
      AiPreset(
        id: existing?.id ?? 'custom_${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        baseUrl: url,
        model: model,
        visionBaseUrl: nextVisionUrl,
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
      appBar: settingsEditSubPageAppBar(
        context,
        title: widget.existing == null ? '添加自定义供应商' : '编辑自定义供应商',
        busy: false,
        onSave: _save,
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 14, bottom: 36),
        children: [
          settingsGroupedContainer(
            children: [
              settingsSingleLineCell('供应商名称', _nameCtrl, hint: '例如：硅基流动 / OpenAI / 中转站'),
              Divider(height: 1, indent: 16, color: kHairline),
              settingsSingleLineCell('Base URL', _urlCtrl, hint: '例如：https://api.openai.com/v1'),
              Divider(height: 1, indent: 16, color: kHairline),
              settingsSingleLineCell(
                '主模型 ID',
                _modelCtrl,
                hint: '例如：gpt-4o-mini / Qwen2.5-72B',
                boldValue: true,
              ),
              Divider(height: 1, indent: 16, color: kHairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('API Key', style: TextStyle(fontSize: 12, color: kMuted)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _keyCtrl,
                            obscureText: _obscureKey,
                            style: TextStyle(
                              fontSize: 16,
                              color: kInk,
                              fontFeatures: kTabularFigures,
                            ),
                            decoration: InputDecoration.collapsed(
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
              Divider(height: 1, indent: 16, color: kHairline),
              settingsSingleLineCell('视觉模型 ID（可选）', _visionModelCtrl, hint: '留空默认复用主模型'),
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

  static bool _isValidHttpUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
  }

  void _save() {
    final bUrl = _baseUrlCtrl.text.trim();
    final vUrl = _visionBaseUrlCtrl.text.trim();
    if (bUrl.isNotEmpty && !_isValidHttpUrl(bUrl)) {
      showAppToast(context, '主端点 BaseURL 须为合法的 http(s) 地址', isError: true);
      return;
    }
    if (vUrl.isNotEmpty && !_isValidHttpUrl(vUrl)) {
      showAppToast(context, '视觉端点须为合法的 http(s) 地址', isError: true);
      return;
    }
    Navigator.of(context).pop<_AiEndpointResult>((
      baseUrl: bUrl,
      model: _modelCtrl.text.trim(),
      apiKey: _apiKeyCtrl.text.trim(),
      visionBaseUrl: vUrl,
      visionModel: _visionModelCtrl.text.trim(),
      visionKey: _visionKeyCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsEditSubPageAppBar(
        context,
        title: '编辑当前端点配置',
        busy: false,
        onSave: _save,
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          settingsGroupHeader('主端点（OpenAI 兼容）'),
          settingsGroupedContainer(
            children: [
              settingsSingleLineCell('主端点 BaseURL', _baseUrlCtrl),
              Divider(height: 1, indent: 16, color: kHairline),
              settingsSingleLineCell('主模型 ID', _modelCtrl, boldValue: true),
              Divider(height: 1, indent: 16, color: kHairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('主 API Key', style: TextStyle(fontSize: 12, color: kMuted)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _apiKeyCtrl,
                            obscureText: _obscureKey,
                            style: TextStyle(
                              fontSize: 16,
                              color: kInk,
                              fontFeatures: kTabularFigures,
                            ),
                            decoration: InputDecoration.collapsed(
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
          settingsGroupHeader('视觉识图独立路由（可选）'),
          settingsGroupedContainer(
            children: [
              settingsSingleLineCell('视觉模型 ID', _visionModelCtrl, hint: '例如 sensenova-6.9-flash'),
              Divider(height: 1, indent: 16, color: kHairline),
              settingsSingleLineCell('视觉端点 Endpoint', _visionBaseUrlCtrl, hint: '留空复用主端点'),
              Divider(height: 1, indent: 16, color: kHairline),
              settingsSingleLineCell(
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
