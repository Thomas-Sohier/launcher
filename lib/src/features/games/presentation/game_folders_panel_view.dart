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
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class GameFoldersPanelView extends StatelessWidget {
  const GameFoldersPanelView({
    super.key,
    required this.panel,
    required this.items,
    this.editing,
  });

  final GameFoldersPanel panel;

  /// The application [ApplicationEditor] shows.
  final MenuEntry? editing;

  /// What the list shows under its "Add…" row, in order: the configured game
  /// folders, or the titles of the applications added.
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final strings = context.launcher.strings;
    final tokens = style.settings;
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
      color: style.colors.scrimLearning,
      child: Center(
        child: Container(
          width: tokens.folderPanelWidth,
          padding: tokens.learningCardPadding,
          decoration: tokens.folderPanel,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.folder_open,
                    color: style.colors.accent,
                    size: tokens.headingIconSize,
                  ),
                  SizedBox(width: tokens.headingGap),
                  Expanded(child: Text(title, style: style.text.dialogTitle)),
                ],
              ),
              SizedBox(height: tokens.learningBodyGap),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: style.text.bodyMuted,
              ),
              SizedBox(height: tokens.learningTitleGap),
              for (var i = first; i < count && i < first + visible; i++)
                _FolderRow(row: rows[i], selected: i == selected),
              if (browser != null &&
                  (browser.loading ||
                      (!browser.atRoots &&
                          browser.folders.isEmpty &&
                          browser.files.isEmpty)))
                Padding(
                  padding: EdgeInsets.all(tokens.rowHorizontalPadding),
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
                    style: style.text.bodyMuted,
                  ),
                ),
              SizedBox(height: tokens.learningHintGap),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ControllerHint(button: 'A', label: strings.text(aLabel)),
                  if (panel case ApplicationEditor(
                    field: ApplicationField.image,
                  ) when editing?.icon != null) ...[
                    SizedBox(width: tokens.footerHintGap),
                    ControllerHint(
                      button: 'Y',
                      label: strings.text('No image'),
                    ),
                  ],
                  if (panel case GameFolderBrowser(:final showHidden)) ...[
                    SizedBox(width: tokens.footerHintGap),
                    ControllerHint(
                      button: 'Y',
                      label: strings.text(
                        showHidden
                            ? 'Hide hidden folders'
                            : 'Show hidden folders',
                      ),
                    ),
                  ],
                  SizedBox(width: tokens.footerHintGap),
                  ControllerHint(
                    button: 'B',
                    label: strings.text(
                      panel is GameFoldersList ? 'Close' : 'Back',
                    ),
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
  const _FolderRow({required this.row, required this.selected});

  final ({IconData icon, String label}) row;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final tokens = style.settings;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.folderRowGap),
      child: FocusFrame(
        active: selected,
        radius: style.radii.row,
        child: Container(
          height: tokens.folderRowHeight,
          padding: tokens.folderRowPadding,
          decoration: style.surfaces.listRow(focused: selected),
          child: Row(
            children: [
              Icon(
                row.icon,
                color: selected ? style.colors.accent : style.colors.muted,
                size: tokens.sidebarIconSize,
              ),
              SizedBox(width: tokens.sidebarGap),
              Expanded(
                child: Text(
                  row.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.listItem,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
