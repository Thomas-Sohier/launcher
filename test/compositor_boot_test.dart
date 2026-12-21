import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/bootstrap_cancellation.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

import 'support/lifecycle_fakes.dart';

class _CountingX11 implements X11Session {
  int closes = 0;

  @override
  Future<void> close() async => closes++;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}: not used');
}

/// A gamescope boot that fails after the X11 session is open (A4): the
/// process port throws before any [AppController] exists.
(ProviderContainer, _CountingX11) _failingBoot() {
  final x11 = _CountingX11();
  final container = ProviderContainer(
    retry: (_, __) => null,
    overrides: [
      compositorEnvironmentProvider.overrideWithValue(const {
        'GAMESCOPE_WAYLAND_DISPLAY': 'gamescope-0',
      }),
      x11SessionOpenerProvider.overrideWithValue(({display}) async => x11),
      processPortProvider.overrideWith((_) => throw StateError('no process')),
    ],
  );
  return (container, x11);
}

void main() {
  test(
    'a failed boot closes each resource exactly once, then degrades',
    () async {
      final (container, x11) = _failingBoot();

      final boot = await container.read(compositorBootProvider.future);
      expect(boot, isA<CompositorBootFailure>());
      expect(boot.warning, contains('no process'));
      expect(x11.closes, 1);

      // ref.onDispose runs closeResources() again: still a single close.
      container.dispose();
      await pumpEventQueue();
      expect(x11.closes, 1);
    },
  );

  test(
    'a bootstrap cancellation after the failure does not close twice',
    () async {
      final (container, x11) = _failingBoot();
      addTearDown(container.dispose);

      await container.read(compositorBootProvider.future);
      container.read(bootstrapCancellationProvider).cancel();
      await pumpEventQueue();

      expect(x11.closes, 1);
    },
  );

  test('a compositor that connects after a cancellation is closed', () async {
    final connector = _SlowConnector();
    final container = ProviderContainer(
      retry: (_, __) => null,
      overrides: [compositorConnectorProvider.overrideWithValue(connector)],
    );
    addTearDown(container.dispose);

    final boot = container.read(compositorBootProvider.future);
    container.read(bootstrapCancellationProvider).cancel();
    connector.connected.complete();

    expect((await boot).controller, isNull);
    expect(connector.compositor.closes, 1);
  });
}

class _SlowConnector implements CompositorConnector {
  final connected = Completer<void>();
  final compositor = _CountingCompositor();

  @override
  Future<CompositorPort> connect() async {
    await connected.future;
    return compositor;
  }
}

class _CountingCompositor extends NoopCompositor {
  int closes = 0;

  @override
  Future<void> close() async => closes++;
}
