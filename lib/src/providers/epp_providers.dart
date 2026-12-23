// CPU Energy Performance Preference (EPP), Riverpod-wrapped.
//
// The only place that selects a platform backend for [EppPort].

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/quick_menu/application/epp_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_epp.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

EppPort platformEpp() {
  if (Platform.isLinux) return LinuxEpp();
  return const UnsupportedEpp();
}

/// Factory of the default backend; swapped by `test/flutter_test_config.dart`.
EppPort Function() createEppPort = platformEpp;

final eppPortProvider = Provider<EppPort>((ref) {
  final port = createEppPort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

@immutable
class EppState {
  const EppState({
    this.available = false,
    this.current,
    this.options = const [],
  });

  static const unavailable = EppState();

  final bool available;
  final String? current;
  final List<String> options;

  bool get isSupported => available && options.length >= 2;

  @override
  bool operator ==(Object other) =>
      other is EppState &&
      other.available == available &&
      other.current == current &&
      listEquals(other.options, options);

  @override
  int get hashCode => Object.hash(available, current, Object.hashAll(options));
}

final eppStateProvider = NotifierProvider<EppNotifier, EppState>(
  EppNotifier.new,
);

class EppNotifier extends Notifier<EppState> {
  @override
  EppState build() => EppState.unavailable;

  EppPort get _port => ref.read(eppPortProvider);

  Future<void> refresh() async {
    if (!_port.isAvailable()) {
      if (!ref.mounted) return;
      state = EppState.unavailable;
      return;
    }
    try {
      final results = await Future.wait([
        _port.availablePreferences(),
        _port.read(),
      ]);
      if (!ref.mounted) return;
      final options = results[0]! as List<String>;
      final current = results[1] as String?;
      state = EppState(
        available: true,
        current: current,
        options: List.unmodifiable(options),
      );
    } on Object catch (e) {
      Log.quickMenu.warning('epp: read failed', e);
      if (!ref.mounted) return;
      state = EppState.unavailable;
    }
  }

  /// Steps to the next or previous available EPP preference.
  /// Throws [EppException] on failure.
  Future<void> step(int direction) async {
    final currentState = state;
    final options = currentState.options;
    if (!currentState.isSupported || options.length < 2) return;
    final currentIndex = currentState.current == null
        ? 0
        : options.indexOf(currentState.current!);
    final start = currentIndex < 0 ? 0 : currentIndex;
    final nextIndex = (start + direction + options.length) % options.length;
    final target = options[nextIndex];
    final previous = state;
    state = EppState(available: true, current: target, options: options);
    try {
      await _port.setPreference(target);
      await refresh();
    } on EppException {
      if (ref.mounted) state = previous;
      rethrow;
    }
  }
}
