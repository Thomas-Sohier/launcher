// Smooth-first automatic TDP control engine.
//
// Prefers steady frame pacing and fast recovery from drops over aggressive
// under-powering: ramps up quickly (+2 W / +3 W after 2 samples), holds a
// deadband between 96 % and 99 % of target FPS, and steps down gently (-1 W
// after 4 stable samples) only after a cooldown following any raise.

import 'package:flutter/foundation.dart';

/// Tunable parameters for [AutoTdpEngine], with smooth-first defaults.
@immutable
final class AutoTdpConfig {
  const AutoTdpConfig({
    this.defaultMinWatts = 8,
    this.defaultTargetFps = 60,
    this.rampUpThreshold = 0.96,
    this.hardDropThreshold = 0.90,
    this.rampUpSamples = 2,
    this.rampDownThreshold = 0.99,
    this.rampDownSamples = 4,
    this.rampDownStep = 1,
    this.rampUpStep = 2,
    this.hardDropStep = 3,
    this.settleAfterChange = const Duration(seconds: 3),
    this.cooldownAfterRaise = const Duration(seconds: 8),
  }) : assert(defaultMinWatts > 0),
       assert(defaultTargetFps > 0),
       assert(hardDropThreshold > 0 && hardDropThreshold <= rampUpThreshold),
       assert(rampUpThreshold <= rampDownThreshold),
       assert(rampUpSamples >= 1),
       assert(rampDownSamples >= 1),
       assert(rampDownStep >= 1),
       assert(rampUpStep >= 1),
       assert(hardDropStep >= rampUpStep);

  /// Default minimum power limit in watts so the APU is never starved.
  final int defaultMinWatts;

  /// Fallback target FPS when a game has no explicit frame-rate cap.
  final int defaultTargetFps;

  /// Fraction of target FPS below which a mild ramp-up is considered.
  final double rampUpThreshold;

  /// Fraction of target FPS below which an urgent ramp-up is considered.
  final double hardDropThreshold;

  /// Consecutive low-FPS samples required before raising TDP.
  final int rampUpSamples;

  /// Fraction of target FPS at or above which FPS is considered stable.
  final double rampDownThreshold;

  /// Consecutive stable-FPS samples required before lowering TDP.
  final int rampDownSamples;

  /// Gentle step down in watts when frame pacing is stable.
  final int rampDownStep;

  /// Step up in watts on a mild frame-rate drop.
  final int rampUpStep;

  /// Urgent step up in watts on a hard frame-rate drop.
  final int hardDropStep;

  /// Duration to ignore samples immediately after a TDP change.
  final Duration settleAfterChange;

  /// Minimum time after a raise before a step down is allowed.
  final Duration cooldownAfterRaise;

  @override
  bool operator ==(Object other) =>
      other is AutoTdpConfig &&
      other.defaultMinWatts == defaultMinWatts &&
      other.defaultTargetFps == defaultTargetFps &&
      other.rampUpThreshold == rampUpThreshold &&
      other.hardDropThreshold == hardDropThreshold &&
      other.rampUpSamples == rampUpSamples &&
      other.rampDownThreshold == rampDownThreshold &&
      other.rampDownSamples == rampDownSamples &&
      other.rampDownStep == rampDownStep &&
      other.rampUpStep == rampUpStep &&
      other.hardDropStep == hardDropStep &&
      other.settleAfterChange == settleAfterChange &&
      other.cooldownAfterRaise == cooldownAfterRaise;

  @override
  int get hashCode => Object.hash(
    defaultMinWatts,
    defaultTargetFps,
    rampUpThreshold,
    hardDropThreshold,
    rampUpSamples,
    rampDownThreshold,
    rampDownSamples,
    rampDownStep,
    rampUpStep,
    hardDropStep,
    settleAfterChange,
    cooldownAfterRaise,
  );
}

/// Pure, deterministic state machine that recommends TDP adjustments from
/// observed FPS samples.
final class AutoTdpEngine {
  AutoTdpEngine({
    required this.minWatts,
    required this.maxWatts,
    required this.targetFps,
    required int initialWatts,
    this.config = const AutoTdpConfig(),
  }) : assert(minWatts > 0),
       assert(maxWatts >= minWatts),
       assert(targetFps > 0),
       _currentWatts = initialWatts.clamp(minWatts, maxWatts);

  final int minWatts;
  final int maxWatts;
  final int targetFps;
  final AutoTdpConfig config;

  int _currentWatts;
  int _dropCount = 0;
  int _stableCount = 0;
  Duration? _lastChangeAt;
  Duration? _lastRaiseAt;

  /// The currently applied power limit in watts.
  int get currentWatts => _currentWatts;

  /// Feeds an observed [fps] sample at monotonic timestamp [now].
  ///
  /// Returns the new target power limit in watts if an adjustment should be
  /// applied, or `null` to hold steady.
  int? feed(double fps, {required Duration now}) {
    if (fps.isNaN || fps.isInfinite || fps <= 0) {
      return null;
    }

    final lastChange = _lastChangeAt;
    if (lastChange != null && now - lastChange < config.settleAfterChange) {
      return null;
    }

    final hardDropLimit = targetFps * config.hardDropThreshold;
    final rampUpLimit = targetFps * config.rampUpThreshold;
    final rampDownLimit = targetFps * config.rampDownThreshold;

    if (fps < hardDropLimit) {
      _stableCount = 0;
      _dropCount++;
      if (_dropCount >= config.rampUpSamples) {
        final next = (_currentWatts + config.hardDropStep).clamp(
          minWatts,
          maxWatts,
        );
        return next > _currentWatts ? next : null;
      }
      return null;
    }

    if (fps < rampUpLimit) {
      _stableCount = 0;
      _dropCount++;
      if (_dropCount >= config.rampUpSamples) {
        final next = (_currentWatts + config.rampUpStep).clamp(
          minWatts,
          maxWatts,
        );
        return next > _currentWatts ? next : null;
      }
      return null;
    }

    if (fps >= rampDownLimit) {
      _dropCount = 0;
      _stableCount++;
      final lastRaise = _lastRaiseAt;
      final cooledDown =
          lastRaise == null || now - lastRaise >= config.cooldownAfterRaise;
      if (_stableCount >= config.rampDownSamples &&
          cooledDown &&
          _currentWatts > minWatts) {
        final next = (_currentWatts - config.rampDownStep).clamp(
          minWatts,
          maxWatts,
        );
        return next < _currentWatts ? next : null;
      }
      return null;
    }

    // Deadband between rampUpThreshold and rampDownThreshold: hold steady.
    _dropCount = 0;
    _stableCount = 0;
    return null;
  }

  /// Records that [watts] was applied to the hardware at [now].
  void recordApplied(
    int watts, {
    required Duration now,
    required bool wasRaise,
  }) {
    _currentWatts = watts.clamp(minWatts, maxWatts);
    _dropCount = 0;
    _stableCount = 0;
    _lastChangeAt = now;
    if (wasRaise) {
      _lastRaiseAt = now;
    }
  }

  /// Clears accumulated sample counters (e.g. on pause/resume) so stale
  /// samples from before an overlay or menu do not trigger false adjustments.
  void resetSamples() {
    _dropCount = 0;
    _stableCount = 0;
  }
}
