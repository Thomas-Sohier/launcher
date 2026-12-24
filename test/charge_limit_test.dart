import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/application/charge_limit_port.dart';
import 'package:switch_launcher/src/features/battery/application/linux_charge_limit.dart';
import 'package:switch_launcher/src/features/battery/models/charge_limit.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/machine_capabilities.dart';
import 'package:switch_launcher/src/features/settings/models/settings_row_action.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// The Legion Go: UPower's own flag does not follow the firmware.
class _Source implements ChargeLimitSource {
  ChargeLimitReading? reading = const ChargeLimitReading(
    enabled: false,
    chargeTypes: 'Standard [Long_Life]\n',
  );
  bool readFails = false;
  bool writeFails = false;
  bool ignoresWrites = false;
  bool closed = false;
  final writes = <bool>[];

  @override
  Future<ChargeLimitReading?> read() async {
    if (readFails) throw StateError('no bus');
    return reading;
  }

  @override
  Future<void> write({required bool enabled}) async {
    if (writeFails) throw StateError('not authorized');
    writes.add(enabled);
    if (ignoresWrites) return;
    reading = ChargeLimitReading(
      enabled: enabled,
      chargeTypes: enabled ? 'Standard [Long_Life]' : '[Standard] Long_Life',
    );
  }

  @override
  Future<void> close() async => closed = true;
}

class _Port implements ChargeLimitPort {
  ChargeLimit limit = ChargeLimit.on;
  bool fails = false;
  int writes = 0;
  Completer<void>? gate;

  @override
  Future<ChargeLimit> read() async => limit;

  @override
  Future<void> setEnabled({required bool enabled}) async {
    writes++;
    await gate?.future;
    if (fails) {
      throw const ChargeLimitException('Could not change the charge limit');
    }
    limit = enabled ? ChargeLimit.on : ChargeLimit.off;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  group('LinuxChargeLimit', () {
    test('the kernel wins over UPower', () async {
      final source = _Source();
      final port = LinuxChargeLimit(source: source);
      expect(await port.read(), ChargeLimit.on);
      source.reading = const ChargeLimitReading(
        enabled: true,
        chargeTypes: '[Standard] Long_Life',
      );
      expect(await port.read(), ChargeLimit.off);
    });

    test('without charge types, UPower is believed', () {
      expect(
        translateChargeLimit(const ChargeLimitReading(enabled: true)),
        ChargeLimit.on,
      );
      expect(
        translateChargeLimit(const ChargeLimitReading(enabled: false)),
        ChargeLimit.off,
      );
    });

    test('no such battery, or no bus: unsupported', () async {
      final source = _Source()..reading = null;
      final port = LinuxChargeLimit(source: source);
      expect(await port.read(), ChargeLimit.unsupported);
      source.readFails = true;
      expect(await port.read(), ChargeLimit.unsupported);
    });

    test('turns off and on again', () async {
      final source = _Source();
      final port = LinuxChargeLimit(source: source);
      await port.setEnabled(enabled: false);
      expect(await port.read(), ChargeLimit.off);
      await port.setEnabled(enabled: true);
      expect(await port.read(), ChargeLimit.on);
      expect(source.writes, [false, true]);
      await port.dispose();
      expect(source.closed, isTrue);
    });

    test('a refused or ignored write is a ChargeLimitException', () async {
      for (final source in [
        _Source()..writeFails = true,
        _Source()..ignoresWrites = true,
      ]) {
        await expectLater(
          LinuxChargeLimit(source: source).setEnabled(enabled: false),
          throwsA(isA<ChargeLimitException>()),
        );
      }
    });
  });

  group('setting', () {
    Future<ProviderContainer> open(ChargeLimitPort port) async {
      final container = ProviderContainer(
        overrides: [
          chargeLimitPortProvider.overrideWithValue(port),
          settingsProvider.overrideWithValue(const Settings(language: 'fr')),
        ],
      );
      addTearDown(container.dispose);
      container
        ..listen(chargeLimitProvider, (_, _) {})
        ..listen(toastProvider, (_, _) {});
      await pumpEventQueue();
      return container;
    }

    Future<void> press(ProviderContainer container) => container
        .read(settingsActionsProvider)
        .execute(SettingsRowAction.toggleChargeLimit);

    test('toggles the machine and says so', () async {
      final port = _Port();
      final container = await open(port);
      expect(container.read(chargeLimitProvider), ChargeLimit.on);
      await press(container);
      expect(port.limit, ChargeLimit.off);
      expect(container.read(chargeLimitProvider), ChargeLimit.off);
      final toast = container.read(toastProvider)!;
      expect(toast.message, contains('Limite de charge'));
      expect(toast.isError, isFalse);
    });

    test('a failure keeps what the machine applies', () async {
      final container = await open(_Port()..fails = true);
      await press(container);
      expect(container.read(chargeLimitProvider), ChargeLimit.on);
      expect(
        container.read(toastProvider),
        const Toast(
          'Impossible de changer la limite de charge',
          severity: ToastSeverity.error,
        ),
      );
    });

    test('a second press during a change is ignored', () async {
      final port = _Port()..gate = Completer<void>();
      final container = await open(port);
      final first = press(container);
      await press(container);
      port.gate!.complete();
      await first;
      expect(port.writes, 1);
      expect(port.limit, ChargeLimit.off);
    });

    test('the row exists only where the charge can be limited', () async {
      final power = kSettingsSchema.firstWhere(
        (c) => c.title == 'Power & display',
      );
      final row = power.rows.indexWhere((r) => r.label == 'Charge limit');
      const settings = Settings();
      expect(power.selectableRowIndexesFor(settings), isNot(contains(row)));
      expect(
        power.selectableRowIndexesFor(
          settings,
          const MachineCapabilities(chargeLimit: true),
        ),
        contains(row),
      );
    });

    test('entering Settings reads the machine again', () async {
      final port = _Port();
      final container = await open(port);
      port.limit = ChargeLimit.off;
      container.read(settingsNavProvider.notifier).enter();
      await pumpEventQueue();
      expect(container.read(chargeLimitProvider), ChargeLimit.off);
    });
  });
}
