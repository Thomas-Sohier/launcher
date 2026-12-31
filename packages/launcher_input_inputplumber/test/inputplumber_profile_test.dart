import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:test/test.dart';

void main() {
  test('null, empty, or whitespace base falls back to minimal valid profile',
      () {
    for (final base in [null, '', '   \n\t\n']) {
      final patched = patchInputPlumberProfile(base);
      expect(patched, contains('version: 1'));
      expect(patched, contains('kind: DeviceProfile'));
      expect(patched, contains('button: Guide'));
      expect(patched, contains('- dbus: ui_guide'));
      expect(patched, contains('button: QuickAccess'));
      expect(patched, contains('- dbus: ui_quick'));
      expect(patchInputPlumberProfile(patched), patched);
    }
  });

  test('replaces flow-style empty mapping: [] cleanly', () {
    const base = '''
version: 1
kind: DeviceProfile
name: Default
mapping: []
''';
    final patched = patchInputPlumberProfile(base);
    expect(patched, isNot(contains('mapping: []')));
    expect(patched, contains('name: Default'));
    expect(patched, contains('button: Guide'));
    expect(patched, contains('- dbus: ui_guide'));
    expect(patched, contains('button: QuickAccess'));
    expect(patched, contains('- dbus: ui_quick'));
    expect(patchInputPlumberProfile(patched), patched);
  });

  test('preserves all existing mappings in default.yaml-style profile', () {
    const base = '''
version: 1
kind: DeviceProfile
name: Default
mapping:
- name: Left Top
  source_event:
    gamepad:
      button: LeftTop
  target_events:
  - gamepad:
      button: LeftPaddle1
- name: Right Top
  source_event:
    gamepad:
      button: RightTop
  target_events:
  - gamepad:
      button: RightPaddle1
- name: Keyboard Button
  source_event:
    gamepad:
      button: Keyboard
  target_events:
  - dbus: ui_osk
- name: Quick Access 2
  source_event:
    gamepad:
      button: QuickAccess2
  target_events:
  - gamepad:
      button: QuickAccess2
- name: Dial Up
  source_event:
    gamepad:
      dial:
        name: RightStick
        direction: clockwise
  target_events:
  - mouse:
      wheel:
        direction: up
''';
    final patched = patchInputPlumberProfile(base);
    expect(patched, contains('button: LeftTop'));
    expect(patched, contains('button: RightTop'));
    expect(patched, contains('button: Keyboard'));
    expect(patched, contains('button: QuickAccess2'));
    expect(patched, contains('dial:'));
    expect(patched, contains('button: Guide'));
    expect(patched, contains('- dbus: ui_guide'));
    expect(patched, contains('button: QuickAccess'));
    expect(patched, contains('- dbus: ui_quick'));
    // Uses the existing 0-space indentation for list items.
    expect(patched, contains('\n- name: Guide\n'));
    expect(patched, contains('\n- name: Quick Access\n'));
    expect(patchInputPlumberProfile(patched), patched);
  });

  test('replaces existing QuickAccess/Guide mappings without duplicating', () {
    const base = '''
version: 1
kind: DeviceProfile
name: Custom
mapping:
  - name: Old Quick Access
    source_event:
      gamepad:
        button: QuickAccess
    target_events:
      - gamepad:
          button: Guide
      - gamepad:
          button: South
  - name: Duplicate Guide
    source_event: { gamepad: { button: "Guide" } }
    target_events:
      - gamepad:
          button: Guide
  - name: Keep Me
    source_event:
      gamepad:
        button: East
    target_events:
      - gamepad:
          button: North
''';
    final patched = patchInputPlumberProfile(base);
    expect(patched, isNot(contains('Old Quick Access')));
    expect(patched, isNot(contains('Duplicate Guide')));
    expect(patched, contains('button: East'));
    expect(
        RegExp(r'button:\s*QuickAccess\b').allMatches(patched), hasLength(1));
    expect(RegExp(r'button:\s*Guide\b').allMatches(patched), hasLength(1));
    expect(RegExp(r'dbus:\s*ui_quick\b').allMatches(patched), hasLength(1));
    expect(RegExp(r'dbus:\s*ui_guide\b').allMatches(patched), hasLength(1));
    expect(patchInputPlumberProfile(patched), patched);
  });

  test('preserves top-level keys after mapping block', () {
    const base = '''
version: 1
kind: DeviceProfile
name: Ordered
mapping:
  - name: South
    source_event:
      gamepad:
        button: South
    target_events:
      - gamepad:
          button: South

target_devices:
  - xb360
''';
    final patched = patchInputPlumberProfile(base);
    final quickIdx = patched.indexOf('dbus: ui_quick');
    final targetIdx = patched.indexOf('target_devices:');
    expect(quickIdx, greaterThan(0));
    expect(targetIdx, greaterThan(quickIdx));
    expect(patched, contains('\n\ntarget_devices:\n  - xb360\n'));
    expect(patchInputPlumberProfile(patched), patched);
  });

  test('appends mapping section when absent from non-empty yaml', () {
    const base = 'version: 1\nkind: DeviceProfile\nname: Minimal\n';
    final patched = patchInputPlumberProfile(base);
    expect(patched, contains('name: Minimal'));
    expect(patched, contains('mapping:'));
    expect(patched, contains('dbus: ui_guide'));
    expect(patched, contains('dbus: ui_quick'));
    expect(patchInputPlumberProfile(patched), patched);
  });

  test('handles CRLF input and keeps idempotency', () {
    const base =
        'version: 1\r\nkind: DeviceProfile\r\nname: Win\r\nmapping: []\r\n';
    final patched = patchInputPlumberProfile(base);
    expect(patched, isNot(contains('\r')));
    expect(patched, contains('dbus: ui_guide'));
    expect(patched, contains('dbus: ui_quick'));
    expect(patchInputPlumberProfile(patched), patched);
  });

  group('paddleMappings', () {
    test('remaps specified paddles while preserving unmapped base entries', () {
      const base = '''
version: 1
kind: DeviceProfile
name: LegionGo
mapping:
  - name: LeftPaddle1
    source_event:
      gamepad:
        button: LeftPaddle1
    target_events:
      - gamepad:
          button: LeftBumper
  - name: RightPaddle1
    source_event:
      gamepad:
        button: RightPaddle1
    target_events:
      - gamepad:
          button: RightBumper
''';
      final mappings = {
        'LeftPaddle1': 'South',
        'RightPaddle2': 'East',
      };
      final patched = patchInputPlumberProfile(base, paddleMappings: mappings);
      // Overridden paddle replaced without duplication.
      expect(
        RegExp(r'button:\s*LeftPaddle1\b').allMatches(patched),
        hasLength(1),
      );
      expect(patched, isNot(contains('button: LeftBumper')));
      expect(patched, contains('button: South'));
      // Unmapped paddle preserved from base YAML.
      expect(patched, contains('button: RightPaddle1'));
      expect(patched, contains('button: RightBumper'));
      // Newly added paddle appended.
      expect(patched, contains('button: RightPaddle2'));
      expect(patched, contains('button: East'));
      // Forced Guide/QuickAccess rules remain present.
      expect(patched, contains('- dbus: ui_guide'));
      expect(patched, contains('- dbus: ui_quick'));
      // Idempotent.
      expect(
        patchInputPlumberProfile(patched, paddleMappings: mappings),
        patched,
      );
    });

    test('writes paddle mappings into minimal profile when base is empty', () {
      final patched = patchInputPlumberProfile(
        null,
        paddleMappings: {'RightPaddle3': 'North'},
      );
      expect(patched, contains('button: RightPaddle3'));
      expect(patched, contains('button: North'));
      expect(patched, contains('- dbus: ui_guide'));
      expect(patched, contains('- dbus: ui_quick'));
    });

    test('rejects empty target or source button names', () {
      expect(
        () => patchInputPlumberProfile(
          null,
          paddleMappings: {'LeftPaddle1': '   '},
        ),
        throwsArgumentError,
      );
      expect(
        () => patchInputPlumberProfile(
          null,
          paddleMappings: {'': 'South'},
        ),
        throwsArgumentError,
      );
    });
  });

  group('gyroFallback', () {
    test('injects mouse fallback mapping and is idempotent', () {
      const base = '''
version: 1
kind: DeviceProfile
name: LegionGo
mapping:
  - name: Left Top
    source_event:
      gamepad:
        button: LeftTop
    target_events:
      - gamepad:
          button: LeftPaddle1
''';
      const fallback = InputPlumberGyroFallback(
        mode: 'mouse',
        sensitivity: 1.25,
        invertY: true,
      );
      final patched = patchInputPlumberProfile(base, gyroFallback: fallback);
      expect(patched, contains('button: LeftTop'));
      expect(patched, contains('- name: Gyro Fallback (Mouse)'));
      expect(patched, contains('name: Gyro1'));
      expect(patched, contains('speed_pps: 1000'));
      expect(patched, isNot(contains('options:')));
      expect(patched, isNot(contains('invert_y:')));
      expect(
        patchInputPlumberProfile(patched, gyroFallback: fallback),
        patched,
      );
    });

    test('injects right_stick fallback using schema-valid AxisEvent', () {
      const fallback = InputPlumberGyroFallback(
        mode: 'right_stick',
        activation: 'always',
        sensitivity: 0.75,
      );
      final patched = patchInputPlumberProfile(null, gyroFallback: fallback);
      expect(patched, contains('- name: Gyro Fallback (Right Stick)'));
      expect(patched, contains('name: Gyro1'));
      expect(patched, isNot(contains('options:')));
      expect(patched, contains('name: RightStick'));
      expect(patched, isNot(contains('speed:')));
      expect(patched, isNot(contains('invert_y:')));
      expect(
        patchInputPlumberProfile(patched, gyroFallback: fallback),
        patched,
      );
    });

    test('removes existing gyro fallback entry when gyroFallback is null', () {
      const withFallback = InputPlumberGyroFallback(
        mode: 'mouse',
        activation: 'LeftBumper',
      );
      final patched = patchInputPlumberProfile(
        null,
        gyroFallback: withFallback,
      );
      expect(patched, contains('Gyro Fallback (Mouse)'));
      final cleared = patchInputPlumberProfile(patched);
      expect(cleared, isNot(contains('Gyro Fallback')));
      expect(cleared, contains('dbus: ui_guide'));
      expect(cleared, contains('dbus: ui_quick'));
    });

    test('replaces previous gyro fallback entry when switching mode', () {
      final mouse = patchInputPlumberProfile(
        null,
        gyroFallback: const InputPlumberGyroFallback(mode: 'mouse'),
      );
      final stick = patchInputPlumberProfile(
        mouse,
        gyroFallback: const InputPlumberGyroFallback(
          mode: 'right_stick',
          activation: 'LeftPaddle1',
        ),
      );
      expect(stick, isNot(contains('Gyro Fallback (Mouse)')));
      expect(
        RegExp(r'Gyro Fallback').allMatches(stick),
        hasLength(1),
      );
      expect(stick, contains('Gyro Fallback (Right Stick)'));
      expect(stick, contains('name: RightStick'));
    });

    test('rejects invalid mode, activation, or sensitivity', () {
      expect(
        () => patchInputPlumberProfile(
          null,
          gyroFallback: const InputPlumberGyroFallback(mode: 'invalid'),
        ),
        throwsArgumentError,
      );
      expect(
        () => patchInputPlumberProfile(
          null,
          gyroFallback: const InputPlumberGyroFallback(
            mode: 'mouse',
            activation: 'invalid',
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => patchInputPlumberProfile(
          null,
          gyroFallback: const InputPlumberGyroFallback(
            mode: 'mouse',
            sensitivity: 0,
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('keyboardNav', () {
    test(
      'emits all 10 mappings, strips conflicting buttons, keeps Guide/QuickAccess, and is idempotent',
      () {
        const base = '''
version: 1
kind: DeviceProfile
name: LegionGo
mapping:
  - name: Keep LeftTop
    source_event:
      gamepad:
        button: LeftTop
    target_events:
      - gamepad:
          button: LeftPaddle1
  - name: Old DPadUp
    source_event:
      gamepad:
        button: DPadUp
    target_events:
      - gamepad:
          button: DPadUp
  - name: Old South
    source_event: { gamepad: { button: South } }
    target_events:
      - gamepad:
          button: South
  - name: Old East
    source_event:
      gamepad:
        button: East
    target_events:
      - gamepad:
          button: East
''';
        final patched = patchInputPlumberProfile(base, keyboardNav: true);

        // Unrelated base mapping and managed D-Bus mappings preserved.
        expect(patched, contains('button: LeftTop'));
        expect(patched, contains('button: Guide'));
        expect(patched, contains('- dbus: ui_guide'));
        expect(patched, contains('button: QuickAccess'));
        expect(patched, contains('- dbus: ui_quick'));

        // Conflicting base mappings stripped (no duplicates).
        expect(patched, isNot(contains('Old DPadUp')));
        expect(patched, isNot(contains('Old South')));
        expect(patched, isNot(contains('Old East')));
        expect(RegExp(r'button:\s*DPadUp\b').allMatches(patched), hasLength(1));
        expect(RegExp(r'button:\s*South\b').allMatches(patched), hasLength(1));
        expect(RegExp(r'button:\s*East\b').allMatches(patched), hasLength(1));

        // Exact 10 Keyboard Nav entries emitted.
        for (final expected in const [
          '- name: $keyboardNavEntryPrefix DPadUp',
          '- name: $keyboardNavEntryPrefix DPadDown',
          '- name: $keyboardNavEntryPrefix DPadLeft',
          '- name: $keyboardNavEntryPrefix DPadRight',
          '- name: $keyboardNavEntryPrefix South',
          '- name: $keyboardNavEntryPrefix East',
          '- name: $keyboardNavEntryPrefix LeftStick Up',
          '- name: $keyboardNavEntryPrefix LeftStick Down',
          '- name: $keyboardNavEntryPrefix LeftStick Left',
          '- name: $keyboardNavEntryPrefix LeftStick Right',
          '- keyboard: KeyUp',
          '- keyboard: KeyDown',
          '- keyboard: KeyLeft',
          '- keyboard: KeyRight',
          '- keyboard: KeyEnter',
          '- keyboard: KeyEsc',
          'name: LeftStick',
          'direction: up',
          'direction: down',
          'direction: left',
          'direction: right',
          'deadzone: 0.35',
        ]) {
          expect(patched, contains(expected));
        }

        // Idempotent when re-patched with keyboardNav: true.
        expect(
          patchInputPlumberProfile(patched, keyboardNav: true),
          patched,
        );
      },
    );

    test(
      'strips existing LeftStick axis mappings while preserving RightStick and dials',
      () {
        const base = '''
version: 1
kind: DeviceProfile
name: LegionGo
mapping:
  - name: Old Left Stick Block
    source_event:
      gamepad:
        axis:
          name: LeftStick
    target_events:
      - gamepad:
          axis:
            name: LeftStick
  - name: Old Left Stick Flow Axis
    source_event:
      gamepad:
        axis: { name: LeftStick, direction: up }
    target_events:
      - keyboard: KeyW
  - name: Old Left Stick Flow Source
    source_event: { gamepad: { axis: { name: "LeftStick" } } }
    target_events:
      - keyboard: KeyS
  - name: Keep Right Stick
    source_event:
      gamepad:
        axis:
          name: RightStick
    target_events:
      - gamepad:
          axis:
            name: RightStick
  - name: Keep Left Dial
    source_event:
      gamepad:
        dial:
          name: LeftStick
          direction: clockwise
    target_events:
      - mouse:
          wheel:
            direction: up
''';
        final patched = patchInputPlumberProfile(base, keyboardNav: true);
        expect(patched, isNot(contains('Old Left Stick Block')));
        expect(patched, isNot(contains('Old Left Stick Flow Axis')));
        expect(patched, isNot(contains('Old Left Stick Flow Source')));
        expect(patched, contains('Keep Right Stick'));
        expect(patched, contains('Keep Left Dial'));
        expect(
          RegExp(r'- name: Keyboard Nav LeftStick ').allMatches(patched),
          hasLength(4),
        );
        expect(patchInputPlumberProfile(patched, keyboardNav: true), patched);
      },
    );

    test('strips Keyboard Nav entries cleanly when disabled', () {
      final enabled = patchInputPlumberProfile(
        null,
        paddleMappings: const {'LeftPaddle1': 'North'},
        gyroFallback: const InputPlumberGyroFallback(mode: 'mouse'),
        keyboardNav: true,
      );
      expect(enabled, contains(keyboardNavEntryPrefix));

      final disabled = patchInputPlumberProfile(
        enabled,
        paddleMappings: const {'LeftPaddle1': 'North'},
        gyroFallback: const InputPlumberGyroFallback(mode: 'mouse'),
      );
      expect(disabled, isNot(contains(keyboardNavEntryPrefix)));
      expect(disabled, isNot(contains('keyboard: KeyUp')));
      expect(disabled, isNot(contains('deadzone: 0.35')));
      expect(disabled, contains('dbus: ui_guide'));
      expect(disabled, contains('dbus: ui_quick'));
      expect(disabled, contains('button: LeftPaddle1'));
      expect(disabled, contains('Gyro Fallback (Mouse)'));
      expect(
        patchInputPlumberProfile(
          disabled,
          paddleMappings: const {'LeftPaddle1': 'North'},
          gyroFallback: const InputPlumberGyroFallback(mode: 'mouse'),
        ),
        disabled,
      );
    });
  });
}
