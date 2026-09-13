import 'dart:io';

/// Resolve user artwork relative to the configuration folder on the host OS.
String resolveAssetPath(String root, String path) =>
    File(path).isAbsolute ? path : '$root/$path';
