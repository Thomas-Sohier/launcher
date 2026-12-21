import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/shared/assets/image_bytes.dart';

/// Stores [bytes] in [cache] and returns the file, or null when they are not
/// an image the tiles can show. Files are named after their content: a cover
/// replaced on disk gets a new name, so the image cache never shows the old
/// one, and two sources of one picture share a file.
Future<String?> cacheArtworkBytes(String cache, Uint8List bytes) async {
  if (bytes.length > maxArtworkBytes || !isDisplayableImage(bytes)) return null;
  try {
    final file = File(p.join(cache, '${sha1.convert(bytes)}.img'));
    if (!await file.exists()) {
      await file.parent.create(recursive: true);
      // Written aside then renamed: a file cut short by a crash would
      // otherwise be trusted on every later scan.
      final partial = File('${file.path}.part');
      await partial.writeAsBytes(bytes, flush: true);
      await partial.rename(file.path);
    }
    return file.path;
  } on FileSystemException {
    return null;
  }
}

/// Removes from [cache] every file not in [kept].
Future<void> pruneArtworkCache(String cache, Set<String> kept) async {
  try {
    await for (final entity in Directory(cache).list()) {
      if (entity is File && !kept.contains(entity.path)) await entity.delete();
    }
  } on FileSystemException {
    // No cache yet, or one we cannot clean: neither hides a cover.
  }
}
