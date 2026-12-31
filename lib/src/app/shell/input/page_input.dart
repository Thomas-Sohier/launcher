// Keys of the full-screen pages reached from the dock or the Guide: Settings
// and Controllers. B (or the page's own exit) leaves through [ShellRoutes].

import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_bluetooth/launcher_bluetooth.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/game_config_input.dart';
import 'package:switch_launcher/src/app/shell/input/press_again.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/application/artwork_search_provider.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_actions.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/connectivity/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_viewer_provider.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/settings/application/connection_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/application/settings_row_draft.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

class SettingsInput extends ShellInput {
  SettingsInput(
    super.ref,
    this._routes, {
    void Function(CatalogApplication)? launchApp,
  }) : _launchApp = launchApp,
       _browser = FileBrowserInput(ref),
       _gameConfig = GameConfigInput(ref, _routes);

  final ShellRoutes _routes;
  final void Function(CatalogApplication)? _launchApp;
  final FileBrowserInput _browser;
  final GameConfigInput _gameConfig;

  void handle(NavKey key) {
    final nav = ref.read(settingsNavProvider);
    final notifier = ref.read(settingsNavProvider.notifier);

    // The file browser sits above the page and owns every key.
    if (ref.read(filePanelProvider) case final panel?) {
      return _browser.handle(key, panel);
    }

    if (nav.subPage is GameConfigSubPage) {
      return _gameConfig.handle(
        key,
        host: GameConfigHost(onBack: notifier.closeSubPage),
      );
    }
    if (nav.onContent && nav.subPage == null && nav.category.embedsGameConfig) {
      return _gameConfig.handle(
        key,
        host: GameConfigHost(
          onBack: notifier.backToSidebar,
          onSidebar: notifier.backToSidebar,
        ),
      );
    }

    if (nav.subPage is LogViewerSubPage) {
      return _handleLogViewer(key, notifier);
    }

    switch (nav.activity) {
      case EditingValue(:final value):
        _edit(key, nav, value);
      case LearningButton():
        // En apprentissage, l'Isolate capture les touches; B annule
        if (key == NavKey.b) {
          sfx(SoundEffect.back);
          input.cancelLearn();
          notifier.stopLearning();
        }
      case Browsing():
        _browse(key, nav);
    }
  }

