import 'package:switch_launcher/src/config/config_value.dart';
import 'package:switch_launcher/src/domain/home_order.dart';

/// The home screen: its tiles, rows, folders, grid and backdrop.
class HomeSettings extends ConfigValue {
  const HomeSettings({
    this.background,
    this.cornerRadiusFraction = 0.012,
    this.tileAspectRatio = 1.0,
    this.showDesktopButton = true,
    Set<String> folderSources = const {},
    Set<String> hiddenEntryIds = const {},
    List<String> favoriteEntries = const [],
    this.order = HomeOrder.recent,
    this.rowLimit = defaultRowLimit,
    this.filters = false,
    this.gridColumns = defaultGridColumns,
    this.wallpaperDim = 0.0,
    this.wallpaperBlur = 0.0,
  }) : _folderSources = folderSources,
       _hiddenEntryIds = hiddenEntryIds,
       _favoriteEntries = favoriteEntries;

  final String? background;
  final double cornerRadiusFraction;
  static const double minCornerRadiusFraction = 0.0;
  static const double maxCornerRadiusFraction = 0.5;
  final double tileAspectRatio;
  static const double minTileAspectRatio = 0.25;
  static const double maxTileAspectRatio = 4.0;

  /// Dark scrim opacity drawn over the wallpaper (`wallpaper_dim`), clamped
  /// to `[minWallpaperDim, maxWallpaperDim]`.
  final double wallpaperDim;
  static const double minWallpaperDim = 0.0;
  static const double maxWallpaperDim = 0.8;

  /// Gaussian blur sigma applied to the wallpaper image (`wallpaper_blur`),
  /// clamped to `[minWallpaperBlur, maxWallpaperBlur]`.
  final double wallpaperBlur;
  static const double minWallpaperBlur = 0.0;
  static const double maxWallpaperBlur = 24.0;

  /// The dock's Desktop button (shown only where a desktop session exists).
  final bool showDesktopButton;

  final Set<String> _folderSources;
  Set<String> get folderSources => Set.unmodifiable(_folderSources);

  /// Node ids (`local:<id>`) removed from the home
  /// list through the tile Options menu. The catalogue skips them; the
  /// configuration keeps the entry, so deleting `hidden_entries` restores it.
  final Set<String> _hiddenEntryIds;
  Set<String> get hiddenEntryIds => Set.unmodifiable(_hiddenEntryIds);

  /// Node ids pinned into the favourites row with `Y` on a home tile. The
  /// order is the order they were added, so the row does not shuffle when the
  /// catalogue is refreshed; a folder is never a favourite.
  final List<String> _favoriteEntries;
  List<String> get favoriteEntries => List.unmodifiable(_favoriteEntries);

  /// Order of the home rows, folders and favourites (`home_order`).
  /// [HomeOrder.config] keeps the configuration order; the launch history is
  /// still recorded, so going back to [HomeOrder.recent] loses nothing.
  final HomeOrder order;

  /// Tiles a home row shows before the "All software" tile takes over
  /// (`home_row_limit`), between [minRowLimit] and [maxRowLimit]. Set in
  /// Settings with the arrows.
  final int rowLimit;
  static const defaultRowLimit = 12;
  static const minRowLimit = 6;
  static const maxRowLimit = 100;

  /// When `false`, the home screen shows a single unified "All" row instead
  /// of per-source L/R filter rows (`home_filters`).
  final bool filters;

  /// Columns of the open-folder grid (and of "All software"), between
  /// [minGridColumns] and [maxGridColumns]. Set in Settings with the arrows.
  final int gridColumns;
  static const defaultGridColumns = 4;
  static const minGridColumns = 3;
  static const maxGridColumns = 10;

  factory HomeSettings.fromMap(Map<String, dynamic> m) => HomeSettings(
    background: m['background'] as String?,
    cornerRadiusFraction: clampFinite(
      m['corner_radius_fraction'] as num?,
      0.012,
      minCornerRadiusFraction,
      maxCornerRadiusFraction,
    ),
    tileAspectRatio: clampFinite(
      m['tile_aspect_ratio'] as num?,
      1.0,
      minTileAspectRatio,
      maxTileAspectRatio,
    ),
    showDesktopButton: (m['show_desktop_button'] as bool?) ?? true,
    folderSources: Set<String>.unmodifiable(
      (m['folder_sources'] as List? ?? const []).map((value) => '$value'),
    ),
    hiddenEntryIds: Set<String>.unmodifiable(
      (m['hidden_entries'] as List? ?? const []).map((value) => '$value'),
    ),
    favoriteEntries: List<String>.unmodifiable(
      (m['favorite_entries'] as List? ?? const []).map((value) => '$value'),
    ),
    order: HomeOrder.values.asNameMap()[m['home_order']] ?? HomeOrder.recent,
    rowLimit: switch (m['home_row_limit']) {
      final int limit => limit.clamp(minRowLimit, maxRowLimit),
      _ => defaultRowLimit,
    },
    filters: (m['home_filters'] as bool?) ?? false,
    gridColumns: switch (m['grid_columns']) {
      final int columns => columns.clamp(minGridColumns, maxGridColumns),
      _ => defaultGridColumns,
    },
    wallpaperDim: clampFinite(
      m['wallpaper_dim'],
      0.0,
      minWallpaperDim,
      maxWallpaperDim,
    ),
    wallpaperBlur: clampFinite(
      m['wallpaper_blur'],
      0.0,
      minWallpaperBlur,
      maxWallpaperBlur,
    ),
  );

  HomeSettings copyWith({
    String? background,
    bool clearBackground = false,
    double? cornerRadiusFraction,
    double? tileAspectRatio,
    bool? showDesktopButton,
    Set<String>? folderSources,
    Set<String>? hiddenEntryIds,
    List<String>? favoriteEntries,
    HomeOrder? order,
    int? rowLimit,
    bool? filters,
    int? gridColumns,
    double? wallpaperDim,
    double? wallpaperBlur,
  }) => HomeSettings(
    background: clearBackground ? null : (background ?? this.background),
    cornerRadiusFraction: cornerRadiusFraction ?? this.cornerRadiusFraction,
    tileAspectRatio: tileAspectRatio ?? this.tileAspectRatio,
    showDesktopButton: showDesktopButton ?? this.showDesktopButton,
    folderSources: folderSources ?? this.folderSources,
    hiddenEntryIds: hiddenEntryIds ?? this.hiddenEntryIds,
    favoriteEntries: favoriteEntries ?? this.favoriteEntries,
    order: order ?? this.order,
    rowLimit: rowLimit ?? this.rowLimit,
    filters: filters ?? this.filters,
    gridColumns: gridColumns ?? this.gridColumns,
    wallpaperDim: wallpaperDim ?? this.wallpaperDim,
    wallpaperBlur: wallpaperBlur ?? this.wallpaperBlur,
  );

  @override
  List<Object?> get values => [
    background,
    cornerRadiusFraction,
    tileAspectRatio,
    showDesktopButton,
    _folderSources,
    _hiddenEntryIds,
    _favoriteEntries,
    order,
    rowLimit,
    filters,
    gridColumns,
    wallpaperDim,
    wallpaperBlur,
  ];
}
