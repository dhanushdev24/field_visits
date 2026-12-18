import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Copies a picked photo into the app's own documents folder, so it
/// survives restarts (picker temp files can be cleaned up by the OS).
///
/// The database stores a path *relative* to the documents folder. On iOS
/// the absolute container path can change between installs and updates,
/// so an absolute path saved today may point nowhere tomorrow.
class PhotoStorage {
  static String? _docsPath;

  /// Call once at startup.
  static Future<void> init() async {
    _docsPath = (await getApplicationDocumentsDirectory()).path;
  }

  /// Copies [sourcePath] in and returns the relative path to store.
  static Future<String> keep(String sourcePath, String visitId) async {
    // Resolve fresh: the app's data folder can move (see class doc).
    await init();
    final docs = _docsPath!;
    final dir = Directory(p.join(docs, 'photos'));
    await dir.create(recursive: true);
    final ext = p.extension(sourcePath).isEmpty
        ? '.jpg'
        : p.extension(sourcePath);
    final relative = p.join('photos', '$visitId$ext');
    await File(sourcePath).copy(p.join(docs, relative));
    return relative;
  }

  /// The file for a stored relative path, or null if it is missing.
  static File? fileFor(String? relative) {
    if (relative == null || _docsPath == null) return null;
    final f = File(p.join(_docsPath!, relative));
    return f.existsSync() ? f : null;
  }
}
