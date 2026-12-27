/// Dock composition (§5.1). [bigPicture] appears only where Steam is linked and
/// installed, [desktop] where a desktop session exists and the user keeps it
/// (`show_desktop_button`), see `dockProvider`.
enum DockAction { library, controllers, settings, bigPicture, desktop, power }

const List<DockAction> kDefaultDock = [
  DockAction.library,
  DockAction.controllers,
  DockAction.settings,
  DockAction.power,
];
