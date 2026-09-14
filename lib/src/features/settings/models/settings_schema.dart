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

String _hex(Color c) {
  String h(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0');
  return '#${h(c.r)}${h(c.g)}${h(c.b)}'.toUpperCase();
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
    RowDef('User name', value: (v, s) => s.userName),
    RowDef('Accent colour', value: (v, s) => _hex(s.accent)),
    RowDef('Tile aspect ratio', value: (v, s) => s.tileAspectRatio.toString()),
  ]),
  CatDef('System', Icons.tune, [
    RowDef('Launcher app id', value: (v, s) => s.launcherAppId),
    RowDef('App workspace', value: (v, s) => '${s.appWorkspace}'),
    RowDef('Launch timeout', value: (v, s) => '${s.launchTimeout.inSeconds}s'),
    RowDef('Close timeout', value: (v, s) => '${s.closeTimeout.inSeconds}s'),
  ]),
  CatDef('About', Icons.info_outline, [
    RowDef('Guide binding', value: (v, s) => v.guideBinding.describe()),
    RowDef('Version', value: (v, s) => '0.1.0'),
  ]),
];
