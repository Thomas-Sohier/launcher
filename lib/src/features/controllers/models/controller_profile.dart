// Per-game and global virtual controller profiles (gamepad target + back-paddle
// remappings).

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';

/// How the controller's gyroscope should be handled.
enum GyroMode {
  /// Gyro disabled (no fallback mapping injected).
  off,

  /// Native gyro exposed directly to games that support it (e.g. DualSense).
  native,

  /// Fallback: map gyro motion to relative mouse movement.
  asMouse,

  /// Fallback: map gyro motion to right analog stick deflection.
  asRightStick,
}

/// When gyro fallback mapping is active.
enum GyroActivation { always, holdL2, holdL1, holdPaddle, toggle }

/// Gyroscope configuration for fallback mapping (mouse / right stick) or
/// explicit native / off selection.
@immutable
class GyroConfig {
  const GyroConfig({
    this.mode = GyroMode.off,
    this.activation = GyroActivation.holdL2,
    this.sensitivityPercent = 100,
    this.invertY = false,
  }) : assert(
         sensitivityPercent >= minSensitivity &&
             sensitivityPercent <= maxSensitivity,
         'sensitivityPercent must be between $minSensitivity and $maxSensitivity',
       );

  static const int minSensitivity = 25;
  static const int maxSensitivity = 200;
  static const List<int> sensitivityChoices = [50, 75, 100, 125, 150, 175, 200];

  static const off = GyroConfig();

  final GyroMode mode;
  final GyroActivation activation;
  final int sensitivityPercent;
  final bool invertY;

  bool get isFallback =>
      mode == GyroMode.asMouse || mode == GyroMode.asRightStick;

