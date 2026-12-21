// Layer 5 — responsive, localised in-game pause overlay.
//
// A console-style dialog: graphite panel over a dark scrim, the application
// artwork thumbnail, its name and how long it has been paused in the header,
// then a ruled list whose focused row wears the shared pulsing focus frame.
// The button hints close the panel: under it they crossed the dock pills in the
// fallback composition (no gtk-layer-shell), which reads as a broken layout.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/modal_panel.dart';

class OverlayMenu extends ConsumerStatefulWidget {
  const OverlayMenu({
    super.key,
    required this.appTitle,
    this.artwork,
    this.pausedSince,
  });

  final String appTitle;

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
  Widget build(BuildContext context) =>
      LauncherStyleScope.modal(child: Builder(builder: _panel));

  Widget _panel(BuildContext context) {
    final scope = context.launcher;
    final strings = scope.strings;
    final style = context.style;
    final modal = style.modal;

    return ModalPanel(
      panelKey: const ValueKey('overlay-panel'),
      header: ModalHeader(
        leading: _OverlayThumbnail(artwork: widget.artwork),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.appTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.dialogTitle,
            ),
            SizedBox(height: modal.titleGap),
            Text(_status(strings), style: style.text.bodyMuted),
          ],
        ),
      ),
      body: [
        SizedBox(height: modal.itemInset),
        for (final choice in OverlayMenu.order)
          Touchable(
            target: TouchItem(TouchArea.choice, choice),
            child: _OverlayItem(choice: choice),
          ),
      ],
      hints: [
        ControllerHint(button: 'B', label: strings.text('Back')),
        ControllerHint(button: 'A', label: strings.text('OK')),
      ],
    );
  }

  /// "Paused for 12 min" — the console tells you how long the game has been
  /// sitting there. Under a minute the plain state is enough.
  String _status(AppStrings strings) {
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
  const _OverlayThumbnail({required this.artwork});

  final Uri? artwork;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final size = style.modal.thumbnailSize;
    return SizedBox.square(
      dimension: size,
      child: AppArtwork(
        artwork: artwork,
        width: size,
        height: size,
        borderRadius: style.radii.borderSmall,
        fallback: _icon(style),
      ),
    );
  }

  Widget _icon(LauncherStyle style) => Padding(
    padding: EdgeInsets.all(style.modal.thumbnailPadding),
    child: Icon(
      Icons.pause_circle_filled_rounded,
      color: style.colors.accent,
      size: style.modal.thumbnailIconSize,
    ),
  );
}

class _OverlayItem extends ConsumerWidget {
  const _OverlayItem({required this.choice});

  final OverlayChoice choice;
  String _label(AppStrings strings) => switch (choice) {
    OverlayChoice.resume => strings.text('Resume'),
    OverlayChoice.home => strings.text('Return to home'),
    OverlayChoice.quit => strings.text('Quit'),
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
    return ModalMenuItem(
      icon: _icons[choice] ?? Icons.circle_outlined,
      label: _label(context.launcher.strings),
      highlighted: highlighted,
      destructive: choice == OverlayChoice.quit,
    );
  }
}