  void _browse(NavKey key, SettingsNavState nav) {
    final notifier = ref.read(settingsNavProvider.notifier);
    switch (key) {
      case NavKey.up:
        cursor(moved: notifier.up());
      case NavKey.down:
        cursor(moved: notifier.down());
      case NavKey.left:
        // On a sub-page, B goes back; left stays on the page.
        if (nav.subPage != null) {
          sfx(SoundEffect.boundary);
        } else {
          cursor(moved: notifier.alongLine(-1) || notifier.backToSidebar());
        }
      case NavKey.right:
        cursor(moved: notifier.alongLine(1) || notifier.intoContent());
      case NavKey.l2:
        cursor(moved: notifier.pageUp());
      case NavKey.r2:
        cursor(moved: notifier.pageDown());
      case NavKey.plus || NavKey.minus when nav.subPage is WifiNetworkSubPage:
        _showWifiHelp(nav);
      case NavKey.plus || NavKey.minus when nav.row?.help.isNotEmpty ?? false:
        _showRowHelp(nav.row!);
      case NavKey.l:
      case NavKey.minus:
        if (key == NavKey.minus &&
            nav.cursor is ContentCursor &&
            nav.subPage == null &&
            nav.category.listsApplications) {
          sfx(SoundEffect.select);
          run(ref.read(artworkSearchControllerProvider).syncLibrary());
        } else {
          _section(moved: notifier.previousCategory());
        }
      case NavKey.r:
      case NavKey.plus:
        _section(moved: notifier.nextCategory());
      case NavKey.a:
        switch (nav.cursor) {
          case SidebarCursor():
            sfx(
              notifier.intoContent()
                  ? SoundEffect.select
                  : SoundEffect.boundary,
            );
          case ContentCursor(:final rowIndex, :final subPage):
            switch (subPage) {
              case ApplicationSubPage(:final id):
                _activateApplicationRow(id, kApplicationRows[rowIndex]);
              case CatalogApplicationSubPage(:final catalogId):
                _activateCatalogApplicationRow(
                  catalogId,
                  CatalogAppField.values[rowIndex],
                );
              case ArtworkSubPage(:final target, :final canBrowseLocal):
                if (rowIndex == 0) {
                  sfx(SoundEffect.select);
                  ref.read(artworkSearchControllerProvider).open(target);
                } else if (rowIndex == 1) {
                  sfx(SoundEffect.select);
                  ref.read(artworkSearchControllerProvider).openHero(target);
                } else if (rowIndex == 2) {
                  sfx(SoundEffect.select);
                  run(
                    ref
                        .read(artworkSearchControllerProvider)
                        .mapProviderId(
                          catalogId: target.catalogId,
                          title: target.title,
                        ),
                  );
                } else if (rowIndex == 3 &&
                    canBrowseLocal &&
                    target.manualEntryId != null) {
                  sfx(SoundEffect.select);
                  run(
                    ref
                        .read(filePanelProvider.notifier)
                        .open(
                          FolderPicker.applicationImage,
                          target: target.manualEntryId!,
                        ),
                  );
                } else {
                  sfx(SoundEffect.boundary);
                }
              case AddApplicationSubPage():
                _addApplication(rowIndex);
              case GameFoldersSubPage():
                _activateFolderRow(rowIndex);
              case GameConfigSubPage():
              case LogViewerSubPage():
              case HealthSubPage():
              case ActivityStatsSubPage():
                sfx(SoundEffect.boundary);
              case ConnectionsSubPage(:final list):
                _activateConnection(_connection(list, rowIndex));
              case WifiNetworkSubPage(:final ssid):
                _activateWifiPage(ssid, rowIndex);
              case SubMenuSubPage():
                _activateRow(nav.row);
              case null when nav.category.listsApplications:
                _activateApplicationList(rowIndex);
              case null:
                _activateRow(nav.row);
            }
        }
      case NavKey.x:
        if (nav.cursor case ContentCursor(
          :final rowIndex,
          subPage: ConnectionsSubPage(:final list),
        )) {
          _openWifiPage(_connection(list, rowIndex));
        } else if (nav.row?.slot case final slot?) {
          _openWifiPage(ref.read(connectionsHubProvider)[slot]);
        } else if (nav.cursor case ContentCursor(
          subPage: null,
        ) when nav.category.listsApplications) {
          sfx(SoundEffect.section);
          ref.read(applicationFilterProvider.notifier).next();
        } else {
          sfx(SoundEffect.boundary);
        }
      case NavKey.y:
        switch (nav.cursor) {
          case ContentCursor(
            :final rowIndex,
            subPage: ApplicationSubPage(:final id),
          ):
            _clear(id, kApplicationRows[rowIndex]);
          case ContentCursor(
            :final rowIndex,
            subPage: CatalogApplicationSubPage(:final catalogId),
          ):
            if (rowIndex == CatalogAppField.cover.index &&
                ref
                    .read(settingsProvider)
                    .sources
                    .customArtworks
                    .containsKey(catalogId)) {
              sfx(SoundEffect.select);
              run(
                ref.read(settingsActionsProvider).clearCustomCover(catalogId),
              );
            } else {
              sfx(SoundEffect.boundary);
            }
          case ContentCursor(
            :final rowIndex,
            subPage: ArtworkSubPage(:final target),
          ):
            if (rowIndex == 0) {
              if (target.manualEntryId case final id?) {
                final hasIcon =
                    ref.read(configProvider).value?.entryById(id)?.icon != null;
                if (hasIcon) {
                  sfx(SoundEffect.select);
                  run(
                    ref
                        .read(settingsActionsProvider)
                        .clearApplicationValue(id, ApplicationField.image),
                  );
                } else {
                  sfx(SoundEffect.boundary);
                }
              } else if (ref
                  .read(settingsProvider)
                  .sources
                  .customArtworks
                  .containsKey(target.catalogId)) {
                sfx(SoundEffect.select);
                run(
                  ref
                      .read(settingsActionsProvider)
                      .clearCustomCover(target.catalogId),
                );
              } else {
                sfx(SoundEffect.boundary);
              }
            } else if (rowIndex == 1) {
              final hasHero =
                  (ref
                              .read(gameMetadataProvider)
                              .value?[target.catalogId]
                              ?.heroPath ??
                          '')
                      .isNotEmpty;
              if (hasHero) {
                sfx(SoundEffect.select);
                run(
                  ref
                      .read(artworkSearchControllerProvider)
                      .clearHero(target.catalogId),
                );
              } else {
                sfx(SoundEffect.boundary);
              }
            } else {
              sfx(SoundEffect.boundary);
            }
          case ContentCursor(
            :final rowIndex,
            subPage: ConnectionsSubPage(:final list),
          ):
            _forgetConnection(_connection(list, rowIndex));
          case ContentCursor(subPage: AddApplicationSubPage()):
            _browseApplication();
          case ContentCursor(subPage: HealthSubPage()):
            sfx(SoundEffect.select);
            run(ref.read(systemHealthProvider.notifier).refresh());
            ref.invalidate(moduleStatusesProvider);
          case ContentCursor(:final rowIndex, subPage: null)
              when nav.category.listsApplications:
            if (_application(rowIndex) case final entry?) {
              sfx(
                notifier.openApplicationProfile(entry.id)
                    ? SoundEffect.select
                    : SoundEffect.boundary,
              );
            } else if (_detectedApplication(rowIndex) case final app?) {
              sfx(
                notifier.openCatalogApplicationProfile(app.id)
                    ? SoundEffect.select
                    : SoundEffect.boundary,
              );
            } else {
              sfx(SoundEffect.boundary);
            }
          default:
            if (nav.row?.slot case final slot?) {
              _forgetConnection(ref.read(connectionsHubProvider)[slot]);
            } else {
              sfx(SoundEffect.boundary);
            }
        }
      case NavKey.b:
        sfx(SoundEffect.back);
        if (nav.subPage != null) {
          notifier.closeSubPage();
        } else if (nav.onContent) {
          notifier.backToSidebar();
        } else {
          _routes.leaveSettings();
        }
      default:
        sfx(SoundEffect.boundary);
    }
  }

