import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';
import 'package:switch_launcher/src/lifecycle/overlay_mode.dart';

void main() {
  void expectMode(
    OverlayMode mode, {
    GuideSessionState guide = GuideSessionState.closed,
    bool menu = false,
    bool window = false,
  }) {
    expect(mode.guideState, guide);
    expect(mode.quickMenuOpen, menu);
    expect(mode.quickWindowUp, window);
  }

  test('the window outlives the quick menu until the Guide takes it', () {
    final handover = const OverlayQuickMenu().handOver();
    expectMode(handover, window: true);

    final acquiring = handover.withGuide(GuideSessionState.acquiring);
    expectMode(acquiring, guide: GuideSessionState.acquiring, window: true);
    expectMode(acquiring.windowTaken(), guide: GuideSessionState.acquiring);
  });

  test('closing the Guide leaves the quick menu and its window alone', () {
    const closed = GuideSessionState.closed;
    expectMode(
      const OverlayQuickMenu().withGuide(closed),
      menu: true,
      window: true,
    );
    expectMode(const OverlayHandover().withGuide(closed), window: true);
    expectMode(
      const OverlayGuide(
        GuideSessionState.error,
        quickWindowUp: true,
      ).withGuide(closed),
      window: true,
    );
    expectMode(const OverlayGuide(GuideSessionState.open).withGuide(closed));
  });

  test('a late show keeps whatever the Guide holds', () {
    expectMode(const OverlayNone().windowShown(), window: true);
    expectMode(
      const OverlayGuide(GuideSessionState.error).windowShown(),
      guide: GuideSessionState.error,
      window: true,
    );
  });
}
