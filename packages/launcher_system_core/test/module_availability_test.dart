import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:test/test.dart';

void main() {
  group('ModuleAvailability', () {
    test('supports exhaustive switching and value equality', () {
      const available = ModuleAvailable();
      expect(available, const ModuleAvailable());
      expect(available.hashCode, const ModuleAvailable().hashCode);

      const reasons = <UnavailabilityReason>[
        MissingBinary('nmcli'),
        MissingDbusService('org.freedesktop.NetworkManager'),
        UnsupportedHardware('no hwmon fan'),
        UnsupportedPlatform(),
        PermissionDenied('/dev/input/event0'),
      ];

      for (final reason in reasons) {
        final ModuleAvailability state = ModuleUnavailable(reason);
        final label = switch (state) {
          ModuleAvailable() => 'ok',
          ModuleUnavailable(reason: MissingBinary(:final binary)) =>
            'bin:$binary',
          ModuleUnavailable(reason: MissingDbusService(:final service)) =>
            'dbus:$service',
          ModuleUnavailable(reason: UnsupportedHardware(:final detail)) =>
            'hw:$detail',
          ModuleUnavailable(reason: UnsupportedPlatform()) => 'platform',
          ModuleUnavailable(reason: PermissionDenied(:final detail)) =>
            'perm:$detail',
        };
        expect(label, isNotEmpty);
        expect(state, ModuleUnavailable(reason));
        expect(state.hashCode, ModuleUnavailable(reason).hashCode);
        expect(state.toString(), contains('ModuleUnavailable'));
      }
    });
  });
}
