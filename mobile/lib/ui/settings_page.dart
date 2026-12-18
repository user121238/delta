import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../data/app_db.dart';
import '../data/backup_service.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import 'widgets/shared_widgets.dart';

class SettingsPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final VoidCallback onChanged;
  final VoidCallback? onLockNow;

  const SettingsPage({
    super.key,
    required this.db,
    required this.media,
    required this.onChanged,
    this.onLockNow,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _heightCtrl = TextEditingController();
  final _targetWeightCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  final _prefCtrl = TextEditingController();

  final _baseUrlCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _apiKeyCtrl = TextEditingController();
  final _visionBaseUrlCtrl = TextEditingController();
  final _visionModelCtrl = TextEditingController();
  final _visionKeyCtrl = TextEditingController();
  Map<String, String> _providerKeys = {};

  final _pinCtrl = TextEditingController();
  bool _hasPin = false;

  final _serverUrlCtrl = TextEditingController();
  final _serverPinCtrl = TextEditingController();
  String _lastSyncAt = '';
  List<EntryItem> _trashEntries = const [];

  bool _loading = true;
  bool _busy = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final profile = await widget.db.getProfile();
    final ai = await widget.db.getAiConfig();
    final pinHash = await widget.db.getLocalPinHash();
    final sync = await widget.db.getSyncConfig();
    final trash = await widget.db.getDeletedEntries(limit: 100);

    if (!mounted) return;
    setState(() {
      _trashEntries = trash;
      _heightCtrl.text = profile.heightCm.toStringAsFixed(0);
      _targetWeightCtrl.text = profile.targetWeightJin.toStringAsFixed(1);
      _budgetCtrl.text = profile.dailyCalorieBudget.toString();
      _prefCtrl.text = profile.preferences;

      _baseUrlCtrl.text = ai.baseUrl;
      _modelCtrl.text = ai.model;
      _apiKeyCtrl.text = ai.apiKey;
      _visionBaseUrlCtrl.text = ai.visionBaseUrl;
      _visionModelCtrl.text = ai.visionModel;
      _visionKeyCtrl.text = ai.visionApiKey;
      _providerKeys = Map<String, String>.from(ai.providerKeys);

      _hasPin = pinHash != null && pinHash.isNotEmpty;
      _serverUrlCtrl.text = sync.serverUrl;
      _serverPinCtrl.text = sync.pin;
      _lastSyncAt = sync.lastSyncAt;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _heightCtrl.dispose();
    _targetWeightCtrl.dispose();
    _budgetCtrl.dispose();
    _prefCtrl.dispose();
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    _visionBaseUrlCtrl.dispose();
    _visionModelCtrl.dispose();
    _visionKeyCtrl.dispose();
    _pinCtrl.dispose();
    _serverUrlCtrl.dispose();
    _serverPinCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(AiPreset preset) {
    final curNorm = AiConfig.normalizeEndpoint(_baseUrlCtrl.text);
    if (curNorm.isNotEmpty && _apiKeyCtrl.text.trim().isNotEmpty) {
      _providerKeys[curNorm] = _apiKeyCtrl.text.trim();
    }
    final curVNorm = AiConfig.normalizeEndpoint(_visionBaseUrlCtrl.text);
    if (curVNorm.isNotEmpty && _visionKeyCtrl.text.trim().isNotEmpty) {
      _providerKeys[curVNorm] = _visionKeyCtrl.text.trim();
    }

    final nextNorm = AiConfig.normalizeEndpoint(preset.baseUrl);
    final nextVNorm = AiConfig.normalizeEndpoint(preset.visionBaseUrl);

    setState(() {
      _baseUrlCtrl.text = preset.baseUrl;
      _modelCtrl.text = preset.model;
      _apiKeyCtrl.text = _providerKeys[nextNorm] ?? '';
      _visionBaseUrlCtrl.text = preset.visionBaseUrl;
      _visionModelCtrl.text = preset.visionModel;
      _visionKeyCtrl.text = nextVNorm.isNotEmpty ? (_providerKeys[nextVNorm] ?? '') : '';
    });
  }

  Future<void> _saveSettings() async {
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final oldProfile = await widget.db.getProfile();
      await widget.db.saveProfile(oldProfile.copyWith(
        heightCm: double.tryParse(_heightCtrl.text) ?? oldProfile.heightCm,
        targetWeightJin: double.tryParse(_targetWeightCtrl.text) ?? oldProfile.targetWeightJin,
        dailyCalorieBudget: int.tryParse(_budgetCtrl.text) ?? oldProfile.dailyCalorieBudget,
        preferences: _prefCtrl.text.trim(),
      ));

      final nextKeys = Map<String, String>.from(_providerKeys);
      final pNorm = AiConfig.normalizeEndpoint(_baseUrlCtrl.text);
      if (pNorm.isNotEmpty && _apiKeyCtrl.text.trim().isNotEmpty) {
        nextKeys[pNorm] = _apiKeyCtrl.text.trim();
      }
      final vNorm = AiConfig.normalizeEndpoint(_visionBaseUrlCtrl.text);
      if (vNorm.isNotEmpty && _visionKeyCtrl.text.trim().isNotEmpty) {
        nextKeys[vNorm] = _visionKeyCtrl.text.trim();
      }

      await widget.db.saveAiConfig(AiConfig(
        baseUrl: _baseUrlCtrl.text.trim(),
        apiKey: _apiKeyCtrl.text.trim(),
        model: _modelCtrl.text.trim(),
        visionBaseUrl: _visionBaseUrlCtrl.text.trim(),
        visionApiKey: _visionKeyCtrl.text.trim(),
        visionModel: _visionModelCtrl.text.trim(),
        providerKeys: nextKeys,
      ));

      await widget.db.saveSyncConfig(SyncConfig(
        serverUrl: _serverUrlCtrl.text.trim(),
        pin: _serverPinCtrl.text.trim(),
        lastSyncAt: _lastSyncAt,
      ));

      widget.onChanged();
      if (mounted) {
        setState(() => _statusMsg = '设置已保存在本机。');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportZip() async {
    setState(() {
      _busy = true;
      _statusMsg = '正在打包完整备份（含图片）…';
    });
    try {
      final zipBytes = await BackupService.exportZipBytes(widget.db, widget.media);
      final tempDir = await getTemporaryDirectory();
      final name = 'delta-backup-${localTodayIso().replaceAll('-', '')}.zip';
      final outFile = File(p.join(tempDir.path, name));
      await outFile.writeAsBytes(zipBytes, flush: true);

      await SharePlus.instance.share(
        ShareParams(files: [XFile(outFile.path)], text: 'Delta 轻迹备份'),
      );
      if (mounted) setState(() => _statusMsg = '已导出 $name（${(zipBytes.length / 1024).round()} KB）');
    } catch (e) {
      if (mounted) setState(() => _statusMsg = '导出失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackup({required bool replaceExisting}) async {
    if (replaceExisting) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('整库覆盖恢复？', style: TextStyle(fontSize: 16)),
          content: const Text(
            '覆盖导入会清空本机现有记录并替换为备份文件中的数据，确认继续？',
            style: TextStyle(fontSize: 13),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
              child: const Text('确认覆盖'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    setState(() {
      _busy = true;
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
      widget.onChanged();
      if (mounted) {
        setState(() => _statusMsg =
            '导入完成：新增 ${res.importedEntries} 条记录、${res.importedMessages} 条对话、${res.importedMediaFiles} 张图'
            '${res.skippedDuplicates > 0 ? '（跳过重复 ${res.skippedDuplicates} 条）' : ''}');
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = '导入失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncServer({required bool pull}) async {
    setState(() {
      _busy = true;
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
        widget.onChanged();
        if (mounted) {
          setState(() => _statusMsg =
              '已从服务器合并：新增 ${res.importedEntries} 条记录、${res.importedMessages} 条对话、${res.importedMediaFiles} 张图。');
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
        if (mounted) {
          setState(() => _statusMsg =
              '已推送合并到服务器：新增 ${res['importedEntries'] ?? 0} 条记录、${res['importedMediaFiles'] ?? 0} 张图。');
        }
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = '同步失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openTrashSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('最近删除 · 回收站',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kInk)),
                    const Spacer(),
                    Text('${_trashEntries.length} 条',
                        style: const TextStyle(fontSize: 13, color: kMuted)),
                  ],
                ),
                const SizedBox(height: 12),
                if (_trashEntries.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text('回收站为空', style: TextStyle(fontSize: 14, color: kMuted)),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(ctx).size.height * 0.55,
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _trashEntries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final item = _trashEntries[idx];
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFAFAFA),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: kBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.summary,
                                  style: const TextStyle(
                                      fontSize: 14.5, fontWeight: FontWeight.w600, color: kInk)),
                              const SizedBox(height: 2),
                              Text('${item.occurredDate} · ${item.kind}',
                                  style: const TextStyle(fontSize: 12, color: kMuted)),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () async {
                                        await widget.db.restoreEntry(item.id);
                                        final updated = await widget.db.getDeletedEntries(limit: 100);
                                        widget.onChanged();
                                        if (mounted) setState(() => _trashEntries = updated);
                                        setSheetState(() {});
                                      },
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 40),
                                        shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10)),
                                      ),
                                      child: const Text('恢复记录', style: TextStyle(fontSize: 13)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: () async {
                                        await widget.db.purgeEntry(item.id);
                                        widget.media.cleanupOrphanFiles(
                                          await widget.db.getAllReferencedMediaUrls(),
                                        );
                                        final updated = await widget.db.getDeletedEntries(limit: 100);
                                        widget.onChanged();
                                        if (mounted) setState(() => _trashEntries = updated);
                                        setSheetState(() {});
                                      },
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFFE11D48),
                                        minimumSize: const Size(0, 40),
                                        shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10)),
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
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kPaper,
      appBar: AppBar(
        backgroundColor: kPaper,
        elevation: 0,
        title: const Text('设置与离线备份',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: kInk)),
        actions: [
          if (_hasPin && widget.onLockNow != null)
            IconButton(
              icon: const Icon(Icons.lock_outline, color: kInk),
              tooltip: '立即锁定',
              onPressed: () {
                Navigator.of(context).pop();
                widget.onLockNow?.call();
              },
            ),
          TextButton(
            onPressed: _busy ? null : _saveSettings,
            child: const Text('保存', style: TextStyle(fontWeight: FontWeight.w700, color: kInk)),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 32),
              children: [
                if (_statusMsg != null) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: kBorder),
                    ),
                    child: Text(_statusMsg!, style: const TextStyle(fontSize: 12, color: kInk)),
                  ),
                  const SizedBox(height: 10),
                ],
                _sectionCard(
                  '个人目标',
                  Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: _field('身高 (cm)', _heightCtrl, number: true)),
                          const SizedBox(width: 8),
                          Expanded(child: _field('目标体重 (斤)', _targetWeightCtrl, number: true)),
                          const SizedBox(width: 8),
                          Expanded(child: _field('日热量预算', _budgetCtrl, number: true)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _field('个人习惯与偏好（注入 AI 上下文）', _prefCtrl, maxLines: 2),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _sectionCard(
                  'AI 模型直连（手机端直接请求）',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: kAiPresets.map((preset) {
                          final active =
                              AiConfig.normalizeEndpoint(_baseUrlCtrl.text) ==
                                  AiConfig.normalizeEndpoint(preset.baseUrl) &&
                              _modelCtrl.text.trim() == preset.model;
                          return ChoiceChip(
                            label: Text(preset.title, style: const TextStyle(fontSize: 11)),
                            selected: active,
                            onSelected: (_) => _applyPreset(preset),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      _field('主端点 BaseURL', _baseUrlCtrl),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _field('主模型', _modelCtrl)),
                          const SizedBox(width: 8),
                          Expanded(child: _field('主 API Key', _apiKeyCtrl, obscure: true)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _field('视觉模型（留空同主）', _visionModelCtrl)),
                          const SizedBox(width: 8),
                          Expanded(child: _field('视觉 Endpoint（可选）', _visionBaseUrlCtrl)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _field('视觉 Key（留空自动复用）', _visionKeyCtrl, obscure: true),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _sectionCard(
                  '数据备份与迁移（兼容服务端 .zip / .json）',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: _busy ? null : _exportZip,
                            style: FilledButton.styleFrom(
                              backgroundColor: kInk,
                              minimumSize: const Size(0, 44),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.download, size: 18),
                            label: const Text('导出 .zip 备份', style: TextStyle(fontSize: 13.5)),
                          ),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : () => _importBackup(replaceExisting: false),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.merge_type, size: 18),
                            label: const Text('合并导入', style: TextStyle(fontSize: 13.5)),
                          ),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : () => _importBackup(replaceExisting: true),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.restore_page_outlined, size: 18),
                            label: const Text('整库覆盖导入', style: TextStyle(fontSize: 13.5)),
                          ),
                        ],
                      ),
                      const Divider(height: 22),
                      const Text(
                        'PBEM00 家庭服务器可选同步（通过局域网 / EasyTier）',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kInk),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(flex: 2, child: _field('服务器地址', _serverUrlCtrl)),
                          const SizedBox(width: 8),
                          Expanded(child: _field('访问 PIN', _serverPinCtrl, obscure: true)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _busy ? null : () => _syncServer(pull: true),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              child: const Text('从服务器拉取合并', style: TextStyle(fontSize: 13)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _busy ? null : () => _syncServer(pull: false),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              child: const Text('推送合并到服务器', style: TextStyle(fontSize: 13)),
                            ),
                          ),
                        ],
                      ),
                      if (_lastSyncAt.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('上次同步：$_lastSyncAt',
                            style: const TextStyle(fontSize: 11, color: kMuted)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _sectionCard(
                  '最近删除（回收站）',
                  InkWell(
                    onTap: _openTrashSheet,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      height: 46,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAFAFA),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kBorder),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.delete_outline, size: 19, color: kInk),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text('查看误删记录与彻底清理',
                                style: TextStyle(fontSize: 14, color: kInk)),
                          ),
                          Text(
                            '${_trashEntries.length} 条',
                            style: const TextStyle(fontSize: 13, color: kMuted),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.chevron_right, size: 18, color: kMuted),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _sectionCard(
                  '本机隐私锁（PIN）',
                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          _hasPin ? '修改 PIN（留空点设置即关闭）' : '设置本机解锁 PIN（可选）',
                          _pinCtrl,
                          obscure: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                await widget.db.saveLocalPin(_pinCtrl.text);
                                final has = _pinCtrl.text.trim().isNotEmpty;
                                _pinCtrl.clear();
                                setState(() {
                                  _hasPin = has;
                                  _statusMsg = has ? '已启用本机 PIN 锁。' : '已关闭本机 PIN 锁。';
                                });
                              },
                        style: FilledButton.styleFrom(
                          backgroundColor: kInk,
                          minimumSize: const Size(72, 46),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(_hasPin ? '更新' : '启用',
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _sectionCard(String title, Widget child) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kInk)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController ctrl, {
    bool number = false,
    bool obscure = false,
    int maxLines = 1,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
      obscureText: obscure,
      maxLines: obscure ? 1 : maxLines,
      style: const TextStyle(fontSize: 14, color: kInk),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 12.5, color: kMuted),
        filled: true,
        fillColor: const Color(0xFFFAFAFA),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: kBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: kBorder),
        ),
      ),
    );
  }
}
