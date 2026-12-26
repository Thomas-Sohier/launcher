// ISO hub section for Settings › Library (LibrarySettingsSection.tsx).
//
// Uses `context.style` and `context.motion` tokens exclusively (zero hardcoded
// colours, radii, decorations, font sizes or durations).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Remembers when the player last triggered a manual library rescan in this
/// session (scoped per [ProviderContainer], never leaked across tests).
final _lastLibraryScanProvider =
    NotifierProvider<_LastLibraryScanNotifier, DateTime?>(
      _LastLibraryScanNotifier.new,
    );

class _LastLibraryScanNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  void markNow() => state = DateTime.now();
}

/// Full Settings › Library hub: live catalog summary, automatic sources,
/// local game folders, Windows & Steam execution, and maintenance actions.
class LibraryHubSection extends ConsumerStatefulWidget {
  const LibraryHubSection({
    super.key,
    required this.settings,
    required this.rows,
    required this.rowKeys,
    this.fixedView,
    this.fixedSelectedRow,
  });

  final Settings settings;
  final List<RowDef> rows;
  final List<GlobalKey> rowKeys;

  /// Frozen state for previews; null follows the live providers.
  final SettingsView? fixedView;
  final int? fixedSelectedRow;

  @override
  ConsumerState<LibraryHubSection> createState() => _LibraryHubSectionState();
}

class _LibraryHubSectionState extends ConsumerState<LibraryHubSection> {
  static const _runnerValues = <String>['umu-run', 'proton', 'wine', ''];

  bool get _isPreview => widget.fixedView != null;

  int _rowIndex(String label) =>
      widget.rows.indexWhere((r) => r.label == label);

  Widget _keyed(int index, Widget child) {
    final wrapped = index >= 0
        ? Touchable(
            target: TouchItem(TouchArea.settingsRow, index),
            child: child,
          )
        : child;
    if (index >= 0 && index < widget.rowKeys.length) {
      return KeyedSubtree(key: widget.rowKeys[index], child: wrapped);
    }
    return wrapped;
  }

  void _saveSources(SourcesSettings next) {
    if (_isPreview) return;
    unawaited(
      ref
          .read(configProvider.notifier)
          .saveSettings(widget.settings.copyWith(sources: next)),
    );
  }

