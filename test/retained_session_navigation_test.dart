import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/shell_controller.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';

void main() {
  test(
    'A resumes a retained session instead of launching a home tile',
    () async {
      final input = ManualInputService();
      await input.start([]);
      final controller = _RetainedController();
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(controller),
          swayWarningProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(controller.dispose);
      addTearDown(input.dispose);

      container.read(shellControllerProvider.notifier).navigate(NavKey.a);

      expect(controller.resumeCalls, 1);
    },
  );

  test('Settings returns to its entry context', () async {
    final input = ManualInputService();
    await input.start([]);
    final controller = _RetainedController();
    final container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(controller),
        swayWarningProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(controller.dispose);
    addTearDown(input.dispose);
    final shell = container.read(shellControllerProvider.notifier);

    shell.openSettings(fromGuide: true);
    shell.leaveSettings();
    expect(container.read(overlayProvider), OverlayChoice.resume);

    container.read(overlayProvider.notifier).hide();
    shell.openSettings();
    shell.leaveSettings();
    expect(container.read(overlayProvider), isNull);
  });
}

class _RetainedController extends AppController {
  _RetainedController()
    : super(
        sway: _NoopSway(),
        options: const LifecycleOptions(
          launcherWorkspace: 1,
          appWorkspace: 2,
          launcherAppId: 'fl_launcher',
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  int resumeCalls = 0;

  @override
  GuideSessionState get guideState => GuideSessionState.retained;

  @override
  bool get guideSessionActive => true;

  @override
  LifecycleState get state => LifecycleState.running;

  @override
  Future<void> returnToSession() async => resumeCalls++;
}

class _NoopSway implements SwayPort {
  @override
  Stream<SwayWindowEvent> get onWindow => const Stream.empty();

  @override
  Future<Map<String, dynamic>> getTree() async => const {};

  @override
  Map<String, dynamic>? findWindowByPids(
    Map<String, dynamic> tree,
    Set<int> pids,
  ) => null;

  @override
  Future<bool> runCommand(String command) async => true;

  @override
  Future<void> close() async {}
}
