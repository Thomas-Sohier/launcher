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
import 'package:switch_launcher/src/features/home/presentation/widgets/status_bar.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.settings,
    required this.tilesBuilder,
    required this.dockBuilder,
    required this.footerBuilder,
    this.online = true,
    this.wired = false,
    this.selectedFolder,
  });

  final Settings settings;
  final Widget Function(ResponsiveMetrics) tilesBuilder;
  final Widget Function(ResponsiveMetrics) dockBuilder;
  final Widget Function(ResponsiveMetrics) footerBuilder;
  final bool online;
  final bool wired;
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

        return Stack(
          fit: StackFit.expand,
          children: [
            _background(context.launcher),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: metrics.safeInset),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: metrics.safeInset),
                  child: StatusBar(
                    settings: settings,
                    metrics: metrics,
                    online: online,
                    wired: wired,
                    heading: folder == null
                        ? null
                        : _FolderHeading(folder: folder, metrics: metrics),
                  ),
                ),
                // The row spans the full width so tiles bleed off the edge. An
                // open folder is a grid instead: it fills the centre band.
                if (folder == null)
                  Expanded(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        height: metrics.titleBandHeight + metrics.tileHeight,
                        child: tilesBuilder(metrics),
                      ),
                    ),
                  )
                else
                  Expanded(child: tilesBuilder(metrics)),
                dockBuilder(metrics),
                footerBuilder(metrics),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _background(LauncherScope scope) {
    final theme = scope.theme;
    final bg = settings.background;
    if (bg != null && bg.isNotEmpty) {
      final path = resolveAssetPath(scope.assetsRoot, bg);
      final f = File(path);
      return Image.file(
        f,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => ColoredBox(color: theme.background),
      );
    }
    return ColoredBox(color: theme.background);
  }
}

class _FolderHeading extends StatelessWidget {
  const _FolderHeading({required this.folder, required this.metrics});

  final CatalogFolder folder;
  final ResponsiveMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.folder_rounded,
          color: theme.accent,
          size: metrics.statusFontSize * 1.2,
        ),
        SizedBox(width: metrics.statusFontSize * .45),
        Flexible(
          child: Text(
            folder.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: theme.onSurface,
              fontSize: metrics.statusFontSize,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
