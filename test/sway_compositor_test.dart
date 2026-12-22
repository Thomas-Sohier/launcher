import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/sway/sway_compositor.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';
import 'package:switch_launcher/src/sway/sway_socket.dart';

/// Faux client IPC : aucun socket.
class _FakeIpc implements SwayIpc {
  _FakeIpc() {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  Future<void> closeSinks() => events.close();

  final events = StreamController<SwayWindowEvent>.broadcast();
  final sent = <String>[];
  final results = <bool>[];
  Exception? failure;
  Map<String, dynamic> tree = const {};

  @override
  Stream<SwayWindowEvent> get onWindow => events.stream;

  @override
  Future<Map<String, dynamic>> getTree() async {
    if (failure case final failure?) throw failure;
    return tree;
  }

  @override
  Future<bool> runCommand(String command) async {
    sent.add(command);
    if (failure case final failure?) throw failure;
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
      ('[con_id=7] move to workspace number 2; [con_id=7] fullscreen enable; '
          'workspace number 2; [con_id=7] focus'),
      ('[con_id=8] move to workspace number 2; workspace number 2; '
          '[con_id=8] focus'),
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

  test('a lost IPC only surfaces as CompositorException', () async {
    final c = _make(
      _FakeIpc()..failure = const SocketException('Sway command socket closed'),
    );
    final typed = throwsA(isA<CompositorException>());
    await expectLater(c.findWindow({9}), typed);
    await expectLater(c.showLauncher(), typed);
    await expectLater(c.presentApplication(7, fullscreen: true), typed);
    await expectLater(c.wakeDisplay(), typed);
  });

  test('no socket is announced nor found', () async {
    final empty = Directory.systemTemp.createTempSync('no-sway');
    addTearDown(empty.deleteSync);
    expect(
      await resolveSwaySocketPath({
        'SWAYSOCK': '${empty.path}/gone.sock',
        'XDG_RUNTIME_DIR': empty.path,
      }, runUserRoot: empty.path),
      isNull,
    );
  });

  test('the socket is found from the environment, then by scanning', () async {
    final root = Directory.systemTemp.createTempSync('sway');
    addTearDown(() => root.deleteSync(recursive: true));
    final user = Directory('${root.path}/1000')..createSync();
    final found = File('${user.path}/sway-ipc.1000.42.sock')..createSync();
    final announced = File('${root.path}/announced.sock')..createSync();
    expect(
      await resolveSwaySocketPath({
        'SWAYSOCK': announced.path,
        'XDG_RUNTIME_DIR': user.path,
      }),
      announced.path,
    );
    expect(
      await resolveSwaySocketPath({'XDG_RUNTIME_DIR': user.path}),
      found.path,
    );
    expect(
      await resolveSwaySocketPath(const {}, runUserRoot: root.path),
      found.path,
    );
  });
}
