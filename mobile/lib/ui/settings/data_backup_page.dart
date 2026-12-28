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

/// Selected user action returned from [showBackupPreviewSheet].
enum BackupImportChoice { merge, replace }

/// Selected scope returned from [showCsvExportSheet].
class CsvExportSelection {
  final String label;
  final String? startDate;
  final String? endDate;
  final bool includeTrash;

  const CsvExportSelection({
    required this.label,
    this.startDate,
    this.endDate,
    this.includeTrash = false,
  });
}

/// Dual-theme restore preview sheet showing date range, counts, duplicates,
/// conflicts, missing media and AI config warnings before any DB mutation.
Future<BackupImportChoice?> showBackupPreviewSheet(
  BuildContext context,
  BackupPreview preview,
) {
  return showDeltaBottomSheet<BackupImportChoice>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final palette = DeltaPalette.of(ctx);
      final stats = preview.dbStats;
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '恢复前预览',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${preview.fileName}（${preview.isZip ? 'ZIP 含图片' : '纯 JSON'}）',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: palette.sub),
              ),
              const SizedBox(height: 12),
              _previewCard(
                palette,
                children: [
                  _previewKvRow(palette, '日期范围', preview.dateRangeLabel),
                  Divider(height: 1, color: palette.hairline),
                  _previewKvRow(
                    palette,
                    '导出时间',
                    preview.exportedAt.replaceFirst('T', ' '),
                  ),
                  Divider(height: 1, color: palette.hairline),
                  _previewKvRow(
                    palette,
                    '记录 / 回收站',
                    '${preview.entryCount} 条 / ${preview.trashCount} 条',
                  ),
                  Divider(height: 1, color: palette.hairline),
                  _previewKvRow(
                    palette,
                    '对话 / 图片',
                    '${preview.messageCount} 条 / ${preview.mediaFileCount} 张',
                  ),
                  Divider(height: 1, color: palette.hairline),
                  _previewKvRow(
                    palette,
                    '常用餐 / 个人校准',
                    '${preview.savedMealCount} 个 / ${preview.calibratedFoodCount} 项',
                  ),
                  Divider(height: 1, color: palette.hairline),
                  _previewKvRow(
                    palette,
                    '收尾日期',
                    '${preview.closedDietDayCount} 天',
                  ),
                  Divider(height: 1, color: palette.hairline),
                  _previewKvRow(
                    palette,
                    '含 AI 配置',
                    preview.hasAiConfig
                        ? '是（${preview.aiProviderCount} 项）'
                        : '否',
                    valueColor:
                        preview.hasAiConfig ? palette.amberAccent : palette.sub,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _previewCard(
                palette,
                children: [
                  _previewKvRow(
                    palette,
                    '合并预计跳过重复',
                    '${preview.totalDuplicates} 项',
                    valueColor: preview.totalDuplicates > 0
                        ? palette.amberAccent
                        : palette.positive,
                  ),
                  if (preview.totalIdConflicts > 0) ...[
                    Divider(height: 1, color: palette.hairline),
                    _previewKvRow(
                      palette,
                      'ID 冲突（自动保留两份）',
                      '${preview.totalIdConflicts} 项',
                      valueColor: palette.amberAccent,
                    ),
                  ],
                  Divider(height: 1, color: palette.hairline),
                  _previewKvRow(
                    palette,
                    '本机现有数据',
                    '${stats.existingActiveEntryCount} 条记录 / ${preview.existingMediaFileCount} 张图',
                    valueColor: palette.sub,
                  ),
                ],
              ),
              if (preview.warnings.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey('backup-preview-warnings'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.amberAccent.withValues(
                      alpha: palette.isDark ? 0.16 : 0.10,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: palette.amberAccent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < preview.warnings.length; i++) ...[
                        if (i > 0) const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: palette.amberAccent,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                preview.warnings[i],
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.4,
                                  color: palette.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('backup-preview-merge-btn'),
                  onPressed: () => Navigator.pop(ctx, BackupImportChoice.merge),
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.primaryCtaBg,
                    foregroundColor: palette.onMainButton,
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '合并导入（推荐）',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  key: const ValueKey('backup-preview-replace-btn'),
                  onPressed: () =>
                      Navigator.pop(ctx, BackupImportChoice.replace),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.danger,
                    side: BorderSide(
                      color: palette.danger.withValues(alpha: 0.45),
                    ),
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '覆盖恢复（替换本机全部数据）',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  key: const ValueKey('backup-preview-cancel-btn'),
                  onPressed: () => Navigator.pop(ctx),
                  style: TextButton.styleFrom(
                    foregroundColor: palette.sub,
                    minimumSize: const Size(0, 44),
                  ),
                  child: const Text('取消'),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Second explicit confirmation before destructive overwrite restore.
Future<bool> confirmOverwriteBackupDialog(
  BuildContext context,
  BackupPreview preview,
) async {
  final palette = DeltaPalette.of(context);
  final stats = preview.dbStats;
  final aiLine = preview.hasAiConfig
      ? '\n• 此备份含 AI 配置与密钥，本机 AI 配置也将被覆盖。'
      : '';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: palette.card,
      title: Text(
        '确认覆盖全部数据？',
        style: TextStyle(
          fontSize: 16.5,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
      ),
      content: SingleChildScrollView(
        child: Text(
          '将清空本机现有的 ${stats.existingActiveEntryCount} 条记录、'
          '${stats.existingTrashCount} 条回收站、'
          '${stats.existingMessageCount} 条对话、'
          '${stats.existingSavedMealCount} 个常用餐与 '
          '${stats.existingCalibratedFoodCount} 项个人校准，'
          '并替换为备份中的 ${preview.entryCount} 条记录（${preview.dateRangeLabel}）。'
          '$aiLine\n\n若恢复中途失败，系统会保留原数据库与旧图片回滚。',
          style: TextStyle(fontSize: 13, height: 1.5, color: palette.sub),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('backup-overwrite-cancel-btn'),
          onPressed: () => Navigator.pop(ctx, false),
          style: TextButton.styleFrom(
            foregroundColor: palette.sub,
            minimumSize: const Size(44, 44),
          ),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('backup-overwrite-confirm-btn'),
          onPressed: () => Navigator.pop(ctx, true),
          style: FilledButton.styleFrom(
            backgroundColor: palette.danger,
            foregroundColor: Colors.white,
            minimumSize: const Size(44, 44),
          ),
          child: const Text('确认覆盖'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// Dual-theme CSV export scope selector with explicit non-restorable notice.
Future<CsvExportSelection?> showCsvExportSheet(
  BuildContext context, {
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  String offsetIso(int daysAgo) =>
      fmtIsoDate(DateTime(ref.year, ref.month, ref.day - daysAgo));
  final today = fmtIsoDate(ref);
  var includeTrash = false;

  final scopes = <(String, String?, String?)>[
    ('全部记录', null, null),
    ('近 7 天', offsetIso(6), today),
    ('近 30 天', offsetIso(29), today),
    ('近 90 天', offsetIso(89), today),
  ];

  return showDeltaBottomSheet<CsvExportSelection>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (sheetCtx, setSheetState) {
        final palette = DeltaPalette.of(sheetCtx);
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '导出可读副本（CSV）',
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: palette.amberAccent.withValues(
                    alpha: palette.isDark ? 0.16 : 0.10,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: palette.amberAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  'CSV 仅用于查看或表格分析，不能用于完整恢复（不含图片、对话、常用餐和设置）。未知营养数据会留空，不会填成 0。',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: palette.ink,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: () =>
                    setSheetState(() => includeTrash = !includeTrash),
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 46),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '包含回收站中的记录',
                          style: TextStyle(fontSize: 14, color: palette.ink),
                        ),
                      ),
                      Switch.adaptive(
                        key: const ValueKey('csv-include-trash-switch'),
                        value: includeTrash,
                        activeThumbColor: Colors.white,
                        activeTrackColor: palette.positive,
                        onChanged: (v) =>
                            setSheetState(() => includeTrash = v),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < scopes.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: i == 0
                      ? FilledButton(
                          key: ValueKey('csv-scope-$i'),
                          onPressed: () => Navigator.pop(
                            ctx,
                            CsvExportSelection(
                              label: scopes[i].$1,
                              startDate: scopes[i].$2,
                              endDate: scopes[i].$3,
                              includeTrash: includeTrash,
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.primaryCtaBg,
                            foregroundColor: palette.onMainButton,
                            minimumSize: const Size(0, 46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            scopes[i].$1,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : OutlinedButton(
                          key: ValueKey('csv-scope-$i'),
                          onPressed: () => Navigator.pop(
                            ctx,
                            CsvExportSelection(
                              label: scopes[i].$1,
                              startDate: scopes[i].$2,
                              endDate: scopes[i].$3,
                              includeTrash: includeTrash,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.ink,
                            side: BorderSide(color: palette.hairline),
                            minimumSize: const Size(0, 46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            scopes[i].$1,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                ),
              ],
            ],
          ),
        );
      },
    ),
  );
}

Widget _previewCard(
  DeltaPalette palette, {
  required List<Widget> children,
}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    decoration: BoxDecoration(
      color: palette.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: palette.hairline),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: children,
    ),
  );
}

Widget _previewKvRow(
  DeltaPalette palette,
  String label,
  String value, {
  Color? valueColor,
}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, color: palette.sub),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: valueColor ?? palette.ink,
              fontFeatures: kTabularFigures,
            ),
          ),
        ),
      ],
    ),
  );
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
  StorageUsage? _usage;

  @override
  void initState() {
    super.initState();
    _lastBackupAt = widget.initialLastBackupAt;
    _refreshUsage();
  }

  Future<void> _refreshUsage() async {
    try {
      final usage = await BackupService.measureStorageUsage(
        widget.db,
        widget.media,
      );
      if (mounted) {
        setState(() => _usage = usage);
      }
    } catch (_) {
      // Non-blocking diagnostic stat; ignore transient read errors.
    }
  }

  Future<void> _openExportModeSheet() async {
    await showDeltaBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '导出数据',
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '默认导出不含 AI 密钥和密码锁，分享给他人更安全',
                style: TextStyle(fontSize: 12.5, color: palette.sub),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('backup-export-safe-btn'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _exportZip(includeAiConfig: false);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.primaryCtaBg,
                    foregroundColor: palette.onMainButton,
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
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
                child: OutlinedButton(
                  key: const ValueKey('backup-export-with-ai-btn'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _exportZip(includeAiConfig: true);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.ink,
                    side: BorderSide(color: palette.hairline),
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '连同 AI 配置一起导出（含密钥）',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  key: const ValueKey('backup-export-csv-btn'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _openCsvExportFlow();
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.ink,
                    side: BorderSide(color: palette.hairline),
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    '导出可读副本（CSV · 不可用于恢复）',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _timestamp() {
    final now = DateTime.now();
    return '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}'
        '-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
  }

  Future<void> _exportZip({required bool includeAiConfig}) async {
    if (_busy) return;
    setState(() => _busy = true);
    showAppToast(context, '正在打包备份…');
    try {
      final tempDir = await getTemporaryDirectory();
      final outFile = File(p.join(tempDir.path, 'delta-backup-${_timestamp()}.zip'));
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
        showAppToast(context, '备份已生成（${formatBytes(zipLength)}）');
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, '导出失败: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openCsvExportFlow() async {
    if (_busy) return;
    final selection = await showCsvExportSheet(context);
    if (selection == null || !mounted) return;
    setState(() => _busy = true);
    showAppToast(context, '正在生成 CSV 可读副本…');
    try {
      final tempDir = await getTemporaryDirectory();
      final outFile = File(p.join(tempDir.path, 'delta-records-${_timestamp()}.csv'));
      final res = await BackupService.exportCsvToFile(
        widget.db,
        outputPath: outFile.path,
        startDate: selection.startDate,
        endDate: selection.endDate,
        includeTrash: selection.includeTrash,
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(outFile.path, mimeType: 'text/csv')],
          text: 'Delta 轻迹记录副本（CSV，仅供查看，不可完整恢复）',
        ),
      );
      if (mounted) {
        showAppToast(
          context,
          'CSV 已生成：${res.rowCount} 条记录（${formatBytes(res.byteLength)}）',
        );
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'CSV 导出失败: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importBackupWithPreview() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['zip', 'json'],
      );
      if (picked == null || !mounted) return;

      final pickedPath = picked.path;
      final useFile =
          pickedPath != null && pickedPath.isNotEmpty && File(pickedPath).existsSync();
      final BackupPreview preview;
      if (useFile) {
        preview = await BackupService.previewBackupFile(
          file: File(pickedPath),
          fileName: picked.name,
          db: widget.db,
          media: widget.media,
        );
      } else {
        final bytes = await picked.readAsBytes();
        preview = await BackupService.previewBackupBytes(
          bytes: bytes,
          fileName: picked.name,
          db: widget.db,
          media: widget.media,
        );
      }
      if (!mounted) return;

      final choice = await showBackupPreviewSheet(context, preview);
      if (choice == null || !mounted) return;

      final replaceExisting = choice == BackupImportChoice.replace;
      if (replaceExisting) {
        final confirmed = await confirmOverwriteBackupDialog(context, preview);
        if (!confirmed || !mounted) return;
      }

      final ImportResult res;
      if (useFile) {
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
      await _refreshUsage();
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
    final palette = DeltaPalette.of(context);
    final summary = formatBackupSummary(_lastBackupAt);
    final warn = shouldWarnBackupOverdue(_lastBackupAt, widget.activeEntryCount);
    final usage = _usage;

    return Scaffold(
      backgroundColor: palette.backdrop,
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
                      warn
                          ? Icons.schedule_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 18,
                      color: warn ? palette.amberAccent : palette.positive,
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
                              color: warn ? palette.amberAccent : palette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _lastBackupAt.isNotEmpty
                                ? '上次导出：$_lastBackupAt'
                                : '数据仅保存在这台手机，建议偶尔导出备份',
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.muted,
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
          settingsGroupHeader('本机存储占用'),
          settingsGroupedContainer(
            children: [
              Padding(
                key: const ValueKey('storage-usage-card'),
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            usage == null
                                ? '正在统计…'
                                : '共 ${formatBytes(usage.totalBytes)}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            usage == null
                                ? '包含数据库与本地照片'
                                : '数据库 ${formatBytes(usage.databaseBytes)} · '
                                    '图片 ${formatBytes(usage.mediaBytes)}（${usage.mediaFileCount} 张）',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: palette.muted,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('storage-usage-refresh-btn'),
                      onPressed: _busy ? null : _refreshUsage,
                      tooltip: '刷新存储占用',
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      icon: Icon(
                        Icons.refresh_rounded,
                        size: 20,
                        color: palette.sub,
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
                trailing: Icon(
                  Icons.download_outlined,
                  size: 18,
                  color: palette.muted,
                ),
                onTap: _busy ? null : _openExportModeSheet,
              ),
              Divider(height: 1, indent: 16, color: palette.hairline),
              settingsNavRow(
                title: '导入备份',
                trailing: Icon(
                  Icons.upload_file_outlined,
                  size: 18,
                  color: palette.muted,
                ),
                onTap: _busy ? null : _importBackupWithPreview,
              ),
              Divider(height: 1, indent: 16, color: palette.hairline),
              settingsNavRow(
                title: '导出可读副本 (.csv)',
                trailing: Icon(
                  Icons.table_chart_outlined,
                  size: 18,
                  color: palette.muted,
                ),
                onTap: _busy ? null : _openCsvExportFlow,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(
              '导出备份默认不含 AI 密钥和密码锁；导入前会先展示日期范围、记录数、图片缺失和冲突预览。CSV 仅为可读副本，不能用于完整恢复。',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: palette.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
