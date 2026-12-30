// Settings › Applications › Add an application: installed applications to add
// from, then "Choose a file…".

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart' show NavKey;
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/applications_list_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Applications › Add an application: the installed ones, then "Choose a
/// file…" for a program that is not among them.
class AddApplicationList extends ConsumerWidget {
  const AddApplicationList({super.key, this.fixedNav, this.fixedInstalled});

  /// Navigation and applications frozen for previews.
  final SettingsNavState? fixedNav;
  final List<InstalledApplication>? fixedInstalled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final style = context.style;
    final fixed = fixedNav;
    final List<InstalledApplication>? installed =
        fixedInstalled ?? ref.watch(installedApplicationsProvider).value;
    final applications = installed ?? const <InstalledApplication>[];
    final fileRow = applications.length;
    final fileFocused = fixed != null
        ? fixed.rowIndex == fileRow
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex == fileRow));
    return GroupedListPage(
      fixedNav: fixed,
      storageKey: 'settings-add-application',
      rows: [for (var i = 0; i < applications.length; i++) i],
      extent: style.settings.installedRowExtent,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SettingsCategoryHeading(SettingsCategoryId.applications),
          SettingsBreadcrumb(
            parent: strings.text('Applications'),
            title: strings.text('Add an application'),
            trailing: installed == null
                ? null
                : strings.detectedCount(applications.length),
          ),
          SizedBox(height: style.surfaces.consoleSectionGap),
          const CountedSectionLabel(
            label: 'Applications installed on the system',
          ),
          SizedBox(height: style.settings.rowBottomMargin),
        ],
      ),
      empty: EmptyState(
        icon: LucideIcons.search,
        title: strings.text(
          installed == null ? 'Scanning…' : 'No applications',
        ),
        message: strings.text(
          'The applications installed on this machine appear here.',
        ),
      ),
      line: (index, {required focused}) =>
          _InstalledLine(application: applications[index], row: index),
      footerRow: fileRow,
      footer: Touchable(
        target: TouchItem(TouchArea.settingsRow, fileRow),
        child: ConsoleActionRow(
          icon: LucideIcons.folderOpen,
          label: strings.text('Choose a file…'),
          description: strings.text(
            'Pick an executable, an AppImage or a .desktop file',
          ),
          focused: fileFocused,
        ),
      ),
    );
  }
}

class _InstalledLine extends StatelessWidget {
  const _InstalledLine({required this.application, required this.row});

  final InstalledApplication application;
  final int row;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final settings = style.settings;
    final strings = context.launcher.strings;
    final available = application.status == InstalledStatus.available;
    return Row(
      children: [
        OutlinedCover(title: application.title, picture: application.artwork),
        SizedBox(width: settings.coverGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ApplicationTitle(title: application.title),
              DottedLine.cut(
                text: [
                  strings.text(switch (application.kind) {
                    CatalogSourceKind.desktop => 'Desktop',
                    CatalogSourceKind.pcGame => 'Program',
                    final kind => kind.label,
                  }),
                  // Two programs often share a name: their folder tells them
                  // apart.
                  if (application.kind == CatalogSourceKind.pcGame)
                    p.dirname(application.application.sourceId),
                ].join(' · '),
                end: switch (application.status) {
                  InstalledStatus.available => null,
                  InstalledStatus.added => strings.text('Already added'),
                  InstalledStatus.automatic => strings.text(
                    'Already on the home screen',
                  ),
                },
                endStyle: style.text.consoleRowDescription.copyWith(
                  color: colors.accent,
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: settings.coverGap),
        Touchable(
          target: TouchItem(
            TouchArea.settingsRow,
            SettingsRowTouch(row, NavKey.a),
          ),
          child: DecoratedBox(
            decoration: settings.addButton(enabled: available),
            child: Padding(
              padding: settings.primaryButtonPadding,
              child: Text(
                strings.text(available ? 'Add' : 'Added'),
                style: style.text.consoleSegmentLabel.copyWith(
                  color: available ? colors.accent : colors.textSubtle,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
