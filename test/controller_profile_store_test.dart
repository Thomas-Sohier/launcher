import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_store.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';

void main() {
  group('ControllerProfile model', () {
    test('JSON round-trip preserves targetGamepad and paddleMappings', () {
      final profiles = ControllerProfiles(
        global: ControllerProfile(
          targetGamepad: GamepadTarget.ds5,
          paddleMappings: const {'LeftPaddle1': 'L3', 'RightPaddle1': 'R3'},
        ),
        apps: {
          'steam:123': ControllerProfile(
            targetGamepad: GamepadTarget.xb360,
            paddleMappings: const {'LeftPaddle1': 'A', 'LeftPaddle2': 'B'},
          ),
          'local:foo': ControllerProfile(
            paddleMappings: const {'RightPaddle2': 'X'},
          ),
        },
      );

      final decoded = ControllerProfiles.fromJson(profiles.toJson());
      expect(decoded, profiles);
      expect(decoded.hashCode, profiles.hashCode);
    });

    test('effectiveFor inherits default -> global -> game', () {
      final profiles = ControllerProfiles(
        global: ControllerProfile(
          paddleMappings: const {'LeftPaddle1': 'L3', 'RightPaddle1': 'R3'},
        ),
        apps: {
          'game1': ControllerProfile(
            targetGamepad: GamepadTarget.ds5,
            paddleMappings: const {'LeftPaddle1': 'A'},
          ),
          'game2': ControllerProfile(
            paddleMappings: const {'LeftPaddle2': 'B'},
          ),
        },
      );

      final unknown = profiles.effectiveFor(
        'unknown',
        defaultTarget: GamepadTarget.xb360,
      );
      expect(unknown.targetGamepad, GamepadTarget.xb360);
      expect(unknown.paddleMappings, {
        'LeftPaddle1': 'L3',
        'RightPaddle1': 'R3',
      });

      final game1 = profiles.effectiveFor(
        'game1',
        defaultTarget: GamepadTarget.xb360,
      );
      expect(game1.targetGamepad, GamepadTarget.ds5);
      expect(game1.paddleMappings, {'LeftPaddle1': 'A', 'RightPaddle1': 'R3'});

      final game2 = profiles.effectiveFor(
        'game2',
        defaultTarget: GamepadTarget.ds5,
      );
      expect(game2.targetGamepad, GamepadTarget.ds5);
      expect(game2.paddleMappings, {
        'LeftPaddle1': 'L3',
        'LeftPaddle2': 'B',
        'RightPaddle1': 'R3',
      });
    });

    test('withPaddle removes mapping on null or empty', () {
      final initial = ControllerProfile(
        targetGamepad: GamepadTarget.ds5,
        paddleMappings: const {'LeftPaddle1': 'L3', 'RightPaddle1': 'R3'},
      );
      final removedNull = initial.withPaddle('LeftPaddle1', null);
      expect(removedNull.paddleMappings, {'RightPaddle1': 'R3'});

      final removedEmpty = removedNull.withPaddle('RightPaddle1', '');
      expect(removedEmpty.paddleMappings, isEmpty);
      expect(removedEmpty.targetGamepad, GamepadTarget.ds5);
      expect(removedEmpty.isEmpty, isFalse);

      final cleared = removedEmpty.withTarget(null);
      expect(cleared.isEmpty, isTrue);
    });

    test(
      'withApp removes empty profile and paddleMappings is unmodifiable',
      () {
        final profile = ControllerProfile(
          paddleMappings: const {'LeftPaddle1': 'A'},
        );
        expect(
          () => profile.paddleMappings['LeftPaddle2'] = 'B',
          throwsUnsupportedError,
        );

        final profiles = ControllerProfiles(apps: {'g1': profile});
        expect(profiles.withApp('g1', ControllerProfile.empty).apps, isEmpty);
        expect(profiles.withoutApp('g1').apps, isEmpty);
      },
    );

    test('fromJson ignores invalid target and empty entries', () {
      final parsed = ControllerProfiles.fromJson(const {
        'global': {
          'targetGamepad': 'invalid',
          'paddleMappings': {'LeftPaddle1': '', '': 'A', 'RightPaddle1': 'Y'},
        },
        'apps': {'empty': <String, Object?>{}, 'bad': 'not-a-map'},
      });
      expect(parsed.global.targetGamepad, isNull);
      expect(parsed.global.paddleMappings, {'RightPaddle1': 'Y'});
      expect(parsed.apps, isEmpty);
    });
  });

  group('FileControllerProfileStore', () {
    test('returns empty on missing file and round-trips writes', () async {
      final dir = await Directory.systemTemp.createTemp('ctrl_prof_store_');
      addTearDown(() => dir.delete(recursive: true));
      final store = FileControllerProfileStore(
        path: p.join(dir.path, 'nested', 'controller_profiles.json'),
      );

      expect(await store.read(), ControllerProfiles.empty);

      final profiles = ControllerProfiles(
        global: ControllerProfile(
          targetGamepad: GamepadTarget.ds5,
          paddleMappings: const {'LeftPaddle1': 'L3'},
        ),
        apps: {
          'game:1': ControllerProfile(
            targetGamepad: GamepadTarget.xb360,
            paddleMappings: const {'RightPaddle3': 'RB'},
          ),
        },
      );
      await store.write(profiles);
      expect(await store.read(), profiles);
    });

    test('returns empty on corrupt JSON file', () async {
      final dir = await Directory.systemTemp.createTemp('ctrl_prof_corrupt_');
      addTearDown(() => dir.delete(recursive: true));
      final filePath = p.join(dir.path, 'controller_profiles.json');
      await File(filePath).writeAsString('{not valid json');

      final store = FileControllerProfileStore(path: filePath);
      expect(await store.read(), ControllerProfiles.empty);
    });
  });
}
