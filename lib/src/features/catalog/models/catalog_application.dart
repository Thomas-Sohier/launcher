import 'package:flutter/foundation.dart';

enum AppProfile { pausable, realtime, background }

/// Action performed when Guide is pressed.
///
/// [pauseMenu] is the historical local-app value. [openMenu] is explicit and
/// keeps the menu open without suspending the client.
enum GuideAction { pauseMenu, openMenu, background, disconnect, close }

/// Where a tile comes from. `steam`, `flatpak` and `desktop` are the
/// installed-application sources (`AppSourcePort`); each can be grouped into
/// a folder through `folder_sources`, like `local`.
enum CatalogSourceKind { local, steam, flatpak, desktop, emulation, other }

/// `CatalogSource.groupId` (and id namespace) of the games found in the game
/// folders: local entries that are not user additions.
const gamesGroupId = 'games';

/// Order of the home rows, their folders and the favourites: last launched
/// first as on the console, or the order of the configuration.
enum HomeOrder { recent, config }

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

/// Launch details independent from the source that published an application.
@immutable
class ApplicationLaunchSpec {
  const ApplicationLaunchSpec({
    required this.executable,
    List<String> arguments = const [],
    this.cwd,
    this.fullscreen = true,
    this.profile = AppProfile.pausable,
    this.guideAction = GuideAction.pauseMenu,
    this.steamAppId,
    this.environment = const {},
    this.processTree = false,
    this.wrapper = const [],
  }) : _arguments = arguments;
  final String executable;
  final List<String> _arguments;
  List<String> get arguments => List.unmodifiable(_arguments);
  final String? cwd;
  final bool fullscreen;
  final AppProfile profile;
  final GuideAction guideAction;

  /// Steam appid when the application is a Steam game. The spec still starts
  /// the Steam client (`steam -silent steam://rungameid/<id>`); the id lets a
  /// compositor backend recognise the game's window (`STEAM_GAME`) instead of
  /// following the client's.
  final int? steamAppId;

  /// Variables added to the launcher's own environment for this program
  /// (`WINEPREFIX`, `PROTONPATH`…).
  final Map<String, String> environment;

  /// Follow every descendant of the program rather than its process group:
  /// Proton's container starts the game in a session of its own. Signals
  /// then reach the tree, and the window may take as long as a Steam game's.
  final bool processTree;

  /// Program and arguments put before the game's own command, when a store
  /// starts it (Steam); [environment] is then meant for the game as well.
  final List<String> wrapper;

  /// The same launch, through another command or with other variables.
  ApplicationLaunchSpec copyWith({
    String? executable,
    List<String>? arguments,
    Map<String, String>? environment,
    List<String>? wrapper,
  }) => ApplicationLaunchSpec(
    executable: executable ?? this.executable,
    arguments: arguments ?? _arguments,
    cwd: cwd,
    fullscreen: fullscreen,
    profile: profile,
    guideAction: guideAction,
    steamAppId: steamAppId,
    environment: environment ?? this.environment,
    processTree: processTree,
    wrapper: wrapper ?? this.wrapper,
  );

  @override
  bool operator ==(Object other) =>
      other is ApplicationLaunchSpec &&
      executable == other.executable &&
      listEquals(arguments, other.arguments) &&
      cwd == other.cwd &&
      fullscreen == other.fullscreen &&
      profile == other.profile &&
      guideAction == other.guideAction &&
      steamAppId == other.steamAppId &&
      mapEquals(environment, other.environment) &&
      processTree == other.processTree &&
      listEquals(wrapper, other.wrapper);

  @override
  int get hashCode => Object.hash(
    executable,
    Object.hashAll(arguments),
    cwd,
    fullscreen,
    profile,
    guideAction,
    steamAppId,
    Object.hashAllUnordered(
      environment.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    processTree,
    Object.hashAll(wrapper),
  );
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
  CatalogApplicationSection({
    required this.name,
    required List<CatalogApplication> entries,
  }) : entries = List.unmodifiable(entries);
  @override
  final String name;
  @override
  final List<CatalogApplication> entries;

  @override
  bool operator ==(Object other) =>
      other is CatalogApplicationSection &&
      name == other.name &&
      listEquals(entries, other.entries);

  @override
  int get hashCode => Object.hash(name, Object.hashAll(entries));
}

@immutable
class CatalogNodeSection implements CatalogSection {
  CatalogNodeSection({required this.name, required List<CatalogNode> entries})
    : entries = List.unmodifiable(entries);
  @override
  final String name;
  @override
  final List<CatalogNode> entries;

  @override
  bool operator ==(Object other) =>
      other is CatalogNodeSection &&
      name == other.name &&
      listEquals(entries, other.entries);

  @override
  int get hashCode => Object.hash(name, Object.hashAll(entries));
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

/// Compatibilité pour les vues qui manipulent une section hétérogène. Le
/// contrôle de type rend l'opération explicitement invalide pour un dossier.
extension CatalogNodeLaunch on CatalogNode {
  ApplicationLaunchSpec get launchSpec {
    if (this case final CatalogApplication application) {
      return application.launchSpec;
    }
    throw StateError('Catalog folders do not have a launch spec');
  }
}

/// Adapts a source-specific application while enforcing a stable namespace.
@immutable
class CatalogApplicationAdapter implements CatalogApplication {
  const CatalogApplicationAdapter({
    required this.namespace,
    required this.sourceId,
    required this.title,
    required this.launchSpec,
    this.source = const CatalogSource(kind: CatalogSourceKind.other),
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
  final CatalogSource source;
  @override
  final String? badge;
  @override
  final Uri? artwork;
  @override
  final ApplicationLaunchSpec launchSpec;

  @override
  bool operator ==(Object other) =>
      other is CatalogApplicationAdapter &&
      namespace == other.namespace &&
      sourceId == other.sourceId &&
      title == other.title &&
      subtitle == other.subtitle &&
      badge == other.badge &&
      artwork == other.artwork &&
      source == other.source &&
      launchSpec == other.launchSpec;

  @override
  int get hashCode => Object.hash(
    namespace,
    sourceId,
    title,
    subtitle,
    badge,
    artwork,
    source,
    launchSpec,
  );
}
