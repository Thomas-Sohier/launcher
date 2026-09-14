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

abstract interface class CatalogSection {
  String get name;
  List<CatalogApplication> get entries;
}

@immutable
class CatalogApplicationSection implements CatalogSection {
  const CatalogApplicationSection({required this.name, required this.entries});
  @override
  final String name;
  @override
  final List<CatalogApplication> entries;
}

abstract interface class CatalogApplication {
  String get id;
  String get title;
  String? get subtitle;
  String? get badge;
  Uri? get artwork;
  ApplicationLaunchSpec get launchSpec;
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
