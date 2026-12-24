// Which surface owns navigation input: the one rule shared by the gamepad,
// the keyboard and the touch screen.

import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// The single surface that currently owns non-volume navigation input.
sealed class ActiveInputSurface {
  const ActiveInputSurface();
}

/// The Guide layer is acquiring or returning input; navigation is ignored.
final class TransitioningSurface extends ActiveInputSurface {
  const TransitioningSurface();
}

/// The virtual keyboard owns every non-volume key.
final class TextEntrySurface extends ActiveInputSurface {
  const TextEntrySurface(this.session);

  final int session;
}

/// A modal in the shared slot owns keys above routes and active apps.
final class ModalSurface extends ActiveInputSurface {
  const ModalSurface(this.modal);

  final LauncherModal modal;
}

/// A launch owns the keys (B gives it up); the page [beneath] still takes a
/// touch.
sealed class LaunchSurface extends ActiveInputSurface {
  const LaunchSurface(this.beneath);

  final PageSurface beneath;
}

/// A launch waiting for its process (Steam client starting).
final class PendingLaunchSurface extends LaunchSurface {
  const PendingLaunchSurface(super.beneath);
}

/// A followed process whose window has not appeared yet.
final class StartingLaunchSurface extends LaunchSurface {
  const StartingLaunchSurface(super.beneath);
}

/// What the screen shows when nothing is above it.
sealed class PageSurface extends ActiveInputSurface {
  const PageSurface();
}

/// An active (non-retained) application owns the screen behind the home view.
final class BlockedByAppSurface extends PageSurface {
  const BlockedByAppSurface();
}

/// The Guide overlay is open on the home route.
final class GuideOverlaySurface extends PageSurface {
  const GuideOverlaySurface(this.choice);

  final OverlayChoice choice;
}

/// A regular route (`home`, `settings`, `controllers`).
final class RouteSurface extends PageSurface {
  const RouteSurface(this.mode);

  final ShellMode mode;
}

/// Resolves which surface receives navigation input, in strict priority order.
ActiveInputSurface resolveInputSurface({
  required ShellMode mode,
  required LifecycleControllerPort? lifecycle,
  required int? textEntrySession,
  required LauncherModal? modal,
  required OverlayChoice? overlay,
}) {
  final guideState = lifecycle?.guideState;
  if (guideState == GuideSessionState.acquiring ||
      guideState == GuideSessionState.returning) {
    return const TransitioningSurface();
  }
  if (textEntrySession != null) {
    return TextEntrySurface(textEntrySession);
  }
  if (modal != null) {
    return ModalSurface(modal);
  }
  final page = _pageSurface(mode, lifecycle, overlay);
  if (lifecycle?.hasPendingLaunch == true) {
    return PendingLaunchSurface(page);
  }
  if (lifecycle?.state == LifecycleState.starting) {
    return StartingLaunchSurface(page);
  }
  return page;
}

PageSurface _pageSurface(
  ShellMode mode,
  LifecycleControllerPort? lifecycle,
  OverlayChoice? overlay,
) {
  if (mode != ShellMode.home) return RouteSurface(mode);
  if (overlay != null) return GuideOverlaySurface(overlay);
  if (lifecycle?.guideState != GuideSessionState.retained &&
      lifecycle?.state.isActive == true) {
    return const BlockedByAppSurface();
  }
  return RouteSurface(mode);
}
