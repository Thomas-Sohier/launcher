// Atomic file writes: content goes to a sibling `.part` file, is flushed, and
// is then renamed over the target so readers never observe a truncated file.

import 'dart:io';
import 'dart:typed_data';

/// Writes [contents] to [path] atomically by flushing a sibling `.part` file
/// and renaming it into place.
///
/// When [beforeRename] is supplied, it runs against the temporary file path
/// before the atomic rename (for example, to `chmod` an executable script).
Future<void> atomicWriteString(
  String path,
  String contents, {
  Future<void> Function(String partialPath)? beforeRename,
}) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  final partial = File('$path.part');
  await partial.writeAsString(contents, flush: true);
  if (beforeRename != null) {
    await beforeRename(partial.path);
  }
  await partial.rename(path);
}

/// Writes [bytes] to [path] atomically by flushing a sibling `.part` file and
/// renaming it into place.
Future<void> atomicWriteBytes(String path, Uint8List bytes) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  final partial = File('$path.part');
  await partial.writeAsBytes(bytes, flush: true);
  await partial.rename(path);
}
