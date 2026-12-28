import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:path/path.dart' as p;

class MediaStore {
  final Directory dataDir;
  late final Directory uploadsRoot;

  MediaStore(this.dataDir) {
    uploadsRoot = Directory(p.join(dataDir.path, 'uploads'));
    if (!uploadsRoot.existsSync()) {
      uploadsRoot.createSync(recursive: true);
    }
  }

  static final Random _rng = Random.secure();

  Future<String> saveImageBytes(Uint8List bytes, {String ext = '.jpg'}) async {
    final now = DateTime.now();
    final monthFolder = '${now.year}${now.month.toString().padLeft(2, '0')}';
    final targetDir = Directory(p.join(uploadsRoot.path, monthFolder));
    if (!targetDir.existsSync()) {
      await targetDir.create(recursive: true);
    }

    final cleanExt = ext.startsWith('.') ? ext.toLowerCase() : '.${ext.toLowerCase()}';
    final stamp = '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    final suffix = List.generate(8, (_) => _rng.nextInt(16).toRadixString(16)).join();
    final fileName = '${stamp}_$suffix$cleanExt';
    final fullPath = p.join(targetDir.path, fileName);
    await File(fullPath).writeAsBytes(bytes, flush: true);
    return '/uploads/$monthFolder/$fileName';
  }

  Future<List<String>> saveImageFiles(List<File> files, {int maxCount = 9}) async {
    final saved = <String>[];
    for (final file in files.take(maxCount)) {
      if (!file.existsSync()) continue;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) continue;
      final ext = p.extension(file.path);
      final normalizedExt = const {'.png', '.webp', '.gif', '.jpg', '.jpeg'}.contains(ext.toLowerCase())
          ? (ext.toLowerCase() == '.jpeg' ? '.jpg' : ext.toLowerCase())
          : '.jpg';
      saved.add(await saveImageBytes(bytes, ext: normalizedExt));
    }
    return saved;
  }

  File? resolveFile(String relativeUrl) {
    if (!relativeUrl.startsWith('/uploads/')) return null;
    final sub = relativeUrl.substring('/uploads/'.length);
    final segments = sub.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;

    final candidate = p.normalize(p.joinAll([uploadsRoot.path, ...segments]));
    final rootPrefix = p.normalize(uploadsRoot.path) + p.separator;
    if (!candidate.startsWith(rootPrefix)) return null;
    return File(candidate);
  }

  Future<List<String>> loadAsDataUrls(List<String> relativeUrls) async {
    final out = <String>[];
    for (final url in relativeUrls) {
      final f = resolveFile(url);
      if (f == null || !f.existsSync()) continue;
      final bytes = await f.readAsBytes();
      final ext = p.extension(f.path).toLowerCase();
      final mime = switch (ext) {
        '.png' => 'image/png',
        '.webp' => 'image/webp',
        '.gif' => 'image/gif',
        _ => 'image/jpeg',
      };
      out.add('data:$mime;base64,${base64Encode(bytes)}');
    }
    return out;
  }

  Future<String?> fileToDataUrl(File file) async {
    if (!file.existsSync()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    final ext = p.extension(file.path).toLowerCase();
    final mime = switch (ext) {
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      _ => 'image/jpeg',
    };
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }

  int cleanupOrphanFiles(Set<String> referencedUrls) {
    if (!uploadsRoot.existsSync()) return 0;
    var deleted = 0;
    for (final entity in uploadsRoot.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final rel = p.relative(entity.path, from: uploadsRoot.path).replaceAll('\\', '/');
      final url = '/uploads/$rel';
      if (referencedUrls.contains(url)) continue;
      try {
        entity.deleteSync();
        deleted++;
      } catch (_) {
        // ignore transient delete errors
      }
    }
    return deleted;
  }

  List<({String relativePath, File file})> enumerateAllUploads() {
    if (!uploadsRoot.existsSync()) return const [];
    final out = <({String relativePath, File file})>[];
    for (final entity in uploadsRoot.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final rel = p.relative(entity.path, from: uploadsRoot.path).replaceAll('\\', '/');
      out.add((relativePath: rel, file: entity));
    }
    return out;
  }

  /// Returns the count and total size in bytes of all files under `uploads/`.
  ({int fileCount, int totalBytes}) storageStats() {
    var count = 0;
    var bytes = 0;
    for (final item in enumerateAllUploads()) {
      try {
        bytes += item.file.lengthSync();
        count++;
      } catch (_) {
        // Skip files removed or unreadable during inspection.
      }
    }
    return (fileCount: count, totalBytes: bytes);
  }
}
