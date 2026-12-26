// Layer 5 — home screen composition (§5.1).
//
// Assembles the Switch-replica layout: status bar (top) · selected title and
// tile row · dock · footer hints, over a flat graphite or custom background.
// Pure presentation — all input handling and lifecycle live in the shell
// (main.dart) and AppController.

import 'dart:math' as math;

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/models/home_layout.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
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

  /// What fills the empty band between the row and the dock (the last launch),
  /// drawn only when the screen leaves room for it.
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
              _background(context.launcher),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: metrics.safeInset * 0.5),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.safeInset,
                    ),
                    child: statusBuilder(metrics),
                  ),
                  // The home stage centers the title band, tile row, optional
                  // last-launch caption, and dock between the top bar and the
                  // footer. An open folder is a grid instead: it fills the
                  // centre band and hides the dock.
                  if (folder == null)
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final statusSize = context.style.home.statusSize;
                          final rowHeight =
                              metrics.titleBandHeight + metrics.tileHeight;
                          final room =
                              constraints.maxHeight -
                              rowHeight -
                              metrics.dockHeight;
                          final showBand = room >= statusSize * 3;
                          final dockGap = math.min(
                            math.max(0.0, room),
                            metrics.dockGap * 1.8,
                          );
                          return Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                height: rowHeight,
                                child: tilesBuilder(metrics),
                              ),
                              if (showBand)
                                Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: metrics.safeInset,
                                    vertical: statusSize * 0.85,
                                  ),
                                  child: Center(child: bandBuilder(metrics)),
                                )
                              else if (dockGap > 0)
                                SizedBox(height: dockGap),
                              dockBuilder(metrics),
                            ],
                          );
                        },
                      ),
                    )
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

  Widget _background(LauncherScope scope) {
    final colors = scope.theme.colors;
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
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: const RoundedRectangleBorder(),
              gradient: RadialGradient(
                center: Alignment.topCenter,
                radius: 0.9,
                colors: [colors.accentSoft, Colors.transparent],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
