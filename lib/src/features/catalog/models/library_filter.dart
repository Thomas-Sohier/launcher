import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';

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

  /// The filters that are also a folder of the home screen (`folder_sources`
  /// names them), in folder order. Each application is in exactly one.
  static const folders = [steam, emulation, pcGames, applications, mine];

  /// The folder category of [application], null for an `other` source.
  /// Steam, emulation and the PC games folders are games; applications are
  /// Flatpak and desktop entries; the rest of `local` is what the user added.
  static LibraryFilter? categoryOf(CatalogApplication application) {
    final source = application.source;
    return switch (source.kind) {
      CatalogSourceKind.steam => steam,
      CatalogSourceKind.emulation => emulation,
      CatalogSourceKind.flatpak || CatalogSourceKind.desktop => applications,
      CatalogSourceKind.local =>
        source.groupId == gamesGroupId ? pcGames : mine,
      CatalogSourceKind.other => null,
    };
  }

  bool matches(CatalogApplication application) {
    final category = categoryOf(application);
    return switch (this) {
      all => true,
      games =>
        category == steam || category == emulation || category == pcGames,
      _ => category == this,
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

/// Sort order of the "All software" grid (the library), cycled there with `+`.
enum LibrarySort {
  defaultOrder('Recent'),
  alphabetical('A–Z'),
  reverseAlphabetical('Z–A');

  const LibrarySort(this.label);

  /// English key of the translated name.
  final String label;

  /// The next sort order, wrapping around.
  LibrarySort next() => values[(index + 1) % values.length];

  /// [applications] ordered by this sort.
  List<CatalogApplication> apply(List<CatalogApplication> applications) {
    if (this == defaultOrder) return applications;
    final copy = [...applications]
      ..sort((a, b) {
        final cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        final result = cmp != 0 ? cmp : a.id.compareTo(b.id);
        return this == alphabetical ? result : -result;
      });
    return copy;
  }
}
