import 'package:launcher_daemon_client/launcher_daemon_client.dart';
import 'package:test/test.dart';

import 'memory_transport.dart';

void main() {
  group('DaemonClient', () {
    test(
      'multiplexes parallel requests and correlates out-of-order responses',
      () async {
        final transport = MemoryDaemonTransport();
        final client = DaemonClient(connector: () async => transport);
        addTearDown(client.dispose);

        await client.connect();
        expect(client.isConnected, isTrue);

        final first = client.sendHello(clientName: 'test-front');
        final second = client.send(
          DaemonCommand.showOsd(
            const DaemonOsdRequest(kind: DaemonOsdKind.volume, level: 60),
          ),
        );

        expect(transport.sentMessages.length, equals(2));
        final id1 = transport.sentMessages[0]['id']! as int;
        final id2 = transport.sentMessages[1]['id']! as int;
        expect(id1, isNot(equals(id2)));

        // Respond in reverse order.
        transport.receiveJson(<String, Object?>{
          'id': id2,
          'ok': true,
          'result': <String, Object?>{'shown': true},
        });
        transport.receiveJson(<String, Object?>{
          'id': id1,
          'ok': true,
          'result': <String, Object?>{
            'protocolVersion': kDaemonProtocolVersion,
          },
        });

        expect(await second, equals(<String, Object?>{'shown': true}));
        expect(
          await first,
          equals(<String, Object?>{'protocolVersion': kDaemonProtocolVersion}),
        );
      },
    );

    test('surfaces structured daemon errors as DaemonException', () async {
      final transport = MemoryDaemonTransport();
      final client = DaemonClient(connector: () async => transport);
      addTearDown(client.dispose);

      await client.connect();
      final future = client.send(DaemonCommand(DaemonCommands.showOsd));
      final id = transport.sentMessages.single['id']! as int;

      transport.receiveJson(<String, Object?>{
        'id': id,
        'ok': false,
        'error': <String, Object?>{
          'code': 'invalid_request',
          'message': 'Bad params',
        },
      });

      await expectLater(
        future,
        throwsA(
          isA<DaemonException>()
              .having((e) => e.code, 'code', 'invalid_request')
              .having((e) => e.message, 'message', 'Bad params')
              .having((e) => e.cmd, 'cmd', DaemonCommands.showOsd)
              .having((e) => e.requestId, 'requestId', id),
        ),
      );
    });

    test('ignores the events pushed by an older binary', () async {
      final transport = MemoryDaemonTransport();
      final client = DaemonClient(connector: () async => transport);
      addTearDown(client.dispose);

      await client.connect();
      final future = client.sendHello();
      transport
        ..receiveJson(<String, Object?>{
          'event': 'activity',
          'data': <String, Object?>{'kind': 'osd'},
        })
        ..receiveJson(<String, Object?>{'id': 1, 'ok': true});

      expect(await future, isEmpty);
      expect(client.isConnected, isTrue);
    });

    test('times out pending requests cleanly', () async {
      final transport = MemoryDaemonTransport();
      final client = DaemonClient(
        connector: () async => transport,
        requestTimeout: const Duration(milliseconds: 30),
      );
      addTearDown(client.dispose);

      await client.connect();
      await expectLater(
        client.send(DaemonCommand(DaemonCommands.showOsd)),
        throwsA(
          isA<DaemonException>().having(
            (e) => e.code,
            'code',
            DaemonErrorCodes.timeout,
          ),
        ),
      );
    });

    test('fails pending requests when the daemon drops', () async {
      final transport = MemoryDaemonTransport();
      final client = DaemonClient(connector: () async => transport);
      addTearDown(client.dispose);

      await client.connect();
      final expectation = expectLater(
        client.send(DaemonCommand(DaemonCommands.showOsd)),
        throwsA(
          isA<DaemonException>().having(
            (e) => e.code,
            'code',
            DaemonErrorCodes.disconnected,
          ),
        ),
      );
      await transport.closeFromServer();

      await expectation;
      expect(client.isConnected, isFalse);
    });

    test('disconnects and fails pending requests on malformed frame', () async {
      final transport = MemoryDaemonTransport();
      final client = DaemonClient(connector: () async => transport);
      addTearDown(client.dispose);

      await client.connect();
      final pending = client.send(DaemonCommand(DaemonCommands.showOsd));
      // Zero length header violates framing rules.
      transport.receiveBytes(<int>[0, 0, 0, 0]);

      await expectLater(
        pending,
        throwsA(
          isA<DaemonException>().having(
            (e) => e.code,
            'code',
            DaemonErrorCodes.framingError,
          ),
        ),
      );
      expect(client.isConnected, isFalse);
      expect(transport.closed, isTrue);
    });

    test(
      'dispose fails pending requests, closes transport, and is idempotent',
      () async {
        final transport = MemoryDaemonTransport();
        final client = DaemonClient(connector: () async => transport);

        await client.connect();
        final pending = client.send(DaemonCommand(DaemonCommands.showOsd));
        final expectation = expectLater(
          pending,
          throwsA(
            isA<DaemonException>().having(
              (e) => e.code,
              'code',
              DaemonErrorCodes.disposed,
            ),
          ),
        );

        await client.dispose();
        await client.dispose();

        await expectation;
        expect(client.isConnected, isFalse);
        expect(transport.closed, isTrue);
        await expectLater(
          client.send(DaemonCommand(DaemonCommands.showOsd)),
          throwsA(
            isA<DaemonException>().having(
              (e) => e.code,
              'code',
              DaemonErrorCodes.disposed,
            ),
          ),
        );
      },
    );
  });
}
