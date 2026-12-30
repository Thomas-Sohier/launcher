import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';

/// Namespace prefix of manual entries loaded from `config.toml`.
const manualCatalogNamespace = 'local';

/// Catalogue node id for a manual `config.toml` entry with raw [id].
/// Keeps the persisted `local:<id>` format so favorites, hidden entries,
/// launch history and profiles stay compatible.
String manualCatalogId(String id) => '$manualCatalogNamespace:$id';

/// Library filter / home folder category shared by `CatalogSourceKind` and
/// `LibraryFilter` so source metadata has a single source of truth.
enum CatalogFilterCategory { steam, emulation, pcGames, applications, mine }

/// Whether enhancement systems (MAKO, OptiScaler, FSR 4) apply to a source.
enum EnhancementEligibility { none, always, windowsTargetOnly }

/// Single source of truth for display, library categorization, and enhancement
/// eligibility of a [CatalogSourceKind].
@immutable
class CatalogSourceMeta {
  const CatalogSourceMeta({
    required this.label,
    this.filterCategory,
    this.enhancements = EnhancementEligibility.none,
    this.fsr4 = false,
  });

  /// English i18n key displayed in the Options › Informations panel.
  final String label;

  /// Library filter / home folder category, or null for `other`.
  final CatalogFilterCategory? filterCategory;

  /// Whether enhancement systems (MAKO, OptiScaler, FSR 4) may apply.
  final EnhancementEligibility enhancements;

  /// Whether FSR 4 applies (only when [enhancements] also allows it).
  final bool fsr4;
}

/// Where a tile comes from. `manual` entries come from `config.toml`, `pcGame`
/// entries come from scanned local game folders, and `steam`, `flatpak`,
/// `desktop` and `emulation` are the installed-application sources
/// (`AppSourcePort`).
enum CatalogSourceKind {
  manual(
    CatalogSourceMeta(
      label: 'Local',
      filterCategory: CatalogFilterCategory.mine,
      enhancements: EnhancementEligibility.windowsTargetOnly,
      fsr4: true,
    ),
  ),
  pcGame(
    CatalogSourceMeta(
      label: 'PC games',
      filterCategory: CatalogFilterCategory.pcGames,
      enhancements: EnhancementEligibility.always,
      fsr4: true,
    ),
  ),
  steam(
    CatalogSourceMeta(
      label: 'Steam',
      filterCategory: CatalogFilterCategory.steam,
      enhancements: EnhancementEligibility.always,
      fsr4: true,
    ),
  ),
  flatpak(
    CatalogSourceMeta(
      label: 'Flatpak',
      filterCategory: CatalogFilterCategory.applications,
      enhancements: EnhancementEligibility.always,
    ),
  ),
  desktop(
    CatalogSourceMeta(
      label: 'Applications',
      filterCategory: CatalogFilterCategory.applications,
    ),
  ),
  emulation(
    CatalogSourceMeta(
      label: 'Emulation',
      filterCategory: CatalogFilterCategory.emulation,
      enhancements: EnhancementEligibility.always,
    ),
  ),
  other(CatalogSourceMeta(label: 'Other'));

  const CatalogSourceKind(this.meta);

  final CatalogSourceMeta meta;

  /// English i18n key for this source's display label.
  String get label => meta.label;

  /// Home folder / library filter category, or null for `other`.
  CatalogFilterCategory? get filterCategory => meta.filterCategory;

  /// Whether enhancement systems may act on this source (and [spec] when the
  /// source is `manual`).
  bool supportsEnhancements([ApplicationLaunchSpec? spec]) =>
      switch (meta.enhancements) {
        EnhancementEligibility.none => false,
        EnhancementEligibility.always => true,
        EnhancementEligibility.windowsTargetOnly =>
          spec != null && isWindowsLaunchSpec(spec),
      };

  /// Whether FSR 4 may act on this source (and [spec] when `manual`).
  bool supportsFsr4([ApplicationLaunchSpec? spec]) =>
      meta.fsr4 && supportsEnhancements(spec);
}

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

/// A [CatalogApplication] started with a replacement [launchSpec], forwarding
/// all other fields from [_application].
class CatalogApplicationWithLaunchSpec implements CatalogApplication {
  const CatalogApplicationWithLaunchSpec(this._application, this.launchSpec);

  final CatalogApplication _application;

  @override
  final ApplicationLaunchSpec launchSpec;
  @override
  String get id => _application.id;
  @override
  String get title => _application.title;
  @override
  String? get subtitle => _application.subtitle;
  @override
  String? get badge => _application.badge;
  @override
  Uri? get artwork => _application.artwork;
  @override
  CatalogSource get source => _application.source;
}

extension CatalogApplicationLaunchSpecX on CatalogApplication {
  /// Returns a view of this application started with [launchSpec].
  CatalogApplication withLaunchSpec(ApplicationLaunchSpec launchSpec) =>
      CatalogApplicationWithLaunchSpec(this, launchSpec);

  /// Returns a view of this application showing [artwork] instead.
  CatalogApplication withArtwork(Uri? artwork) =>
      CatalogApplicationWithArtwork(this, artwork);
}

/// A [CatalogApplication] displayed with a replacement [artwork] URI.
class CatalogApplicationWithArtwork implements CatalogApplication {
  const CatalogApplicationWithArtwork(this._application, this.artwork);

  final CatalogApplication _application;

  @override
  final Uri? artwork;
  @override
  String get id => _application.id;
  @override
  String get title => _application.title;
  @override
  String? get subtitle => _application.subtitle;
  @override
  String? get badge => _application.badge;
  @override
  ApplicationLaunchSpec get launchSpec => _application.launchSpec;
  @override
  CatalogSource get source => _application.source;
}
