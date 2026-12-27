// Layer 5 — home screen composition (§5.1).
//
// Assembles the Switch-replica layout: status bar (top) · selected title and
// tile row · dock · footer hints, over a flat graphite or custom background.
// Pure presentation — all input handling and lifecycle live in the shell
// (main.dart) and AppController.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/models/home_layout.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.layout,
    required this.tilesBuilder,
    required this.dockBuilder,
    required this.footerBuilder,
    required this.statusBuilder,
    required this.bandBuilder,
    this.selectedFolder,
  });

  final HomeLayout layout;
  final Widget Function(ResponsiveMetrics) tilesBuilder;
  final Widget Function(ResponsiveMetrics) dockBuilder;
  final Widget Function(ResponsiveMetrics) footerBuilder;

  /// The quiet line at the bottom of the stage (the last launch), drawn only
  /// when the screen leaves room for it under the dock.
  final Widget Function(ResponsiveMetrics) bandBuilder;

  /// The status bar, built by a host that listens to the network and battery
  /// pollers so their updates do not rebuild the home screen.
  final Widget Function(ResponsiveMetrics metrics) statusBuilder;
  final CatalogFolder? selectedFolder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = ResponsiveMetrics.of(
          Size(constraints.maxWidth, constraints.maxHeight),
          overscanFraction: layout.overscanSafeAreaFraction,
          tileAspectRatio: layout.tileAspectRatio,
          cornerRadiusFraction: layout.cornerRadiusFraction,
          uiScale: layout.uiScale,
          gridColumns: layout.gridColumns,
        );
        final folder = selectedFolder;

        return LauncherStyleScope(
          unit: metrics.scale,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Builder(builder: _background),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.safeInset,
                    ),
                    child: statusBuilder(metrics),
                  ),
                  // The home stage centres the title band, the row and the dock
                  // between the top bar and the footer. An open folder is a
                  // grid instead: it fills the stage and hides the dock.
                  if (folder == null)
                    Expanded(child: _stage(context, metrics))
                  else
                    Expanded(child: tilesBuilder(metrics)),
                  footerBuilder(metrics),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _stage(BuildContext context, ResponsiveMetrics metrics) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final home = context.style.home;
          final rowHeight = metrics.titleBandHeight + metrics.tileHeight;
          final group = rowHeight + metrics.dockTopGap + metrics.dockHeight;
          // Under the dock, once the stage is centred.
          final below = (constraints.maxHeight - group) / 2;
          return Stack(
            children: [
              Positioned.fill(
                bottom: home.stageBottomPadding,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: rowHeight, child: tilesBuilder(metrics)),
                    SizedBox(height: metrics.dockTopGap),
                    dockBuilder(metrics),
                  ],
                ),
              ),
              if (below >= home.lastLaunchRoom)
                Positioned(
                  left: metrics.rowStart,
                  right: metrics.rowStart,
                  bottom: home.lastLaunchBottom,
                  child: Center(child: bandBuilder(metrics)),
                ),
            ],
          );
        },
      );

  Widget _background(BuildContext context) {
    final colors = context.style.colors;
    final bg = layout.background;
    final base = bg != null && bg.isNotEmpty
        ? AppArtwork.path(
            path: bg,
            fallback: ColoredBox(color: colors.background),
          )
        : ColoredBox(color: colors.background);
    return Stack(
      fit: StackFit.expand,
      children: [
        base,
        IgnorePointer(
          child: DecoratedBox(decoration: context.style.home.ambientWash),
        ),
      ],
    );
  }
}