  void _section({required bool moved}) =>
      sfx(moved ? SoundEffect.section : SoundEffect.boundary);

  void _handleLogViewer(NavKey key, SettingsNavNotifier notifier) {
    final viewer = ref.read(logViewerProvider.notifier);
    switch (key) {
      case NavKey.up:
        cursor(moved: viewer.moveSelection(-1));
      case NavKey.down:
        cursor(moved: viewer.moveSelection(1));
      case NavKey.l2:
        cursor(moved: viewer.pageSelection(-1));
      case NavKey.r2:
        cursor(moved: viewer.pageSelection(1));
      case NavKey.l:
      case NavKey.minus:
        sfx(SoundEffect.section);
        viewer.cycleLevel(-1);
      case NavKey.r:
      case NavKey.plus:
        sfx(SoundEffect.section);
        viewer.cycleLevel(1);
      case NavKey.left:
        cursor(moved: viewer.cycleDomain(-1));
      case NavKey.right:
        cursor(moved: viewer.cycleDomain(1));
      case NavKey.y:
        sfx(SoundEffect.select);
        run(viewer.refresh());
      case NavKey.b:
        sfx(SoundEffect.back);
        notifier.closeSubPage();
      default:
        sfx(SoundEffect.boundary);
    }
  }

  void _activateRow(RowDef? row) {
    if (row?.slot case final slot?) {
      return _activateConnection(ref.read(connectionsHubProvider)[slot]);
    }
    // Dimmed with its reason: nothing to do here.
    if (row?.unavailable?.call(ref.read(settingsViewProvider)) != null) {
      return sfx(SoundEffect.boundary);
    }
    if (row?.machineEditor case final editor?) {
      sfx(SoundEffect.select);
      final position = editor.position(ref.read(settingsViewProvider));
      _machineOrigin = position;
      ref.read(settingsNavProvider.notifier).startEditing(position);
      return;
    }
    if (row != null && row.isSubMenu) {
      sfx(SoundEffect.select);
      ref.read(settingsNavProvider.notifier).openSubMenu();
      return;
    }
    if (row?.editor case final editor?) {
      sfx(SoundEffect.select);
      ref
          .read(settingsNavProvider.notifier)
          .startEditing(editor.position(ref.read(settingsProvider)));
      return;
    }
    if (row != null && row.toggle != null) {
      sfx(SoundEffect.select);
      run(ref.read(settingsActionsProvider).toggle(row));
      return;
    }
    switch (row?.action) {
      // "Connected controllers" leads to the Controllers page: the row's
      // action is a route change, so the shell owns it.
      case SettingsRowAction.openControllers:
        sfx(SoundEffect.select);
        _routes.openControllers();
      case SettingsRowAction.toggleAirplane when !_airplaneConfirmed():
        break;
      case final action?:
        sfx(SoundEffect.select);
        // SettingsActions owns persistence and learning side effects.
        run(ref.read(settingsActionsProvider).execute(action));
      case null:
        sfx(SoundEffect.boundary);
    }
  }

