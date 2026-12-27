// Power draw per game: once a minute, what the battery delivers while a game
// is on screen, filed under the limits in force. Nothing is read without a
// game in front of the player.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/on_screen_application.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/system_monitor_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/storage/json_state_store.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// Where the averages are kept, by catalogue id. A missing or damaged file
/// means nothing measured yet.
abstract interface class EnergyLogStore {
  /// The store the provider builds by default. `test/flutter_test_config.dart`
  /// swaps it for one in memory.
  @visibleForTesting
  static EnergyLogStore Function() createDefault = FileEnergyLogStore.new;

  Future<Map<String, GameEnergy>> read();

  /// Throws [StoreException].
  Future<void> write(Map<String, GameEnergy> games);
}

/// `$XDG_STATE_HOME/switch-launcher/energy_log.json`.
class FileEnergyLogStore implements EnergyLogStore {
  FileEnergyLogStore({String? path, Map<String, String>? environment})
    : _store = FileJsonStateStore(
        fileName: 'energy_log.json',
        path: path,
        environment: environment,
        fallback: const {},
        decode: _decode,
        encode: _encode,
        logger: Log.battery,
        label: 'energy log',
      );

  final FileJsonStateStore<Map<String, GameEnergy>> _store;

  static Map<String, GameEnergy> _decode(Object? raw) {
    if (raw is! Map || raw['games'] is! Map) return const {};
    return {
      for (final MapEntry(:key, :value) in (raw['games'] as Map).entries)
        if (key is String && key.isNotEmpty && value is Map)
          key: GameEnergy({
            for (final MapEntry(key: raw, value: average) in value.entries)
              if ((_key(raw), _average(average)) case (
                final key?,
                final average?,
              ))
                key: average,
          }),
    };
  }

  /// `10`, `10@40`, `low-power@30`; `0` when neither limit nor mode is known.
  /// The numbers alone are what earlier versions wrote.
  static final _keyPattern = RegExp(
    r'^(?:(\d{1,3})|([a-z][a-z-]{0,31}))(?:@(\d{1,3}))?$',
  );

  static EnergyKey? _key(Object? raw) {
    final match = raw is String ? _keyPattern.firstMatch(raw) : null;
    if (match == null) return null;
    final watts = int.tryParse(match[1] ?? '');
    if (watts != null && watts > 200) return null;
    final fps = int.tryParse(match[3] ?? '');
    return EnergyKey(
      tdpWatts: watts == 0 ? null : watts,
      mode: match[2],
      fpsLimit: fps == 0 ? null : fps,
    );
  }

  static String _keyText(EnergyKey key) =>
      '${key.tdpWatts ?? key.mode ?? 0}'
      '${key.fpsLimit == null ? '' : '@${key.fpsLimit}'}';

  static PowerAverage? _average(Object? raw) {
    if (raw is! Map) return null;
    final minutes = raw['minutes'];
    final watts = raw['watts'];
    final gpu = raw['gpu'];
    final brightness = raw['brightness'];
    if (minutes is! int || minutes < 1 || watts is! num) return null;
    if (!isPlausibleDraw(watts.toDouble())) return null;
    return PowerAverage(
      minutes: minutes.clamp(1, PowerAverage.window),
      watts: watts.toDouble(),
      gpuPercent: gpu is num ? gpu.toDouble().clamp(0, 100) : null,
      brightnessPercent: brightness is num
          ? brightness.toDouble().clamp(0, 100)
          : null,
    );
  }

  static Object _encode(Map<String, GameEnergy> games) => {
    'version': 1,
    'games': {
      for (final MapEntry(:key, :value) in games.entries)
        key: {
          for (final MapEntry(key: limits, value: average)
              in value.samples.entries)
            _keyText(limits): {
              'minutes': average.minutes,
              'watts': _round(average.watts),
              if (average.gpuPercent case final gpu?) 'gpu': _round(gpu),
              if (average.brightnessPercent case final brightness?)
                'brightness': _round(brightness),
            },
        },
    },
  };

  static double _round(double value) => (value * 100).round() / 100;

  @override
  Future<Map<String, GameEnergy>> read() => _store.read();

  @override
  Future<void> write(Map<String, GameEnergy> games) => _store.write(games);
}

/// Averages that last as long as the process.
class MemoryEnergyLogStore implements EnergyLogStore {
  MemoryEnergyLogStore([this.games = const {}]);

  Map<String, GameEnergy> games;

  @override
  Future<Map<String, GameEnergy>> read() async => games;

  @override
  Future<void> write(Map<String, GameEnergy> games) async => this.games = games;
}

