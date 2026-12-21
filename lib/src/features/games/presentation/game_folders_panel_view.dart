// Layer 5 — the game-folders panel of Settings.
//
// Same dialog language as the Guide-learning and pairing overlays: a framed
// tile over a dark scrim. It shows either the configured folders, or the
// folder browser used to add one. Only a window of rows around the cursor is
// built, so a folder with hundreds of subfolders stays cheap.

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/games/models/game_folders_panel.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class GameFoldersPanelView extends StatelessWidget {
  const GameFoldersPanelView({
    super.key,
    required this.panel,
    required this.items,
    required this.unit,
    this.editing,
  });

  final GameFoldersPanel panel;

  /// The application [ApplicationEditor] shows.
  final MenuEntry? editing;

  /// What the list shows under its "Add…" row, in order: the configured game
  /// folders, or the titles of the applications added.
  final List<String> items;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final tokens = theme.settings;
    final rows = _rows(panel, items, strings, editing);
    final count = rows.length;
    final visible = tokens.folderVisibleRows;
    final selected = panel.selected.clamp(0, count == 0 ? 0 : count - 1);
    final first = (selected - visible ~/ 2).clamp(
      0,
      (count - visible).clamp(0, count),
    );
    final browser = switch (panel) {
      final GameFolderBrowser browser => browser,
      GameFoldersList() || ApplicationEditor() => null,
    };
    final picker = switch (panel) {
      GameFoldersList(:final picker) ||
      GameFolderBrowser(:final picker) => picker,
      ApplicationEditor() => FolderPicker.application,
    };

    final (title, subtitle) = switch (panel) {
      GameFoldersList() => switch (picker) {
        FolderPicker.application => (
          strings.text('Added applications'),
          strings.text(
            'Every application added here gets a tile on the home screen.',
          ),
        ),
        _ => (
          strings.text('Game folders'),
          strings.text(
            'Every game found in these folders gets a tile on the home screen.',
          ),
        ),
      },
      GameFolderBrowser(:final path?) => (
        strings.text(_browserTitle(picker)),
        path,
      ),
      GameFolderBrowser() => (
        strings.text(_browserTitle(picker)),
        strings.text('Locations'),
      ),
      ApplicationEditor(:final id) => (
        editing?.title ?? id,
        strings.text('Changes are saved at once.'),
      ),
    };

    final aLabel = switch (panel) {
      GameFoldersList() when selected > 0 => 'Edit',
      ApplicationEditor(field: ApplicationField.remove) => 'Remove',
      ApplicationEditor(
        field: ApplicationField.profile || ApplicationField.fullscreen,
      ) =>
        'Change',
      ApplicationEditor() => 'Choose',
      GameFolderBrowser(selectedFile: _?) => 'Choose',
      GameFolderBrowser(selectedFolder: _?) => 'Open',
      _ => 'Select',
    };

    return ColoredBox(
      color: tokens.learningScrim,
      child: Center(
        child: Container(
          width: tokens.folderPanelWidth * unit,
          padding: EdgeInsets.all(tokens.learningPadding * unit),
          decoration: BoxDecoration(
            color: tokens.tile,
            borderRadius: BorderRadius.circular(
              tokens.learningCornerRadius * unit,
            ),
            border: Border.all(
              color: theme.accent,
              width: tokens.focusBorderWidth * unit,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.folder_open,
                    color: theme.accent,
                    size: tokens.headingIconSize * unit,
                  ),
                  SizedBox(width: tokens.headingGap * unit),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.scaledTextStyle(
                        theme.material.textTheme.headlineSmall,
                        unit,
                        theme.onSurface,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: tokens.learningBodyGap * unit),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.scaledTextStyle(
                  theme.material.textTheme.bodyLarge,
                  unit,
                  theme.muted,
                ),
              ),
              SizedBox(height: tokens.learningTitleGap * unit),
              for (var i = first; i < count && i < first + visible; i++)
                _FolderRow(row: rows[i], selected: i == selected, unit: unit),
              if (browser != null &&
                  (browser.loading ||
                      (!browser.atRoots &&
                          browser.folders.isEmpty &&
                          browser.files.isEmpty)))
                Padding(
                  padding: EdgeInsets.all(tokens.rowHorizontalPadding * unit),
                  child: Text(
                    strings.text(
                      browser.loading
                          ? 'Loading…'
                          : switch (picker) {
                              FolderPicker.avatar ||
                              FolderPicker.applicationImage => 'No pictures',
                              FolderPicker.application ||
                              FolderPicker.applicationFile => 'No applications',
                              FolderPicker.gameFolder => 'No subfolders',
                            },
                    ),
                    style: theme.scaledTextStyle(
                      theme.material.textTheme.bodyLarge,
                      unit,
                      theme.muted,
                    ),
                  ),
                ),
              SizedBox(height: tokens.learningHintGap * unit),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ControllerHint(
                    button: 'A',
                    label: strings.text(aLabel),
                    unit: unit,
                  ),
                  if (panel case ApplicationEditor(
                    field: ApplicationField.image,
                  ) when editing?.icon != null) ...[
                    SizedBox(width: tokens.footerHintGap * unit),
                    ControllerHint(
                      button: 'Y',
                      label: strings.text('No image'),
                      unit: unit,
                    ),
                  ],
                  if (panel case GameFolderBrowser(:final showHidden)) ...[
                    SizedBox(width: tokens.footerHintGap * unit),
                    ControllerHint(
                      button: 'Y',
                      label: strings.text(
                        showHidden
                            ? 'Hide hidden folders'
                            : 'Show hidden folders',
                      ),
                      unit: unit,
                    ),
                  ],
                  SizedBox(width: tokens.footerHintGap * unit),
                  ControllerHint(
                    button: 'B',
                    label: strings.text(
                      panel is GameFoldersList ? 'Close' : 'Back',
                    ),
                    unit: unit,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _browserTitle(FolderPicker picker) => switch (picker) {
    FolderPicker.avatar || FolderPicker.applicationImage => 'Choose a picture',
    FolderPicker.application ||
    FolderPicker.applicationFile => 'Choose an application',
    FolderPicker.gameFolder => 'Choose a folder',
  };

  static const _profiles = {
    AppProfile.pausable: 'Pauses it',
    AppProfile.realtime: 'Keeps running',
    AppProfile.background: 'In the background',
  };

  /// Editor rows: what each one holds now.
  static List<({IconData icon, String label})> _editorRows(
    MenuEntry? entry,
    AppStrings strings,
  ) {
    String row(String name, String value) => '${strings.text(name)} : $value';
    return [
      for (final field in ApplicationField.values)
        switch (field) {
          ApplicationField.file => (
            icon: Icons.insert_drive_file_outlined,
            label: row(
              'Command',
              entry == null ? '' : [entry.exec, ...entry.args].join(' '),
            ),
          ),
          ApplicationField.image => (
            icon: Icons.image_outlined,
            label: row(
              'Image',
              entry?.icon == null
                  ? strings.text('No image')
                  : p.basename(entry!.icon!),
            ),
          ),
          ApplicationField.profile => (
            icon: Icons.pause_circle_outline,
            label: row(
              'Guide button',
              strings.text(_profiles[entry?.profile ?? AppProfile.pausable]!),
            ),
          ),
          ApplicationField.fullscreen => (
            icon: Icons.fullscreen,
            label: row(
              'Full screen',
              strings.text((entry?.fullscreen ?? true) ? 'On' : 'Off'),
            ),
          ),
          ApplicationField.remove => (
            icon: Icons.delete_outline,
            label: strings.text('Remove this application'),
          ),
        },
    ];
  }

  /// One entry per selectable row, in the order the cursor walks them.
  List<({IconData icon, String label})> _rows(
    GameFoldersPanel panel,
    List<String> items,
    AppStrings strings,
    MenuEntry? editing,
  ) => switch (panel) {
    ApplicationEditor() => _editorRows(editing, strings),
    GameFoldersList(picker: FolderPicker.application) => [
      (icon: Icons.add, label: strings.text('Add an application…')),
      for (final title in items) (icon: Icons.apps, label: title),
    ],
    GameFoldersList() => [
      (icon: Icons.add, label: strings.text('Add a folder…')),
      for (final folder in items) (icon: Icons.folder, label: folder),
    ],
    GameFolderBrowser(atRoots: true, :final folders) => [
      for (final root in folders) (icon: Icons.storage, label: root),
    ],
    GameFolderBrowser(
      :final files,
      :final folders,
      :final picksFile,
      :final picker,
    ) =>
      [
        // Files first: the player rarely needs to go deeper than the folder
        // holding them.
        for (final file in files)
          (
            icon: picker.picksImage ? Icons.image_outlined : Icons.apps,
            label: p.basename(file),
          ),
        if (!picksFile)
          (
            icon: Icons.check_circle_outline,
            label: strings.text('Use this folder'),
          ),
        for (final folder in folders)
          (icon: Icons.folder_outlined, label: p.basename(folder)),
      ],
  };
}

class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.row,
    required this.selected,
    required this.unit,
  });

  final ({IconData icon, String label}) row;
  final bool selected;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final tokens = theme.settings;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.hairline * 2 * unit),
      child: FocusFrame(
        active: selected,
        unit: unit,
        radius: tokens.cornerRadius * unit,
        child: Container(
          height: tokens.folderRowHeight * unit,
          padding: EdgeInsets.symmetric(
            horizontal: tokens.rowHorizontalPadding * unit,
          ),
          decoration: BoxDecoration(
            color: selected ? tokens.focusedFill : tokens.transparent,
            borderRadius: BorderRadius.circular(tokens.cornerRadius * unit),
          ),
          child: Row(
            children: [
              Icon(
                row.icon,
                color: selected ? theme.accent : theme.muted,
                size: tokens.sidebarIconSize * unit,
              ),
              SizedBox(width: tokens.sidebarGap * unit),
              Expanded(
                child: Text(
                  row.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.titleLarge,
                    unit,
                    theme.onSurface,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
