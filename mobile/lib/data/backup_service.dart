import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import '../models/delta_models.dart';
import 'app_db.dart';
import 'media_store.dart';

typedef _ZipFileEntry = ({String filePath, String relativePath});
typedef _ZipMediaEntry = ({String relativePath, Uint8List bytes});
typedef _DecodedZipBundle = ({
  String? exportJsonText,
  List<_ZipMediaEntry> mediaFiles,
  List<String> mediaRelativePaths,
  int skippedInvalidEntries,
});
typedef _StreamExtractResult = ({
  String? exportJsonText,
  int importedMediaFiles,
  List<String> mediaRelativePaths,
  int skippedInvalidEntries,
});

/// Formatted human-readable byte size for storage usage and export summaries.
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024.0;
  if (kb < 1024) {
    return kb < 10 ? '${kb.toStringAsFixed(1)} KB' : '${kb.round()} KB';
  }
  final mb = kb / 1024.0;
  if (mb < 1024) {
    return mb < 10 ? '${mb.toStringAsFixed(1)} MB' : '${mb.round()} MB';
  }
  final gb = mb / 1024.0;
  return '${gb.toStringAsFixed(2)} GB';
}

/// RFC-4180 CSV field escaping for Chinese text, commas, quotes, and newlines.
String escapeCsvField(String value) {
  if (value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

class StorageUsage {
  final int databaseBytes;
  final int mediaBytes;
  final int mediaFileCount;

  const StorageUsage({
    required this.databaseBytes,
    required this.mediaBytes,
    required this.mediaFileCount,
  });

  int get totalBytes => databaseBytes + mediaBytes;
}

class CsvExportResult {
  final String csvText;
  final int rowCount;
  final int byteLength;
  final String dateRangeLabel;

  const CsvExportResult({
    required this.csvText,
    required this.rowCount,
    required this.byteLength,
    required this.dateRangeLabel,
  });
}

class BackupPreview {
  final String fileName;
  final bool isZip;
  final String exportedAt;
  final String? minDate;
  final String? maxDate;
  final int entryCount;
  final int trashCount;
  final int messageCount;
  final int mediaFileCount;
  final int missingMediaCount;
  final int savedMealCount;
  final int calibratedFoodCount;
  final int closedDietDayCount;
  final bool hasAiConfig;
  final int aiProviderCount;
  final BackupDbStats dbStats;
  final int existingMediaFileCount;
  final List<String> warnings;

  const BackupPreview({
    required this.fileName,
    required this.isZip,
    required this.exportedAt,
    required this.minDate,
    required this.maxDate,
    required this.entryCount,
    required this.trashCount,
    required this.messageCount,
    required this.mediaFileCount,
    required this.missingMediaCount,
    required this.savedMealCount,
    required this.calibratedFoodCount,
    required this.closedDietDayCount,
    required this.hasAiConfig,
    required this.aiProviderCount,
    required this.dbStats,
    required this.existingMediaFileCount,
    required this.warnings,
  });

  String get dateRangeLabel {
    if (minDate == null || maxDate == null) return '无记录日期';
    return minDate == maxDate ? minDate! : '$minDate ～ $maxDate';
  }

  int get totalDuplicates => dbStats.totalDuplicates;
  int get totalIdConflicts => dbStats.totalIdConflicts;
}

String? _normalizeUploadRelPath(String rawUrl) {
  final trimmed = rawUrl.trim().replaceAll('\\', '/');
  String sub;
  if (trimmed.startsWith('/uploads/')) {
    sub = trimmed.substring('/uploads/'.length);
  } else if (trimmed.startsWith('uploads/')) {
    sub = trimmed.substring('uploads/'.length);
  } else {
    return null;
  }
  final segments = sub.split('/').where((s) => s.isNotEmpty).toList();
  if (segments.isEmpty || segments.contains('..')) return null;
  return segments.join('/');
}

int _countAiProviders(AiConfig config) {
  final ids = <String>{
    for (final p in config.customProviders)
      if (p.id.trim().isNotEmpty) p.id.trim(),
    for (final k in config.providerKeys.keys)
      if (k.trim().isNotEmpty) k.trim(),
  };
  if (ids.isNotEmpty) return ids.length;
  return config.apiKey.trim().isNotEmpty || config.visionApiKey.trim().isNotEmpty ? 1 : 0;
}

ExportSnapshot _parseSnapshotJsonText(String jsonText) {
  final Object? decoded;
  try {
    decoded = jsonDecode(jsonText);
  } catch (e) {
    throw FormatException('export.json 不是有效的 JSON：$e');
  }
  if (decoded is! Map) {
    throw const FormatException('export.json 格式无效');
  }
  return ExportSnapshot.fromBackupJson(Map<String, dynamic>.from(decoded));
}

Future<BackupPreview> _buildBackupPreview({
  required String fileName,
  required bool isZip,
  required ExportSnapshot snapshot,
  required List<String> mediaRelativePaths,
  required int skippedInvalidEntries,
  required AppDb db,
  required MediaStore media,
}) async {
  String? minDate;
  String? maxDate;
  for (final e in [...snapshot.entries, ...snapshot.trashEntries]) {
    final d = e.occurredDate.trim();
    if (!isValidIsoDateKey(d)) continue;
    if (minDate == null || d.compareTo(minDate) < 0) minDate = d;
    if (maxDate == null || d.compareTo(maxDate) > 0) maxDate = d;
  }

  final referencedRels = <String>{};
  for (final e in [...snapshot.entries, ...snapshot.trashEntries]) {
    for (final url in e.mediaUrls) {
      final rel = _normalizeUploadRelPath(url);
      if (rel != null) referencedRels.add(rel);
    }
  }
  for (final m in snapshot.messages) {
    for (final url in m.mediaUrls) {
      final rel = _normalizeUploadRelPath(url);
      if (rel != null) referencedRels.add(rel);
    }
  }

  final presentSet = mediaRelativePaths.toSet();
  var missingMediaCount = 0;
  for (final rel in referencedRels) {
    if (!presentSet.contains(rel)) missingMediaCount++;
  }

  final warnings = <String>[];
  if (!isZip && referencedRels.isNotEmpty) {
    warnings.add('纯 JSON 备份不包含图片文件（引用了 $missingMediaCount 张附件），如需恢复图片请使用 .zip 备份');
  } else if (isZip && missingMediaCount > 0) {
    warnings.add('压缩包内缺少 $missingMediaCount 张记录引用的图片，文字记录仍可正常恢复');
  }
  if (skippedInvalidEntries > 0) {
    warnings.add('已自动忽略压缩包内 $skippedInvalidEntries 个异常路径条目');
  }
  final aiConfig = snapshot.aiConfig;
  final hasAiConfig = aiConfig != null;
  final aiProviderCount = aiConfig == null ? 0 : _countAiProviders(aiConfig);
  if (hasAiConfig) {
    warnings.add('此备份包含 AI 配置与密钥，导入前请确认备份来源可信');
  }

  final dbStats = await db.inspectImportPreview(snapshot);
  final existingMediaFileCount = media.storageStats().fileCount;

  return BackupPreview(
    fileName: fileName,
    isZip: isZip,
    exportedAt: snapshot.exportedAt,
    minDate: minDate,
    maxDate: maxDate,
    entryCount: snapshot.entries.length,
    trashCount: snapshot.trashEntries.length,
    messageCount: snapshot.messages.length,
    mediaFileCount: mediaRelativePaths.length,
    missingMediaCount: missingMediaCount,
    savedMealCount: snapshot.savedMeals.length,
    calibratedFoodCount: snapshot.calibratedFoods.length,
    closedDietDayCount: snapshot.closedDietDays.length,
    hasAiConfig: hasAiConfig,
    aiProviderCount: aiProviderCount,
    dbStats: dbStats,
    existingMediaFileCount: existingMediaFileCount,
    warnings: warnings,
  );
}

void _encodeZipToFileInIsolate(
  String outputPath,
  String jsonText,
  List<_ZipFileEntry> uploads,
) {
  final outFile = File(outputPath);
  if (!outFile.parent.existsSync()) {
    outFile.parent.createSync(recursive: true);
  }
  final encoder = ZipFileEncoder();
  encoder.create(outputPath);
  try {
    encoder.addArchiveFile(ArchiveFile.string('export.json', jsonText));
    for (final item in uploads) {
      final f = File(item.filePath);
      if (f.existsSync()) {
        encoder.addFileSync(f, 'uploads/${item.relativePath}', ZipFileEncoder.store);
      }
    }
  } finally {
    encoder.closeSync();
  }
}

_StreamExtractResult _extractZipFromFileInIsolate(
  String zipPath,
  String? stagingRootPath,
) {
  final input = InputFileStream(zipPath);
  String? exportJsonText;
  var importedMediaFiles = 0;
  var skippedInvalidEntries = 0;
  final mediaRelativePaths = <String>[];
  final rootNorm =
      stagingRootPath == null ? null : p.normalize(stagingRootPath) + p.separator;

  try {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input);
    } catch (e) {
      throw FormatException('压缩包损坏或无法读取：$e');
    }
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final normalized = file.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
      if (normalized.isEmpty || normalized.split('/').contains('..')) {
        skippedInvalidEntries++;
        continue;
      }

      if (normalized == 'export.json') {
        final content = file.content;
        exportJsonText = utf8.decode(content);
        file.clear();
        continue;
      }

      if (normalized.startsWith('uploads/')) {
        final rel = normalized.substring('uploads/'.length);
        final segments = rel.split('/').where((s) => s.isNotEmpty).toList();
        if (segments.isEmpty || segments.contains('..')) {
          skippedInvalidEntries++;
          continue;
        }
        final cleanRel = segments.join('/');
        if (stagingRootPath == null || rootNorm == null) {
          mediaRelativePaths.add(cleanRel);
          importedMediaFiles++;
          file.clear();
          continue;
        }

        final targetPath = p.normalize(p.joinAll([stagingRootPath, ...segments]));
        if (!targetPath.startsWith(rootNorm)) {
          skippedInvalidEntries++;
          continue;
        }

        final targetFile = File(targetPath);
        if (!targetFile.parent.existsSync()) {
          targetFile.parent.createSync(recursive: true);
        }
        final out = OutputFileStream(targetPath);
        try {
          file.writeContent(out);
        } finally {
          out.closeSync();
        }
        mediaRelativePaths.add(cleanRel);
        importedMediaFiles++;
        file.clear();
      }
    }
  } finally {
    input.closeSync();
  }

  return (
    exportJsonText: exportJsonText,
    importedMediaFiles: importedMediaFiles,
    mediaRelativePaths: mediaRelativePaths,
    skippedInvalidEntries: skippedInvalidEntries,
  );
}

