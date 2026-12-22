import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../data/app_db.dart';
import '../../data/backup_service.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';
import '../../data/media_store.dart';
import 'settings_shared.dart';

String formatBackupSummary(String lastBackupAt, {DateTime? now}) {
  final raw = lastBackupAt.trim();
  if (raw.isEmpty) return '尚未备份';
  final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
  if (parsed == null) return '已备份';
  final ref = now ?? DateTime.now();
  final backupDay = DateTime(parsed.year, parsed.month, parsed.day);
  final todayDay = DateTime(ref.year, ref.month, ref.day);
  final diffDays = todayDay.difference(backupDay).inDays;
  if (diffDays <= 0) return '今天已备份';
  return '$diffDays 天前备份';
}

bool shouldWarnBackupOverdue(String lastBackupAt, int activeEntryCount, {DateTime? now}) {
  if (activeEntryCount <= 0) return false;
  final raw = lastBackupAt.trim();
  if (raw.isEmpty) return true;
  final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
  if (parsed == null) return false;
  final ref = now ?? DateTime.now();
  final backupDay = DateTime(parsed.year, parsed.month, parsed.day);
  final todayDay = DateTime(ref.year, ref.month, ref.day);
  return todayDay.difference(backupDay).inDays > 14;
}

class DataBackupSubPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final String initialLastBackupAt;
  final int activeEntryCount;
  final VoidCallback onDataChanged;

  const DataBackupSubPage({
    super.key,
    required this.db,
    required this.media,
    required this.initialLastBackupAt,
    required this.activeEntryCount,
    required this.onDataChanged,
  });

  @override
  State<DataBackupSubPage> createState() => _DataBackupSubPageState();
}

class _DataBackupSubPageState extends State<DataBackupSubPage> {
  late String _lastBackupAt;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _lastBackupAt = widget.initialLastBackupAt;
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
              Text(
                '导出备份',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kInk),
              ),
              const SizedBox(height: 4),
              Text(
                '选择是否一并备份 AI 配置和密钥',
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
                    '只导出记录和图片（更安全）',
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
                    side: BorderSide(color: kHairline),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text(
                    '连同 AI 配置一起导出',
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
      '正在打包备份…',
    );
    try {
      final tempDir = await getTemporaryDirectory();
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}'
          '-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final name = 'delta-backup-$stamp.zip';
      final outFile = File(p.join(tempDir.path, name));
      final zipLength = await BackupService.exportZipToFile(
        widget.db,
        widget.media,
        outputPath: outFile.path,
        includeAiConfig: includeAiConfig,
      );
      final latestBackup = await widget.db.getLastBackupAt();

      await SharePlus.instance.share(
        ShareParams(files: [XFile(outFile.path)], text: 'Delta 轻迹备份'),
      );
      widget.onDataChanged();
      if (mounted) {
        setState(() => _lastBackupAt = latestBackup);
        showAppToast(context, '备份已生成（${(zipLength / 1024).round()} KB）');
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
              Text(
                '导入备份',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kInk),
              ),
              const SizedBox(height: 4),
              Text(
                '合并会跳过重复记录；覆盖会替换本机全部数据',
                style: TextStyle(fontSize: 12, color: kSub),
              ),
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
                  child: const Text(
                    '合并导入（推荐）',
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
                    _importBackup(replaceExisting: true);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kDanger,
                    side: BorderSide(color: kDanger.withValues(alpha: 0.4)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text(
                    '覆盖恢复',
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

  Future<void> _importBackup({required bool replaceExisting}) async {
    if (_busy) return;
    if (replaceExisting) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('确认覆盖全部数据？', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          content: Text(
            '将清空并替换本机所有记录、对话、档案与标签。如果备份里含 AI 配置，也会一并替换。',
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
      if (picked == null) return;
      final pickedPath = picked.path;
      final ImportResult res;
      if (pickedPath != null && pickedPath.isNotEmpty && File(pickedPath).existsSync()) {
        res = await BackupService.importBackupFile(
          file: File(pickedPath),
          fileName: picked.name,
          db: widget.db,
          media: widget.media,
          replaceExisting: replaceExisting,
        );
      } else {
        final bytes = await picked.readAsBytes();
        res = await BackupService.importBackupBytes(
          bytes: bytes,
          fileName: picked.name,
          db: widget.db,
          media: widget.media,
          replaceExisting: replaceExisting,
        );
      }
      widget.onDataChanged();
      if (mounted) {
        final aiMsg = res.aiConfigImported
            ? '，含 AI 配置（新增 ${res.importedAiProviders} 项）'
            : '';
        showAppToast(
          context,
          '导入完成：新增 ${res.importedEntries} 条记录、${res.importedMessages} 条对话、${res.importedMediaFiles} 张图片$aiMsg'
          '${res.skippedDuplicates > 0 ? '，跳过重复 ${res.skippedDuplicates} 条' : ''}',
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
    final summary = formatBackupSummary(_lastBackupAt);
    final warn = shouldWarnBackupOverdue(_lastBackupAt, widget.activeEntryCount);
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsSubPageAppBar(context, title: '数据备份与恢复'),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 36),
        children: [
          settingsGroupHeader('本机备份状态'),
          settingsGroupedContainer(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                child: Row(
                  children: [
                    Icon(
                      warn ? Icons.schedule_rounded : Icons.check_circle_outline_rounded,
                      size: 18,
                      color: warn ? kAmberAccent : kEmeraldAccent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            summary,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: warn ? kAmberAccent : kInk,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _lastBackupAt.isNotEmpty
                                ? '上次导出：$_lastBackupAt'
                                : '数据仅保存在这台手机，建议偶尔导出备份',
                            style: TextStyle(
                              fontSize: 12,
                              color: kMuted,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          settingsGroupHeader('备份与恢复'),
          settingsGroupedContainer(
            children: [
              settingsNavRow(
                title: '导出备份',
                trailing: Icon(Icons.download_outlined, size: 18, color: kMuted),
                onTap: _busy ? null : _openExportModeSheet,
              ),
              Divider(height: 1, indent: 16, color: kHairline),
              settingsNavRow(
                title: '导入备份',
                trailing: Icon(Icons.upload_file_outlined, size: 18, color: kMuted),
                onTap: _busy ? null : _openImportModeSheet,
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(
              '导出默认不含 AI 密钥和密码锁，分享给别人更放心。',
              style: TextStyle(fontSize: 12, height: 1.45, color: kMuted),
            ),
          ),
        ],
      ),
    );
  }
}