  final _airplane = PressAgain();

  /// Airplane mode cuts a Bluetooth controller off: turning it on takes a
  /// second press, as in the quick menu.
  bool _airplaneConfirmed() {
    if (ref.read(connectivityProvider).airplane != false) return true;
    if (_airplane.press(ref.read(monotonicClockProvider)())) return true;
    sfx(SoundEffect.move);
    say('Press A again to enable Airplane mode (turns off Bluetooth)');
    return false;
  }

  /// An installed application is added and the list stays, to add another; the
  /// row after the last one opens the file browser.
  void _addApplication(int index) {
    final installed = ref.read(installedApplicationsProvider).value;
    final application = installed?.elementAtOrNull(index);
    if (application == null) return _browseApplication();
    if (application.status != InstalledStatus.available) {
      return sfx(SoundEffect.boundary);
    }
    sfx(SoundEffect.select);
    run(ref.read(settingsActionsProvider).addInstalledApplication(application));
  }

  void _browseApplication() {
    sfx(SoundEffect.select);
    run(ref.read(filePanelProvider.notifier).open(FolderPicker.application));
  }

  /// Row -1 syncs the library, row 0 adds an application, the others open
  /// theirs.
  void _activateApplicationList(int index) {
    if (index == -1) {
      if (ref.read(librarySyncProgressProvider) != null) {
        sfx(SoundEffect.boundary);
        return;
      }
      sfx(SoundEffect.select);
      run(ref.read(artworkSearchControllerProvider).syncLibrary());
      return;
    }
    sfx(SoundEffect.select);
    if (index == 0) {
      ref.read(settingsNavProvider.notifier).openAddApplication();
      return;
    }
    if (_application(index) case final entry?) {
      ref.read(settingsNavProvider.notifier).openApplication(entry.id);
      return;
    }
    if (_detectedApplication(index) case final app?) {
      ref.read(settingsNavProvider.notifier).openCatalogApplication(app.id);
    }
  }

  /// The manual application on row [index] of the list; null on header actions
  /// or on an auto-detected catalogue row.
  MenuEntry? _application(int index) => index <= 0
      ? null
      : ref.read(configProvider).value?.allEntries.elementAtOrNull(index - 1);

  /// The auto-detected catalogue application on row [index], if any.
  CatalogApplication? _detectedApplication(int index) {
    final manualCount = ref.read(configProvider).value?.allEntries.length ?? 0;
    final detectedIndex = index - 1 - manualCount;
    if (detectedIndex < 0) return null;
    return ref
        .read(detectedApplicationsProvider)
        .elementAtOrNull(detectedIndex);
  }

