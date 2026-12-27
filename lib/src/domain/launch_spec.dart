import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Whether [path] names a Windows executable (`.exe`, case-insensitive).
bool isWindowsExecutable(String path) =>
    p.extension(path).toLowerCase() == '.exe';

/// First argument in [args] naming a Windows executable (`.exe`), or null.
/// Scans all arguments so flags placed before the `.exe` do not hide it.
String? findWindowsExecutableArg(List<String> args) {
  for (final arg in args) {
    if (isWindowsExecutable(arg)) return arg;
  }
  return null;
}

/// Whether [spec] targets a Windows/Wine/Proton executable.
bool isWindowsLaunchSpec(ApplicationLaunchSpec spec) =>
    spec.processTree ||
    isWindowsExecutable(spec.executable) ||
    findWindowsExecutableArg(spec.arguments) != null;

enum AppProfile { pausable, realtime, background }

/// Action performed when Guide is pressed.
///
/// [pauseMenu] is the historical local-app value. [openMenu] is explicit and
/// keeps the menu open without suspending the client.
enum GuideAction { pauseMenu, openMenu, background, disconnect, close }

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
    this.steamClient = false,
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

  /// Opens the Steam client itself (Big Picture) rather than a program: one
  /// already running is reused, and the session lasts as long as the client.
  final bool steamClient;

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
    steamClient: steamClient,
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
      listEquals(wrapper, other.wrapper) &&
      steamClient == other.steamClient;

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
    steamClient,
  );
}
