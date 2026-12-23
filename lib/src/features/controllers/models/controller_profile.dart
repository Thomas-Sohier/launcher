// Per-game and global virtual controller profiles (gamepad target + back-paddle
// remappings).

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';

/// Virtual controller overrides applied globally or for a single game.
///
/// A `null` [targetGamepad] inherits from the layer below (game -> global ->
/// settings default). [paddleMappings] entries override matching paddles from
/// the layer below.
@immutable
class ControllerProfile {
  const ControllerProfile._({this.targetGamepad, required this.paddleMappings});

  factory ControllerProfile({
    GamepadTarget? targetGamepad,
    Map<String, String> paddleMappings = const {},
  }) => ControllerProfile._(
    targetGamepad: targetGamepad,
    paddleMappings: Map.unmodifiable(paddleMappings),
  );

  static const empty = ControllerProfile._(paddleMappings: {});

  /// Hardware back-paddle names exposed by InputPlumber on Legion Go / similar
  /// handhelds.
  static const paddleButtons = <String>[
    'LeftPaddle1',
    'LeftPaddle2',
    'RightPaddle1',
    'RightPaddle2',
    'RightPaddle3',
  ];

  /// Standard gamepad buttons offered as back-paddle targets.
  static const targetButtonChoices = <String>[
    'L3',
    'R3',
    'A',
    'B',
    'X',
    'Y',
    'LB',
    'RB',
  ];

  /// Virtual gamepad target override, or `null` to inherit.
  final GamepadTarget? targetGamepad;

  /// Back-paddle remappings (paddle name -> target button name).
  final Map<String, String> paddleMappings;

  bool get isEmpty => targetGamepad == null && paddleMappings.isEmpty;

  /// Merges this profile over [base]: explicit fields here win, others inherit.
  ControllerProfile over(ControllerProfile base) => ControllerProfile(
    targetGamepad: targetGamepad ?? base.targetGamepad,
    paddleMappings: {...base.paddleMappings, ...paddleMappings},
  );

  ControllerProfile withTarget(GamepadTarget? target) =>
      ControllerProfile(targetGamepad: target, paddleMappings: paddleMappings);

  /// Sets [paddle] to [target], or removes the mapping when [target] is null
  /// or empty.
  ControllerProfile withPaddle(String paddle, String? target) {
    final next = Map<String, String>.of(paddleMappings);
    if (target == null || target.isEmpty) {
      next.remove(paddle);
    } else {
      next[paddle] = target;
    }
    return ControllerProfile(
      targetGamepad: targetGamepad,
      paddleMappings: next,
    );
  }

  Map<String, Object?> toJson() => {
    if (targetGamepad != null) 'targetGamepad': targetGamepad!.name,
    if (paddleMappings.isNotEmpty) 'paddleMappings': paddleMappings,
  };

  factory ControllerProfile.fromJson(Object? raw) {
    if (raw is! Map) return empty;
    final rawTarget = raw['targetGamepad'];
    GamepadTarget? target;
    if (rawTarget is String) {
      for (final value in GamepadTarget.values) {
        if (value.name == rawTarget) {
          target = value;
          break;
        }
      }
    }
    final rawPaddles = raw['paddleMappings'];
    final paddles = <String, String>{};
    if (rawPaddles is Map) {
      for (final entry in rawPaddles.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String &&
            key.isNotEmpty &&
            value is String &&
            value.isNotEmpty) {
          paddles[key] = value;
        }
      }
    }
    if (target == null && paddles.isEmpty) return empty;
    return ControllerProfile(targetGamepad: target, paddleMappings: paddles);
  }

  @override
  bool operator ==(Object other) =>
      other is ControllerProfile &&
      other.targetGamepad == targetGamepad &&
      mapEquals(other.paddleMappings, paddleMappings);

  @override
  int get hashCode => Object.hash(
    targetGamepad,
    Object.hashAllUnordered(
      paddleMappings.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

/// Global and per-game controller profiles stored together.
@immutable
class ControllerProfiles {
  const ControllerProfiles._({required this.global, required this.apps});

  factory ControllerProfiles({
    ControllerProfile global = ControllerProfile.empty,
    Map<String, ControllerProfile> apps = const {},
  }) => ControllerProfiles._(
    global: global,
    apps: Map.unmodifiable({
      for (final entry in apps.entries)
        if (!entry.value.isEmpty) entry.key: entry.value,
    }),
  );

  static const empty = ControllerProfiles._(
    global: ControllerProfile.empty,
    apps: {},
  );

  final ControllerProfile global;
  final Map<String, ControllerProfile> apps;

  ControllerProfile forApp(String appId) =>
      apps[appId] ?? ControllerProfile.empty;

  /// Resolves the effective profile for [appId]: game over global, falling back
  /// to [defaultTarget] when neither specifies a virtual gamepad target.
  ControllerProfile effectiveFor(
    String appId, {
    required GamepadTarget defaultTarget,
  }) {
    final merged = forApp(appId).over(global);
    return merged.targetGamepad == null
        ? merged.withTarget(defaultTarget)
        : merged;
  }

  ControllerProfiles withGlobal(ControllerProfile profile) =>
      ControllerProfiles(global: profile, apps: apps);

  ControllerProfiles withApp(String appId, ControllerProfile profile) {
    final next = Map<String, ControllerProfile>.of(apps);
    if (profile.isEmpty) {
      next.remove(appId);
    } else {
      next[appId] = profile;
    }
    return ControllerProfiles(global: global, apps: next);
  }

  ControllerProfiles withoutApp(String appId) {
    if (!apps.containsKey(appId)) return this;
    final next = Map<String, ControllerProfile>.of(apps)..remove(appId);
    return ControllerProfiles(global: global, apps: next);
  }

  Map<String, Object?> toJson() => {
    if (!global.isEmpty) 'global': global.toJson(),
    if (apps.isNotEmpty)
      'apps': {
        for (final entry in apps.entries)
          if (!entry.value.isEmpty) entry.key: entry.value.toJson(),
      },
  };

  factory ControllerProfiles.fromJson(Object? raw) {
    if (raw is! Map) return empty;
    final global = ControllerProfile.fromJson(raw['global']);
    final rawApps = raw['apps'];
    final apps = <String, ControllerProfile>{};
    if (rawApps is Map) {
      for (final entry in rawApps.entries) {
        final key = entry.key;
        if (key is String && key.isNotEmpty) {
          final profile = ControllerProfile.fromJson(entry.value);
          if (!profile.isEmpty) apps[key] = profile;
        }
      }
    }
    if (global.isEmpty && apps.isEmpty) return empty;
    return ControllerProfiles(global: global, apps: apps);
  }

  @override
  bool operator ==(Object other) =>
      other is ControllerProfiles &&
      other.global == global &&
      mapEquals(other.apps, apps);

  @override
  int get hashCode => Object.hash(
    global,
    Object.hashAllUnordered(
      apps.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}
