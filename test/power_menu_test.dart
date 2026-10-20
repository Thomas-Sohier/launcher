import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/power/application/linux_power.dart';
import 'package:switch_launcher/src/features/power/application/macos_power.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/application/windows_power.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

void main() {
  group('PowerMenuNotifier', () {
    test('opens on sleep and wraps in both directions', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final menu = container.read(powerMenuProvider.notifier);

      expect(container.read(powerMenuProvider), isNull);
      menu.show();
      expect(container.read(powerMenuProvider), PowerAction.sleep);

      menu.move(-1);
      expect(container.read(powerMenuProvider), PowerAction.powerOff);
      menu.move(1);
      expect(container.read(powerMenuProvider), PowerAction.sleep);
      menu.move(1);
      menu.move(1);
      expect(container.read(powerMenuProvider), PowerAction.powerOff);

      menu.hide();
      expect(container.read(powerMenuProvider), isNull);
    });

    test('moving a closed menu does nothing', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(powerMenuProvider.notifier).move(1);
      expect(container.read(powerMenuProvider), isNull);
    });
  });

  group('Platform backends', () {
    test('Linux asks logind through systemctl', () {
      final power = LinuxPower();
      expect(power.commandFor(PowerAction.sleep), [
        'systemctl',
        'suspend',
        '--no-ask-password',
        '--no-block',
      ]);
      expect(power.commandFor(PowerAction.restart).take(2), [
        'systemctl',
        'reboot',
      ]);
      expect(power.commandFor(PowerAction.powerOff).take(2), [
        'systemctl',
        'poweroff',
      ]);
    });

    test('Windows uses the shipped shutdown and powrprof tools', () {
      final power = WindowsPower();
      expect(power.commandFor(PowerAction.sleep).first, 'rundll32.exe');
      expect(power.commandFor(PowerAction.restart), [
        'shutdown.exe',
        '/r',
        '/t',
        '0',
      ]);
      expect(power.commandFor(PowerAction.powerOff), [
        'shutdown.exe',
        '/s',
        '/t',
        '0',
      ]);
    });

    test('macOS uses pmset and System Events', () {
      final power = MacOsPower();
      expect(power.commandFor(PowerAction.sleep), ['pmset', 'sleepnow']);
      expect(power.commandFor(PowerAction.restart).first, 'osascript');
      expect(
        power.commandFor(PowerAction.powerOff).last,
        contains('shut down'),
      );
    });

    test('an unimplemented platform fails with a readable message', () async {
      await expectLater(
        const UnsupportedPower().execute(PowerAction.sleep),
        throwsA(
          isA<PowerExecutionException>().having(
            (error) => error.message,
            'message',
            contains('not implemented'),
          ),
        ),
      );
    });

    // Shared by every CommandPower backend, exercised through Linux.
    test('runs the command and surfaces a refusal', () async {
      final calls = <List<String>>[];
      Future<ProcessResult> ok(String exe, List<String> args) async {
        calls.add([exe, ...args]);
        return ProcessResult(1, 0, '', '');
      }

      await LinuxPower(runner: ok).execute(PowerAction.sleep);
      expect(calls.single.first, 'systemctl');
      expect(calls.single, contains('suspend'));

      Future<ProcessResult> refused(String exe, List<String> args) async =>
          ProcessResult(1, 1, '', 'Call to Suspend failed: Access denied');

      await expectLater(
        LinuxPower(runner: refused).execute(PowerAction.powerOff),
        throwsA(
          isA<PowerExecutionException>().having(
            (error) => error.message,
            'message',
            contains('Access denied'),
          ),
        ),
      );
    });
  });

  testWidgets('menu lists the three actions with button hints', (tester) async {
    await tester.pumpWidget(_menu());

    expect(find.text('Power options'), findsOneWidget);
    expect(find.text('Sleep'), findsOneWidget);
    expect(find.text('Restart'), findsOneWidget);
    expect(find.text('Power off'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
  });

  testWidgets('menu renders nothing while closed', (tester) async {
    await tester.pumpWidget(_menu(selected: null));

    expect(find.text('Power options'), findsNothing);
  });
}

Widget _menu({PowerAction? selected = PowerAction.sleep}) => MaterialApp(
  theme: LauncherTheme(accent: Colors.cyan).material,
  home: ProviderScope(
    overrides: [
      settingsProvider.overrideWithValue(const Settings(showClock: false)),
      powerMenuProvider.overrideWith(() => _PowerPreview(selected)),
    ],
    child: const PowerMenu(),
  ),
);

class _PowerPreview extends PowerMenuNotifier {
  _PowerPreview(this.initial);

  final PowerAction? initial;

  @override
  PowerAction? build() => initial;
}
