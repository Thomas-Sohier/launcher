import 'package:dbus/dbus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_bluetooth/launcher_bluetooth.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/features/idle/application/linux_screen_idle.dart';
import 'package:switch_launcher/src/features/idle/application/linux_screen_power.dart';
import 'package:switch_launcher/src/features/quick_menu/application/dbus_quick_settings_sources.dart';
import 'package:switch_launcher/src/providers/dbus_providers.dart';

class _FakeBus implements DBusClient {
  int closedCount = 0;

  @override
  Future<void> close() async {
    closedCount++;
  }

  @override
  Future<DBusMethodSuccessResponse> callMethod({
    String? destination,
    required DBusObjectPath path,
    String? interface,
    required String name,
    Iterable<DBusValue> values = const [],
    DBusSignature? replySignature,
    bool noReplyExpected = false,
    bool noAutoStart = false,
    bool allowInteractiveAuthorization = false,
  }) async {
    throw DBusMethodResponseException(
      DBusMethodErrorResponse.unknownMethod('fake'),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('dbusHubProvider returns a shared lazy DBusHub', () {
    final container = ProviderContainer();
    final hubA = container.read(dbusHubProvider);
    final hubB = container.read(dbusHubProvider);
    expect(hubA, same(hubB));
    container.dispose();
  });

  test(
    'disposing sources with an injected DBusHub never closes the hub',
    () async {
      final systemBus = _FakeBus();
      final sessionBus = _FakeBus();
      final hub = DBusHub(
        systemFactory: () => systemBus,
        sessionFactory: () => sessionBus,
      );

      final nm = DBusNetworkManagerSource(hub: hub);
      await expectLater(nm.objects(), throwsA(isA<Object>()));
      await nm.close();

      final bluez = DBusBluezSource(hub: hub);
      await expectLater(bluez.getManagedObjects(), throwsA(isA<Object>()));
      await bluez.close();

      final upower = DBusUPowerSource(hub: hub);
      await expectLater(upower.read(), throwsA(isA<Object>()));
      await upower.close();

      final chargeLimit = UPowerChargeLimitSource(hub: hub);
      await expectLater(chargeLimit.read(), throwsA(isA<Object>()));
      await chargeLimit.close();

      final inhibitor = DBusScreenSaverInhibitor(hub: hub);
      expect(await inhibitor.inhibit(), isNull);
      await inhibitor.close();

      final resume = DBusResumeSource(hub: hub);
      await resume.close();

      final steamOs = DBusSteamOsManager(hub: hub);
      await expectLater(steamOs.availableProfiles(), throwsA(isA<Object>()));
      await steamOs.close();

      final cpu = DBusPowerStationCpu(hub: hub);
      expect(await cpu.boostEnabled(), isNull);
      await cpu.close();

      final logind = DBusLogindBrightness(hub: hub);
      await expectLater(
        logind.set('backlight', 'amdgpu_bl0', 50),
        throwsA(isA<Object>()),
      );
      await logind.close();

      expect(systemBus.closedCount, 0);
      expect(sessionBus.closedCount, 0);

      await hub.close();
      expect(systemBus.closedCount, 1);
      expect(sessionBus.closedCount, 1);
    },
  );

  test(
    'DBusResumeSource returns empty stream when hub system bus is null',
    () async {
      final hub = DBusHub(systemFactory: () => throw StateError('no bus'));
      final resume = DBusResumeSource(hub: hub);
      expect(await resume.resumed.isEmpty, isTrue);
      await resume.close();
      await hub.close();
    },
  );
}
