// Layer 5 — home screen composition (§5.1).
//
// Assembles the Switch-replica layout: status bar (top) · selected title and
// tile row · dock · footer hints, over a flat graphite or custom background.
// Pure presentation — all input handling and lifecycle live in the shell
// (main.dart) and AppController.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.settings,
    required this.tilesBuilder,
    required this.dockBuilder,
    required this.footerBuilder,
    required this.statusBuilder,
    required this.bandBuilder,
    this.selectedFolder,
  });

  final Settings settings;
  final Widget Function(ResponsiveMetrics) tilesBuilder;
  final Widget Function(ResponsiveMetrics) dockBuilder;
  final Widget Function(ResponsiveMetrics) footerBuilder;

  /// What fills the empty band between the row and the dock (the last launch),
  /// drawn only when the screen leaves room for it.
  final Widget Function(ResponsiveMetrics) bandBuilder;

  /// The status bar, built by a host that listens to the network and battery
  /// pollers so their updates do not rebuild the home screen.
  final Widget Function(ResponsiveMetrics metrics, Widget? heading)
  statusBuilder;
  final CatalogFolder? selectedFolder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = ResponsiveMetrics.of(
          Size(constraints.maxWidth, constraints.maxHeight),
          overscanFraction: settings.overscanSafeAreaFraction,
          tileAspectRatio: settings.tileAspectRatio,
          cornerRadiusFraction: settings.cornerRadiusFraction,
          uiScale: settings.uiScale,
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
                  SizedBox(height: metrics.safeInset),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.safeInset,
                    ),
                    child: statusBuilder(
                      metrics,
                      folder == null ? null : _FolderHeading(folder: folder),
                    ),
                  ),
                  // The row spans the full width so tiles bleed off the edge. An
                  // open folder is a grid instead: it fills the centre band.
                  if (folder == null)
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          // The row keeps its place at the top; what is left
                          // under it is the band, on a screen tall enough for a
                          // caption.
                          final statusSize = context.style.home.statusSize;
                          final rowHeight =
                              metrics.titleBandHeight + metrics.tileHeight;
                          final room = constraints.maxHeight - rowHeight;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Align(
                                alignment: Alignment.topLeft,
                                child: SizedBox(
                                  height: rowHeight,
                                  child: tilesBuilder(metrics),
                                ),
                              ),
                              if (room >= statusSize * 3)
                                Padding(
                                  padding: EdgeInsets.only(
                                    left: metrics.safeInset,
                                    top: statusSize * 1.4,
                                  ),
                                  child: bandBuilder(metrics),
                                ),
                            ],
                          );
                        },
                      ),
                    )
                  else
                    Expanded(child: tilesBuilder(metrics)),
                  // An open folder is all grid: its tiles take the dock's place.
                  if (folder == null) dockBuilder(metrics),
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
    final bg = settings.background;
    if (bg != null && bg.isNotEmpty) {
      final path = resolveAssetPath(scope.assetsRoot, bg);
      final f = File(path);
      return Image.file(
        f,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => ColoredBox(color: colors.background),
      );
    }
    return ColoredBox(color: colors.background);
  }
}

class _FolderHeading extends StatelessWidget {
  const _FolderHeading({required this.folder});

  final CatalogFolder folder;
  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final statusSize = style.home.statusSize;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.folder_rounded,
          color: style.colors.accent,
          size: statusSize * 1.2,
        ),
        SizedBox(width: statusSize * .45),
        Flexible(
          child: Text(
            folder.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.home.folderHeading,
          ),
        ),
      ],
    );
  }
}
