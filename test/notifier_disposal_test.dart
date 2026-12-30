// A notifier may go while it waits for the machine: it must not touch its
// state anymore, and what the player asked for is still written.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:logging/logging.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/connectivity/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/games/application/file_browser_port.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_store.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/settings/application/connection_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_row_draft.dart';
import 'package:switch_launcher/src/features/settings/application/settings_saver.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/connectivity_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/pad_sensors_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';

/// Holds the calls of a fake port, once closed, until it is opened again.
class _Gate {
  Completer<void>? _closed;
  Object? _error;

  void close() => _closed = Completer();

  void open([Object? error]) {
    _error = error;
    _closed!.complete();
  }

  Future<void> pass() async {
    final closed = _closed;
    if (closed == null) return;
    await closed.future;
    if (_error case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }
}

final _gate = _Gate();

class _Window implements GuideWindowPlatform {
  final calls = <String>[];

  Future<void> _call(String name) async {
    calls.add(name);
    await _gate.pass();
  }

  @override
  Future<int> create() => _call('create').then((_) => 42);
  @override
  Future<void> show() => _call('show');
  @override
  Future<void> showNotice() => _call('notice');
  @override
  Future<void> hide() => _call('hide');
}

class _Radios extends UnsupportedConnectivity {
  @override
  Future<ConnectivityStatus> read() async {
    await _gate.pass();
    return const ConnectivityStatus(wifi: true);
  }

  @override
  Future<void> setWifi({required bool on}) => _gate.pass();
}

class _GatedActions extends SettingsActions {
  _GatedActions(super.ref);

  @override
  Future<void> saveEdit(RowDef row, int position) => _gate.pass();
}

class _GatedTextEntry extends TextEntryNotifier {
  @override
  Future<String?> open(TextEntryRequest request) async {
    await _gate.pass();
    return 'Renamed';
  }
}

class _RecordingInput extends ManualInputService {
  int setBindingsCalls = 0;

  @override
  void setBindings(List<Binding> bindings) {
    setBindingsCalls++;
  }
}

class _Sensors extends UnsupportedPadSensors {
  @override
  Future<PadSensors> read() async {
    await _gate.pass();
    return const PadSensors(touchpad: true);
  }

  @override
  Future<void> set(PadSensor sensor, {required bool on}) => _gate.pass();
}

class _Quick extends UnsupportedQuickSettings {
  final calls = <String>[];
  TdpRange? tdp;

  @override
  Future<QuickSettings> read() async {
    await _gate.pass();
    return QuickSettings(
      volume: 0.5,
      profiles: const ['balanced', customProfile],
      profile: 'balanced',
      tdp: tdp,
    );
  }

  @override
  Future<TdpRange?> readTdp() async =>
      const TdpRange(min: 5, max: 30, current: 15);

  @override
  Future<void> setPerformanceProfile(String id) async {
    calls.add(id);
    await _gate.pass();
  }

  @override
  Future<void> setTdp(int watts) async => calls.add('$watts W');

  @override
  Future<void> setVolume(double value) async => calls.add('volume');
}

class _Display extends UnsupportedDisplayPerf {
  @override
  Future<DisplayPerfState> read() async {
    await _gate.pass();
    return const DisplayPerfState(
      fpsLimit: 30,
      scalingFilter: ScalingFilter.linear,
      sharpness: 5,
    );
  }

  @override
  Future<void> setFpsLimit(int fps) => _gate.pass();
  @override
  Future<void> setScalingFilter(ScalingFilter filter) => _gate.pass();
  @override
  Future<void> setSharpness(int level) => _gate.pass();
}

class _Overlay extends UnsupportedPerfOverlay {
  @override
  bool get isAvailable => true;
  @override
  Future<PerfOverlayLevel?> read() async => PerfOverlayLevel.off;
  @override
  Future<void> set(PerfOverlayLevel level) => _gate.pass();
}

class _Browser extends UnsupportedFileBrowser {
  @override
  Future<List<String>> roots() async {
    await _gate.pass();
    return const ['/games'];
  }
}

class _Enhancement extends UnsupportedEnhancement {
  const _Enhancement() : super(mako);