/// Tracks staged media mutations so any filesystem or SQLite failure rolls
/// back both overwritten files and newly created files/directories cleanly.
class _MediaCommitSession {
  final Directory uploadsRoot;
  final bool replaceExisting;
  final Set<String> _handledPaths = <String>{};
  final List<File> _createdFiles = <File>[];
  final List<Directory> _createdDirs = <Directory>[];
  final List<(File target, File backup)> _backedUpFiles =
      <(File target, File backup)>[];
  Directory? _rollbackDir;
  bool _rolledBack = false;

  String? get rollbackDirPath => _rollbackDir?.path;

  _MediaCommitSession(
    this.uploadsRoot, {
    required this.replaceExisting,
  });

  File? _prepareTarget(String relativePath) {
    final segments =
        relativePath.replaceAll('\\', '/').split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty || segments.contains('..')) return null;
    final rootNorm = p.normalize(uploadsRoot.path) + p.separator;
    final targetPath = p.normalize(p.joinAll([uploadsRoot.path, ...segments]));
    if (!targetPath.startsWith(rootNorm)) return null;
    if (!_handledPaths.add(targetPath)) return null;

    final targetFile = File(targetPath);
    final existed = targetFile.existsSync();
    if (!replaceExisting && existed) return null;

    _ensureParentDirs(targetFile.parent);
    if (existed) {
      _rollbackDir ??= Directory.systemTemp.createTempSync('delta_media_rollback_');
      final backup = File(p.join(_rollbackDir!.path, '${_backedUpFiles.length}.bak'));
      targetFile.copySync(backup.path);
      _backedUpFiles.add((targetFile, backup));
    } else {
      _createdFiles.add(targetFile);
    }
    return targetFile;
  }

  void _ensureParentDirs(Directory targetParent) {
    final rootNorm = p.normalize(uploadsRoot.path);
    final targetNorm = p.normalize(targetParent.path);
    if (targetParent.existsSync()) return;
    if (targetNorm == rootNorm) {
      targetParent.createSync();
      _createdDirs.add(targetParent);
      return;
    }
    final rel = p.relative(targetNorm, from: rootNorm);
    final parts = p.split(rel).where((s) => s.isNotEmpty && s != '.').toList();
    var current = uploadsRoot;
    if (!current.existsSync()) {
      current.createSync(recursive: true);
      _createdDirs.add(current);
    }
    for (final part in parts) {
      current = Directory(p.join(current.path, part));
      if (!current.existsSync()) {
        current.createSync();
        _createdDirs.add(current);
      }
    }
  }

  int commitFromStagingDir(Directory stagingDir) {
    if (!stagingDir.existsSync()) return 0;
    var committed = 0;
    for (final entity in stagingDir.listSync(recursive: true)) {
      if (entity is! File) continue;
      final rel = p.relative(entity.path, from: stagingDir.path);
      final targetFile = _prepareTarget(rel);
      if (targetFile == null) continue;
      entity.copySync(targetFile.path);
      committed++;
    }
    return committed;
  }

  int commitFromBytes(List<_ZipMediaEntry> mediaFiles) {
    var committed = 0;
    for (final mediaItem in mediaFiles) {
      final targetFile = _prepareTarget(mediaItem.relativePath);
      if (targetFile == null) continue;
      targetFile.writeAsBytesSync(mediaItem.bytes, flush: true);
      committed++;
    }
    return committed;
  }

  ({List<String> failures, String? manifestPath}) rollback({Object? importError}) {
    if (_rolledBack) {
      return (failures: const <String>[], manifestPath: null);
    }
    _rolledBack = true;

    final failures = <String>[];
    final unrecoveredBackups = <Map<String, String>>[];
    final failedCreatedDeletes = <Map<String, String>>[];
    final failedDirDeletes = <Map<String, String>>[];

    for (final created in _createdFiles.reversed) {
      try {
        if (created.existsSync()) created.deleteSync();
      } catch (e) {
        failures.add('删除新建文件失败：${created.path} ($e)');
        failedCreatedDeletes.add({'targetPath': created.path, 'error': '$e'});
      }
    }

    for (final entry in _backedUpFiles.reversed) {
      final target = entry.$1;
      final backup = entry.$2;
      try {
        if (!backup.existsSync()) {
          final reason = '恢复副本不存在';
          failures.add('恢复旧图片失败（$reason）：${target.path} <- ${backup.path}');
          unrecoveredBackups.add({
            'targetPath': target.path,
            'backupPath': backup.path,
            'error': reason,
          });
          continue;
        }
        backup.copySync(target.path);
      } catch (e) {
        failures.add('恢复旧图片失败：${target.path} <- ${backup.path} ($e)');
        unrecoveredBackups.add({
          'targetPath': target.path,
          'backupPath': backup.path,
          'error': '$e',
        });
      }
    }

    for (final dir in _createdDirs.reversed) {
      try {
        if (dir.existsSync() && dir.listSync().isEmpty) dir.deleteSync();
      } catch (e) {
        failures.add('清理新建目录失败：${dir.path} ($e)');
        failedDirDeletes.add({'dirPath': dir.path, 'error': '$e'});
      }
    }

    String? manifestPath;
    final dir = _rollbackDir;
    if (failures.isNotEmpty && dir != null && dir.existsSync()) {
      final manifest = File(p.join(dir.path, 'recovery_manifest.json'));
      try {
        manifest.writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert({
            'createdAt': DateTime.now().toIso8601String(),
            if (importError != null) 'importError': '$importError',
            'unrecoveredBackups': unrecoveredBackups,
            'failedCreatedDeletes': failedCreatedDeletes,
            'failedDirDeletes': failedDirDeletes,
          }),
          flush: true,
        );
        manifestPath = manifest.path;
      } catch (e) {
        failures.add('写入恢复清单失败：${manifest.path} ($e)');
      }
    }

    return (failures: failures, manifestPath: manifestPath);
  }

  void cleanup() {
    final dir = _rollbackDir;
    _rollbackDir = null;
    if (dir != null && dir.existsSync()) {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }
}

