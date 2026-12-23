import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';
import 'package:switch_launcher/src/lifecycle/overlay_mode.dart';

void main() {
  void expectMode(
    OverlayMode mode, {
    GuideSessionState guide = GuideSessionState.closed,
    bool opening = false,
    bool menu = false,
    bool window = false,
  }) {
    expect(mode.guideState, guide);
    expect(mode.quickMenuOpening, opening);
    expect(mode.quickMenuOpen, menu);
    expect(mode.quickWindowUp, window);
  }

  test('the window outlives the quick menu until the Guide takes it', () {
    final handover = const OverlayQuickMenu().handOver();
    expectMode(handover, window: true);

    final acquiring = handover.withGuide(GuideSessionState.acquiring);
    expect(
      acquiring,
      const OverlayGuideOverQuickWindow(GuideActiveState.acquiring),
    );
    expectMode(acquiring, guide: GuideSessionState.acquiring, window: true);

    final taken = acquiring.windowTaken();
    expect(taken, const OverlayGuide(GuideActiveState.acquiring));
    expectMode(taken, guide: GuideSessionState.acquiring);
  });

  test('quick menu opening lifecycle stays mutually exclusive', () {
    final opening = const OverlayNone().beginQuickMenuOpening();
    expect(opening, const OverlayQuickMenuOpening());
    expectMode(opening, opening: true);

    // Cancelling before show returns to none.
    expectMode(opening.endQuickMenuOpening());

    // Showing transitions to handover; ending the opening leaves handover alone.
    final shown = opening.windowShown();
    expect(shown, const OverlayHandover());
    expectMode(shown.endQuickMenuOpening(), window: true);

    // Opening does not clobber an active Guide or open quick menu.
    expectMode(
      const OverlayQuickMenu().beginQuickMenuOpening(),
      menu: true,
      window: true,
    );
    expectMode(
      const OverlayGuide(GuideActiveState.open).beginQuickMenuOpening(),
      guide: GuideSessionState.open,
    );
  });

  test('closing the Guide leaves the quick menu and its window alone', () {
    const closed = GuideSessionState.closed;
    expectMode(
      const OverlayQuickMenu().withGuide(closed),
      menu: true,
      window: true,
    );
    expectMode(
      const OverlayQuickMenuOpening().withGuide(closed),
      opening: true,
    );
    expectMode(const OverlayHandover().withGuide(closed), window: true);
    expectMode(
      const OverlayGuideOverQuickWindow(
        GuideActiveState.error,
      ).withGuide(closed),
      window: true,
    );
    expectMode(const OverlayGuide(GuideActiveState.open).withGuide(closed));
  });

  test('a late show keeps whatever the Guide holds', () {
    expectMode(const OverlayNone().windowShown(), window: true);
    expect(
      const OverlayGuide(GuideActiveState.error).windowShown(),
      const OverlayGuideOverQuickWindow(GuideActiveState.error),
    );
    expectMode(
      const OverlayGuide(GuideActiveState.error).windowShown(),
      guide: GuideSessionState.error,
      window: true,
    );
  });

  test('OverlayGuide equality and GuideActiveState mapping', () {
    expect(GuideActiveState.fromSession(GuideSessionState.closed), isNull);
    for (final active in GuideActiveState.values) {
      expect(GuideActiveState.fromSession(active.sessionState), active);
      expect(OverlayGuide(active), OverlayGuide(active));
      expect(OverlayGuide(active).hashCode, OverlayGuide(active).hashCode);
      expect(
        OverlayGuideOverQuickWindow(active),
        OverlayGuideOverQuickWindow(active),
      );
      expect(
        OverlayGuideOverQuickWindow(active).hashCode,
        OverlayGuideOverQuickWindow(active).hashCode,
      );
      expect(
        OverlayGuide(active) == OverlayGuideOverQuickWindow(active),
        isFalse,
      );
    }
  });
}
