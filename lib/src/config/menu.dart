// Layer 3 — the launchable applications of config.toml (§10).

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

AppProfile _profileFrom(String? s, String entryId) {
  switch (s) {
    case 'realtime':
      return AppProfile.realtime;
    case 'background':
      return AppProfile.background;
    case 'pausable':
    case null:
      return AppProfile.pausable;
    default:
      Log.config.warning(
        'Unknown profile "$s" for entry "$entryId". Defaulting to "pausable".',
      );
      return AppProfile.pausable;
  }
}

GuideAction _guideActionFrom(String? s, String entryId) {
  switch (s) {
    case 'background':
      return GuideAction.background;
    case 'disconnect':
      return GuideAction.disconnect;
    case 'close':
      return GuideAction.close;
    case 'pause_menu':
    case null:
      return GuideAction.pauseMenu;
    case 'open_menu':
      return GuideAction.openMenu;
    default:
      Log.config.warning(
        'Unknown guide_action "$s" for entry "$entryId". Defaulting to "pause_menu".',
      );
      return GuideAction.pauseMenu;
  }
}

/// One launchable application (§10 "Champs par entrée").
///
/// Pure configuration DTO stored in `config.toml`; convert to a
/// [CatalogApplication] with [toCatalogApplication].
@immutable
class MenuEntry {
  const MenuEntry({
    required this.id,
    required this.title,
    required this.exec,
    this.icon,
    List<String> args = const [],
    this.cwd,
    this.fullscreen = true,
    this.profile = AppProfile.pausable,
    this.guideAction = GuideAction.pauseMenu,
    this.badge,
    this.subtitle,
  }) : _args = args;

  final String id;
  final String title;
  final String exec;
  final String? icon;
  final List<String> _args;
  List<String> get args => List.unmodifiable(_args);
  final String? cwd;
  final bool fullscreen;
  final AppProfile profile;
  final GuideAction guideAction;
  final String? badge;
  final String? subtitle;

  Uri? get artwork => switch (icon) {
    null || '' => null,
    final uri when uri.startsWith('file:') => Uri.parse(uri),
    // A path, not a URI: spaces, `#` and `%` are part of the name.
    final path => Uri.file(path),
  };

  /// The nullable fields are dropped with their `clear…` flag.
  MenuEntry copyWith({
    String? title,
    String? exec,
    String? icon,
    bool clearIcon = false,
    List<String>? args,
    String? cwd,
    bool clearCwd = false,
    bool? fullscreen,
    AppProfile? profile,
    GuideAction? guideAction,
    String? badge,
    bool clearBadge = false,
    String? subtitle,
    bool clearSubtitle = false,
  }) => MenuEntry(
    id: id,
    title: title ?? this.title,
    exec: exec ?? this.exec,
    icon: clearIcon ? null : icon ?? this.icon,
    args: args ?? _args,
    cwd: clearCwd ? null : cwd ?? this.cwd,
    fullscreen: fullscreen ?? this.fullscreen,
    profile: profile ?? this.profile,
    guideAction: guideAction ?? this.guideAction,
    badge: clearBadge ? null : badge ?? this.badge,
    subtitle: clearSubtitle ? null : subtitle ?? this.subtitle,
  );

  ApplicationLaunchSpec get launchSpec => ApplicationLaunchSpec(
    executable: exec,
    arguments: args,
    cwd: cwd,
    fullscreen: fullscreen,
    profile: profile,
    guideAction: guideAction,
  );

  /// Converts this configuration entry into its canonical [CatalogApplication]
  /// (`local:<id>` with [CatalogSourceKind.manual]).
  CatalogApplication toCatalogApplication({
    ApplicationLaunchSpec? launchSpec,
  }) => _ManualCatalogApplication(
    id: manualCatalogId(id),
    title: title,
    subtitle: subtitle,
    badge: badge,
    artwork: artwork,
    launchSpec: launchSpec ?? this.launchSpec,
  );

