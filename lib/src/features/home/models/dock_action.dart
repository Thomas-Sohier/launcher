/// Default dock composition (§5.1) — configurable later via theme hooks.
enum DockAction {
  allApps,
  categories,
  media,
  gallery,
  controllers,
  settings,
  power,
}

const List<DockAction> kDefaultDock = [
  DockAction.allApps,
  DockAction.categories,
  DockAction.media,
  DockAction.gallery,
  DockAction.controllers,
  DockAction.settings,
  DockAction.power,
];
