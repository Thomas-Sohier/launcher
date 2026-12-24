// Layer 3 — the whole configuration: settings and menu sections (§10).

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/config/menu.dart';
import 'package:switch_launcher/src/config/settings.dart';

/// The whole parsed configuration.
@immutable
class LauncherConfig {
  LauncherConfig({required this.settings, required List<MenuSection> sections})
    : sections = List.unmodifiable(sections),
      _indexById = {
        for (final s in sections)
          for (final e in s.entries) e.id: e,
      };

  LauncherConfig._share(LauncherConfig other, this.settings)
    : sections = other.sections,
      _indexById = other._indexById;

  final Settings settings;
  final List<MenuSection> sections;
  final Map<String, MenuEntry> _indexById;

  /// Same sections (the very same list, so a `select` on them sees no
  /// change), other [settings].
  LauncherConfig withSettings(Settings settings) =>
      LauncherConfig._share(this, settings);

  /// Flattened list of every entry across sections.
  List<MenuEntry> get allEntries => [for (final s in sections) ...s.entries];

  LauncherConfig withGuideBinding(String encoded) => LauncherConfig(
    settings: settings.copyWith(guideBinding: encoded),
    sections: sections,
  );

  /// Lookup instantané en O(1).
  MenuEntry? entryById(String id) => _indexById[id];

  factory LauncherConfig.fromMap(Map<String, dynamic> m) {
    final settings = Settings.fromMap(
      (m['settings'] as Map?)?.cast<String, dynamic>() ?? {},
    );
    final rawMenus = (m['menu'] as List?) ?? const [];
    final sections = rawMenus
        .map((e) => MenuSection.fromMap((e as Map).cast<String, dynamic>()))
        .toList();

    // Validation stricte d'unicité d'ID (§10).
    final seen = <String>{};
    for (final s in sections) {
      for (final e in s.entries) {
        if (!seen.add(e.id)) {
          throw FormatException(
            'Duplicate entry id detected in config: "${e.id}"',
          );
        }
      }
    }
    return LauncherConfig(settings: settings, sections: sections);
  }

  Map<String, dynamic> toMap() {
    return {
      'settings': settings.toMap(),
      'menu': sections.map((s) => s.toMap()).toList(growable: false),
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LauncherConfig &&
          runtimeType == other.runtimeType &&
          settings == other.settings &&
          listEquals(sections, other.sections);

  @override
  int get hashCode => Object.hash(settings, Object.hashAll(sections));
}