/// A handheld draws a few watts to a few dozen: anything else is a bad reading.
bool isPlausibleDraw(double watts) => watts >= 1 && watts <= 200;

final energyLogStoreProvider = Provider<EnergyLogStore>(
  (_) => EnergyLogStore.createDefault(),
);

final energyLogProvider =
    AsyncNotifierProvider<EnergyLogNotifier, Map<String, GameEnergy>>(
      EnergyLogNotifier.new,
    );

/// Fed by the shell from the lifecycle stream, like the play time.
class EnergyLogNotifier extends AsyncNotifier<Map<String, GameEnergy>> {
  static const period = Duration(minutes: 1);

  /// Samples between two writes: the most a power cut can lose.
  static const samplesPerWrite = 5;

  final _onScreen = OnScreenApplication();
  String? _following;

  /// Advances when the game on screen changes: a slower reading is dropped.
  int _session = 0;
  Timer? _timer;
  StreamSubscription<BatteryStatus?>? _battery;
  BatteryStatus? _status;
  bool _sampling = false;
  int _unsaved = 0;
  Future<void> _writes = Future.value();

  @override
  Future<Map<String, GameEnergy>> build() {
    ref.onDispose(_unfollow);
    return ref.read(energyLogStoreProvider).read();
  }

  /// See [OnScreenApplication.update] for [menuOverApplication].
  void observe(LifecycleSnapshot snapshot, {bool menuOverApplication = false}) {
    final id = _onScreen.update(
      snapshot,
      menuOverApplication: menuOverApplication,
    );
    if (id == _following) return;
    unawaited(stop());
    if (id == null) return;
    _following = id;
    _battery = ref
        .read(batteryPortProvider)
        .watch()
        .listen(
          (status) => _status = status,
          onError: (Object e) =>
              Log.battery.warning('energy log: battery not followed', e),
        );
    // The first sample a minute in: the battery reports its rate late, and
    // the first one still speaks of the launcher.
    _timer = Timer.periodic(period, (_) => unawaited(_sample(id)));
  }

  /// Stops measuring; completes once everything is on disk.
  Future<void> stop() {
    _unfollow();
    _save();
    return _writes;
  }

  void _unfollow() {
    _session++;
    _following = null;
    _timer?.cancel();
    _timer = null;
    unawaited(_battery?.cancel());
    _battery = null;
    _status = null;
  }

  Future<void> _sample(String id) async {
    final watts = _onBattery();
    if (_sampling || watts == null) return;
    _sampling = true;
    final session = _session;
    try {
      final quick = ref.read(quickSettingsPortProvider);
      final (tdp, brightness, telemetry, display, _) = await (
        quick.readTdp(),
        quick.readBrightness(),
        ref.read(systemMonitorPortProvider).read(),
        ref.read(displayPerfPortProvider).read(),
        future,
      ).wait;
      // The mode only matters where it decides on its own.
      final mode = tdp == null ? (await quick.read()).profile : null;
      // Paused, closed or plugged in meanwhile: the minute is not the game's.
      if (!ref.mounted || session != _session || _onBattery() == null) return;
      final games = state.value ?? const <String, GameEnergy>{};
      state = AsyncData(
        Map.unmodifiable({
          ...games,
          id: (games[id] ?? GameEnergy()).plus(
            key: EnergyKey(
              tdpWatts: tdp?.current,
              mode: mode,
              fpsLimit: switch (display.fpsLimit) {
                null || 0 => null,
                final fps => fps,
              },
            ),
            watts: watts,
            gpu: telemetry?.gpuPercent,
            brightness: brightness == null ? null : (brightness * 100).round(),
          ),
        }),
      );
      if (++_unsaved >= samplesPerWrite) _save();
    } on Object catch (e) {
      Log.battery.warning('energy log: sample skipped', e);
    } finally {
      _sampling = false;
    }
  }

  /// The draw in watts, null when plugged in or not reported.
  double? _onBattery() => switch (_status) {
    BatteryStatus(pluggedIn: false, powerWatts: final watts?)
        when isPlausibleDraw(watts) =>
      watts,
    _ => null,
  };

  void _save() {
    final games = state.value;
    if (_unsaved == 0 || games == null) return;
    _unsaved = 0;
    final store = ref.read(energyLogStoreProvider);
    _writes = _writes.then((_) async {
      try {
        await store.write(games);
      } on StoreException catch (e) {
        // Kept in memory; the next write carries everything again.
        Log.battery.warning('energy log not saved', e);
      }
    });
  }
}
