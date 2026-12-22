import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:launcher_linux_ffi/netlink.dart';
import 'package:test/test.dart';

Uint8List _datagram(List<String> fields) =>
    Uint8List.fromList(utf8.encode('${fields.join('\x00')}\x00'));

void main() {
  group('KernelUevent.parse', () {
    test('reads the header and the properties of a battery change', () {
      final uevent = KernelUevent.parse(_datagram([
        ('change@/devices/virtual/misc/uhid/0005:045E:0B13.0004/power_supply/'
            'xpadneo-battery'),
        'ACTION=change',
        ('DEVPATH=/devices/virtual/misc/uhid/0005:045E:0B13.0004/power_supply/'
            'xpadneo-battery'),
        'SUBSYSTEM=power_supply',
        'POWER_SUPPLY_CAPACITY=80',
        'SEQNUM=4242',
      ]))!;
      expect(uevent.action, 'change');
      expect(uevent.devpath, endsWith('/xpadneo-battery'));
      expect(uevent.subsystem, 'power_supply');
      expect(uevent.properties['POWER_SUPPLY_CAPACITY'], '80');
    });

    test('falls back on the header without ACTION or DEVPATH', () {
      final uevent = KernelUevent.parse(
          _datagram(['remove@/devices/x', 'SUBSYSTEM=net']))!;
      expect(uevent.action, 'remove');
      expect(uevent.devpath, '/devices/x');
      expect(uevent.subsystem, 'net');
    });

    test('rejects what is not a kernel uevent', () {
      expect(KernelUevent.parse(_datagram(['libudev', 'ACTION=add'])), isNull);
      expect(KernelUevent.parse(Uint8List(0)), isNull);
    });
  });

  test('native sockets are rejected off Linux', () {
    expect(
        () => NetlinkSocket.open(NetlinkChannel.route), throwsUnsupportedError);
    expect(KernelEvents.networkChanges().first, throwsUnsupportedError);
  }, skip: Platform.isLinux ? 'Unsupported-platform contract' : false);

  group('on Linux', () {
    for (final channel in NetlinkChannel.values) {
      test('the ${channel.name} socket opens, waits and closes', () {
        final socket = NetlinkSocket.open(channel);
        expect(socket.isOpen, isTrue);
        if (socket.wait(Duration.zero)) {
          // Something changed on the machine at that very moment.
          expect(socket.receive().messages, isNotEmpty);
        } else {
          expect(socket.receive().messages, isEmpty);
        }
        expect(() => socket.wait(const Duration(milliseconds: -1)),
            throwsArgumentError);
        socket
          ..close()
          ..close();
        expect(socket.isOpen, isFalse);
        expect(socket.receive, throwsStateError);
      });
    }

    for (final (name, events) in [
      ('network', KernelEvents.networkChanges),
      ('device', () => KernelEvents.deviceChanges('power_supply')),
    ]) {
      test('$name changes run without error and stop promptly', () async {
        final errors = <Object>[];
        final subscription = events().listen((_) {}, onError: errors.add);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final stopwatch = Stopwatch()..start();
        await subscription.cancel();
        expect(errors, isEmpty);
        // Woken by the eventfd, not by a poll() timeout or the 2 s fallback.
        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 1)));
      });
    }
  }, skip: Platform.isLinux ? false : 'Requires Linux netlink');
}
