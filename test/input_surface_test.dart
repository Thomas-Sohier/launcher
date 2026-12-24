import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/shell/input_surface.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

class _FakeLifecycle extends Fake implements LifecycleControllerPort {
  _FakeLifecycle({
    this.state = LifecycleState.stopped,
    this.guideState = GuideSessionState.closed,
    this.hasPendingLaunch = false,
  });

  @override
  final LifecycleState state;

  @override
  final GuideSessionState guideState;

  @override
  final bool hasPendingLaunch;
}

void main() {
  test('transitioning guide state beats every other surface', () {
    for (final guide in [
      GuideSessionState.acquiring,
      GuideSessionState.returning,
    ]) {
      final surface = resolveInputSurface(
        mode: ShellMode.home,
        lifecycle: _FakeLifecycle(
          state: LifecycleState.running,
          guideState: guide,
          hasPendingLaunch: true,
        ),
        textEntrySession: 1,
        modal: const QuickMenuState(),
        overlay: OverlayChoice.resume,
      );
      expect(surface, isA<TransitioningSurface>());
    }
  });

  test('text entry beats modal, pending, starting, active app and route', () {
    final surface = resolveInputSurface(
      mode: ShellMode.home,
      lifecycle: _FakeLifecycle(
        state: LifecycleState.starting,
        hasPendingLaunch: true,
      ),
      textEntrySession: 3,
      modal: const QuickMenuState(),
      overlay: OverlayChoice.resume,
    );
    expect(surface, isA<TextEntrySurface>());
    expect((surface as TextEntrySurface).session, 3);
  });

  test('modal beats an active app (quick menu over a running game)', () {
    const modal = QuickMenuState();
    final surface = resolveInputSurface(
      mode: ShellMode.home,
      lifecycle: _FakeLifecycle(state: LifecycleState.running),
      textEntrySession: null,
      modal: modal,
      overlay: null,
    );
    expect(surface, isA<ModalSurface>());
    expect((surface as ModalSurface).modal, same(modal));
  });

  test('pending launch beats starting and route', () {
    final surface = resolveInputSurface(
      mode: ShellMode.home,
      lifecycle: _FakeLifecycle(
        state: LifecycleState.starting,
        hasPendingLaunch: true,
      ),
      textEntrySession: null,
      modal: null,
      overlay: null,
    );
    expect(surface, isA<PendingLaunchSurface>());
    expect(
      (surface as PendingLaunchSurface).beneath,
      isA<BlockedByAppSurface>(),
    );
  });

  test('starting launch returns StartingLaunchSurface', () {
    final surface = resolveInputSurface(
      mode: ShellMode.home,
      lifecycle: _FakeLifecycle(state: LifecycleState.starting),
      textEntrySession: null,
      modal: null,
      overlay: null,
    );
    expect(surface, isA<StartingLaunchSurface>());
    expect(
      (surface as StartingLaunchSurface).beneath,
      isA<BlockedByAppSurface>(),
    );
  });

  test('a launch keeps the page beneath it', () {
    ActiveInputSurface under(LifecycleState state, OverlayChoice? overlay) =>
        (resolveInputSurface(
                  mode: ShellMode.home,
                  lifecycle: _FakeLifecycle(
                    state: state,
                    hasPendingLaunch: true,
                  ),
                  textEntrySession: null,
                  modal: null,
                  overlay: overlay,
                )
                as LaunchSurface)
            .beneath;

    expect(under(LifecycleState.stopped, null), isA<RouteSurface>());
    expect(
      under(LifecycleState.starting, OverlayChoice.home),
      isA<GuideOverlaySurface>(),
    );
  });

  test('active non-retained app blocks home only without overlay', () {
    expect(
      resolveInputSurface(
        mode: ShellMode.home,
        lifecycle: _FakeLifecycle(state: LifecycleState.running),
        textEntrySession: null,
        modal: null,
        overlay: null,
      ),
      isA<BlockedByAppSurface>(),
    );

    final withOverlay = resolveInputSurface(
      mode: ShellMode.home,
      lifecycle: _FakeLifecycle(state: LifecycleState.running),
      textEntrySession: null,
      modal: null,
      overlay: OverlayChoice.resume,
    );
    expect(withOverlay, isA<GuideOverlaySurface>());
    expect((withOverlay as GuideOverlaySurface).choice, OverlayChoice.resume);

    final retained = resolveInputSurface(
      mode: ShellMode.home,
      lifecycle: _FakeLifecycle(
        state: LifecycleState.paused,
        guideState: GuideSessionState.retained,
      ),
      textEntrySession: null,
      modal: null,
      overlay: null,
    );
    expect(retained, isA<RouteSurface>());
    expect((retained as RouteSurface).mode, ShellMode.home);

    final onSettings = resolveInputSurface(
      mode: ShellMode.settings,
      lifecycle: _FakeLifecycle(state: LifecycleState.running),
      textEntrySession: null,
      modal: null,
      overlay: null,
    );
    expect(onSettings, isA<RouteSurface>());
    expect((onSettings as RouteSurface).mode, ShellMode.settings);
  });
}
