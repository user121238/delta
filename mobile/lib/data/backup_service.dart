import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../models/delta_models.dart';
import 'app_db.dart';
import 'media_store.dart';

typedef _ZipMediaEntry = ({String relativePath, Uint8List bytes});
typedef _DecodedZipBundle = ({String? exportJsonText, List<_ZipMediaEntry> mediaFiles});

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

    return Isolate.run(() => _encodeZipInIsolate(jsonText, uploads));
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
      throw const FormatException('压缩包内未找到 export.json（请用服务端新版备份或重新导出 .zip）。');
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

  static Future<ImportResult> pullFromServer({
    required String serverUrl,
    required String pin,
    required AppDb db,
    required MediaStore media,
    bool replaceExisting = false,
  }) async {
    final base = serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) throw ArgumentError('请先填写服务器地址');

    final headers = <String, String>{};
    if (pin.trim().isNotEmpty) headers['X-Delta-Pin'] = pin.trim();

    final resp = await http
        .get(Uri.parse('$base/api/export'), headers: headers)
        .timeout(const Duration(seconds: 60));

    if (resp.statusCode == 401) {
      throw Exception('服务器访问密码（PIN）校验失败');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('拉取服务器备份失败 (${resp.statusCode})');
    }

    return importBackupBytes(
      bytes: resp.bodyBytes,
      fileName: 'server-export.zip',
      db: db,
      media: media,
      replaceExisting: replaceExisting,
    );
  }

  static Future<Map<String, dynamic>> pushToServer({
    required String serverUrl,
    required String pin,
    required AppDb db,
    required MediaStore media,
    bool replaceExisting = false,
  }) async {
    final base = serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) throw ArgumentError('请先填写服务器地址');

    final zipBytes = await exportZipBytes(db, media);
    final req = http.MultipartRequest('POST', Uri.parse('$base/api/import'));
    if (pin.trim().isNotEmpty) {
      req.headers['X-Delta-Pin'] = pin.trim();
    }
    req.fields['mode'] = replaceExisting ? 'replace' : 'merge';
    req.files.add(
      http.MultipartFile.fromBytes(
        'file',
        zipBytes,
        filename: 'delta-mobile-sync.zip',
      ),
    );

    final streamed = await req.send().timeout(const Duration(seconds: 90));
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode == 401) {
      throw Exception('服务器访问密码（PIN）校验失败');
    }
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception('上传至服务器失败 (${streamed.statusCode}): $body');
    }
    return Map<String, dynamic>.from(jsonDecode(body) as Map);
  }
}
