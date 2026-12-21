import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/unsupported_compositor.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

class _Port implements QuickSettingsPort {
  _Port({this.tdp = const TdpRange(min: 4, max: 30, current: 15)});

  final TdpRange? tdp;
  final calls = <String>[];
  bool failVolume = false;

  @override
  Future<QuickSettings> read() async => QuickSettings(
    brightness: 0.5,
    volume: 0.4,
    profiles: const ['low-power', 'balanced', 'performance'],
    profile: 'balanced',
    tdp: tdp,
  );
  @override
  Future<void> setGpuClock(int? mhz) async => calls.add('g:$mhz');
  @override
  Future<void> setBrightness(double v) async => calls.add('b:$v');
  @override
  Future<void> setVolume(double v) async {
    if (failVolume) {
      throw const QuickSettingsException(QuickSetting.volume, 'no sink');
    }
    calls.add('v:$v');
  }

  @override
  Future<void> setPerformanceProfile(String id) async => calls.add('p:$id');
  @override
  Future<void> setTdp(int w) async => calls.add('t:$w');
}

class _Running extends AppController {
  _Running()
    : super(
        compositor: const UnsupportedCompositor(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  int opens = 0;
  int closes = 0;
  bool _open = false;

  @override
  bool get hasActive => true;
  @override
  bool get quickMenuOpen => _open;
  @override
  Future<bool> openQuickMenu() async {
    opens++;
    return _open = true;
  }

  @override
  Future<void> closeQuickMenu() async {
    closes++;
    _open = false;
  }
}

void main() {
  Future<(ProviderContainer, _Port, ShellController)> setUp({
    AppController? controller,
    _Port? port,
  }) async {
    final input = ManualInputService();
    await input.start([]);
    final p = port ?? _Port();
    final container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(controller),
        compositorWarningProvider.overrideWithValue(null),
        quickSettingsPortProvider.overrideWithValue(p),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await input.dispose();
    });
    return (container, p, container.read(shellControllerProvider.notifier));
  }

  test('the quick-menu key opens it on the home; B closes', () async {
    final (c, _, shell) = await setUp();
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    expect(c.read(quickMenuProvider), QuickRow.brightness);
    expect(c.read(quickSettingsProvider).volume, 0.4);
    shell.navigate(NavKey.b);
    await pumpEventQueue();
    expect(c.read(modalProvider), isNull);
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    expect(c.read(modalProvider), isNull);
  });

  test('rows move, left/right call the port', () async {
    final (c, port, shell) = await setUp();
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.left);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(c.read(quickMenuProvider), QuickRow.tdp);
    expect(port.calls, ['b:0.55', 'v:0.35', 'p:performance', 't:16']);
    shell.navigate(NavKey.down); // wraps
    expect(c.read(quickMenuProvider), QuickRow.brightness);
  });

  test('an unavailable TDP row is skipped', () async {
    final (c, _, shell) = await setUp(port: _Port(tdp: null));
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.up); // wraps past the missing TDP row
    expect(c.read(quickMenuProvider), QuickRow.performance);
  });

  test('a failed write becomes a translated toast', () async {
    final (c, port, shell) = await setUp(port: _Port()..failVolume = true);
    shell.navigate(NavKey.quickMenu);
    await pumpEventQueue();
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.right);
    await pumpEventQueue();
    expect(port.calls, isEmpty);
    final toast = c.read(toastProvider);
    expect(toast?.severity, ToastSeverity.error);
    expect(toast?.message, contains('no sink'));
  });

  test(
    'above a running application it asks the controller, no pause',
    () async {
      final ctrl = _Running();
      final (c, _, shell) = await setUp(controller: ctrl);
      addTearDown(ctrl.dispose);
      shell.navigate(NavKey.quickMenu);
      await pumpEventQueue();
      expect(ctrl.opens, 1);
      expect(c.read(quickMenuProvider), QuickRow.brightness);
      shell.navigate(NavKey.quickMenu);
      await pumpEventQueue();
      expect(ctrl.closes, 1);
      expect(c.read(modalProvider), isNull);
    },
  );
}
