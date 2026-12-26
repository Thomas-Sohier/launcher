// Layer 5 — responsive, localised in-game pause menu.
//
// A console-style drawer docked on the left edge, mirror of the quick menu on
// the right: top system status strip, cover + title + paused duration header,
// scrollable action list with crisp white focus outline, and unified bottom
// controller hints bar.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/presentation/system_status_strip.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';
import 'package:switch_launcher/src/shared/widgets/application_cover.dart';

class OverlayMenu extends ConsumerStatefulWidget {
  const OverlayMenu({
    super.key,
    required this.appTitle,
    this.artwork,
    this.pausedSince,
  });

  final String appTitle;

  /// Cover of the paused application, shown in the header; null leaves the
  /// monogram cover instead of a broken thumbnail.
  final Uri? artwork;

  /// When the session was paused. The overlay opens on the pause, so it
  /// defaults to the moment the menu was mounted; the captures pin it.
  final DateTime? pausedSince;

  @override
  ConsumerState<OverlayMenu> createState() => _OverlayMenuState();
}

class _OverlayMenuState extends ConsumerState<OverlayMenu>
    with SingleTickerProviderStateMixin {
  late final DateTime _pausedSince =
      widget.pausedSince ?? ref.read(clockProvider)();
  late final AnimationController _controller = AnimationController(vsync: this);
  late final CurvedAnimation _entrance = CurvedAnimation(
    parent: _controller,
    curve: const LauncherMotion().standard,
  );
  var _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = context.motion;
    if (!motion.enabled) {
      _controller.value = 1;
    } else if (!_started) {
      _controller
        ..duration = motion.slow
        ..forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _entrance.dispose();
    _controller.dispose();
    super.dispose();
  }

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

    return ModalScrim(
      alignment: Alignment.centerLeft,
      entrance: _entrance,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(-1, 0),
          end: Offset.zero,
        ).animate(_entrance),
        child: Container(
          key: const ValueKey('overlay-panel'),
          width: modal.guidePanelWidth,
          height: double.infinity,
          decoration: modal.guideDrawer,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SystemStatusStrip(),
              const Rule(),
              Padding(
                padding: modal.guideHeaderPadding,
                child: Row(
                  children: [
                    Container(
                      foregroundDecoration: modal.guideCoverFrame,
                      child: ApplicationCover(
                        title: widget.appTitle,
                        artwork: widget.artwork,
                        size: modal.coverSize,
                        borderRadius: style.radii.borderMd,
                      ),
                    ),
                    SizedBox(width: modal.guideHeaderGap),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.appTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.text.consoleTopBarTitle,
                          ),
                          SizedBox(height: modal.titleGap),
                          _PausedStatus(pausedSince: _pausedSince),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Rule(),
              Expanded(
                child: SingleChildScrollView(
                  padding: modal.guideBodyPadding,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, choice) in choices.indexed) ...[
                        if (choice == OverlayChoice.sleep && index > 0) ...[
                          SizedBox(height: modal.guideDividerGap),
                          const Rule(),
                          SizedBox(height: modal.guideDividerGap),
                        ] else if (index > 0)
                          SizedBox(height: modal.guideRowGap),
                        Touchable(
                          target: TouchItem(TouchArea.choice, choice),
                          child: _OverlayItem(
                            choice: choice,
                            keptPaused: keptPaused,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              _GuideFooter(strings: strings),
            ],
          ),
        ),
      ),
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
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    return Row(
      children: [
        ClipOval(
          child: ColoredBox(
            color: colors.healthy,
            child: SizedBox.square(dimension: surfaces.consoleSmallGap * 1.4),
          ),
        ),
        SizedBox(width: surfaces.consoleSmallGap * 1.25),
        Expanded(
          child: Text(
            _status(context.launcher.strings, startedAt),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: style.text.consoleSubtitleMono,
          ),
        ),
      ],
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
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final modal = style.modal;
    final destructive = choice == OverlayChoice.quit;
    final trailing = choice == OverlayChoice.home && keptPaused
        ? strings.text('Game kept paused')
        : null;

    return FocusFrame(
      active: highlighted,
      radius: style.radii.md,
      child: AnimatedContainer(
        duration: context.motion.fast,
        curve: context.motion.standard,
        padding: modal.guideRowPadding,
        decoration: modal.guideRow(focused: highlighted),
        child: Row(
          children: [
            Icon(
              _icons[choice],
              size: surfaces.consoleIconSize,
              color: destructive
                  ? colors.danger
                  : highlighted
                  ? colors.onSurface
                  : colors.muted,
            ),
            SizedBox(width: surfaces.consoleInlineGap * 1.2),
            Expanded(
              child: Text(
                _label(strings),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleRowLabel.copyWith(
                  color: destructive ? colors.dangerText : colors.rowLabel,
                ),
              ),
            ),
            if (trailing != null) ...[
              SizedBox(width: surfaces.consoleInlineGap),
              Text(
                trailing,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: style.text.consoleRowDescription,
              ),
            ],
            SizedBox(width: surfaces.consoleSmallGap),
            Icon(
              Icons.chevron_right_rounded,
              size: surfaces.consoleChevronSize,
              color: colors.textSubtle,
            ),
          ],
        ),
      ),
    );
  }
}

class _GuideFooter extends StatelessWidget {
  const _GuideFooter({required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final surfaces = style.surfaces;
    return Container(
      height: modal.guideFooterHeight,
      padding: modal.guideFooterPadding,
      decoration: style.surfaces.footerBar,
      child: LayoutBuilder(
        builder: (context, constraints) => FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _GuideFooterHint(
                  button: 'B',
                  label: strings.text('Back'),
                  keyTarget: NavKey.b,
                ),
                SizedBox(width: surfaces.consoleInlineGap),
                _GuideFooterHint(
                  button: 'Y',
                  label: strings.text('Game profile'),
                  keyTarget: NavKey.y,
                ),
                SizedBox(width: surfaces.consoleInlineGap),
                _GuideFooterHint(
                  button: 'A',
                  label: strings.text('OK'),
                  keyTarget: NavKey.a,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GuideFooterHint extends StatelessWidget {
  const _GuideFooterHint({
    required this.button,
    required this.label,
    required this.keyTarget,
  });

  final String button;
  final String label;
  final NavKey keyTarget;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Touchable(
      target: TouchKey(keyTarget),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConsoleGlyph(label: button),
          SizedBox(width: style.surfaces.consoleSmallGap * 1.4),
          Text(label, style: style.text.consoleRowDescription),
        ],
      ),
    );
  }
}
