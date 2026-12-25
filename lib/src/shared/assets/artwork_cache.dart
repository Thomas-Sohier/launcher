import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/shared/assets/image_bytes.dart';
import 'package:switch_launcher/src/shared/io/atomic_file.dart';

final _inFlight = <String, Future<String?>>{};

/// Stores [bytes] in [cache] and returns the file, or null when they are not
/// an image the tiles can show. Files are named after their content: a cover
/// replaced on disk gets a new name, so the image cache never shows the old
/// one, and two sources of one picture share a file.
Future<String?> cacheArtworkBytes(String cache, Uint8List bytes) {
  if (!isValidArtworkBytes(bytes)) return Future.value();
  final path = p.join(cache, '${sha1.convert(bytes)}.img');
  final existing = _inFlight[path];
  if (existing != null) return existing;
  // Coalesce concurrent writes of identical artwork so two tiles sharing the
  // same cover never race on the sibling `.part` file.
  final future = () async {
    try {
      final file = File(path);
      if (!await file.exists()) {
        // Written aside then renamed: a file cut short by a crash would
        // otherwise be trusted on every later scan.
        await atomicWriteBytes(file.path, bytes);
      }
      return file.path;
    } on FileSystemException {
      return null;
    }
  }();
  _inFlight[path] = future;
  return future.whenComplete(() {
    if (identical(_inFlight[path], future)) _inFlight.remove(path);
  });
}

/// Fetches artwork bytes for every item in [items], caches valid images under
/// [cache] by content hash, and prunes stale files no longer referenced.
/// Errors from [fetch] are isolated per item so one bad cover never hides the
/// rest.
Future<List<(T, String?)>> cacheAndPruneArtwork<T>(
  String cache,
  Iterable<T> items,
  Future<Uint8List?> Function(T item) fetch,
) async {
  final results = await Future.wait(
    items.map((item) async {
      String? file;
      try {
        final bytes = await fetch(item);
        if (bytes != null) {
          file = await cacheArtworkBytes(cache, bytes);
        }
      } on Exception {
        file = null; // a missing or unreadable cover is local to one tile
      }
      return (item, file);
    }),
  );
  await pruneArtworkCache(cache, {
    for (final (_, file) in results)
      if (file != null) file,
  });
  return results;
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
