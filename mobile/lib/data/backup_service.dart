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
typedef _DecodedZipBundle = ({String? exportJsonText, List<_ZipMediaEntry> mediaFiles});
typedef _StreamExtractResult = ({String? exportJsonText, int importedMediaFiles});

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
  String stagingRootPath,
) {
  final input = InputFileStream(zipPath);
  String? exportJsonText;
  var importedMediaFiles = 0;
  final rootNorm = p.normalize(stagingRootPath) + p.separator;

  try {
    final archive = ZipDecoder().decodeStream(input);
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final normalized = file.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
      if (normalized.isEmpty || normalized.split('/').contains('..')) continue;

      if (normalized == 'export.json') {
        final content = file.content;
        exportJsonText = utf8.decode(content);
        file.clear();
        continue;
      }

      if (normalized.startsWith('uploads/')) {
        final rel = normalized.substring('uploads/'.length);
        final segments = rel.split('/').where((s) => s.isNotEmpty).toList();
        if (segments.isEmpty || segments.contains('..')) continue;

        final targetPath = p.normalize(p.joinAll([stagingRootPath, ...segments]));
        if (!targetPath.startsWith(rootNorm)) continue;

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
        importedMediaFiles++;
        file.clear();
      }
    }
  } finally {
    input.closeSync();
  }

  return (exportJsonText: exportJsonText, importedMediaFiles: importedMediaFiles);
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

_DecodedZipBundle _decodeZipInIsolate(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  String? exportJsonText;
  final mediaFiles = <_ZipMediaEntry>[];

  for (final file in archive.files) {
    if (!file.isFile) continue;
    final normalized = file.name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
    if (normalized.isEmpty || normalized.split('/').contains('..')) continue;

    if (normalized == 'export.json') {
      exportJsonText = utf8.decode(file.content);
      continue;
    }

    if (normalized.startsWith('uploads/')) {
      final rel = normalized.substring('uploads/'.length);
      if (rel.isNotEmpty) {
        mediaFiles.add((relativePath: rel, bytes: Uint8List.fromList(file.content)));
      }
    }
  }
  return (exportJsonText: exportJsonText, mediaFiles: mediaFiles);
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
