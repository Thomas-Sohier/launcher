// What the launcher holds above the active application: nothing, an opening
// quick menu, an open quick menu, a quick menu window waiting for takeover, or
// an active Guide phase (with or without the quick menu window still up).
// [OverlayCoordinator] moves between these mutually exclusive states.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';

/// Active Guide phases: every [GuideSessionState] except `closed`.
/// Makes an active Guide without a valid phase unrepresentable at compile time.
enum GuideActiveState {
  acquiring(GuideSessionState.acquiring),
  open(GuideSessionState.open),
  retained(GuideSessionState.retained),
  returning(GuideSessionState.returning),
  error(GuideSessionState.error);

  const GuideActiveState(this.sessionState);

  final GuideSessionState sessionState;

  static GuideActiveState? fromSession(GuideSessionState state) =>
      switch (state) {
        GuideSessionState.closed => null,
        GuideSessionState.acquiring => acquiring,
        GuideSessionState.open => open,
        GuideSessionState.retained => retained,
        GuideSessionState.returning => returning,
        GuideSessionState.error => error,
      };
}

sealed class OverlayMode {
  const OverlayMode();

  GuideSessionState get guideState => GuideSessionState.closed;

  bool get quickMenuOpening => false;

  bool get quickMenuOpen => false;

  /// The quick menu has shown the window and nothing has taken or hidden it
  /// yet: whoever takes over, or fails to, must deal with it.
  bool get quickWindowUp => false;

  /// Marks the start of a quick menu opening before its window is shown.
  OverlayMode beginQuickMenuOpening() => switch (this) {
    OverlayNone() => const OverlayQuickMenuOpening(),
    _ => this,
  };

  /// Ends a quick menu opening that did not reach [OverlayQuickMenu] or show
  /// its window. Leaves any other state untouched.
  OverlayMode endQuickMenuOpening() => switch (this) {
    OverlayQuickMenuOpening() => const OverlayNone(),
    _ => this,
  };

  /// The Guide takes over an open quick menu: the menu is gone, its window
  /// stays until the Guide takes or hides it.
  OverlayMode handOver() =>
      this is OverlayQuickMenu ? const OverlayHandover() : this;

  OverlayMode withGuide(GuideSessionState state) {
    final active = GuideActiveState.fromSession(state);
    if (active != null) {
      return quickWindowUp
          ? OverlayGuideOverQuickWindow(active)
          : OverlayGuide(active);
    }
    // Closing the Guide must not close anything else.
    return switch (this) {
      OverlayGuide() => const OverlayNone(),
      OverlayGuideOverQuickWindow() => const OverlayHandover(),
      OverlayNone() ||
      OverlayQuickMenuOpening() ||
      OverlayQuickMenu() ||
      OverlayHandover() => this,
    };
  }

  /// The quick menu has just put the window up, without being open yet.
  OverlayMode windowShown() => switch (this) {
    OverlayNone() || OverlayQuickMenuOpening() => const OverlayHandover(),
    OverlayGuide(:final phase) => OverlayGuideOverQuickWindow(phase),
    OverlayQuickMenu() ||
    OverlayHandover() ||
    OverlayGuideOverQuickWindow() => this,
  };

  /// The window is hidden, or now belongs to the Guide: no quick menu is left.
  OverlayMode windowTaken() => switch (this) {
    OverlayGuide(:final phase) ||
    OverlayGuideOverQuickWindow(:final phase) => OverlayGuide(phase),
    OverlayNone() ||
    OverlayQuickMenuOpening() ||
    OverlayQuickMenu() ||
    OverlayHandover() => const OverlayNone(),
  };
}

final class OverlayNone extends OverlayMode {
  const OverlayNone();
}

/// The quick menu opening is in flight (acquiring input or showing its window).
final class OverlayQuickMenuOpening extends OverlayMode {
  const OverlayQuickMenuOpening();

  @override
  bool get quickMenuOpening => true;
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
/// take it over (or a late show just landed), and its state is still `closed`.
final class OverlayHandover extends OverlayMode {
  const OverlayHandover();

  @override
  bool get quickWindowUp => true;
}

/// An active Guide phase owning the overlay, with no quick menu window left.
@immutable
final class OverlayGuide extends OverlayMode {
  const OverlayGuide(this.phase);

  final GuideActiveState phase;

  @override
  GuideSessionState get guideState => phase.sessionState;

  @override
  bool operator ==(Object other) =>
      other is OverlayGuide && other.phase == phase;

  @override
  int get hashCode => Object.hash(OverlayGuide, phase);

  @override
  String toString() => 'OverlayGuide(${phase.name})';
}

/// An active Guide phase while the quick menu's window is still up and must be
/// hidden if the Guide fails or aborts before taking ownership.
@immutable
final class OverlayGuideOverQuickWindow extends OverlayMode {
  const OverlayGuideOverQuickWindow(this.phase);

  final GuideActiveState phase;

  @override
  GuideSessionState get guideState => phase.sessionState;

  @override
  bool get quickWindowUp => true;

  @override
  bool operator ==(Object other) =>
      other is OverlayGuideOverQuickWindow && other.phase == phase;

  @override
  int get hashCode => Object.hash(OverlayGuideOverQuickWindow, phase);

  @override
  String toString() => 'OverlayGuideOverQuickWindow(${phase.name})';
}
