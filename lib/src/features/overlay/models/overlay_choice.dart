/// Actions exposed by the Guide surface. The presentation can choose which
/// entries to render without changing lifecycle semantics.
///
/// [power] is a gateway, like [settings]: it opens the dock's modal Power menu
/// above the Guide surface and does not touch the session itself.
enum OverlayChoice { resume, home, quit, settings, power }

/// Wording and status shown for the two supported in-game session kinds.
enum OverlaySessionKind { localPaused, moonlightActive }