  void _cycleRunner(SourcesSettings sources, int delta) {
    if (_isPreview) return;
    final current = sources.exeRunner.trim();
    final idx = _runnerValues.indexOf(current);
    final nextIdx = idx < 0
        ? (delta >= 0 ? 0 : _runnerValues.length - 1)
        : (idx + delta + _runnerValues.length) % _runnerValues.length;
    _saveSources(sources.copyWith(exeRunner: _runnerValues[nextIdx]));
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;

    final sources = widget.settings.sources;
    final fixedView = widget.fixedView;
    final int? selectedRow = fixedView != null
        ? widget.fixedSelectedRow
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex));
    final (String detectedGames, String windowsGames) = fixedView != null
        ? (fixedView.detectedGames, fixedView.windowsGames)
        : ref.watch(
            settingsViewProvider.select(
              (v) => (v.detectedGames, v.windowsGames),
            ),
          );
    final lastScanAt = _isPreview ? null : ref.watch(_lastLibraryScanProvider);
    final lastScanLabel = _formatLastScan(lastScanAt, strings);

    final autoIdx = _rowIndex('Automatic sources');
    final refreshIdx = _rowIndex('Refresh applications');
    final foldersIdx = _rowIndex('Game folders');
    final rescanIdx = _rowIndex('Scan folders again');
    final gameConfigIdx = _rowIndex('Game configuration');

    final enabledSourceNames = [
      if (sources.steam) 'Steam',
      if (sources.flatpak) 'Flatpak',
      if (sources.emulation) strings.text('Emulation'),
      if (sources.desktop) '.desktop',
    ];
    final folderCount = sources.gameFolders.length;

    final effectiveRunner = _isPreview
        ? switch (windowsGames) {
            'Disabled' => strings.text('Disabled'),
            final other when other.isNotEmpty => strings.text(other),
            _ => 'umu-run',
          }
        : _runnerLabel(sources.exeRunner, strings);

    final iconBadgeSize = style.settings.thumbnailSize * .7;

    void openGameFolders() {
      if (_isPreview) return;
      unawaited(
        ref
            .read(settingsActionsProvider)
            .execute(SettingsRowAction.manageGameFolders),
      );
    }

    void rescanNow() {
      if (_isPreview) return;
      ref.read(_lastLibraryScanProvider.notifier).markNow();
      final actions = ref.read(settingsActionsProvider);
      unawaited(actions.execute(SettingsRowAction.refreshAppSources));
      unawaited(actions.execute(SettingsRowAction.rescanGameFolders));
    }

    void openGameConfig() {
      if (_isPreview) return;
      final perfCategory = kSettingsSchema.indexWhere(
        (c) => c.embedsGameConfig,
      );
      if (perfCategory >= 0) {
        ref.read(settingsNavProvider.notifier).selectCategory(perfCategory);
      } else {
        ref.read(settingsNavProvider.notifier).openGameConfig();
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // --- Unboxed live catalog summary ---
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: surfaces.consoleSmallGap * 1.2,
                runSpacing: surfaces.consoleSmallGap * .5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    enabledSourceNames.isEmpty
                        ? strings.text('No automatic sources')
                        : enabledSourceNames.join(', '),
                    style: style.text.consoleSubtitleMono.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  if (detectedGames.isNotEmpty) ...[
                    Text('·', style: style.text.consoleRowDescription),
                    Text(
                      detectedGames,
                      style: style.text.consoleRowDescription,
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            Text(
              '${strings.text('Last scan')} · $lastScanLabel',
              style: style.text.consoleRowDescription.copyWith(
                color: colors.textSubtle,
              ),
            ),
          ],
        ),
        SizedBox(height: surfaces.consoleSectionGap * .85),

        // --- Section 1: Automatic sources ---
        ConsoleSectionLabel(strings.text('Automatic sources')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          autoIdx,
          ConsoleToggleRow(
            label: strings.text('Steam library'),
            description: strings.text(
              'Automatic detection · ~/.local/share/Steam',
            ),
            checked: sources.steam,
            focused: selectedRow == autoIdx,
            onTap: () => _saveSources(sources.copyWith(steam: !sources.steam)),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Flatpak applications'),
          description: strings.text(
            'Applications and launchers installed via Flatpak',
          ),
          checked: sources.flatpak,
          onTap: () =>
              _saveSources(sources.copyWith(flatpak: !sources.flatpak)),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Emulation & ROMs'),
          description: strings.text('Configured emulators and system folders'),
          checked: sources.emulation,
          onTap: () =>
              _saveSources(sources.copyWith(emulation: !sources.emulation)),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Desktop entries (.desktop)'),
          description: strings.text(
            'Disabled by default · includes Linux system tools',
          ),
          checked: sources.desktop,
          onTap: () =>
              _saveSources(sources.copyWith(desktop: !sources.desktop)),
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 2: Local game folders ---
        Row(
          children: [
            Expanded(
              child: ConsoleSectionLabel(strings.text('Local game folders')),
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            Text(
              strings.isFrench
                  ? '$folderCount dossier${folderCount > 1 ? 's' : ''}'
                  : '$folderCount folder${folderCount == 1 ? '' : 's'}',
              style: style.text.consoleSubtitleMono.copyWith(
                color: colors.textSubtle,
              ),
            ),
          ],
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleCard(
          padding: EdgeInsets.zero,
          child: sources.gameFolders.isEmpty
              ? Padding(
                  padding: surfaces.consoleCardPadding,
                  child: Text(
                    strings.text(
                      'No local folder configured. Add a directory containing your PC games or ROMs.',
                    ),
                    style: style.text.consoleRowDescription,
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (idx, folder)
                        in sources.gameFolders.indexed) ...[
                      if (idx > 0) const Rule(),
                      Padding(
                        padding: surfaces.consoleCardPadding,
                        child: Row(
                          children: [
                            Container(
                              width: iconBadgeSize,
                              height: iconBadgeSize,
                              decoration: surfaces.consoleCardActive(
                                focused: false,
                                borderRadius: style.radii.borderSm,
                              ),
                              child: Icon(
                                Icons.folder_open_rounded,
                                size: surfaces.consoleIconSize,
                                color: colors.accent,
                              ),
                            ),
                            SizedBox(width: surfaces.consoleInlineGap * 1.3),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    folder,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: style.text.consoleSubtitleMono
                                        .copyWith(color: colors.rowLabel),
                                  ),
                                  SizedBox(
                                    height: surfaces.consoleSmallGap * .3,
                                  ),
                                  Text(
                                    _folderSubtitle(folder, strings),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: style.text.consoleRowDescription,
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(width: surfaces.consoleInlineGap),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _isPreview
                                  ? null
                                  : () => unawaited(
                                      ref
                                          .read(settingsActionsProvider)
                                          .removeGameFolder(folder),
                                    ),
                              child: Padding(
                                padding: EdgeInsets.all(
                                  surfaces.consoleSmallGap,
                                ),
                                child: Icon(
                                  Icons.delete_outline_rounded,
                                  size: surfaces.consoleIconSize * .9,
                                  color: colors.muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          foldersIdx,
          ConsoleActionRow(
            icon: Icons.create_new_folder_outlined,
            label: strings.text('Add a game folder…'),
            description: strings.text(
              'Automatically scans Linux executables, AppImages and .exe files',
            ),
            focused: selectedRow == foldersIdx,
            onTap: openGameFolders,
          ),
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 3: Windows & Steam execution ---
        ConsoleSectionLabel(strings.text('Windows & Steam execution')),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleStepperRow(
          label: strings.text('Windows executable runner (.exe)'),
          description: strings.text(
            'Used to launch games from local folders on Bazzite',
          ),
          valueText: effectiveRunner,
          onPrev: () => _cycleRunner(sources, -1),
          onNext: () => _cycleRunner(sources, 1),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        Opacity(
          opacity: sources.steam ? 1 : style.settings.disabledRowOpacity,
          child: ConsoleToggleRow(
            label: strings.text('Close Steam after exiting a game'),
            description: strings.text(
              'Frees RAM as soon as a Steam title closes',
            ),
            checked: sources.closeSteamAfterGame,
            onTap: sources.steam
                ? () => _saveSources(
                    sources.copyWith(
                      closeSteamAfterGame: !sources.closeSteamAfterGame,
                    ),
                  )
                : null,
          ),
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 4: Maintenance ---
        ConsoleSectionLabel(strings.text('Maintenance')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          rescanIdx >= 0 ? rescanIdx : refreshIdx,
          ConsoleActionRow(
            icon: Icons.refresh_rounded,
            label: strings.text('Rescan library now'),
            description: strings.text(
              'Re-indexes Steam, Flatpak, emulation and local folders',
            ),
            focused: selectedRow == refreshIdx || selectedRow == rescanIdx,
            onTap: rescanNow,
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          gameConfigIdx,
          ConsoleActionRow(
            icon: Icons.speed_rounded,
            label: strings.text('Performance & game profiles'),
            description: strings.text(
              'TDP, frequency, OptiScaler, MAKO and per-game profiles',
            ),
            trailingText: strings.text('By default'),
            focused: selectedRow == gameConfigIdx,
            onTap: openGameConfig,
          ),
        ),
      ],
    );
  }
}

String _runnerLabel(String exeRunner, AppStrings strings) {
  final trimmed = exeRunner.trim();
  return switch (trimmed) {
    '' => strings.text('Disabled'),
    'umu-run' => 'umu-run',
    'proton' => 'Proton',
    'wine' => 'Wine',
    _ => trimmed,
  };
}

String _formatLastScan(DateTime? lastScanAt, AppStrings strings) {
  if (lastScanAt == null) return strings.text('At startup');
  final elapsed = DateTime.now().difference(lastScanAt);
  if (elapsed.inMinutes < 1) return strings.text('Just now');
  if (elapsed.inHours < 1) {
    return strings.isFrench
        ? 'Il y a ${elapsed.inMinutes} min'
        : '${elapsed.inMinutes} min ago';
  }
  if (elapsed.inDays < 1) {
    return strings.isFrench
        ? 'Il y a ${elapsed.inHours} h'
        : '${elapsed.inHours} h ago';
  }
  return strings.isFrench
      ? 'Il y a ${elapsed.inDays} j'
      : '${elapsed.inDays} d ago';
}

String _folderSubtitle(String path, AppStrings strings) {
  final lower = path.toLowerCase();
  return lower.contains('mmcblk') ||
          lower.contains('/media/') ||
          lower.contains('/run/media/')
      ? strings.text('External storage')
      : strings.text('Internal storage');
}
