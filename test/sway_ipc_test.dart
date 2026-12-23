import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';
import 'package:switch_launcher/src/sway/sway_protocol.dart';

Uint8List _frame(int type, String payload) {
  final bytes = utf8.encode(payload);
  final result = BytesBuilder();
  result.add(utf8.encode('i3-ipc'));
  final header = ByteData(8)
    ..setUint32(0, bytes.length, Endian.little)
    ..setUint32(4, type, Endian.little);
  result.add(header.buffer.asUint8List());
  result.add(bytes);
  return result.toBytes();
}

Future<(ServerSocket, String)> _server(void Function(Socket) onClient) async {
  final directory = await Directory.systemTemp.createTemp('sway-ipc-');
  final path = '${directory.path}/socket';
  final server = await ServerSocket.bind(
    InternetAddress(path, type: InternetAddressType.unix),
    0,
  );
  server.listen(onClient);
  return (server, path);
}

void main() {
  // Real AF_UNIX sockets. On Windows 11 24H2 (build 26100) these tests crash
  // the kernel: afunix.sys calls a null pointer (bugcheck 0xD1, return address
  // afunix.sys+0xb1fe, process flutter_tester), four times in a row in
  // December 2026. Sway only exists on Linux: return before any socket exists.
  if (Platform.isWindows) {
    test(
      'Sway IPC over AF_UNIX',
      () {},
      skip: 'afunix.sys bugchecks on Windows (see TODO.md)',
    );
    return;
  }

  test('command replies are paired and report Sway failures', () async {
    final (server, path) = await _server((socket) {
      socket.listen((_) {
        socket.add(
          _frame(
            SwayMsgType.runCommand,
            '[{"success":false,"error":"unknown command"}]',
          ),
        );
      });
    });
    addTearDown(server.close);

    final client = await SwayCommandClient.connect(path);
    addTearDown(client.close);
    expect(await client.runCommand('not-a-command'), isFalse);
  });

  test(
    'a malformed late command frame aborts the connection, not the next request',
    () async {
      final (server, path) = await _server((socket) {
        socket.listen((_) {
          socket.add(
            Uint8List.fromList([1, 2, 3, 4, 5, 6, 0, 0, 0, 0, 0, 0, 0, 0]),
          );
        });
      });
      addTearDown(server.close);

      final client = await SwayCommandClient.connect(path);
      addTearDown(client.close);
      await expectLater(client.getTree(), throwsA(isA<FormatException>()));
      await expectLater(client.getTree(), throwsA(isA<SocketException>()));
    },
  );

  // What Sway answers: an object, unlike the list of RUN_COMMAND.
  for (final (reply, accepted) in [
    ('{"success": true}', true),
    ('{"success": false}', false),
    ('[]', false),
  ]) {
    test('event subscription reply $reply: accepted=$accepted', () async {
      final (server, path) = await _server((socket) {
        socket.listen((_) => socket.add(_frame(SwayMsgType.subscribe, reply)));
      });
      addTearDown(server.close);

      final subscribing = SwayEventClient.subscribe(path, const ['window']);
      if (accepted) {
        await (await subscribing).close();
      } else {
        await expectLater(subscribing, throwsA(isA<SocketException>()));
      }
    });
  }

  test(
    'event client closes its stream when the socket drops after subscribe',
    () async {
      late Socket serverSide;
      final (server, path) = await _server((socket) {
        serverSide = socket;
        socket.listen((_) {
          socket.add(_frame(SwayMsgType.subscribe, '{"success": true}'));
        });
      });
      addTearDown(server.close);

      final client = await SwayEventClient.subscribe(path, const ['window']);
      final done = Completer<void>();
      final sub = client.onWindow.listen(null, onDone: done.complete);

      await serverSide.close();
      await done.future.timeout(const Duration(seconds: 2));
      await client.close();
      await sub.cancel();
    },
  );
}