/// Shared atomic ZIP restore coordinator used by both file and byte entrypoints.
/// Runs media commit inside the SQLite transaction's `beforeCommit` hook so any
/// media OR database exception rolls back both DB state and filesystem media.
Future<ImportResult> _runAtomicZipRestore({
  required ExportSnapshot snapshot,
  required AppDb db,
  required MediaStore media,
  required bool replaceExisting,
  required int Function(_MediaCommitSession session) commitMedia,
  Future<void> Function()? afterMediaCommitForTest,
}) async {
  final session = _MediaCommitSession(
    media.uploadsRoot,
    replaceExisting: replaceExisting,
  );
  var committed = false;
  var rolledBackCleanly = false;
  try {
    final result = await db.importSnapshot(
      snapshot,
      replaceExisting: replaceExisting,
      beforeCommit: () async {
        final count = commitMedia(session);
        if (afterMediaCommitForTest != null) {
          await afterMediaCommitForTest();
        }
        return count;
      },
    );
    committed = true;
    return result;
  } catch (importError, importStack) {
    final report = session.rollback(importError: importError);
    if (report.failures.isEmpty) {
      rolledBackCleanly = true;
      Error.throwWithStackTrace(importError, importStack);
    }
    final recoveryLocation = session.rollbackDirPath == null
        ? '无旧媒体恢复副本'
        : '已保留恢复副本于 ${session.rollbackDirPath}'
            '${report.manifestPath == null ? '' : '（路径映射清单：${report.manifestPath}）'}';
    throw StateError(
      '备份导入失败，且媒体回滚不完整（$recoveryLocation）：'
      '原始错误：$importError；'
      '回滚失败明细：${report.failures.join('；')}',
    );
  } finally {
    if (committed || rolledBackCleanly) {
      session.cleanup();
    }
  }
}

