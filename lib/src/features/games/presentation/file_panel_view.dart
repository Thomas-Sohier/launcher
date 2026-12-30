// Layer 5 — the file browser of Settings.
//
// Same dialog language as the Guide-learning and pairing overlays: the
// framed panel of the modals over a dark scrim. Only a window of rows around the cursor is built, so
// a folder with hundreds of subfolders stays cheap.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class FilePanelView extends StatelessWidget {
  const FilePanelView({super.key, required this.panel});

  final FilePanel panel;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final strings = context.launcher.strings;
    final tokens = style.settings;
    final rows = _rows(panel, strings);
    final count = rows.length;
    final visible = tokens.folderVisibleRows;
    final selected = panel.selected.clamp(0, count == 0 ? 0 : count - 1);
    final first = (selected - visible ~/ 2).clamp(
      0,
      (count - visible).clamp(0, count),
    );
    final picker = panel.picker;
    final title = strings.text(switch (picker) {
      FolderPicker.avatar ||
      FolderPicker.applicationImage => 'Choose a picture',
      FolderPicker.application ||
      FolderPicker.applicationFile => 'Choose an application',
      FolderPicker.wireGuardConfig => 'Choose a WireGuard configuration',
      FolderPicker.gameFolder ||
      FolderPicker.applicationFolder => 'Choose a folder',
    });
    final subtitle = panel.path ?? strings.text('Locations');

    final aLabel = switch (panel) {
      FilePanel(loading: true) => null,
      FilePanel(selectedFile: _?) => 'Choose',
      FilePanel(selectedFolder: _?) => 'Open',
      FilePanel(path: _?) when !panel.picksFile => 'Select',
      _ => null,
    };

    return ColoredBox(
      color: style.colors.scrimLearning,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(tokens.rowHorizontalPadding),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Container(
              width: tokens.folderPanelWidth,
              padding: tokens.learningCardPadding,
              decoration: style.surfaces.panel,
              foregroundDecoration: style.surfaces.panelOutline,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        LucideIcons.folderOpen,
                        color: style.colors.accent,
                        size: tokens.headingIconSize,
                      ),
                      SizedBox(width: tokens.headingGap),
                      Expanded(
                        child: Text(title, style: style.text.dialogTitle),
                      ),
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
                    Touchable(
                      target: TouchItem(TouchArea.filePanel, i),
                      child: _FolderRow(row: rows[i], selected: i == selected),
                    ),
                  if (panel.loading ||
                      (!panel.atRoots &&
                          panel.folders.isEmpty &&
                          panel.files.isEmpty))
                    Padding(
                      padding: EdgeInsets.all(tokens.rowHorizontalPadding),
                      child: Text(
                        strings.text(
                          panel.loading
                              ? 'Loading…'
                              : switch (picker) {
                                  FolderPicker.avatar ||
                                  FolderPicker.applicationImage =>
                                    'No pictures',
                                  FolderPicker.application ||
                                  FolderPicker.applicationFile =>
                                    'No applications',
                                  FolderPicker.wireGuardConfig =>
                                    'No .conf file',
                                  FolderPicker.gameFolder ||
                                  FolderPicker.applicationFolder =>
                                    'No subfolders',
                                },
                        ),
                        style: style.text.bodyMuted,
                      ),
                    ),
                  SizedBox(height: tokens.learningHintGap),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (aLabel != null) ...[
                          ControllerHint(
                            button: 'A',
                            label: strings.text(aLabel),
                          ),
                          SizedBox(width: tokens.footerHintGap),
                        ],
                        ControllerHint(
                          button: 'Y',
                          label: strings.text(
                            panel.showHidden
                                ? 'Hide hidden folders'
                                : 'Show hidden folders',
                          ),
                        ),
                        SizedBox(width: tokens.footerHintGap),
                        ControllerHint(
                          button: 'B',
                          label: strings.text('Back'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// One entry per selectable row, in the order the cursor walks them.
  static List<({IconData icon, String label})> _rows(
    FilePanel panel,
    AppStrings strings,
  ) => [
    if (panel.atRoots)
      for (final root in panel.folders)
        (icon: LucideIcons.hardDrive, label: root)
    else ...[
      // Files first: the player rarely needs to go deeper than the folder
      // holding them.
      for (final file in panel.files)
        (
          icon: switch (panel.picker) {
            FolderPicker.wireGuardConfig => LucideIcons.keyRound,
            _ when panel.picker.picksImage => LucideIcons.image,
            _ => LucideIcons.layoutGrid,
          },
          label: p.basename(file),
        ),
      if (!panel.picksFile)
        (icon: LucideIcons.circleCheck, label: strings.text('Use this folder')),
      for (final folder in panel.folders)
        (icon: LucideIcons.folder, label: p.basename(folder)),
    ],
  ];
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
