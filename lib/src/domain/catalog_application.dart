import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';

/// Where a tile comes from. `steam`, `flatpak` and `desktop` are the
/// installed-application sources (`AppSourcePort`); each can be grouped into
/// a folder through `folder_sources`, like `local`.
enum CatalogSourceKind { local, steam, flatpak, desktop, emulation, other }

@immutable
class CatalogSource {
  const CatalogSource({required this.kind, this.groupId});

  final CatalogSourceKind kind;
  final String? groupId;

  @override
  bool operator ==(Object other) =>
      other is CatalogSource && kind == other.kind && groupId == other.groupId;

  @override
  int get hashCode => Object.hash(kind, groupId);
}

abstract interface class CatalogNode {
  String get id;
  String get title;
  String? get subtitle;
  String? get badge;
  Uri? get artwork;
}

abstract interface class CatalogSection {
  String get name;
  List<CatalogNode> get entries;
}

abstract interface class CatalogApplication implements CatalogNode {
  @override
  String get id;
  @override
  String get title;
  @override
  String? get subtitle;
  @override
  String? get badge;
  @override
  Uri? get artwork;
  ApplicationLaunchSpec get launchSpec;
  CatalogSource get source;
}