Uint8List _encodeZipInIsolate(String jsonText, List<_ZipMediaEntry> uploads) {
  final archive = Archive()..addFile(ArchiveFile.string('export.json', jsonText));
  for (final item in uploads) {
    final af = ArchiveFile.bytes('uploads/${item.relativePath}', item.bytes)
      ..compression = CompressionType.none;
    archive.addFile(af);
  }
  return ZipEncoder().encodeBytes(archive);
}

_DecodedZipBundle _decodeZipInIsolate(
  Uint8List bytes, {
  bool includeMediaBytes = true,
}) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (e) {
    throw FormatException('压缩包损坏或无法读取：$e');
  }
  String? exportJsonText;
  final mediaFiles = <_ZipMediaEntry>[];
  final mediaRelativePaths = <String>[];
  var skippedInvalidEntries = 0;

  for (final file in archive.files) {
    if (!file.isFile) continue;
    final normalized = file.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
    if (normalized.isEmpty || normalized.split('/').contains('..')) {
      skippedInvalidEntries++;
      continue;
    }

    if (normalized == 'export.json') {
      exportJsonText = utf8.decode(file.content);
      continue;
    }

    if (normalized.startsWith('uploads/')) {
      final rel = normalized.substring('uploads/'.length);
      final segments = rel.split('/').where((s) => s.isNotEmpty).toList();
      if (segments.isEmpty || segments.contains('..')) {
        skippedInvalidEntries++;
        continue;
      }
      final cleanRel = segments.join('/');
      mediaRelativePaths.add(cleanRel);
      if (includeMediaBytes) {
        mediaFiles.add((relativePath: cleanRel, bytes: Uint8List.fromList(file.content)));
      }
    }
  }
  return (
    exportJsonText: exportJsonText,
    mediaFiles: mediaFiles,
    mediaRelativePaths: mediaRelativePaths,
    skippedInvalidEntries: skippedInvalidEntries,
  );
}

