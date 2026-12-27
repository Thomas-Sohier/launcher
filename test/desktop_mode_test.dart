// The dock's Desktop button: shown only where steamos-manager can switch
// sessions and the setting keeps it; its failures arrive typed.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/desktop_mode_port.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/linux_desktop_mode.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/dock_action.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/desktop_mode_providers.dart';

class _FakeSessionManager implements SessionManagerSource {
  _FakeSessionManager({this.fails = false});

  final bool fails;
  int switched = 0;

  @override
  Future<bool> hasSessionManagement() async {
    if (fails) throw StateError('bus gone');
    return true;
  }

  @override
  Future<void> switchToDesktopMode() async {
    if (fails) throw StateError('org.freedesktop.DBus.Error.ServiceUnknown');
    switched++;
  }
}

class _Desktop implements DesktopModePort {
  const _Desktop({required this.available});
  final bool available;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> switchToDesktop() async {}
}

Future<List<DockAction>> _dock({
  required bool available,
  required bool shown,
}) async {
  final container = ProviderContainer(
    overrides: [
      desktopModePortProvider.overrideWithValue(_Desktop(available: available)),
      settingsProvider.overrideWithValue(
        Settings(home: HomeSettings(showDesktopButton: shown)),
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(desktopModeAvailableProvider.future);
  return container.read(dockProvider);
}

void main() {
  group('LinuxDesktopMode', () {
    test('switches through steamos-manager', () async {
      final source = _FakeSessionManager();
      final desktop = LinuxDesktopMode(source: source);

      expect(await desktop.isAvailable(), isTrue);
      await desktop.switchToDesktop();
      expect(source.switched, 1);
    });

    test('a missing service is unavailable, and fails typed', () async {
      final desktop = LinuxDesktopMode(
        source: _FakeSessionManager(fails: true),
      );

      expect(await desktop.isAvailable(), isFalse);
      await expectLater(
        desktop.switchToDesktop(),
        throwsA(isA<DesktopModeException>()),
      );
    });
  });

  group('dock', () {
    test('has the Desktop button before Power when a session exists', () async {
      expect(await _dock(available: true, shown: true), [
        DockAction.library,
        DockAction.controllers,
        DockAction.settings,
        DockAction.quickMenu,
        DockAction.desktop,
        DockAction.power,
      ]);
    });

    test('hides it without a session manager or when turned off', () async {
      expect(await _dock(available: false, shown: true), kDefaultDock);
      expect(await _dock(available: true, shown: false), kDefaultDock);
    });
  });

  test('show_desktop_button round-trips, default true', () {
    expect(const Settings().home.showDesktopButton, isTrue);
    const off = Settings(home: HomeSettings(showDesktopButton: false));
    expect(off.home.showDesktopButton, isFalse);
    expect(off == const Settings(), isFalse);
  });
}
