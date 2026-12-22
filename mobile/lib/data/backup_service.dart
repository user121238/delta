import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:archive/archive_io.dart';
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
  String uploadsRootPath,
  bool replaceExisting,
) {
  final input = InputFileStream(zipPath);
  String? exportJsonText;
  var importedMediaFiles = 0;
  final rootNorm = p.normalize(uploadsRootPath) + p.separator;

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

        final targetPath = p.normalize(p.joinAll([uploadsRootPath, ...segments]));
        if (!targetPath.startsWith(rootNorm)) continue;

        final targetFile = File(targetPath);
        if (replaceExisting || !targetFile.existsSync()) {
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
        }
        file.clear();
      }
    }
  } finally {
    input.closeSync();
  }

  return (exportJsonText: exportJsonText, importedMediaFiles: importedMediaFiles);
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
      final snapshot = ExportSnapshot.fromJson(Map<String, dynamic>.from(decoded));
      return db.importSnapshot(snapshot, replaceExisting: replaceExisting);
    }

    final zipPath = file.path;
    final uploadsRootPath = media.uploadsRoot.path;
    final extracted = await Isolate.run(
      () => _extractZipFromFileInIsolate(zipPath, uploadsRootPath, replaceExisting),
    );
    if (extracted.exportJsonText == null) {
      throw const FormatException('压缩包内未找到 export.json（请确认是 Delta 导出的 .zip 备份）。');
    }

    final decodedJson = jsonDecode(extracted.exportJsonText!);
    if (decodedJson is! Map) {
      throw const FormatException('export.json 格式无效');
    }
    final snapshot = ExportSnapshot.fromJson(Map<String, dynamic>.from(decodedJson));
    return db.importSnapshot(
      snapshot,
      replaceExisting: replaceExisting,
      importedMediaFiles: extracted.importedMediaFiles,
    );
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
  }) async {
    final lowerName = fileName.toLowerCase();
    final looksLikeZip = lowerName.endsWith('.zip') ||
        (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B);

    if (!looksLikeZip) {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) {
        throw const FormatException('JSON 备份格式无效');
      }
      final snapshot = ExportSnapshot.fromJson(Map<String, dynamic>.from(decoded));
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
    final snapshot = ExportSnapshot.fromJson(Map<String, dynamic>.from(decodedJson));

    var importedMediaFiles = 0;
    final rootNorm = p.normalize(media.uploadsRoot.path) + p.separator;

    for (final mediaItem in bundle.mediaFiles) {
      final segments = mediaItem.relativePath.split('/').where((s) => s.isNotEmpty).toList();
      if (segments.isEmpty || segments.contains('..')) continue;

      final targetPath = p.normalize(p.joinAll([media.uploadsRoot.path, ...segments]));
      if (!targetPath.startsWith(rootNorm)) continue;

      final targetFile = File(targetPath);
      if (replaceExisting || !targetFile.existsSync()) {
        if (!targetFile.parent.existsSync()) {
          await targetFile.parent.create(recursive: true);
        }
        await targetFile.writeAsBytes(mediaItem.bytes, flush: true);
        importedMediaFiles++;
      }
    }

    return db.importSnapshot(
      snapshot,
      replaceExisting: replaceExisting,
      importedMediaFiles: importedMediaFiles,
    );
  }
}
