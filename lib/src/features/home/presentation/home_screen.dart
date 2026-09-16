// Layer 5 — home screen composition (§5.1).
//
// Assembles the Switch-replica layout inside an overscan-safe area:
// status bar (top) · tile row (centre) · dock (bottom), over an optional
// background. Rebuilds on focus/selection changes. Pure presentation — all
// input handling and lifecycle live in the shell (main.dart) and AppController.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/status_bar.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.settings,
    required this.theme,
    required this.section,
    required this.tileRowBuilder,
    required this.dockBuilder,
    required this.indicatorBuilder,
    required this.assetsRoot,
    required this.strings,
    this.online = true,
    this.wired = false,
    this.selectedFolder,
  });

  final Settings settings;
  final LauncherTheme theme;
  final CatalogSection? section;
  final Widget Function(ResponsiveMetrics) tileRowBuilder;
  final Widget Function(ResponsiveMetrics) dockBuilder;
  final Widget Function(ResponsiveMetrics) indicatorBuilder;
  final String assetsRoot;
  final AppStrings strings;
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

        return Stack(
          fit: StackFit.expand,
          children: [
            _background(),
            Padding(
              padding: EdgeInsets.all(metrics.safeInset),
              child: Builder(
                builder: (context) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      StatusBar(
                        settings: settings,
                        theme: theme,
                        metrics: metrics,
                        online: online,
                        wired: wired,
                      ),
                      if (section != null) _sectionLabel(section!, metrics),
                      if (selectedFolder != null)
                        _selectedFolderHeading(selectedFolder!, metrics),
                      Expanded(child: tileRowBuilder(metrics)),
                      indicatorBuilder(metrics),
                      dockBuilder(metrics),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _sectionLabel(CatalogSection section, ResponsiveMetrics m) {
    return Padding(
      padding: EdgeInsets.only(top: m.safeInset * 0.2),
      child: Text(
        section.name.toUpperCase(),
        style: TextStyle(
          color: theme.muted,
          fontSize: m.statusFontSize * 0.8,
          letterSpacing: 2,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _selectedFolderHeading(CatalogFolder folder, ResponsiveMetrics m) {
    return Padding(
      padding: EdgeInsets.only(top: m.safeInset * .35),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.accent.withValues(alpha: .13),
              borderRadius: BorderRadius.circular(m.tileRadius * .45),
              border: Border.all(color: theme.accent.withValues(alpha: .45)),
            ),
            child: Padding(
              padding: EdgeInsets.all(m.statusFontSize * .42),
              child: Icon(
                Icons.folder,
                color: theme.accent,
                size: m.titleFontSize * 1.35,
              ),
            ),
          ),
          SizedBox(width: m.statusFontSize * .7),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                folder.title,
                style: TextStyle(
                  color: theme.onSurface,
                  fontSize: m.titleFontSize * 1.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                strings.applicationCount(folder.children.length),
                style: TextStyle(
                  color: theme.muted,
                  fontSize: m.subtitleFontSize,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _background() {
    final bg = settings.background;
    if (bg != null && bg.isNotEmpty) {
      final path = resolveAssetPath(assetsRoot, bg);
      final f = File(path);
      return Image.file(
        f,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _gradient(),
      );
    }
    return _gradient();
  }

  Widget _gradient() {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [theme.backgroundTop, theme.backgroundBottom],
        ),
      ),
    );
  }
}
