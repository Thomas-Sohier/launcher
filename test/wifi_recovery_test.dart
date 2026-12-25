// When a lost Wi-Fi link restarts the adapter, in virtual time.

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/wifi_recovery.dart';
import 'package:switch_launcher/src/features/network/application/wifi_recovery_port.dart';

class _Port implements WifiRecoveryPort {
  final links = StreamController<WifiLinkChange>.broadcast(sync: true);
  int restarts = 0;
  bool fails = false;

  @override
  Stream<WifiLinkChange> watch() => links.stream;

  @override
  Future<void> restart() async {
    restarts++;
    if (fails) throw const NetworkException('no');
  }

  @override
  Future<void> dispose() => links.close();
}

void main() {
  void run(void Function(FakeAsync async, _Port port) body) =>
      fakeAsync((async) {
        final port = _Port();
        final recovery = WifiRecovery(port);
        body(async, port);
        recovery.dispose();
        async.elapse(const Duration(minutes: 5));
        port.dispose();
      });

  test('a link that does not come back restarts the adapter once', () {
    run((async, port) {
      port.links
        ..add(WifiLinkChange.up)
        ..add(WifiLinkChange.lost);
      async.elapse(WifiRecovery.grace - const Duration(seconds: 1));
      expect(port.restarts, 0);
      async.elapse(const Duration(seconds: 1));
      expect(port.restarts, 1);
      port.links.add(WifiLinkChange.lost);
      async.elapse(const Duration(minutes: 5));
      expect(port.restarts, 1, reason: 'out of range: no loop');
    });
  });

  test('connected again, the next loss counts anew', () {
    run((async, port) {
      port
        ..fails = true
        ..links.add(WifiLinkChange.lost);
      async.elapse(WifiRecovery.grace);
      port.links
        ..add(WifiLinkChange.up)
        ..add(WifiLinkChange.lost);
      async.elapse(WifiRecovery.grace);
      expect(port.restarts, 2);
    });
  });

  test('back in time, or ended on purpose: nothing', () {
    run((async, port) {
      for (final next in [WifiLinkChange.up, WifiLinkChange.ended]) {
        port.links
          ..add(WifiLinkChange.lost)
          ..add(next);
        async.elapse(const Duration(minutes: 5));
      }
      expect(port.restarts, 0);
    });
  });

  test('nothing after dispose', () {
    fakeAsync((async) {
      final port = _Port();
      final recovery = WifiRecovery(port);
      port.links.add(WifiLinkChange.lost);
      recovery.dispose();
      async.elapse(const Duration(minutes: 5));
      expect(port.restarts, 0);
      port.dispose();
    });
  });
}
