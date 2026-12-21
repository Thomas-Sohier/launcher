import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';

/// Filter of the "All software" grid (the library), cycled there with L/R.
/// The only place that says which application belongs to which filter.
enum LibraryFilter {
  all('All'),
  games('Games'),
  steam('Steam'),
  emulation('Emulation'),
  pcGames('PC games'),
  applications('Applications'),
  mine('My additions');

  const LibraryFilter(this.label);

  /// English key of the translated name.
  final String label;

  /// Games are Steam, emulation and the PC games folders; applications are
  /// Flatpak and desktop entries; the rest of `local` is what the user added.
  bool matches(CatalogApplication application) {
    final source = application.source;
    final pcGame =
        source.kind == CatalogSourceKind.local &&
        source.groupId == gamesGroupId;
    return switch (this) {
      all => true,
      games =>
        pcGame ||
            source.kind == CatalogSourceKind.steam ||
            source.kind == CatalogSourceKind.emulation,
      steam => source.kind == CatalogSourceKind.steam,
      emulation => source.kind == CatalogSourceKind.emulation,
      pcGames => pcGame,
      applications =>
        source.kind == CatalogSourceKind.flatpak ||
            source.kind == CatalogSourceKind.desktop,
      mine => source.kind == CatalogSourceKind.local && !pcGame,
    };
  }

  /// The filter [step] (±1) away, wrapping around and skipping the ones that
  /// match none of [applications]. This one when no other has anything.
  LibraryFilter step(int step, List<CatalogApplication> applications) {
    const filters = LibraryFilter.values;
    for (var i = 1; i < filters.length; i++) {
      final candidate = filters[(index + step * i) % filters.length];
      if (applications.any(candidate.matches)) return candidate;
    }
    return this;
  }

  /// [applications] this filter keeps, in order.
  List<CatalogApplication> apply(List<CatalogApplication> applications) =>
      this == all ? applications : applications.where(matches).toList();
}
