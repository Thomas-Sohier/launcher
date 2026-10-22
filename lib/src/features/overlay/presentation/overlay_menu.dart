// Layer 5 — responsive, localised in-game pause overlay.
//
// A console-style dialog: graphite panel over a dark scrim, the application
// artwork thumbnail, its name and how long it has been paused in the header,
// then a ruled list whose focused row wears the shared pulsing focus frame.
// The button hints close the panel: under it they crossed the dock pills in the
// fallback composition (no gtk-layer-shell), which reads as a broken layout.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class OverlayMenu extends ConsumerStatefulWidget {
  const OverlayMenu({
    super.key,
    required this.appTitle,
    this.sessionKind = OverlaySessionKind.localPaused,
    this.artwork,
    this.pausedSince,
  });

  final String appTitle;
  final OverlaySessionKind sessionKind;

  /// Cover of the paused application, shown in the header; null leaves the
  /// state icon instead of a broken thumbnail.
  final Uri? artwork;

  /// When the session was paused. The overlay opens on the pause, so it
  /// defaults to the moment the menu was mounted; the captures pin it.
  final DateTime? pausedSince;

  static const order = <OverlayChoice>[
    OverlayChoice.resume,
    OverlayChoice.home,
    OverlayChoice.quit,
    OverlayChoice.settings,
    OverlayChoice.power,
  ];

  @override
  ConsumerState<OverlayMenu> createState() => _OverlayMenuState();
}

class _OverlayMenuState extends ConsumerState<OverlayMenu> {
  /// The header counts up while the menu is up: a session left paused for an
  /// hour says so.
  static const _tick = Duration(seconds: 30);

