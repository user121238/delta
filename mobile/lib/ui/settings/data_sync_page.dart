import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../data/app_db.dart';
import '../../data/backup_service.dart';
import '../../data/media_store.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';
import 'settings_shared.dart';

typedef _ServerConfigResult = ({String url, String pin});

class DataSyncBackupSubPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final SyncConfig initialSync;
  final VoidCallback onDataChanged;

  const DataSyncBackupSubPage({
    super.key,
    required this.db,
    required this.media,
    required this.initialSync,
    required this.onDataChanged,
  });

  @override
  State<DataSyncBackupSubPage> createState() => _DataSyncBackupSubPageState();
}

class _DataSyncBackupSubPageState extends State<DataSyncBackupSubPage> {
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
    } catch (e) {
      if (mounted) {
        showAppToast(context, '保存失败: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static bool _isValidHttpUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
  }

  Future<void> _syncServer({required bool pull}) async {
    if (_busy) return;
    final url = _serverUrl.trim();
    final pin = _serverPin.trim();
    if (!_isValidHttpUrl(url)) {
      showAppToast(context, '请先配置合法的 http(s) 服务器地址', isError: true);
      return;
    }
    setState(() => _busy = true);
    showAppToast(context, pull ? '正在从家庭服务器拉取并合并…' : '正在打包上传至家庭服务器合并…');
    try {
      if (pull) {
        final res = await BackupService.pullFromServer(
          serverUrl: url,
          pin: pin,
          db: widget.db,
          media: widget.media,
        );
        final nextSyncAt = AppDb.nowSqlStamp();
        await widget.db.saveSyncConfig(
          SyncConfig(serverUrl: url, pin: pin, lastSyncAt: nextSyncAt),
        );
        if (!mounted) return;
        setState(() => _lastSyncAt = nextSyncAt);
        widget.onDataChanged();
        showAppToast(
          context,
          '已从服务器合并：新增 ${res.importedEntries} 条记录、${res.importedMessages} 条对话、${res.importedMediaFiles} 张图',
        );
      } else {
        final res = await BackupService.pushToServer(
          serverUrl: url,
          pin: pin,
          db: widget.db,
          media: widget.media,
        );
        final nextSyncAt = AppDb.nowSqlStamp();
        await widget.db.saveSyncConfig(
          SyncConfig(serverUrl: url, pin: pin, lastSyncAt: nextSyncAt),
        );
        if (!mounted) return;
        setState(() => _lastSyncAt = nextSyncAt);
        widget.onDataChanged();
        showAppToast(
          context,
          '已推送至家庭服务器：新增 ${res['importedEntries'] ?? 0} 条记录、${res['importedMediaFiles'] ?? 0} 张图',
        );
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
    if (_busy) return;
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
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}'
          '-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final name = 'delta-backup-$stamp.zip';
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
    if (_busy) return;
    if (replaceExisting) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('整库覆盖恢复？', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          content: const Text(
            '覆盖导入会清空并替换本机全部记录、对话、个人档案、身体标签与饮水数据；'
            '若备份中包含 AI 配置，也将整份替换本机全部 AI 供应商与 API Key。确认继续？',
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
      if (confirmed != true || !mounted) return;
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
      appBar: settingsSubPageAppBar(context, title: '数据同步与备份'),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 36),
        children: [
          settingsGroupHeader('家庭服务器（局域网 / EasyTier）'),
          settingsGroupedContainer(
            children: [
              settingsReadOnlyKvRow(
                label: '服务器端点',
                value: _serverHostLabel(),
                placeholder: _serverUrl.trim().isEmpty,
                onTap: _busy ? null : _editServerConfig,
              ),
              const Divider(height: 1, indent: 20, color: kHairline),
              settingsReadOnlyKvRow(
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

          settingsGroupHeader('本地离线备份 (.zip / .json)'),
          settingsGroupedContainer(
            children: [
              settingsNavRow(
                title: '导出 .zip 离线备份',
                trailing: const Icon(Icons.download_outlined, size: 18, color: kMuted),
                onTap: _busy ? null : _openExportModeSheet,
              ),
              const Divider(height: 1, indent: 16, color: kHairline),
              settingsNavRow(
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
    final url = _urlCtrl.text.trim();
    if (url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
        showAppToast(context, '服务器地址须为合法的 http(s) 地址', isError: true);
        return;
      }
    }
    Navigator.of(context).pop<_ServerConfigResult>((
      url: url,
      pin: _pinCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsEditSubPageAppBar(
        context,
        title: '编辑服务器配置',
        busy: false,
        onSave: _save,
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 14, bottom: 36),
        children: [
          settingsGroupedContainer(
            children: [
              settingsSingleLineCell('服务器地址', _urlCtrl, hint: '例如：http://192.168.1.100:5080'),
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
