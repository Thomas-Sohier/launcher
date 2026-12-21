import 'package:path/path.dart' as p;

/// Where the sources look, derived from the process environment. Injected so
/// a test points every path at a temporary tree instead of the real `$HOME`.
class SourceEnvironment {
  const SourceEnvironment({
    required this.home,
    required this.dataHome,
    required this.dataDirs,
    this.currentDesktops = const [],
    this.executableDirs = const [],
  });

  factory SourceEnvironment.fromMap(Map<String, String> env) {
    final home = env['HOME'] ?? '';
    String nonEmpty(String? value, String fallback) =>
        value == null || value.isEmpty ? fallback : value;
    return SourceEnvironment(
      home: home,
      dataHome: nonEmpty(
        env['XDG_DATA_HOME'],
        p.posix.join(home, '.local/share'),
      ),
      dataDirs: nonEmpty(
        env['XDG_DATA_DIRS'],
        '/usr/local/share:/usr/share',
      ).split(':').where((dir) => dir.isNotEmpty).toList(growable: false),
      executableDirs: (env['PATH'] ?? '')
          .split(':')
          .where((dir) => dir.isNotEmpty)
          .toList(growable: false),
      currentDesktops: (env['XDG_CURRENT_DESKTOP'] ?? '')
          .split(':')
          .where((name) => name.isNotEmpty)
          .toList(growable: false),
    );
  }

  final String home;
  final String dataHome;

  /// `XDG_DATA_DIRS`, most important first.
  final List<String> dataDirs;

  /// `XDG_CURRENT_DESKTOP`, for `OnlyShowIn` / `NotShowIn`.
  final List<String> currentDesktops;

  /// `PATH`, to find a program by name without a shell.
  final List<String> executableDirs;

  /// Where Flatpak exports `.desktop` files and icons: system, then user.
  List<String> get flatpakExports => [
    '/var/lib/flatpak/exports/share',
    p.posix.join(dataHome, 'flatpak/exports/share'),
  ];

  /// `.desktop` folders of the system and the user, Flatpak exports aside.
  List<String> get desktopApplicationDirs => [
    p.posix.join(dataHome, 'applications'),
    for (final dir in dataDirs)
      if (!dir.contains('flatpak/exports')) p.posix.join(dir, 'applications'),
  ];

  /// `.desktop` files exported by Flatpak: system, then user.
  List<String> get flatpakApplicationDirs => [
    for (final dir in flatpakExports) p.posix.join(dir, 'applications'),
  ];

  /// Every folder holding `.desktop` files.
  List<String> get applicationDirs => [
    ...desktopApplicationDirs,
    ...flatpakApplicationDirs,
  ];

  /// Every data directory an icon theme may live in.
  List<String> get iconDataDirs => [dataHome, ...dataDirs, ...flatpakExports];
}