  /// Row 0 adds a game folder, the others ask before forgetting theirs.
  void _activateFolderRow(int index) {
    sfx(SoundEffect.select);
    if (index == 0) {
      run(ref.read(filePanelProvider.notifier).open(FolderPicker.gameFolder));
      return;
    }
    final folder = ref
        .read(settingsProvider)
        .sources
        .gameFolders
        .elementAtOrNull(index - 1);
    if (folder != null) {
      ref.read(settingsActionsProvider).askRemoveGameFolder(folder);
    }
  }

  ConnectionEntry? _connection(ConnectionList list, int index) =>
      ref.read(connectionEntriesProvider(list)).elementAtOrNull(index);

  void _activateConnection(ConnectionEntry? entry) {
    if (entry == null || connectionActionLabel(entry) == null) {
      return sfx(SoundEffect.boundary);
    }
    if (entry case WifiEntry(opensPage: true)) return _openWifiPage(entry);
    sfx(SoundEffect.select);
    run(ref.read(connectionActionsProvider).activate(entry));
  }

  /// The page of a saved network: X in the list, or A when it is in use.
  void _openWifiPage(ConnectionEntry? entry) {
    if (entry is! WifiEntry || !entry.hasPage) {
      return sfx(SoundEffect.boundary);
    }
    sfx(SoundEffect.select);
    ref.read(settingsNavProvider.notifier).openWifiNetwork(entry.network.ssid);
  }

  void _activateWifiPage(String ssid, int index) {
    final page = ref.read(wifiPageProvider(ssid));
    final item = page?.items.elementAtOrNull(index);
    if (page == null || item == null || page.actionLabel(item) == null) {
      return sfx(SoundEffect.boundary);
    }
    final network = page.network;
    if (item == WifiPageItem.forget) return _askForget(WifiEntry(network));
    sfx(SoundEffect.select);
    final actions = ref.read(connectionActionsProvider);
    switch (item) {
      case WifiPageItem.link:
        run(actions.toggleWifi(network));
      case WifiPageItem.band:
        modal.show(WifiBandState.of(network));
      case WifiPageItem.stays:
        run(actions.toggleWifiStays(network));
      case WifiPageItem.help:
        ref.read(wifiHelpOpenProvider.notifier).toggle();
      case WifiPageItem.autoConnect:
        run(actions.toggleWifiAutoConnect(network));
      case WifiPageItem.reconnect:
        run(actions.reconnectWifi(network));
      case WifiPageItem.forget:
      case WifiPageItem.signal:
      case WifiPageItem.frequency:
      case WifiPageItem.speed:
      case WifiPageItem.security:
      case WifiPageItem.address:
      case WifiPageItem.gateway:
      case WifiPageItem.dns:
      case WifiPageItem.accessPoint:
      case WifiPageItem.hardwareAddress:
        break;
    }
  }

  void _showRowHelp(RowDef row) {
    sfx(SoundEffect.menuOpen);
    modal.show(HelpBubbleState(row.displayLabel, row.help));
  }

  void _showWifiHelp(SettingsNavState nav) {
    final subPage = nav.subPage;
    if (subPage is! WifiNetworkSubPage) return;
    final page = ref.read(wifiPageProvider(subPage.ssid));
    final help = page?.help(page.items.elementAtOrNull(nav.rowIndex ?? 0));
    if (help == null) return sfx(SoundEffect.boundary);
    sfx(SoundEffect.menuOpen);
    modal.show(help);
  }

  /// Y asks before forgetting a saved network, device or tunnel.
  void _forgetConnection(ConnectionEntry? entry) {
    if (entry == null || !entry.canForget) return sfx(SoundEffect.boundary);
    _askForget(entry);
  }

  void _askForget(ConnectionEntry entry) {
    final prompt = switch (entry) {
      WifiEntry(:final network) => RemoveConfirmState(
        RemoveTarget.wifiNetwork,
        network.ssid,
        name: network.ssid,
      ),
      BluetoothEntry(:final device) => RemoveConfirmState.bluetooth(device),
      TunnelEntry(:final tunnel) => RemoveConfirmState(
        RemoveTarget.wireGuardTunnel,
        tunnel.id,
        name: tunnel.name,
      ),
      CommandEntry() => null,
    };
    if (prompt == null) return;
    sfx(SoundEffect.select);
    modal.show(prompt);
  }

