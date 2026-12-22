// Layer 5 — responsive, localised in-game pause menu.
//
// A console-style panel docked on the left edge, mirror of the quick menu on
// the right: the cover, title and durations of the paused application in the
// header, then the list whose focused row wears the shared pulsing focus
// frame, and the button hints at the bottom.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/presentation/system_status_strip.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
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

  @override
  ConsumerState<OverlayMenu> createState() => _OverlayMenuState();
}

class _OverlayMenuState extends ConsumerState<OverlayMenu> {
  late final DateTime _pausedSince =
      widget.pausedSince ?? ref.read(clockProvider)();

  @override
  Widget build(BuildContext context) => ModalScope(builder: _panel);

  Widget _panel(BuildContext context) {
    final scope = context.launcher;
    final strings = scope.strings;
    final style = context.style;
    final modal = style.modal;
    final choices = ref.watch(overlayChoicesProvider);
    // A realtime client is never stopped: do not claim it is.
    final keptPaused =
        ref.read(appControllerProvider)?.active?.isPausable ?? true;

    return ModalPanel(
      placement: ModalPlacement.left,
      statusStrip: const SystemStatusStrip(),
      panelKey: const ValueKey('overlay-panel'),
      header: ModalHeader(
        padding: modal.guideHeaderPadding,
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
            _PausedStatus(pausedSince: _pausedSince),
          ],
        ),
      ),
      body: [
        SizedBox(height: modal.itemInset),
        for (final choice in choices)
          Touchable(
            target: TouchItem(TouchArea.choice, choice),
            child: _OverlayItem(choice: choice, keptPaused: keptPaused),
          ),
      ],
      hints: [
        ControllerHint(button: 'B', label: strings.text('Back')),
        ControllerHint(button: 'Y', label: strings.text('Game profile')),
        ControllerHint(button: 'A', label: strings.text('OK')),
      ],
    );
  }
}

/// Ticking status line of the header: the only part the timer rebuilds.
class _PausedStatus extends ConsumerStatefulWidget {
  const _PausedStatus({required this.pausedSince});

  final DateTime pausedSince;

  @override
  ConsumerState<_PausedStatus> createState() => _PausedStatusState();
}

class _PausedStatusState extends ConsumerState<_PausedStatus> {
  /// The header counts up while the menu is up: a session left paused for an
  /// hour says so.
  static const _tick = Duration(seconds: 30);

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
    final active = ref.watch(guideApplicationIdProvider);
    // The launch record of the running application dates the session.
    final startedAt = ref.watch(
      launchHistoryProvider.select(
        (history) => history.value
            ?.where((record) => record.id == active)
            .firstOrNull
            ?.at,
      ),
    );
    return Text(
      _status(context.launcher.strings, startedAt),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: context.style.text.bodyMuted,
    );
  }

  /// "Paused for 12 min · session of 1 h 12": how long the game has been
  /// sitting there, and how long ago it was started. Under a minute the plain
  /// state is enough, and an unknown start is left out.
  String _status(AppStrings strings, DateTime? startedAt) {
    final now = ref.read(clockProvider)();
    final paused = now.difference(widget.pausedSince);
    final state = paused.inMinutes < 1
        ? strings.text('Paused')
        : '${strings.text('Paused for')} ${_span(paused)}';
    if (startedAt == null) return state;
    final session = now.difference(startedAt);
    if (session.inMinutes < 1) return state;
    return '$state · ${strings.text('session of')} ${_span(session)}';
  }

  static String _span(Duration span) {
    if (span.inMinutes < 60) return '${span.inMinutes} min';
    if (span.inDays >= 1) return '${span.inDays} d';
    final minutes = span.inMinutes % 60;
    return minutes == 0
        ? '${span.inHours} h'
        : '${span.inHours} h ${'$minutes'.padLeft(2, '0')}';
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
    final size = style.modal.coverSize;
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

  Widget _icon(LauncherStyle style) => Icon(
    Icons.pause_circle_filled_rounded,
    color: style.colors.accent,
    size: style.modal.coverIconSize,
  );
}

class _OverlayItem extends ConsumerWidget {
  const _OverlayItem({required this.choice, required this.keptPaused});

  final OverlayChoice choice;
  final bool keptPaused;

  String _label(AppStrings strings) => switch (choice) {
    OverlayChoice.resume => strings.text('Resume'),
    OverlayChoice.home => strings.text('Return to launcher'),
    OverlayChoice.switchGame => strings.text('Switch game'),
    OverlayChoice.gameProfile => strings.text('Game profile'),
    OverlayChoice.sleep => strings.sleepAction,
    OverlayChoice.quit => strings.text('Close game'),
  };

  static const _icons = <OverlayChoice, IconData>{
    OverlayChoice.resume: Icons.play_arrow_rounded,
    OverlayChoice.home: Icons.home_rounded,
    OverlayChoice.switchGame: Icons.swap_horiz_rounded,
    OverlayChoice.gameProfile: Icons.speed_rounded,
    OverlayChoice.sleep: Icons.bedtime_rounded,
    OverlayChoice.quit: Icons.close_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      overlayProvider.select((current) => current == choice),
    );
    // Only does something when the body scrolls (the panel is too tall).
    if (highlighted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Scrollable.ensureVisible(context, alignment: .5);
      });
    }
    final strings = context.launcher.strings;
    return ModalMenuItem(
      icon: _icons[choice],
      label: _label(strings),
      detail: choice == OverlayChoice.home && keptPaused
          ? strings.text('Game kept paused')
          : null,
      height: context.style.modal.guideItemHeight,
      highlighted: highlighted,
      destructive: choice == OverlayChoice.quit,
    );
  }
}