  late final DateTime _pausedSince =
      widget.pausedSince ?? ref.read(clockProvider)();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_tick, (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final tokens = theme.overlay;
    final scale =
        tokens.scaleFor(MediaQuery.sizeOf(context).height) * scope.uiScale;
    final streaming = widget.sessionKind == OverlaySessionKind.moonlightActive;
    final divider = ColoredBox(
      color: theme.divider,
      child: SizedBox(height: scale.clamp(1.0, 2.0), width: double.infinity),
    );

    return ColoredBox(
      color: theme.overlayScrim,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              key: const ValueKey('overlay-panel'),
              width: tokens.panelWidth * scale,
              decoration: BoxDecoration(
                color: tokens.panel,
                borderRadius: BorderRadius.circular(tokens.panelRadius * scale),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .45),
                    blurRadius: 40 * scale,
                    offset: Offset(0, 12 * scale),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.headerHorizontalPadding * scale,
                      vertical: tokens.headerVerticalPadding * scale,
                    ),
                    child: Row(
                      children: [
                        _OverlayThumbnail(
                          artwork: widget.artwork,
                          streaming: streaming,
                          scale: scale,
                          assetsRoot: scope.assetsRoot,
                        ),
                        SizedBox(
                          width: tokens.itemHorizontalPadding * scale * .6,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.appTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.scaledTextStyle(
                                  theme.material.textTheme.headlineSmall,
                                  scale,
                                  theme.onSurface,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: tokens.titleGap * scale),
                              Text(
                                _status(strings, streaming),
                                style: theme.scaledTextStyle(
                                  theme.material.textTheme.bodyLarge,
                                  scale,
                                  theme.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  divider,
                  SizedBox(height: tokens.itemInset * scale),
                  for (final choice in OverlayMenu.order)
                    _OverlayItem(
                      choice: choice,
                      scale: scale,
                      sessionKind: widget.sessionKind,
                    ),
                  SizedBox(height: tokens.itemInset * scale),
                  divider,
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.headerHorizontalPadding * scale,
                      vertical: tokens.headerVerticalPadding * scale * .7,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        ControllerHint(
                          button: 'B',
                          label: strings.text('Back'),
                          unit: scale,
                        ),
                        SizedBox(width: tokens.itemHorizontalPadding * scale),
                        ControllerHint(
                          button: 'A',
                          label: strings.text('OK'),
                          unit: scale,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Paused for 12 min" — the console tells you how long the game has been
  /// sitting there. Under a minute the plain state is enough.
  String _status(AppStrings strings, bool streaming) {
    if (streaming) return strings.text('Active stream');
    final paused = ref.read(clockProvider)().difference(_pausedSince);
    if (paused.inMinutes < 1) return strings.text('Paused');
    final span = paused.inMinutes < 60
        ? '${paused.inMinutes} min'
        : paused.inHours < 24
        ? '${paused.inHours} h'
        : '${paused.inDays} d';
    return '${strings.text('Paused for')} $span';
  }
}

/// Cover of the paused application, or the state icon when it has none (or
/// the file went away): the header never shows a broken image.
class _OverlayThumbnail extends StatelessWidget {
  const _OverlayThumbnail({
    required this.artwork,
    required this.streaming,
    required this.scale,
    required this.assetsRoot,
  });

  final Uri? artwork;
  final bool streaming;
  final double scale;
  final String assetsRoot;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final tokens = theme.overlay;
    final size = tokens.itemIconSize * scale * 1.6;
    final path = _path;
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4 * scale),
        child: path == null
            ? _icon(theme)
            : Image.file(
                File(path),
                fit: BoxFit.cover,
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                errorBuilder: (_, __, ___) => _icon(theme),
              ),
      ),
    );
  }

  String? get _path {
    final artwork = this.artwork;
    if (artwork == null) return null;
    return artwork.scheme == 'file'
        ? artwork.toFilePath()
        : resolveAssetPath(assetsRoot, artwork.toString());
  }

  Widget _icon(LauncherTheme theme) => Padding(
    padding: EdgeInsets.all(4 * scale),
    child: Icon(
      streaming
          ? Icons.cast_connected_rounded
          : Icons.pause_circle_filled_rounded,
      color: theme.accent,
      size: theme.overlay.itemIconSize * scale * 1.2,
    ),
  );
}

class _OverlayItem extends ConsumerWidget {
  const _OverlayItem({
    required this.choice,
    required this.scale,
    required this.sessionKind,
  });

  final OverlayChoice choice;
  final double scale;
  final OverlaySessionKind sessionKind;

  String _label(AppStrings strings) => switch (choice) {
    OverlayChoice.resume =>
      sessionKind == OverlaySessionKind.moonlightActive
          ? strings.text('Return to stream')
          : strings.text('Resume'),
    OverlayChoice.home => strings.text('Return to home'),
    OverlayChoice.quit =>
      sessionKind == OverlaySessionKind.moonlightActive
          ? strings.text('Disconnect')
          : strings.text('Quit'),
    OverlayChoice.settings => strings.text('Settings'),
    OverlayChoice.power => strings.text('Power'),
  };
  static const _icons = <OverlayChoice, IconData>{
    OverlayChoice.resume: Icons.play_arrow_rounded,
    OverlayChoice.home: Icons.home_rounded,
    OverlayChoice.quit: Icons.close_rounded,
    OverlayChoice.settings: Icons.settings_rounded,
    OverlayChoice.power: Icons.power_settings_new_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      overlayProvider.select((current) => current == choice),
    );
    final scope = context.launcher;
    final theme = scope.theme;
    final tokens = theme.overlay;
    final quit = choice == OverlayChoice.quit;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.itemInset * scale,
        vertical: tokens.itemInset * scale * .3,
      ),
      child: FocusFrame(
        active: highlighted,
        unit: scale,
        radius: 4 * scale,
        child: AnimatedContainer(
          duration: tokens.animation,
          curve: Curves.easeOutCubic,
          height: tokens.itemHeight * scale,
          padding: EdgeInsets.symmetric(
            horizontal: tokens.itemHorizontalPadding * scale,
          ),
          decoration: BoxDecoration(
            color: highlighted ? tokens.focusedFill : Colors.transparent,
            borderRadius: BorderRadius.circular(4 * scale),
          ),
          child: Row(
            children: [
              Icon(
                _icons[choice],
                color: quit ? const Color(0xFFFF6B6B) : theme.onSurface,
                size: tokens.itemIconSize * scale,
              ),
              SizedBox(width: tokens.itemHorizontalPadding * scale * .7),
              Expanded(
                child: Text(
                  _label(scope.strings),
                  overflow: TextOverflow.ellipsis,
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.titleLarge,
                    scale,
                    theme.onSurface,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