  void _launchFromSettings(CatalogApplication app) {
    if (_launchApp case final launch?) {
      sfx(SoundEffect.select);
      _routes.leaveSettings();
      launch(app);
      return;
    }
    final ctrl = ref.read(appControllerProvider);
    if (ctrl == null) return sfx(SoundEffect.boundary);
    sfx(SoundEffect.select);
    _routes.leaveSettings();
    run(ctrl.launch(app));
  }

  void _activateApplicationRow(String id, ApplicationRowDef row) {
    final entry = ref.read(configProvider).value?.entryById(id);
    if (entry == null) return;
    final actions = ref.read(settingsActionsProvider);
    if (row.kind != ApplicationRowKind.launch) {
      sfx(SoundEffect.select);
    }
    switch (row.kind) {
      case ApplicationRowKind.launch:
        _launchFromSettings(entry.toCatalogApplication());
      case ApplicationRowKind.text:
        run(actions.editApplicationText(id, row));
      case ApplicationRowKind.browse:
        run(
          ref.read(filePanelProvider.notifier).open(switch (row.field) {
            ApplicationField.image => FolderPicker.applicationImage,
            ApplicationField.workingFolder => FolderPicker.applicationFolder,
            _ => FolderPicker.applicationFile,
          }, target: id),
        );
      case ApplicationRowKind.coverMenu:
        ref
            .read(settingsNavProvider.notifier)
            .openArtwork(
              target: ArtworkSearchTarget(
                catalogId: manualCatalogId(id),
                title: entry.title,
                manualEntryId: id,
              ),
              canBrowseLocal: true,
            );
      case ApplicationRowKind.choice:
        ref
            .read(settingsNavProvider.notifier)
            .startEditing(row.editor!.position(entry));
      case ApplicationRowKind.toggle:
        run(actions.toggleApplication(id, row.field));
      case ApplicationRowKind.profile:
        ref.read(settingsNavProvider.notifier).openApplicationProfile(id);
      case ApplicationRowKind.remove:
        modal.show(
          RemoveConfirmState(RemoveTarget.application, id, name: entry.title),
        );
    }
  }

  void _activateCatalogApplicationRow(String catalogId, CatalogAppField field) {
    final app = ref
        .read(detectedApplicationsProvider)
        .where((a) => a.id == catalogId)
        .firstOrNull;
    if (app == null) return;
    final actions = ref.read(settingsActionsProvider);
    if (field != CatalogAppField.launch) {
      sfx(SoundEffect.select);
    }
    switch (field) {
      case CatalogAppField.launch:
        _launchFromSettings(app);
      case CatalogAppField.cover:
        ref
            .read(settingsNavProvider.notifier)
            .openArtwork(
              target: ArtworkSearchTarget(catalogId: app.id, title: app.title),
              canBrowseLocal: false,
            );
      case CatalogAppField.favorite:
        run(actions.toggleFavorite(app.id));
      case CatalogAppField.hidden:
        run(actions.toggleHidden(app.id));
      case CatalogAppField.performance:
        ref
            .read(settingsNavProvider.notifier)
            .openCatalogApplicationProfile(app.id);
    }
  }

  /// Y empties an optional value.
  void _clear(String id, ApplicationRowDef row) {
    final entry = ref.read(configProvider).value?.entryById(id);
    final canClear = row.canClear;
    if (entry == null || canClear == null || !canClear(entry)) {
      return sfx(SoundEffect.boundary);
    }
    sfx(SoundEffect.select);
    run(ref.read(settingsActionsProvider).clearApplicationValue(id, row.field));
  }

  /// Value of a level of the machine when its row was entered: B restores it.
  int? _machineOrigin;

  /// A level of the machine follows the arrows; other rows wait for A.
  void _follow(RowDef? row, {int? position}) {
    if (row?.machine == null || row!.look != RowLook.slider) return;
    final next = position ?? ref.read(settingsNavProvider).editValue;
    if (next != null) {
      ref.read(settingsRowDraftProvider.notifier).put(row, next);
    }
  }

