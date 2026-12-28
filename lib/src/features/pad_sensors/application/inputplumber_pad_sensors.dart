// Controller sensors through InputPlumber's event filter: a filtered event is
// dropped before it reaches the virtual devices. Needs no root (polkit rule
// shipped with InputPlumber).

import 'dart:async';

import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class InputPlumberPadSensors implements PadSensorsPort {
  InputPlumberPadSensors(this._source);

  final InputPlumberFilterSource _source;
  Future<void> _writes = Future.value();

  static bool _belongs(PadSensor sensor, String capability) => switch (sensor) {
    PadSensor.touchpad =>
      capability.startsWith('Touchpad:') ||
          capability.endsWith('TouchpadForce'),
    PadSensor.gyroscope =>
      capability.startsWith('Gyroscope:') ||
          capability.startsWith('Accelerometer:'),
  };

  /// InputPlumber 0.86 announces `Touchpad:RightPad:Touch:Motion` but only
  /// accepts `Touchpad:RightPad:Motion`.
  static String writable(String capability) => capability.replaceFirstMapped(
    RegExp(r'^(Touchpad:\w+):Touch:'),
    (m) => '${m[1]}:',
  );

  /// On when at least one of its events goes through; null without any.
  static bool? _isOn(
    PadSensor sensor,
    Map<String, List<String>> filterable,
    Map<String, List<String>> filtered,
  ) {
    var exists = false;
    for (final MapEntry(key: source, value: events) in filterable.entries) {
      final silenced = {...?filtered[source]?.map(writable)};
      for (final event in events) {
        if (!_belongs(sensor, event)) continue;
        exists = true;
        if (!silenced.contains(writable(event))) return true;
      }
    }
    return exists ? false : null;
  }

  @override
  Future<PadSensors> read() async {
    try {
      final filterable = await _source.filterableEvents();
      final filtered = await _source.filteredEvents();
      return PadSensors(
        touchpad: _isOn(PadSensor.touchpad, filterable, filtered),
        gyroscope: _isOn(PadSensor.gyroscope, filterable, filtered),
      );
    } on InputPlumberException catch (error) {
      Log.quickMenu.fine('pad sensors unreadable: $error');
      return PadSensors.unavailable;
    }
  }

  /// One write at a time: each replaces the whole filter.
  @override
  Future<void> set(PadSensor sensor, {required bool on}) {
    final write = _writes.then((_) => _set(sensor, on));
    _writes = write.then((_) {}, onError: (_) {});
    return write;
  }

  Future<void> _set(PadSensor sensor, bool on) async {
    Log.quickMenu.info('pad ${sensor.name}: ${on ? 'on' : 'off'}');
    final targetBySource = <String, Set<String>>{};
    final Map<String, List<String>> actual;
    try {
      final filterable = await _source.filterableEvents();
      final filtered = await _source.filteredEvents();
      final next = <String, List<String>>{};
      for (final MapEntry(key: source, value: events) in filterable.entries) {
        final silenced = {...?filtered[source]?.map(writable)};
        final sensorCaps = <String>{};
        // Only what the source announces: one foreign name voids the write.
        final kept = <String>[];
        for (final event in events) {
          final name = writable(event);
          if (_belongs(sensor, event)) {
            sensorCaps.add(name);
            if (!on) kept.add(name);
          } else if (silenced.contains(name)) {
            kept.add(name);
          }
        }
        if (sensorCaps.isNotEmpty) targetBySource[source] = sensorCaps;
        if (kept.isNotEmpty) next[source] = kept;
      }
      await _source.setFilteredEvents(next);
      // A refusal (full or partial) is only written to InputPlumber's own log:
      // re-read the raw FilteredEvents property on every touched source.
      actual = await _source.filteredEvents();
    } on InputPlumberException catch (error) {
      Log.quickMenu.warning('pad ${sensor.name}: failed', error);
      throw _failure(sensor);
    }
    if (targetBySource.isEmpty) {
      Log.quickMenu.warning(
        'pad ${sensor.name}: not applied (no filterable events)',
      );
      throw _failure(sensor);
    }
    final refused = <String>[];
    for (final MapEntry(key: source, value: expected)
        in targetBySource.entries) {
      final silenced = {...?actual[source]?.map(writable)};
      for (final capability in expected) {
        final isSilenced = silenced.contains(capability);
        if (on ? isSilenced : !isSilenced) {
          refused.add('$source ($capability)');
        }
      }
    }
    if (refused.isNotEmpty) {
      Log.quickMenu.warning(
        'pad ${sensor.name}: not applied; refused capabilities: '
        '${refused.join(', ')}',
      );
      throw _failure(sensor);
    }
  }

  static PadSensorsException _failure(PadSensor sensor) =>
      PadSensorsException(sensor, switch (sensor) {
        PadSensor.touchpad => 'The touchpad could not be switched',
        PadSensor.gyroscope => 'The gyroscope could not be switched',
      });

  @override
  Stream<void> get resets => _source.resets;

  @override
  Future<void> dispose() => _source.close();
}
