import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

/// Resolve user artwork relative to the configuration folder on the host OS.
String resolveAssetPath(String root, String path) =>
    File(path).isAbsolute ? path : p.join(root, path);

/// The image behind a resolved file path, for the widgets that display it: they
/// take an [ImageProvider] and know nothing of files. Null without a path.
ImageProvider? fileImage(String? path) =>
    path == null ? null : FileImage(File(path));
