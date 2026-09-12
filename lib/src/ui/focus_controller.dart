// Layer 5 — navigation model (§5.2, controller-first).
//
// Pure state: which region is focused (tile row vs dock), the current section,
// the selected tile, and the selected dock button. Widgets observe this and
// render focus; input is mapped to intents by the shell.

import 'package:flutter/foundation.dart';

import '../config/config_model.dart';

enum FocusRegion { tiles, dock }

/// Default dock composition (§5.1) — configurable later via theme hooks.
enum DockAction { allApps, categories, media, gallery, controllers, settings, power }

const List<DockAction> kDefaultDock = [
  DockAction.allApps,
  DockAction.categories,
  DockAction.media,
  DockAction.gallery,
  DockAction.controllers,
  DockAction.settings,
  DockAction.power,
];

class FocusController extends ChangeNotifier {
  FocusController(this.sections, {this.dock = kDefaultDock});

  final List<MenuSection> sections;
  final List<DockAction> dock;

  FocusRegion region = FocusRegion.tiles;
  int sectionIndex = 0;
  int tileIndex = 0;
  int dockIndex = 0;

  MenuSection? get currentSection =>
      sections.isEmpty ? null : sections[sectionIndex.clamp(0, sections.length - 1)];

  MenuEntry? get selectedEntry {
    final s = currentSection;
    if (s == null || s.entries.isEmpty) return null;
    return s.entries[tileIndex.clamp(0, s.entries.length - 1)];
  }

  DockAction get selectedDock => dock[dockIndex.clamp(0, dock.length - 1)];

  // --- Directional navigation ---------------------------------------------

  void left() {
    if (region == FocusRegion.tiles) {
      if (tileIndex > 0) {
        tileIndex--;
        notifyListeners();
      }
    } else {
      if (dockIndex > 0) {
        dockIndex--;
        notifyListeners();
      }
    }
  }

  void right() {
    if (region == FocusRegion.tiles) {
      final n = currentSection?.entries.length ?? 0;
      if (tileIndex < n - 1) {
        tileIndex++;
        notifyListeners();
      }
    } else {
      if (dockIndex < dock.length - 1) {
        dockIndex++;
        notifyListeners();
      }
    }
  }

  void down() {
    if (region == FocusRegion.tiles) {
      region = FocusRegion.dock;
      notifyListeners();
    }
  }

  void up() {
    if (region == FocusRegion.dock) {
      region = FocusRegion.tiles;
      notifyListeners();
    }
  }

  /// L/R shoulders or +/- : change section, keeping tile selection valid.
  void nextSection() {
    if (sections.length < 2) return;
    sectionIndex = (sectionIndex + 1) % sections.length;
    tileIndex = 0;
    region = FocusRegion.tiles;
    notifyListeners();
  }

  void previousSection() {
    if (sections.length < 2) return;
    sectionIndex = (sectionIndex - 1 + sections.length) % sections.length;
    tileIndex = 0;
    region = FocusRegion.tiles;
    notifyListeners();
  }
}
