// What the launcher holds above the active application: nothing, the quick
// menu or the Guide, never two at once. [AppController] decides when to move
// from one to the other.

import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';

sealed class OverlayMode {
  const OverlayMode();

  GuideSessionState get guideState => GuideSessionState.closed;

  bool get quickMenuOpen => false;

  /// The quick menu has shown the window and nothing has taken or hidden it
  /// yet: whoever takes over, or fails to, must deal with it.
  bool get quickWindowUp => false;

  /// The Guide takes over an open quick menu: the menu is gone, its window
  /// stays.
  OverlayMode handOver() =>
      this is OverlayQuickMenu ? const OverlayHandover() : this;

  OverlayMode withGuide(GuideSessionState state) {
    if (state != GuideSessionState.closed) {
      return OverlayGuide(state, quickWindowUp: quickWindowUp);
    }
    // Closing the Guide must not close anything else.
    if (this is! OverlayGuide) return this;
    return quickWindowUp ? const OverlayHandover() : const OverlayNone();
  }

  /// The quick menu has just put the window up, without being open yet.
  OverlayMode windowShown() => switch (this) {
    OverlayNone() => const OverlayHandover(),
    OverlayGuide(:final guideState) => OverlayGuide(
      guideState,
      quickWindowUp: true,
    ),
    OverlayQuickMenu() || OverlayHandover() => this,
  };

  /// The window is hidden, or now belongs to the Guide: no quick menu is left.
  OverlayMode windowTaken() => switch (this) {
    OverlayGuide(:final guideState) => OverlayGuide(guideState),
    OverlayNone() ||
    OverlayQuickMenu() ||
    OverlayHandover() => const OverlayNone(),
  };
}

final class OverlayNone extends OverlayMode {
  const OverlayNone();
}

/// The quick menu is open above the running application.
final class OverlayQuickMenu extends OverlayMode {
  const OverlayQuickMenu();

  @override
  bool get quickMenuOpen => true;

  @override
  bool get quickWindowUp => true;
}

/// The quick menu's window is up but no menu is open: the Guide is about to
/// take it over, and its state is still `closed`.
final class OverlayHandover extends OverlayMode {
  const OverlayHandover();

  @override
  bool get quickWindowUp => true;
}

final class OverlayGuide extends OverlayMode {
  const OverlayGuide(this.guideState, {this.quickWindowUp = false})
    : assert(guideState != GuideSessionState.closed);

  @override
  final GuideSessionState guideState;

  @override
  final bool quickWindowUp;
}