  factory MenuEntry.fromMap(Map<String, dynamic> m) {
    final id = m['id'];
    final exec = m['exec'];
    if (id is! String || id.isEmpty) {
      throw const FormatException(
        'Menu entry is missing mandatory string "id"',
      );
    }
    if (exec is! String || exec.isEmpty) {
      throw FormatException('Entry "$id" is missing mandatory "exec" command');
    }

    final rawArgs = m['args'];
    final args = rawArgs is List
        ? List<String>.unmodifiable(rawArgs.map((e) => '$e'))
        : const <String>[];

    return MenuEntry(
      id: id,
      title: (m['title'] as String?)?.trim().isNotEmpty == true
          ? (m['title'] as String).trim()
          : id,
      exec: exec,
      icon: m['icon'] as String?,
      args: args,
      cwd: (m['cwd'] as String?)?.isEmpty ?? true ? null : m['cwd'] as String,
      fullscreen: (m['fullscreen'] as bool?) ?? true,
      profile: _profileFrom(m['profile'] as String?, id),
      guideAction: _guideActionFrom(m['guide_action'] as String?, id),
      badge: m['badge'] as String?,
      subtitle: m['subtitle'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'exec': exec,
      if (icon != null) 'icon': icon,
      if (args.isNotEmpty) 'args': args,
      if (cwd != null) 'cwd': cwd,
      'fullscreen': fullscreen,
      'profile': switch (profile) {
        AppProfile.pausable => 'pausable',
        AppProfile.realtime => 'realtime',
        AppProfile.background => 'background',
      },
      'guide_action': switch (guideAction) {
        GuideAction.pauseMenu => 'pause_menu',
        GuideAction.openMenu => 'open_menu',
        GuideAction.background => 'background',
        GuideAction.disconnect => 'disconnect',
        GuideAction.close => 'close',
      },
      if (badge != null) 'badge': badge,
      if (subtitle != null) 'subtitle': subtitle,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuEntry &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          exec == other.exec &&
          icon == other.icon &&
          listEquals(args, other.args) &&
          cwd == other.cwd &&
          fullscreen == other.fullscreen &&
          profile == other.profile &&
          guideAction == other.guideAction &&
          badge == other.badge &&
          subtitle == other.subtitle;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    exec,
    icon,
    Object.hashAll(args),
    cwd,
    fullscreen,
    profile,
    guideAction,
    badge,
    subtitle,
  );
}

@immutable
class _ManualCatalogApplication implements CatalogApplication {
  const _ManualCatalogApplication({
    required this.id,
    required this.title,
    required this.launchSpec,
    this.subtitle,
    this.badge,
    this.artwork,
  });

  @override
  final String id;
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

  @override
  CatalogSource get source =>
      const CatalogSource(kind: CatalogSourceKind.manual);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _ManualCatalogApplication &&
          id == other.id &&
          title == other.title &&
          subtitle == other.subtitle &&
          badge == other.badge &&
          artwork == other.artwork &&
          launchSpec == other.launchSpec;

  @override
  int get hashCode =>
      Object.hash(id, title, subtitle, badge, artwork, launchSpec);
}

/// A named row/section of entries (§5.1 tile row; dock sections group them).
@immutable
class MenuSection {
  const MenuSection({required this.name, required this.entries});

  final String name;
  final List<MenuEntry> entries;

  factory MenuSection.fromMap(Map<String, dynamic> m) {
    final name = (m['name'] as String?) ?? 'Apps';
    final rawEntries = (m['entry'] as List?) ?? const [];
    final entries = List<MenuEntry>.unmodifiable(
      rawEntries.map(
        (e) => MenuEntry.fromMap((e as Map).cast<String, dynamic>()),
      ),
    );
    return MenuSection(name: name, entries: entries);
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'entry': entries.map((e) => e.toMap()).toList(growable: false),
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuSection &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          listEquals(entries, other.entries);

  @override
  int get hashCode => Object.hash(name, Object.hashAll(entries));
}