  GyroConfig copyWith({
    GyroMode? mode,
    GyroActivation? activation,
    int? sensitivityPercent,
    bool? invertY,
  }) => GyroConfig(
    mode: mode ?? this.mode,
    activation: activation ?? this.activation,
    sensitivityPercent: (sensitivityPercent ?? this.sensitivityPercent).clamp(
      minSensitivity,
      maxSensitivity,
    ),
    invertY: invertY ?? this.invertY,
  );

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'activation': activation.name,
    'sensitivityPercent': sensitivityPercent,
    'invertY': invertY,
  };

  factory GyroConfig.fromJson(Object? raw) {
    if (raw is! Map) return off;
    final rawMode = raw['mode'];
    var mode = GyroMode.off;
    if (rawMode is String) {
      for (final value in GyroMode.values) {
        if (value.name == rawMode) {
          mode = value;
          break;
        }
      }
    }
    final rawActivation = raw['activation'];
    var activation = GyroActivation.holdL2;
    if (rawActivation is String) {
      for (final value in GyroActivation.values) {
        if (value.name == rawActivation) {
          activation = value;
          break;
        }
      }
    }
    final rawSensitivity = raw['sensitivityPercent'];
    final sensitivity = rawSensitivity is num
        ? rawSensitivity.round().clamp(minSensitivity, maxSensitivity)
        : 100;
    final rawInvertY = raw['invertY'];
    final invertY = rawInvertY is bool && rawInvertY;
    return GyroConfig(
      mode: mode,
      activation: activation,
      sensitivityPercent: sensitivity,
      invertY: invertY,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GyroConfig &&
      other.mode == mode &&
      other.activation == activation &&
      other.sensitivityPercent == sensitivityPercent &&
      other.invertY == invertY;

  @override
  int get hashCode =>
      Object.hash(mode, activation, sensitivityPercent, invertY);
}

/// Virtual controller overrides applied globally or for a single game.
///
/// A `null` [targetGamepad], [gyro], or [keyboardNav] inherits from the layer
/// below (game -> global -> defaults). [paddleMappings] entries override
/// matching paddles from the layer below.
@immutable
class ControllerProfile {
  const ControllerProfile._({
    this.targetGamepad,
    required this.paddleMappings,
    this.gyro,
    this.keyboardNav,
  });

  factory ControllerProfile({
    GamepadTarget? targetGamepad,
    Map<String, String> paddleMappings = const {},
    GyroConfig? gyro,
    bool? keyboardNav,
  }) => ControllerProfile._(
    targetGamepad: targetGamepad,
    paddleMappings: Map.unmodifiable(paddleMappings),
    gyro: gyro,
    keyboardNav: keyboardNav,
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

  /// Gyroscope override, or `null` to inherit.
  final GyroConfig? gyro;

  /// Keyboard navigation profile override (D-pad & left stick -> arrow keys,
  /// A -> Enter, B -> Escape), or `null` to inherit.
  final bool? keyboardNav;

  bool get isEmpty =>
      targetGamepad == null &&
      paddleMappings.isEmpty &&
      gyro == null &&
      keyboardNav == null;

  /// The gyro in force with this profile over [base]; off when neither sets
  /// one.
  GyroConfig gyroOver(ControllerProfile base) =>
      gyro ?? base.gyro ?? GyroConfig.off;

  /// Whether keyboard navigation is enabled with this profile over [base];
  /// `false` when neither sets it.
  bool keyboardNavOver(ControllerProfile base) =>
      keyboardNav ?? base.keyboardNav ?? false;

  /// Merges this profile over [base]: explicit fields here win, others inherit.
  ControllerProfile over(ControllerProfile base) => ControllerProfile(
    targetGamepad: targetGamepad ?? base.targetGamepad,
    paddleMappings: {...base.paddleMappings, ...paddleMappings},
    gyro: gyro ?? base.gyro,
    keyboardNav: keyboardNav ?? base.keyboardNav,
  );

  ControllerProfile withTarget(GamepadTarget? target) => ControllerProfile(
    targetGamepad: target,
    paddleMappings: paddleMappings,
    gyro: gyro,
    keyboardNav: keyboardNav,
  );

  ControllerProfile withGyro(GyroConfig? gyro) => ControllerProfile(
    targetGamepad: targetGamepad,
    paddleMappings: paddleMappings,
    gyro: gyro,
    keyboardNav: keyboardNav,
  );

  // ignore: avoid_positional_boolean_parameters
  ControllerProfile withKeyboardNav(bool? value) => ControllerProfile(
    targetGamepad: targetGamepad,
    paddleMappings: paddleMappings,
    gyro: gyro,
    keyboardNav: value,
  );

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
      gyro: gyro,
      keyboardNav: keyboardNav,
    );
  }

  Map<String, Object?> toJson() => {
    if (targetGamepad != null) 'targetGamepad': targetGamepad!.name,
    if (paddleMappings.isNotEmpty) 'paddleMappings': paddleMappings,
    if (gyro != null) 'gyro': gyro!.toJson(),
    if (keyboardNav != null) 'keyboardNav': keyboardNav,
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
    final rawGyro = raw['gyro'];
    final gyro = rawGyro is Map ? GyroConfig.fromJson(rawGyro) : null;
    final rawKeyboardNav = raw['keyboardNav'];
    final keyboardNav = rawKeyboardNav is bool ? rawKeyboardNav : null;
    if (target == null &&
        paddles.isEmpty &&
        gyro == null &&
        keyboardNav == null) {
      return empty;
    }
    return ControllerProfile(
      targetGamepad: target,
      paddleMappings: paddles,
      gyro: gyro,
      keyboardNav: keyboardNav,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ControllerProfile &&
      other.targetGamepad == targetGamepad &&
      other.gyro == gyro &&
      other.keyboardNav == keyboardNav &&
      mapEquals(other.paddleMappings, paddleMappings);

  @override
  int get hashCode => Object.hash(
    targetGamepad,
    gyro,
    keyboardNav,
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

  /// What [appId] sets itself; the default profile when null.
  ControllerProfile of(String? appId) => appId == null ? global : forApp(appId);

  GyroConfig gyroFor(String? appId) => of(appId).gyroOver(global);

  bool keyboardNavFor(String? appId) => of(appId).keyboardNavOver(global);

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
