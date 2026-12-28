import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/features/diagnostics/application/module_probe_service.dart';
import 'package:switch_launcher/src/features/diagnostics/models/module_status.dart';

class _FakeBus implements DBusClient {
  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'probeAll reports available and missing binaries and D-Bus services',
    () async {
      final probe = ProgramProbe(
        environment: const {'PATH': '/usr/bin'},
        pathListSeparator: ':',
        exists: (path) async =>
            path == '/usr/bin/wpctl' || path == '/usr/bin/umu-run',
      );
      final hub = DBusHub(
        systemFactory: _FakeBus.new,
        serviceCheck: (_, name) async =>
            name == 'org.bluez' || name == 'org.freedesktop.UPower',
      );

      final service = ModuleProbeService(programs: probe, dbus: hub);
      final results = await service.probeAll();

      expect(
        results.length,
        ModuleProbeService.probedBinaries.length +
            ModuleProbeService.probedDbusServices.length,
      );

      ModuleStatus byId(String id) => results.firstWhere((m) => m.id == id);

      expect(byId('bin:wpctl').availability, const ModuleAvailable());
      expect(byId('bin:umu-run').availability, const ModuleAvailable());
      expect(
        byId('bin:grim').availability,
        const ModuleUnavailable(MissingBinary('grim')),
      );
      expect(byId('dbus:org.bluez').availability, const ModuleAvailable());
      expect(
        byId('dbus:org.freedesktop.NetworkManager').availability,
        const ModuleUnavailable(
          MissingDbusService('org.freedesktop.NetworkManager'),
        ),
      );
    },
  );

  test('probeAll never throws when probes fail', () async {
    final probe = ProgramProbe(
      environment: const {'PATH': '/usr/bin'},
      pathListSeparator: ':',
      exists: (_) async => throw StateError('boom'),
    );
    final hub = DBusHub(
      systemFactory: _FakeBus.new,
      serviceCheck: (_, _) async => throw StateError('dbus boom'),
    );

    final service = ModuleProbeService(programs: probe, dbus: hub);
    final results = await service.probeAll();

    expect(results, isNotEmpty);
    for (final module in results) {
      expect(module.availability, isA<ModuleUnavailable>());
    }
  });
}
