import 'dart:async';

import 'package:launcher_daemon_client/launcher_daemon_client.dart';
import 'package:test/test.dart';

import 'memory_transport.dart';

void main() {
  group('DaemonClient', () {
    test(
      'multiplexes parallel requests and correlates out-of-order responses',
      () async {
        final transport = MemoryDaemonTransport();
        final client = DaemonClient(
          connector: () async => transport,
          autoReconnect: false,
        );
        addTearDown(client.dispose);

        await client.connect();
        expect(client.isConnected, isTrue);

        final first = client.sendHello(clientName: 'test-front');
        final second = client.send(
          DaemonCommand(
            DaemonCommands.setVolume,
            params: const <String, Object?>{'percent': 60},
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
          'result': <String, Object?>{'percent': 60},
        });
        transport.receiveJson(<String, Object?>{
          'id': id1,
          'ok': true,
          'result': <String, Object?>{
            'protocolVersion': kDaemonProtocolVersion,
          },
        });

        expect(await second, equals(<String, Object?>{'percent': 60}));
        expect(
          await first,
          equals(<String, Object?>{'protocolVersion': kDaemonProtocolVersion}),
        );
      },
    );

    test('surfaces structured daemon errors as DaemonException', () async {
      final transport = MemoryDaemonTransport();
      final client = DaemonClient(
        connector: () async => transport,
        autoReconnect: false,
      );
      addTearDown(client.dispose);

      await client.connect();
      final future = client.send(DaemonCommand(DaemonCommands.returnToSession));
      final id = transport.sentMessages.single['id']! as int;

      transport.receiveJson(<String, Object?>{
        'id': id,
        'ok': false,
        'error': <String, Object?>{
          'code': DaemonErrorCodes.invalidState,
          'message': 'No retained session',
        },
      });

      await expectLater(
        future,
        throwsA(
          isA<DaemonException>()
              .having((e) => e.code, 'code', DaemonErrorCodes.invalidState)
              .having((e) => e.message, 'message', 'No retained session')
              .having((e) => e.cmd, 'cmd', DaemonCommands.returnToSession)
              .having((e) => e.requestId, 'requestId', id),
        ),
      );
    });

    test('broadcasts unsolicited events to multiple listeners', () async {
      final transport = MemoryDaemonTransport();
      final client = DaemonClient(
        connector: () async => transport,
        autoReconnect: false,
      );
      addTearDown(client.dispose);

      final listenerA = <DaemonEvent>[];
      final listenerB = <DaemonEvent>[];
      final subA = client.events.listen(listenerA.add);
      final subB = client.events.listen(listenerB.add);
      addTearDown(() async {
        await subA.cancel();
        await subB.cancel();
      });

      await client.connect();
      transport.receiveJson(<String, Object?>{
        'event': DaemonEvents.snapshot,
        'data': <String, Object?>{'state': 'running', 'title': 'Hollow Knight'},
      });
      transport.receiveJson(<String, Object?>{
        'event': DaemonEvents.guidePressed,
        'data': <String, Object?>{'pressed': true},
      });
      await pumpEventQueue();

      expect(listenerA.length, equals(2));
      expect(listenerB, equals(listenerA));
      expect(listenerA.first.event, equals(DaemonEvents.snapshot));
      expect(listenerA.last.event, equals(DaemonEvents.guidePressed));
    });

    test('times out pending requests cleanly', () async {
      final transport = MemoryDaemonTransport();
      final client = DaemonClient(
        connector: () async => transport,
        requestTimeout: const Duration(milliseconds: 30),
        autoReconnect: false,
      );
      addTearDown(client.dispose);

      await client.connect();
      await expectLater(
        client.send(DaemonCommand(DaemonCommands.wakeDisplay)),
        throwsA(
          isA<DaemonException>().having(
            (e) => e.code,
            'code',
            DaemonErrorCodes.timeout,
          ),
        ),
      );
    });

    test(
      'reconnects with bounded backoff after disconnect and invokes onConnected',
      () async {
        final transports = <MemoryDaemonTransport>[];
        var attempts = 0;
        var connectedCalls = 0;
        final reconnected = Completer<void>();

        final client = DaemonClient(
          initialReconnectDelay: const Duration(milliseconds: 10),
          maxReconnectDelay: const Duration(milliseconds: 40),
          onConnected: (c) async {
            connectedCalls++;
            if (connectedCalls == 2 && !reconnected.isCompleted) {
              reconnected.complete();
            }
          },
          connector: () async {
            attempts++;
            // Fail the second attempt (first reconnect) to exercise backoff.
            if (attempts == 2) {
              throw StateError('daemon restarting');
            }
            final transport = MemoryDaemonTransport();
            transports.add(transport);
            return transport;
          },
        );
        addTearDown(client.dispose);

        final states = <DaemonConnectionState>[];
        final stateSub = client.connectionStates.listen(states.add);
        addTearDown(stateSub.cancel);

        await client.connect();
        expect(transports.length, equals(1));
        expect(connectedCalls, equals(1));

        // Pending request fails with disconnected when the server drops.
        final pending = client.send(DaemonCommand(DaemonCommands.guide));
        final expectation = expectLater(
          pending,
          throwsA(
            isA<DaemonException>().having(
              (e) => e.code,
              'code',
              DaemonErrorCodes.disconnected,
            ),
          ),
        );
        await transports.first.closeFromServer();
        await expectation;

        await reconnected.future.timeout(const Duration(seconds: 2));
        expect(client.isConnected, isTrue);
        expect(attempts, equals(3));
        expect(connectedCalls, equals(2));
        expect(states, contains(DaemonConnectionState.disconnected));
        expect(states.last, equals(DaemonConnectionState.connected));
      },
    );

    test('disconnects and fails pending requests on malformed frame', () async {
      final transport = MemoryDaemonTransport();
      final client = DaemonClient(
        connector: () async => transport,
        autoReconnect: false,
      );
      addTearDown(client.dispose);

      await client.connect();
      final pending = client.send(
        DaemonCommand(DaemonCommands.presentLauncher),
      );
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
      expect(
        client.connectionState,
        equals(DaemonConnectionState.disconnected),
      );
      expect(transport.closed, isTrue);
    });

    test(
      'dispose fails pending requests, closes transport, and is idempotent',
      () async {
        final transport = MemoryDaemonTransport();
        final client = DaemonClient(
          connector: () async => transport,
          autoReconnect: false,
        );

        await client.connect();
        final pending = client.send(DaemonCommand(DaemonCommands.closeActive));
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
        expect(client.connectionState, equals(DaemonConnectionState.disposed));
        expect(transport.closed, isTrue);
        await expectLater(
          client.send(DaemonCommand(DaemonCommands.guide)),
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

  group('resolveDaemonSocketPath', () {
    test('prefers explicit env override and falls back to XDG_RUNTIME_DIR', () {
      expect(
        resolveDaemonSocketPath(
          environment: const <String, String>{
            kDaemonSocketEnvVar: '/tmp/custom.sock',
            'XDG_RUNTIME_DIR': '/run/user/1000',
          },
        ),
        equals('/tmp/custom.sock'),
      );
      expect(
        resolveDaemonSocketPath(
          environment: const <String, String>{
            'XDG_RUNTIME_DIR': '/run/user/1000',
          },
        ),
        equals('/run/user/1000/switch-launcher/daemon.sock'),
      );
      expect(
        resolveDaemonSocketPath(environment: const <String, String>{}),
        isNull,
      );
    });
  });
}