  void _adjust(SettingsNavState nav, int direction, {bool large = false}) {
    final moved = ref
        .read(settingsNavProvider.notifier)
        .adjust(direction, large: large);
    cursor(moved: moved);
    if (moved) _follow(nav.row);
  }

  /// A row holds the focus: ←/→ move the value by a step, ↑/↓ by a line (grid
  /// of colours), L/R by a large step (numbers only), A saves it and B puts
  /// the saved value back.
  void _edit(NavKey key, SettingsNavState nav, int value) {
    final notifier = ref.read(settingsNavProvider.notifier);
    switch (key) {
      case NavKey.left:
        _adjust(nav, -1);
      case NavKey.right:
        _adjust(nav, 1);
      case NavKey.up when nav.row?.look == RowLook.swatches:
        cursor(moved: notifier.adjustLine(-1));
      case NavKey.down when nav.row?.look == RowLook.swatches:
        cursor(moved: notifier.adjustLine(1));
      case NavKey.l:
      case NavKey.minus:
        _adjust(nav, -1, large: true);
      case NavKey.r:
      case NavKey.plus:
        _adjust(nav, 1, large: true);
      case NavKey.a:
        sfx(SoundEffect.select);
        notifier.stopEditing();
        final actions = ref.read(settingsActionsProvider);
        if (nav.cursor case ContentCursor(
          :final rowIndex,
          subPage: ApplicationSubPage(:final id),
        )) {
          run(
            actions.saveApplicationEdit(id, kApplicationRows[rowIndex], value),
          );
        } else if (nav.row case final row?) {
          if (row.machine != null && row.look == RowLook.slider) {
            // Already applied, or about to be.
            run(ref.read(settingsRowDraftProvider.notifier).flush());
          } else {
            run(actions.saveEdit(row, value));
          }
        }
      case NavKey.b:
        sfx(SoundEffect.back);
        notifier.stopEditing();
        if (_machineOrigin case final origin? when origin != value) {
          _follow(nav.row, position: origin);
        }
      default:
        sfx(SoundEffect.boundary);
    }
  }
}

/// The file browser of Settings.
class FileBrowserInput extends ShellInput {
  FileBrowserInput(super.ref);

  void handle(NavKey key, FilePanel panel) {
    final notifier = ref.read(filePanelProvider.notifier);
    switch (key) {
      case NavKey.up:
        cursor(moved: notifier.move(-1));
      case NavKey.down:
        cursor(moved: notifier.move(1));
      case NavKey.l2:
        cursor(moved: notifier.page(-1));
      case NavKey.r2:
        cursor(moved: notifier.page(1));
      case NavKey.a:
        _activate(panel);
      case NavKey.b:
        sfx(SoundEffect.back);
        notifier.back();
      case NavKey.y:
        sfx(SoundEffect.select);
        notifier.toggleHidden();
      default:
        sfx(SoundEffect.boundary);
    }
  }

  void _activate(FilePanel panel) {
    final notifier = ref.read(filePanelProvider.notifier);
    switch (panel) {
      case FilePanel(loading: true):
        sfx(SoundEffect.boundary);
      case FilePanel(:final selectedFile?):
        sfx(SoundEffect.select);
        run(_pick(selectedFile, panel));
      case FilePanel(:final selectedFolder?):
        sfx(SoundEffect.select);
        run(notifier.browse(selectedFolder));
      case FilePanel(:final path?) when !panel.picksFile:
        sfx(SoundEffect.select);
        run(_pick(path, panel));
      case FilePanel():
        sfx(SoundEffect.boundary);
    }
  }