  @override
  Future<EnhancementStatus> status() async {
    await _gate.pass();
    return EnhancementStatus.detected;
  }
}

/// The disk in memory.
class _Loader extends ConfigLoader {
  _Loader() : super(explicitPath: '/kiosk/config.toml');

  String text = '[settings]\nuser_name = "Kiosk"\n';

  @override
  Future<bool> seedIfMissing(String content) async => false;

  @override
  Future<String?> readText(File file) async {
    await _gate.pass();
    return text;
  }

  @override
  Future<void> writeText(File target, String content) async {
    await _gate.pass();
    text = content;
  }
}

void main() {
  final logged = <LogRecord>[];

  setUp(() {
    _gate._closed = _gate._error = null;
    logged.clear();
    Logger.root.level = Level.ALL;
    final records = Logger.root.onRecord.listen(logged.add);
    addTearDown(records.cancel);
  });

  ProviderContainer open(List<Override> overrides) {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: overrides,
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Starts [action], lets the notifiers go while it waits, then answers it,
  /// with [error] when given. Fails if [action] does, or if a `catch` hid the
  /// use of a notifier already gone.
  Future<void> goneDuring(
    ProviderContainer container,
    Future<void> Function() action, {
    Object? error,
  }) async {
    _gate.close();
    final running = action();
    await pumpEventQueue();
    container.dispose();
    _gate.open(error);
    await running;
    await pumpEventQueue();
    expect(
      logged.where((r) => '${r.error} ${r.message}'.contains('disposed')),
      isEmpty,
    );
  }

  /// The two ways a reading can end.
  const endings = {'read': null, 'refused': FormatException('refused')};

  group('Guide window', () {
    for (final MapEntry(key: name, value: error) in endings.entries) {
      test('shown ($name)', () async {
        final window = _Window();
        final c = open([guideWindowPlatformProvider.overrideWithValue(window)]);
        final views = c.read(launcherViewsProvider.notifier);
        await goneDuring(c, views.showGuide, error: error);
        expect(window.calls, ['create']);
      });

      test('shown again, then hidden ($name)', () async {
        for (final hide in [false, true]) {
          final window = _Window();
          _gate._closed = _gate._error = null;
          final c = open([
            guideWindowPlatformProvider.overrideWithValue(window),
          ]);
          final views = c.read(launcherViewsProvider.notifier);
          await views.showGuide();
          if (!hide) await views.hideGuide();
          await goneDuring(
            c,
            hide ? views.hideGuide : views.showGuide,
            error: error,
          );
          expect(window.calls.last, hide ? 'hide' : 'show');
        }
      });
    }

    test('an operation that waited its turn does nothing', () async {
      final window = _Window();
      final c = open([guideWindowPlatformProvider.overrideWithValue(window)]);
      final views = c.read(launcherViewsProvider.notifier);
      await goneDuring(
        c,
        () => Future.wait([
          views.showGuide(),
          views.hideNotice(),
          views.hideGuide(),
          views.showGuide(),
        ]),
      );
      expect(window.calls, ['create']);
    });
  });

  for (final MapEntry(key: name, value: error) in endings.entries) {
    test('radios ($name)', () async {
      final c = open([connectivityPortProvider.overrideWithValue(_Radios())]);
      await goneDuring(
        c,
        c.read(connectivityProvider.notifier).load,
        error: error,
      );
    });

    test('quick settings ($name)', () async {
      final c = open([quickSettingsPortProvider.overrideWithValue(_Quick())]);
      await goneDuring(
        c,
        c.read(quickSettingsProvider.notifier).load,
        error: error,
      );
    });

    test('file browser ($name)', () async {
      final c = open([fileBrowserPortProvider.overrideWithValue(_Browser())]);
      final panel = c.read(filePanelProvider.notifier);
      await goneDuring(
        c,
        () => panel.open(FolderPicker.gameFolder),
        error: error,
      );
    });

    test('performance rows ($name)', () async {
      final c = open([displayPerfPortProvider.overrideWithValue(_Display())]);
      await goneDuring(c, c.read(perfMenuProvider.notifier).load, error: error);
    });
  }

  test('graphics systems of the machine', () async {
    final c = open([
      enhancementPortsProvider.overrideWithValue(const [_Enhancement()]),
    ]);
    await goneDuring(c, c.read(missingEnhancementsProvider.notifier).refresh);
  });

  test('the volume key of a menu never opened', () async {
    final port = _Quick();
    final c = open([quickSettingsPortProvider.overrideWithValue(port)]);
    final quick = c.read(quickSettingsProvider.notifier);
    await goneDuring(c, () => quick.stepVolume(1));
    expect(port.calls, isEmpty);
  });

  test('the performance profile is set', () async {
    final port = _Quick();
    final c = open([quickSettingsPortProvider.overrideWithValue(port)]);
    final quick = c.read(quickSettingsProvider.notifier);
    await quick.load();
    await goneDuring(c, () => quick.adjust(QuickRow.performance, 1));
    expect(port.calls, [customProfile]);
  });

  test('the power limit is set once its control appears', () async {
    final port = _Quick();
    final c = open([
      quickSettingsPortProvider.overrideWithValue(port),
      quickDelayProvider.overrideWithValue((_) async {}),
    ]);
    final quick = c.read(quickSettingsProvider.notifier);
    await quick.load();
    await goneDuring(c, () => quick.adjust(QuickRow.tdp, 1));
    expect(port.calls, [customProfile, '16 W']);
  });

  test('a controller sensor is switched and remembered', () async {
    final store = MemoryPadSensorsStore();
    final c = open([
      padSensorsPortProvider.overrideWithValue(_Sensors()),
      padSensorsStoreProvider.overrideWithValue(store),
    ]);
    final sensors = c.read(padSensorsProvider.notifier);
    await sensors.load();
    await goneDuring(c, () => sensors.toggle(PadSensor.touchpad));
    expect(store.choice.touchpad, isFalse);
  });

  test('controller sensors', () async {
    final c = open([padSensorsPortProvider.overrideWithValue(_Sensors())]);
    await goneDuring(c, c.read(padSensorsProvider.notifier).load);
  });

  test('a launch is recorded', () async {
    final store = MemoryLaunchHistoryStore();
    final c = open([launchHistoryStoreProvider.overrideWithValue(store)]);
    await c.read(launchHistoryProvider.future);
    await goneDuring(c, () {
      final saved = c.read(launchHistoryProvider.notifier).record('a');
      c.dispose();
      return saved;
    });
    expect((await store.read()).single.id, 'a');
  });

  group('performance profile', () {
    late MemoryPerfProfileStore store;

    Future<(ProviderContainer, PerfMenuNotifier)> menu({String? appId}) async {
      store = MemoryPerfProfileStore();
      final c = open([
        displayPerfPortProvider.overrideWithValue(_Display()),
        perfOverlayPortProvider.overrideWithValue(_Overlay()),
        perfProfileStoreProvider.overrideWithValue(store),
      ]);
      await c.read(perfProfilesProvider.future);
      final perf = c.read(perfMenuProvider.notifier);
      await perf.load(appId: appId);
      return (c, perf);
    }

    for (final (row, value) in <(QuickRow, Object? Function(GamePerfProfile))>[
      (QuickRow.fpsLimit, (p) => p.fpsLimit),
      (QuickRow.scalingFilter, (p) => p.scalingFilter),
      (QuickRow.sharpness, (p) => p.sharpness),
      (QuickRow.overlay, (p) => p.perfOverlayLevel),
    ]) {
      test('${row.name} is saved', () async {
        for (final appId in ['a', null]) {
          _gate._closed = null;
          final (c, perf) = await menu(appId: appId);
          await goneDuring(c, () => perf.adjust(row, 1));
          final saved = await store.read();
          expect(
            value(appId == null ? saved.global : saved.apps[appId]!),
            isNotNull,
          );
        }
      });
    }

    test('is reset', () async {
      final (c, perf) = await menu(appId: 'a');
      await perf.adjust(QuickRow.fpsLimit, 1);
      expect((await store.read()).apps, contains('a'));
      await goneDuring(c, perf.resetGame);
      expect((await store.read()).apps, isEmpty);
    });

    test('keeps the choice of a graphics system', () async {
      final (c, perf) = await menu(appId: 'a');
      await goneDuring(c, () {
        final saved = perf.adjustOption(makoOutput, 1);
        scheduleMicrotask(c.dispose);
        return saved;
      });
      expect((await store.read()).apps['a']?.enhancements, isNotEmpty);
    });
  });

  group('configuration', () {
    test('writes that waited their turn build on each other', () async {
      final loader = _Loader();
      final c = open([configLoaderProvider.overrideWithValue(loader)]);
      final config = await c.read(configProvider.future);
      final notifier = c.read(configProvider.notifier);
      await goneDuring(
        c,
        () => Future.wait([
          notifier.saveSettings(
            config.settings.copyWith(
              user: config.settings.user.copyWith(name: 'Saved'),
            ),
          ),
          notifier.saveSettings(config.settings.copyWith(language: 'fr')),
          notifier.saveSections(
            (_) => const [MenuSection(name: 'Added', entries: [])],
          ),
        ]),
      );
      expect(
        loader.text,
        allOf(
          contains('Saved'),
          contains("language = 'fr'"),
          contains('Added'),
        ),
      );
    });

    for (final MapEntry(key: name, value: error) in endings.entries) {
      test('an outside edit ($name)', () async {
        final loader = _Loader();
        final c = open([configLoaderProvider.overrideWithValue(loader)]);
        await c.read(configProvider.future);
        final notifier = c.read(configProvider.notifier);
        loader.text = '[settings]\nuser_name = "Other"\n';
        await goneDuring(
          c,
          () => Future.wait([
            notifier.reloadIfChanged(),
            notifier.reloadIfChanged(),
          ]),
          error: error,
        );
      });
    }
  });

  group('settings actions', () {
    for (final MapEntry(key: name, value: error) in endings.entries) {
      test('SettingsSaver.save ($name)', () async {
        final loader = _Loader();
        final c = open([configLoaderProvider.overrideWithValue(loader)]);
        final config = await c.read(configProvider.future);
        final saver = c.read(settingsSaverProvider);
        await goneDuring(
          c,
          () => saver.save(
            config.settings.copyWith(language: 'fr'),
            'Language: French',
          ),
          error: error,
        );
      });

      test('SettingsRowDraftNotifier.flush ($name)', () async {
        final row = [
          for (final category in kSettingsSchema)
            for (final r in category.rows) ...[r, ...r.subRows],
        ].firstWhere((r) => r.look == RowLook.slider && r.machine == null);
        final c = open([
          settingsActionsProvider.overrideWith(_GatedActions.new),
        ]);
        final draft = c.read(settingsRowDraftProvider.notifier);
        draft.put(row, 1);
        await goneDuring(c, draft.flush, error: error);
      });

      test('SettingsActions.removeApplication ($name)', () async {
        final loader = _Loader();
        final c = open([configLoaderProvider.overrideWithValue(loader)]);
        await c.read(configProvider.future);
        final actions = c.read(settingsActionsProvider);
        await goneDuring(
          c,
          () => actions.removeApplication('missing'),
          error: error,
        );
      });

      test('SettingsActions.learnGuide ($name)', () async {
        final loader = _Loader();
        final input = _RecordingInput();
        final c = open([
          configLoaderProvider.overrideWithValue(loader),
          inputServiceProvider.overrideWithValue(input),
        ]);
        await c.read(configProvider.future);
        final actions = c.read(settingsActionsProvider);
        await goneDuring(
          c,
          () => actions.learnGuide(
            Binding(kind: BindingKind.simple, codes: const [316]),
          ),
          error: error,
        );
        expect(input.setBindingsCalls, 0);
      });
    }

    test('SettingsActions editUserName', () async {
      final loader = _Loader();
      final c = open([
        configLoaderProvider.overrideWithValue(loader),
        textEntryProvider.overrideWith(_GatedTextEntry.new),
      ]);
      await c.read(configProvider.future);
      final actions = c.read(settingsActionsProvider);
      await goneDuring(
        c,
        () => actions.execute(SettingsRowAction.editUserName),
      );
    });

    for (final (name, error) in <(String, Object?)>[
      ('ok', null),
      (
        'ConnectivityException',
        const ConnectivityException(RadioKind.wifi, 'Failed'),
      ),
    ]) {
      test('ConnectionActions.switchRadio ($name)', () async {
        final c = open([connectivityPortProvider.overrideWithValue(_Radios())]);
        final actions = c.read(connectionActionsProvider);
        await goneDuring(
          c,
          () => actions.switchRadio(QuickRow.wifi),
          error: error,
        );
      });
    }
  });
}
