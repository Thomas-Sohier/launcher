import 'package:flutter/material.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

import 'settings_row_action.dart';
import 'settings_view.dart';

typedef RowValue = String Function(SettingsView v, Settings s);

class RowDef {
  const RowDef(this.label,
      {this.value, this.action, this.isSectionHeading = false});
  final String label;
  final RowValue? value;
  final SettingsRowAction? action;
  final bool isSectionHeading;

  /// Informational rows and section headings are skipped by controller focus.
  bool get isSelectable => action != null && !isSectionHeading;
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
        .map((choice) => tr(choice.label))
        .firstOrNull ??
    tr('Custom');

String tileRatioChoiceLabel(double ratio) =>
    settingsTileRatioChoices
        .where((choice) => (choice.ratio - ratio).abs() < .01)
        .map((choice) => tr(choice.label))
        .firstOrNull ??
    tr('Custom');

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

String folderSourcesLabel(Set<String> sources) {
  final local = sources.contains('local');
  final moonlight = sources.contains('moonlight');
  if (local && moonlight) return tr('Both');
  if (local) return tr('Local PC');
  if (moonlight) return 'Moonlight';
  return tr('None');
}

String _onOff(bool? value) => tr(value == true ? 'On' : 'Off');
String _surround(MoonlightSurround? value) => switch (value) {
      MoonlightSurround.fiveOne => '5.1',
      MoonlightSurround.sevenOne => '7.1',
      _ => 'Off',
    };

final List<CatDef> kSettingsSchema = [
  CatDef('Controllers', Icons.sports_esports, [
    RowDef('Guide button',
        value: (v, s) => v.guideBinding.describe(),
        action: SettingsRowAction.reassignGuide),
    RowDef('Connected controllers',
        value: (v, s) => isFrench
            ? '${v.gamepadCount} manette${v.gamepadCount == 1 ? '' : 's'} connectée${v.gamepadCount == 1 ? '' : 's'}'
            : '${v.gamepadCount} controller${v.gamepadCount == 1 ? '' : 's'} connected'),
  ]),
  CatDef('Appearance', Icons.palette_outlined, [
    RowDef('Language',
        value: (v, s) => switch (s.language) {
              'fr' => tr('French'),
              'en' => tr('English'),
              _ => tr('Automatic'),
            },
        action: SettingsRowAction.cycleLanguage),
    RowDef('Accent colour',
        value: (v, s) => accentChoiceLabel(s.accent),
        action: SettingsRowAction.cycleAccent),
    RowDef('Tile shape',
        value: (v, s) => tileRatioChoiceLabel(s.tileAspectRatio),
        action: SettingsRowAction.cycleTileRatio),
    const RowDef('Home screen', isSectionHeading: true),
    RowDef('Folder organisation',
        value: (v, s) => folderSourcesLabel(s.folderSources),
        action: SettingsRowAction.cycleFolderSources),
  ]),
  CatDef('Moonlight', Icons.cast_connected, [
    RowDef('Discover Sunshine host',
        value: (v, s) => tr('Scan network'),
        action: SettingsRowAction.discoverMoonlightHost),
    RowDef('Host',
        value: (v, s) => v.moonlightHost,
        action: SettingsRowAction.cycleMoonlightHost),
    RowDef('Pair with host',
        value: (v, s) => tr('Show PIN'),
        action: SettingsRowAction.pairMoonlightHost),
    RowDef('Application',
        value: (v, s) => v.moonlightApplication,
        action: SettingsRowAction.cycleMoonlightApplication),
    RowDef('Refresh applications',
        value: (v, s) => tr('Refresh now'),
        action: SettingsRowAction.refreshMoonlightCatalog),
    RowDef('Stream quality',
        value: (v, s) => v.moonlightProfile,
        action: SettingsRowAction.cycleMoonlightProfile),
    RowDef('Codec',
        value: (v, s) => v.streamProfile?.codec.name.toUpperCase() ?? 'Auto',
        action: SettingsRowAction.cycleMoonlightCodec),
    RowDef('HDR',
        value: (v, s) => _onOff(v.streamProfile?.hdr),
        action: SettingsRowAction.toggleMoonlightHdr),
    RowDef('Rotation',
        value: (v, s) => '${v.streamProfile?.rotation ?? 0}°',
        action: SettingsRowAction.cycleMoonlightRotation),
    RowDef('WAN optimisation',
        value: (v, s) => v.streamProfile?.remote.name ?? 'auto',
        action: SettingsRowAction.cycleMoonlightRemote),
    RowDef('Host local audio',
        value: (v, s) => _onOff(v.streamProfile?.localAudio),
        action: SettingsRowAction.toggleMoonlightLocalAudio),
    RowDef('Surround',
        value: (v, s) => _surround(v.streamProfile?.surround),
        action: SettingsRowAction.cycleMoonlightSurround),
    RowDef('Allow game settings',
        value: (v, s) => _onOff(v.streamProfile?.allowGameSettings),
        action: SettingsRowAction.toggleMoonlightGameSettings),
    RowDef('Allow unsupported modes',
        value: (v, s) => _onOff(v.streamProfile?.allowUnsupported),
        action: SettingsRowAction.toggleMoonlightUnsupported),
    RowDef('Quit remote app after stream',
        value: (v, s) => _onOff(v.streamProfile?.quitAppAfter),
        action: SettingsRowAction.toggleMoonlightQuitAfter),
    RowDef('View only',
        value: (v, s) => _onOff(v.streamProfile?.viewOnly),
        action: SettingsRowAction.toggleMoonlightViewOnly),
    RowDef('Gamepad mouse emulation',
        value: (v, s) => _onOff(v.streamProfile?.mouseEmulation),
        action: SettingsRowAction.toggleMoonlightMouseEmulation),
    RowDef('Windowed',
        value: (v, s) => _onOff(v.streamProfile?.windowed),
        action: SettingsRowAction.toggleMoonlightWindowed),
    RowDef('Platform',
        value: (v, s) => v.streamProfile?.platform.name ?? 'auto',
        action: SettingsRowAction.cycleMoonlightPlatform),
    RowDef('Logs',
        value: (v, s) => v.streamProfile?.logLevel.name ?? 'normal',
        action: SettingsRowAction.cycleMoonlightLogLevel),
  ]),
  CatDef('About', Icons.info_outline, [
    RowDef('Version', value: (v, s) => '0.1.0'),
  ]),
];
