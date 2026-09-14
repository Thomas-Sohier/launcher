import 'package:flutter/foundation.dart';

enum AppProfile { pausable, realtime, background }

enum GuideAction { pauseMenu, background, disconnect, close }

enum EntryType { native, x11 }

/// Launch details independent from the source that published an application.
@immutable
class ApplicationLaunchSpec {
  const ApplicationLaunchSpec(
      {required this.executable,
      this.arguments = const [],
      this.cwd,
      this.fullscreen = true,
      this.type = EntryType.native,
      this.profile = AppProfile.pausable,
      this.guideAction = GuideAction.pauseMenu});
  final String executable;
  final List<String> arguments;
  final String? cwd;
  final bool fullscreen;
  final EntryType type;
  final AppProfile profile;
  final GuideAction guideAction;
}

abstract interface class CatalogNode {
  String get id;
  String get title;
  String? get subtitle;
  String? get badge;
  Uri? get artwork;
}

abstract interface class CatalogFolder implements CatalogNode {
  List<CatalogNode> get children;
}

abstract interface class CatalogSection {
  String get name;
  List<CatalogNode> get entries;
}

@immutable
class CatalogApplicationSection implements CatalogSection {
  const CatalogApplicationSection({required this.name, required this.entries});
  @override
  final String name;
  @override
  final List<CatalogApplication> entries;
}

@immutable
class CatalogNodeSection implements CatalogSection {
  const CatalogNodeSection({required this.name, required this.entries});
  @override
  final String name;
  @override
  final List<CatalogNode> entries;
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
}

/// Compatibility convenience for consumers iterating a heterogeneous section.
extension CatalogNodeLaunch on CatalogNode {
  ApplicationLaunchSpec get launchSpec =>
      (this as CatalogApplication).launchSpec;
}

/// Adapts a source-specific application while enforcing a stable namespace.
@immutable
class CatalogApplicationAdapter implements CatalogApplication {
  const CatalogApplicationAdapter({
    required this.namespace,
    required this.sourceId,
    required this.title,
    required this.launchSpec,
    this.subtitle,
    this.badge,
    this.artwork,
  });

  final String namespace;
  final String sourceId;
  @override
  String get id => '$namespace:$sourceId';
  @override
  final String title;
  @override
  final String? subtitle;
  @override
  final String? badge;
  @override
  final Uri? artwork;
  @override
  final ApplicationLaunchSpec launchSpec;
}
