/// Default dock composition (§5.1) — configurable later via theme hooks.
enum DockAction {
  controllers,
  settings,
  power,
}

const List<DockAction> kDefaultDock = [
  DockAction.controllers,
  DockAction.settings,
  DockAction.power,
];