class BackupService {
  BackupService._();

  /// Streams the SQLite export snapshot and all local media files directly into [outputPath]
  /// inside a background isolate without loading all photos into memory.
  static Future<int> exportZipToFile(
    AppDb db,
    MediaStore media, {
    required String outputPath,
    bool includeAiConfig = false,
  }) async {
    final snapshot = await db.exportSnapshot(includeAiConfig: includeAiConfig);
    final jsonText = const JsonEncoder.withIndent('  ').convert(snapshot.toJson());
    final uploads = [
      for (final item in media.enumerateAllUploads())
        (filePath: item.file.path, relativePath: item.relativePath),
    ];

    await Isolate.run(() => _encodeZipToFileInIsolate(outputPath, jsonText, uploads));
    await db.saveLastBackupAt(AppDb.nowSqlStamp());
    return File(outputPath).length();
  }

  /// Streams a `.zip` or reads a `.json` backup file directly from disk inside an isolate.
  static Future<ImportResult> importBackupFile({
    required File file,
    required String fileName,
    required AppDb db,
    required MediaStore media,
    bool replaceExisting = false,
    @visibleForTesting Future<void> Function()? afterMediaCommitForTest,
  }) async {
    final lowerName = fileName.toLowerCase();
    var looksLikeZip = lowerName.endsWith('.zip');
    if (!looksLikeZip) {
      final raf = await file.open();
      try {
        final header = await raf.read(2);
        looksLikeZip = header.length >= 2 && header[0] == 0x50 && header[1] == 0x4B;
      } finally {
        await raf.close();
      }
    }

    if (!looksLikeZip) {
      final text = await file.readAsString();
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        throw const FormatException('JSON 备份格式无效');
      }
      final snapshot = ExportSnapshot.fromBackupJson(Map<String, dynamic>.from(decoded));
      return db.importSnapshot(snapshot, replaceExisting: replaceExisting);
    }

