/// Rows of the Guide menu, in display order. The widget and the notifier both
/// read the visible ones from `overlayChoicesProvider`.
///
/// [switchGame] and [gameProfile] are gateways: they open a modal above the
/// Guide surface and do not touch the session by themselves.
enum OverlayChoice { resume, home, switchGame, gameProfile, sleep, quit }
