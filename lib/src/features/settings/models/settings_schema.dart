import 'package:flutter/material.dart';
import 'package:switch_launcher/src/config/config_model.dart';

import 'settings_row_action.dart';
import 'settings_view.dart';

typedef RowValue = String Function(SettingsView v, Settings s);

class RowDef {
  const RowDef(this.label, {this.value, this.action});
  final String label;
  final RowValue? value;
  final SettingsRowAction? action;

  /// Informational rows stay visible but are skipped by controller focus.
  bool get isSelectable => action != null;
}

class CatDef {
  const CatDef(this.title, this.icon, this.rows);
  final String title;
  final IconData icon;
  final List<RowDef> rows;

  List<int> get selectableRowIndexes => [
        for (var i = 0; i < rows.length; i++)
          if (rows[i].isSelectable) i,
      ];
}

const settingsAccentChoices = <({String label, Color color})>[
  (label: 'Cyan', color: Color(0xFF00E5FF)),
  (label: 'Blue', color: Color(0xFF448AFF)),
  (label: 'Purple', color: Color(0xFFB06CFF)),
  (label: 'Green', color: Color(0xFF35D49A)),
  (label: 'Orange', color: Color(0xFFFF7849)),
  (label: 'Red', color: Color(0xFFFF4D67)),
];

const settingsTileRatioChoices = <({String label, double ratio})>[
  (label: '16:9', ratio: 16 / 9),
  (label: '3:2', ratio: 3 / 2),
  (label: '4:3', ratio: 4 / 3),
  (label: 'Square', ratio: 1),
];

String accentChoiceLabel(Color color) =>
    settingsAccentChoices
        .where((choice) => choice.color == color)
        .map((choice) => choice.label)
        .firstOrNull ??
    'Custom';

String tileRatioChoiceLabel(double ratio) =>
    settingsTileRatioChoices
        .where((choice) => (choice.ratio - ratio).abs() < .01)
        .map((choice) => choice.label)
        .firstOrNull ??
    'Custom';

({String label, Color color}) nextAccentChoice(Color currentColor) {
  final current = settingsAccentChoices
      .indexWhere((choice) => choice.color == currentColor);
  return settingsAccentChoices[(current + 1) % settingsAccentChoices.length];
}

({String label, double ratio}) nextTileRatioChoice(double currentRatio) {
  final current = settingsTileRatioChoices
      .indexWhere((choice) => (choice.ratio - currentRatio).abs() < .01);
  return settingsTileRatioChoices[
      (current + 1) % settingsTileRatioChoices.length];
}

final List<CatDef> kSettingsSchema = [
  CatDef('Controllers', Icons.sports_esports, [
    RowDef('Guide button',
        value: (v, s) => v.guideBinding.describe(),
        action: SettingsRowAction.reassignGuide),
    RowDef('Connected controllers',
        value: (v, s) => v.gamepadCount == 1
            ? '1 controller connected'
            : '${v.gamepadCount} controllers connected'),
  ]),
  CatDef('Appearance', Icons.palette_outlined, [
    RowDef('Accent colour',
        value: (v, s) => accentChoiceLabel(s.accent),
        action: SettingsRowAction.cycleAccent),
    RowDef('Tile shape',
        value: (v, s) => tileRatioChoiceLabel(s.tileAspectRatio),
        action: SettingsRowAction.cycleTileRatio),
  ]),
  CatDef('Moonlight', Icons.cast_connected, [
    RowDef('Discover Sunshine host',
        value: (v, s) => 'Scan network',
        action: SettingsRowAction.discoverMoonlightHost),
    RowDef('Host',
        value: (v, s) => v.moonlightHost,
        action: SettingsRowAction.cycleMoonlightHost),
    RowDef('Pair with host',
        value: (v, s) => 'Show PIN',
        action: SettingsRowAction.pairMoonlightHost),
    RowDef('Application',
        value: (v, s) => v.moonlightApplication,
        action: SettingsRowAction.cycleMoonlightApplication),
    RowDef('Refresh applications',
        value: (v, s) => 'Refresh now',
        action: SettingsRowAction.refreshMoonlightCatalog),
    RowDef('Stream quality',
        value: (v, s) => v.moonlightProfile,
        action: SettingsRowAction.cycleMoonlightProfile),
  ]),
  CatDef('About', Icons.info_outline, [
    RowDef('Version', value: (v, s) => '0.1.0'),
  ]),
];