    final zipPath = file.path;
    final stagingDir = await Directory.systemTemp.createTemp('delta_restore_stage_');
    try {
      final extracted = await Isolate.run(
        () => _extractZipFromFileInIsolate(zipPath, stagingDir.path),
      );
      if (extracted.exportJsonText == null) {
        throw const FormatException('压缩包内未找到 export.json（请确认是 Delta 导出的 .zip 备份）。');
      }

      final decodedJson = jsonDecode(extracted.exportJsonText!);
      if (decodedJson is! Map) {
        throw const FormatException('export.json 格式无效');
      }
      final snapshot = ExportSnapshot.fromBackupJson(Map<String, dynamic>.from(decodedJson));
      return await _runAtomicZipRestore(
        snapshot: snapshot,
        db: db,
        media: media,
        replaceExisting: replaceExisting,
        commitMedia: (session) => session.commitFromStagingDir(stagingDir),
        afterMediaCommitForTest: afterMediaCommitForTest,
      );
    } finally {
      if (stagingDir.existsSync()) {
        try {
          stagingDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    }
  }

  static Future<Uint8List> exportZipBytes(
    AppDb db,
    MediaStore media, {
    bool includeAiConfig = false,
  }) async {
    final snapshot = await db.exportSnapshot(includeAiConfig: includeAiConfig);
    final jsonText = const JsonEncoder.withIndent('  ').convert(snapshot.toJson());

    final uploads = <_ZipMediaEntry>[];
    for (final item in media.enumerateAllUploads()) {
      final bytes = await item.file.readAsBytes();
      uploads.add((relativePath: item.relativePath, bytes: bytes));
    }

    final zipBytes = await Isolate.run(() => _encodeZipInIsolate(jsonText, uploads));
    await db.saveLastBackupAt(AppDb.nowSqlStamp());
    return zipBytes;
  }

  static Future<StorageUsage> measureStorageUsage(
    AppDb db,
    MediaStore media,
  ) async {
    final dbBytes = db.databaseFileBytes();
    final mediaStats = media.storageStats();
    return StorageUsage(
      databaseBytes: dbBytes,
      mediaBytes: mediaStats.totalBytes,
      mediaFileCount: mediaStats.fileCount,
    );
  }

  /// Inspects a `.zip` or `.json` backup file on disk without mutating DB or media.
  static Future<BackupPreview> previewBackupFile({
    required File file,
    required String fileName,
    required AppDb db,
    required MediaStore media,
  }) async {
    final lowerName = fileName.toLowerCase();
    var looksLikeZip = lowerName.endsWith('.zip');
    if (!looksLikeZip) {
      final raf = await file.open();
      try {
        final header = await raf.read(2);
        looksLikeZip = header.length >= 2 && header[0] == 0x50 && header[1] == 0x4B;
      } finally {
        await raf.close();
      }
    }

    if (!looksLikeZip) {
      final String text;
      try {
        text = await file.readAsString();
      } catch (e) {
        throw FormatException('JSON 备份无法读取（编码或文件损坏）：$e');
      }
      final snapshot = _parseSnapshotJsonText(text);
      return _buildBackupPreview(
        fileName: fileName,
        isZip: false,
        snapshot: snapshot,
        mediaRelativePaths: const [],
        skippedInvalidEntries: 0,
        db: db,
        media: media,
      );
    }

    final zipPath = file.path;
    final inspected = await Isolate.run(
      () => _extractZipFromFileInIsolate(zipPath, null),
    );
    if (inspected.exportJsonText == null) {
      throw const FormatException('压缩包内未找到 export.json（请确认是 Delta 导出的 .zip 备份）。');
    }
    final snapshot = _parseSnapshotJsonText(inspected.exportJsonText!);
    return _buildBackupPreview(
      fileName: fileName,
      isZip: true,
      snapshot: snapshot,
      mediaRelativePaths: inspected.mediaRelativePaths,
      skippedInvalidEntries: inspected.skippedInvalidEntries,
      db: db,
      media: media,
    );
  }

  /// Inspects backup bytes in memory without mutating DB or media.
  static Future<BackupPreview> previewBackupBytes({
    required Uint8List bytes,
    required String fileName,
    required AppDb db,
    required MediaStore media,
  }) async {
    final lowerName = fileName.toLowerCase();
    final looksLikeZip = lowerName.endsWith('.zip') ||
        (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B);

    if (!looksLikeZip) {
      final String text;
      try {
        text = utf8.decode(bytes);
      } catch (e) {
        throw FormatException('JSON 备份无法读取（编码损坏）：$e');
      }
      final snapshot = _parseSnapshotJsonText(text);
      return _buildBackupPreview(
        fileName: fileName,
        isZip: false,
        snapshot: snapshot,
        mediaRelativePaths: const [],
        skippedInvalidEntries: 0,
        db: db,
        media: media,
      );
    }

    final bundle = await Isolate.run(
      () => _decodeZipInIsolate(bytes, includeMediaBytes: false),
    );
    if (bundle.exportJsonText == null) {
      throw const FormatException('压缩包内未找到 export.json（请确认是 Delta 导出的 .zip 备份）。');
    }
    final snapshot = _parseSnapshotJsonText(bundle.exportJsonText!);
    return _buildBackupPreview(
      fileName: fileName,
      isZip: true,
      snapshot: snapshot,
      mediaRelativePaths: bundle.mediaRelativePaths,
      skippedInvalidEntries: bundle.skippedInvalidEntries,
      db: db,
      media: media,
    );
  }

  /// Pure RFC-4180 UTF-8-with-BOM CSV builder for readable record exports.
  /// Unknown nutrition/metric values remain blank (`""`), never coerced to `0`.
  static CsvExportResult buildCsvFromEntries(
    List<EntryItem> entries, {
    String? startDate,
    String? endDate,
    bool includeTrash = false,
    Set<int> trashIds = const {},
  }) {
    final filtered = entries.where((e) {
      final d = e.occurredDate.trim();
      if (startDate != null && startDate.isNotEmpty && d.compareTo(startDate) < 0) {
        return false;
      }
      if (endDate != null && endDate.isNotEmpty && d.compareTo(endDate) > 0) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) {
        final dc = a.occurredDate.compareTo(b.occurredDate);
        if (dc != 0) return dc;
        final tc = a.occurredAt.compareTo(b.occurredAt);
        if (tc != 0) return tc;
        return a.id.compareTo(b.id);
      });

    final headers = <String>[
      '日期',
      '时间',
      '类型',
      '状态',
      '摘要',
      '原始文字',
      '热量(kcal)',
      '蛋白质(g)',
      '碳水(g)',
      '脂肪(g)',
      '高钠',
      '半份',
      '运动消耗(kcal)',
      '运动距离(km)',
      '运动时长(min)',
      '平均心率(bpm)',
      '体重(kg)',
      '体重(斤)',
      '睡眠(h)',
      '食品明细',
      '数据来源',
      'AI点评',
      '附件数量',
    ];

    String fmtOptDouble(double? v) {
      if (v == null || !v.isFinite) return '';
      final rounded = double.parse(v.toStringAsFixed(2));
      if ((rounded - rounded.round()).abs() < 0.001) {
        return rounded.round().toString();
      }
      return rounded.toStringAsFixed(1);
    }

    String kindLabel(String kind) => switch (kind) {
          EntryKinds.meal => '饮食',
          EntryKinds.workout => '运动',
          EntryKinds.weight => '体重',
          _ => '随记',
        };

    String statusLabel(EntryItem e) {
      if (includeTrash && trashIds.contains(e.id)) return '回收站';
      return switch (e.status) {
        EntryStatuses.draft => '草稿',
        EntryStatuses.pendingAi => '待整理',
        _ => '已确认',
      };
    }

    String timePart(String occurredAt) {
      final tIdx = occurredAt.indexOf('T');
      final raw = tIdx >= 0
          ? occurredAt.substring(tIdx + 1)
          : (occurredAt.contains(' ') ? occurredAt.split(' ').last : '');
      return raw.length >= 5 ? raw.substring(0, 5) : raw;
    }

    final buf = StringBuffer('\uFEFF');
    buf.write(headers.map(escapeCsvField).join(','));
    buf.write('\r\n');

    String? minDate;
    String? maxDate;
    for (final e in filtered) {
      final d = e.occurredDate.trim();
      if (isValidIsoDateKey(d)) {
        if (minDate == null || d.compareTo(minDate) < 0) minDate = d;
        if (maxDate == null || d.compareTo(maxDate) > 0) maxDate = d;
      }
      final items = e.mealItems;
      final itemTexts = <String>[];
      final sources = <String>{};
      final topSource = (e.payload['source'] ?? '').toString().trim();
      if (topSource.isNotEmpty) {
        sources.add(FoodSourceLabels.normalize(topSource));
      }
      for (final item in items) {
        final parts = <String>[item.name];
        final amt = item.displayAmount;
        if (amt != null && amt.isNotEmpty) parts.add(amt);
        final details = <String>[];
        if (item.knownKcal != null) details.add('${item.knownKcal}kcal');
        final itemSrc = (item.source ?? '').trim();
        if (itemSrc.isNotEmpty) {
          final norm = FoodSourceLabels.normalize(itemSrc);
          sources.add(norm);
          details.add(norm);
        }
        final tail = details.isEmpty ? '' : ' (${details.join('; ')})';
        itemTexts.add('${parts.join(' ')}$tail');
      }

      final hasActiveKcal = e.payload['active_kcal'] != null;
      final activeKcalStr =
          (e.kind == EntryKinds.workout || hasActiveKcal) && e.payload['active_kcal'] != null
              ? e.activeKcal.toString()
              : '';
      final row = <String>[
        e.occurredDate,
        timePart(e.occurredAt),
        kindLabel(e.kind),
        statusLabel(e),
        e.summary,
        e.rawText,
        e.knownKcal?.toString() ?? '',
        fmtOptDouble(e.knownProteinG),
        fmtOptDouble(e.knownCarbsG),
        fmtOptDouble(e.knownFatG),
        e.kind == EntryKinds.meal && e.isHighSodium ? '是' : '',
        e.kind == EntryKinds.meal && e.isHalved ? '是' : '',
        activeKcalStr,
        fmtOptDouble(e.distanceKm),
        e.durationMin?.toString() ?? '',
        e.avgHr?.toString() ?? '',
        fmtOptDouble(e.kg),
        fmtOptDouble(e.jin),
        fmtOptDouble(e.sleepHours),
        itemTexts.join('; '),
        sources.join(' / '),
        e.aiComment,
        e.mediaUrls.length.toString(),
      ];
      buf.write(row.map(escapeCsvField).join(','));
      buf.write('\r\n');
    }

    final csvText = buf.toString();
    final dateRangeLabel = (minDate == null || maxDate == null)
        ? (startDate != null && endDate != null
            ? '$startDate ～ $endDate'
            : '无记录日期')
        : (minDate == maxDate ? minDate : '$minDate ～ $maxDate');

    return CsvExportResult(
      csvText: csvText,
      rowCount: filtered.length,
      byteLength: utf8.encode(csvText).length,
      dateRangeLabel: dateRangeLabel,
    );
  }

  static Future<CsvExportResult> buildCsvExport(
    AppDb db, {
    String? startDate,
    String? endDate,
    bool includeTrash = false,
  }) async {
    final active = await db.getEntries(limit: 100000);
    final trash = includeTrash ? await db.getDeletedEntries(limit: 100000) : const <EntryItem>[];
    final trashIds = {for (final t in trash) t.id};
    return buildCsvFromEntries(
      [...active, ...trash],
      startDate: startDate,
      endDate: endDate,
      includeTrash: includeTrash,
      trashIds: trashIds,
    );
  }

  static Future<CsvExportResult> exportCsvToFile(
    AppDb db, {
    required String outputPath,
    String? startDate,
    String? endDate,
    bool includeTrash = false,
  }) async {
    final res = await buildCsvExport(
      db,
      startDate: startDate,
      endDate: endDate,
      includeTrash: includeTrash,
    );
    final outFile = File(outputPath);
    if (!outFile.parent.existsSync()) {
      outFile.parent.createSync(recursive: true);
    }
    await outFile.writeAsBytes(utf8.encode(res.csvText), flush: true);
    return res;
  }

  static Future<ImportResult> importBackupBytes({
    required Uint8List bytes,
    required String fileName,
    required AppDb db,
    required MediaStore media,
    bool replaceExisting = false,
    @visibleForTesting Future<void> Function()? afterMediaCommitForTest,
  }) async {
    final lowerName = fileName.toLowerCase();
    final looksLikeZip = lowerName.endsWith('.zip') ||
        (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B);

    if (!looksLikeZip) {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) {
        throw const FormatException('JSON 备份格式无效');
      }
      final snapshot = ExportSnapshot.fromBackupJson(Map<String, dynamic>.from(decoded));
      return db.importSnapshot(snapshot, replaceExisting: replaceExisting);
    }

    final bundle = await Isolate.run(() => _decodeZipInIsolate(bytes));
    if (bundle.exportJsonText == null) {
      throw const FormatException('压缩包内未找到 export.json（请确认是 Delta 导出的 .zip 备份）。');
    }

    final decodedJson = jsonDecode(bundle.exportJsonText!);
    if (decodedJson is! Map) {
      throw const FormatException('export.json 格式无效');
    }
    final snapshot = ExportSnapshot.fromBackupJson(Map<String, dynamic>.from(decodedJson));
    return await _runAtomicZipRestore(
      snapshot: snapshot,
      db: db,
      media: media,
      replaceExisting: replaceExisting,
      commitMedia: (session) => session.commitFromBytes(bundle.mediaFiles),
      afterMediaCommitForTest: afterMediaCommitForTest,
    );
  }
}
