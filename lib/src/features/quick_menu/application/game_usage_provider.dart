// What the game of the quick menu consumes, sampled while its line is watched,
// that is while the menu is on screen.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/providers/usage_providers.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

/// The figures shown; at least one of them is known.
@immutable
class GameUsage {
  const GameUsage({this.cpuPercent, this.memoryBytes});

  /// Share of all processors since the previous reading, 0 to 100.
  final int? cpuPercent;
  final int? memoryBytes;

  @override
  bool operator ==(Object other) =>
      other is GameUsage &&
      other.cpuPercent == cpuPercent &&
      other.memoryBytes == memoryBytes;

  @override
  int get hashCode => Object.hash(cpuPercent, memoryBytes);
}

/// Null from the home, and while there is no figure to show.
final gameUsageProvider =
    NotifierProvider.autoDispose<GameUsageNotifier, GameUsage?>(
      GameUsageNotifier.new,
    );

class GameUsageNotifier extends Notifier<GameUsage?> {
  static const period = Duration(seconds: 1);

  ({ProcessScope scope, Duration cpuTime, DateTime at})? _previous;

  @override
  GameUsage? build() {
    _previous = null;
    final appId = ref.watch(perfMenuProvider.select((p) => p.appId));
    if (appId == null) return null;
    final timer = Timer.periodic(period, (_) => state = _sample(appId));
    ref.onDispose(timer.cancel);
    return _sample(appId);
  }

  GameUsage? _sample(String appId) {
    final port = ref.read(usagePortProvider);
    final scope = ref.read(runningScopeProvider)(appId);
    final usage = scope == null ? null : port.read(scope);
    final previous = _previous;
    if (scope == null || usage == null) {
      _previous = null;
      return null;
    }
    final at = ref.read(clockProvider)();
    _previous = (scope: scope, cpuTime: usage.cpuTime, at: at);
    int? cpu;
    // A rate needs two readings of the same counter, some time apart.
    if (previous != null && previous.scope == scope) {
      final used = (usage.cpuTime - previous.cpuTime).inMicroseconds;
      final elapsed = at.difference(previous.at).inMicroseconds;
      if (used >= 0 && elapsed > 0) {
        cpu = (used * 100 / (elapsed * port.processorCount)).round().clamp(
          0,
          100,
        );
      }
    }
    return cpu == null && usage.memoryBytes == null
        ? null
        : GameUsage(cpuPercent: cpu, memoryBytes: usage.memoryBytes);
  }
}