  /// Closes the browser and saves what it picked; after an addition the
  /// cursor lands on the new row of the list.
  Future<void> _pick(String path, FilePanel panel) async {
    final actions = ref.read(settingsActionsProvider);
    final nav = ref.read(settingsNavProvider.notifier);
    ref.read(filePanelProvider.notifier).hide();
    switch (panel.picker) {
      case FolderPicker.gameFolder:
        await actions.addGameFolder(path);
        final at = ref.read(settingsProvider).sources.gameFolders.indexOf(path);
        if (ref.read(settingsNavProvider).subPage is GameFoldersSubPage) {
          nav.moveTo(at + 1);
        }
      case FolderPicker.application:
        await actions.addApplication(path);
        if (ref.read(settingsNavProvider).subPage is AddApplicationSubPage) {
          nav.closeSubPage();
        }
        if (ref.read(settingsNavProvider).category.listsApplications) {
          nav.showApplication(manualEntryId(path));
        }
      case FolderPicker.applicationFile:
        await actions.replaceApplicationFile(panel.target!, path);
      case FolderPicker.applicationImage:
        await actions.changeApplication(
          panel.target!,
          (e) => e.copyWith(icon: path),
        );
      case FolderPicker.applicationFolder:
        await actions.changeApplication(
          panel.target!,
          (e) => e.copyWith(cwd: path),
        );
      case FolderPicker.wireGuardConfig:
        await ref.read(connectionActionsProvider).importTunnel(path);
      case FolderPicker.avatar:
        await actions.setAvatarPicture(path);
    }
  }
}

class ControllersInput extends ShellInput {
  ControllersInput(super.ref, this._routes);

  final ShellRoutes _routes;

  BluetoothActions get _bluetooth => ref.read(bluetoothActionsProvider);

  void handle(NavKey key) {
    final nav = ref.read(controllersNavigationProvider.notifier);
    final btState = ref.read(bluetoothStateProvider);
    final item = nav.currentItem();
    switch (key) {
      case NavKey.up:
        cursor(moved: nav.up());
      case NavKey.down:
        cursor(moved: nav.down());
      case NavKey.left:
        cursor(moved: nav.left());
      case NavKey.right:
        cursor(moved: nav.right());
      case NavKey.a:
        _activate(item, btState);
      case NavKey.y:
        _forgetOrRefresh(item, btState);
      case NavKey.x:
        if (btState is BluetoothReady) {
          sfx(SoundEffect.select);
          run(_bluetooth.toggleScan());
        } else {
          sfx(SoundEffect.boundary);
        }
      case NavKey.b:
        sfx(SoundEffect.back);
        _routes.leaveControllers();
      default:
        sfx(SoundEffect.boundary);
    }
  }

  void _activate(ControllersItem? item, BluetoothState btState) {
    final busy = btState is BluetoothReady ? btState.busyAddress : null;
    switch (item) {
      case ConnectedControllerItem(:final bluetooth):
        if (bluetooth == null || busy == bluetooth.address) {
          sfx(SoundEffect.boundary);
          return;
        }
        sfx(SoundEffect.select);
        run(_bluetooth.disconnect(bluetooth.address));
      case BluetoothActionItem():
        if (btState is BluetoothPoweredOff) {
          sfx(SoundEffect.select);
          run(_bluetooth.powerOn());
        } else if (btState is BluetoothReady) {
          sfx(SoundEffect.select);
          run(_bluetooth.toggleScan());
        } else {
          sfx(SoundEffect.boundary);
        }
      case BluetoothDeviceItem(:final device):
        if (busy == device.address) {
          sfx(SoundEffect.boundary);
          return;
        }
        sfx(SoundEffect.select);
        run(_bluetooth.activate(device));
      case null:
        sfx(SoundEffect.boundary);
        say('No controllers detected.');
    }
  }

  /// Y asks before forgetting a paired device, as in Settings; on anything else
  /// it reads the controllers again.
  void _forgetOrRefresh(ControllersItem? item, BluetoothState btState) {
    final busy = btState is BluetoothReady ? btState.busyAddress : null;
    final device = switch (item) {
      ConnectedControllerItem(:final bluetooth) => bluetooth,
      BluetoothDeviceItem(:final device) => device,
      _ => null,
    };
    sfx(SoundEffect.select);
    if (device != null && device.paired && busy != device.address) {
      return modal.show(RemoveConfirmState.bluetooth(device));
    }
    try {
      input.rescan();
    } catch (exception) {
      ref.read(controllersErrorProvider.notifier).report(exception);
    }
  }
}
