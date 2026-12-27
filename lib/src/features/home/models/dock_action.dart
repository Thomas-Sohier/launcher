/// Dock composition (§5.1). [desktop] appears only where a desktop session
/// exists and the user keeps it (`show_desktop_button`), see `dockProvider`.
enum DockAction { library, controllers, settings, quickMenu, desktop, power }

const List<DockAction> kDefaultDock = [
  DockAction.library,
  DockAction.controllers,
  DockAction.settings,
  DockAction.quickMenu,
  DockAction.power,
];
