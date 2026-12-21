import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/unsupported_compositor.dart';
import 'package:switch_launcher/src/sway/sway_compositor.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';

/// Faux client IPC : aucun socket.
class _FakeIpc implements SwayIpc {
  final events = StreamController<SwayWindowEvent>.broadcast();
  final sent = <String>[];
  final results = <bool>[];
  Map<String, dynamic> tree = const {};

  @override
  Stream<SwayWindowEvent> get onWindow => events.stream;

  @override
  Future<Map<String, dynamic>> getTree() async => tree;

  @override
  Future<bool> runCommand(String command) async {
    sent.add(command);
    return results.isEmpty ? true : results.removeAt(0);
  }

  @override
  Future<void> close() async {}
}

SwayCompositor _make(_FakeIpc ipc, {String appId = 'fl_launcher'}) =>
    SwayCompositor(
      ipc: ipc,
      layout: () => SwayLayout(
        launcherWorkspace: 1,
        appWorkspace: 2,
        launcherAppId: appId,
      ),
    );

void main() {
  test('presentApplication emits the historical batch', () async {
    final ipc = _FakeIpc();
    await _make(ipc).presentApplication(7, fullscreen: true);
    await _make(ipc).presentApplication(8, fullscreen: false);
    expect(ipc.sent, [
      '[con_id=7] move to workspace number 2; [con_id=7] fullscreen enable; '
          'workspace number 2; [con_id=7] focus',
      '[con_id=8] move to workspace number 2; workspace number 2; '
          '[con_id=8] focus',
    ]);
  });

  test('showApplication / showLauncher commands', () async {
    final ipc = _FakeIpc();
    final c = _make(ipc);
    await c.showApplication(7);
    await c.showApplication(null);
    await c.showLauncher();
    expect(ipc.sent, [
      'workspace number 2; [con_id=7] focus',
      'workspace number 2',
      'workspace number 1; [app_id="fl_launcher"] focus',
    ]);
  });

  test('adoptApplicationWindow moves without switching workspace', () async {
    final ipc = _FakeIpc();
    await _make(ipc).adoptApplicationWindow(9);
    expect(ipc.sent, ['[con_id=9] move to workspace number 2']);
  });

  test('showLauncher quotes and escapes the app_id', () async {
    final ipc = _FakeIpc();
    await _make(ipc, appId: r'my "app" \ x').showLauncher();
    expect(ipc.sent, [r'workspace number 1; [app_id="my \"app\" \\ x"] focus']);
  });

  test('a rejected command raises CompositorException', () async {
    final ipc = _FakeIpc()..results.add(false);
    expect(_make(ipc).showLauncher(), throwsA(isA<CompositorException>()));
  });

  test('wakeDisplay falls back to power on', () async {
    final ipc = _FakeIpc()..results.add(false);
    await _make(ipc).wakeDisplay();
    expect(ipc.sent, ['output * dpms on', 'output * power on']);
  });

  test('findWindow and events are translated to neutral types', () async {
    final ipc = _FakeIpc()
      ..tree = {
        'nodes': [
          {
            'id': 42,
            'pid': 9,
            'app_id': 'demo',
            'window_properties': {'class': 'Demo'},
          },
        ],
      };
    final c = _make(ipc);
    final w = await c.findWindow({9});
    expect((w!.id, w.pid, w.appId, w.windowClass), (42, 9, 'demo', 'Demo'));
    expect(await c.findWindow({1}), isNull);

    final next = c.onWindow.first;
    ipc.events.add(const SwayWindowEvent('close', {'id': 42, 'pid': 9}));
    final e = await next;
    expect(e.change, CompositorWindowChange.closed);
    expect(e.window.id, 42);
  });

  test('UnsupportedCompositor fails cleanly', () async {
    const c = UnsupportedCompositor();
    expect(await c.findWindow({1}), isNull);
    expect(c.showLauncher(), throwsA(isA<CompositorException>()));
    expect(c.adoptApplicationWindow(1), throwsA(isA<CompositorException>()));
    await c.wakeDisplay();
  });
}
