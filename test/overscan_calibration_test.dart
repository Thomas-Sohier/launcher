import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/input/modal_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/models/overscan_calibration_state.dart';
import 'package:switch_launcher/src/features/settings/presentation/overscan_calibration_dialog.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

final _refProvider = Provider<Ref>((ref) => ref);

class _FakeConfigNotifier extends ConfigNotifier {
  final List<Settings> saved = [];

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: const Settings(), sections: const []);

  @override
  Future<void> saveSettings(Settings newSettings) async {
    saved.add(newSettings);
    state = AsyncData(state.requireValue.withSettings(newSettings));
  }
}

void main() {
  group('OverscanCalibrationState', () {
    test('clamps initial and adjusted values within 0%..10%', () {
      final low = OverscanCalibrationState(
        initialFraction: -0.02,
        fraction: -0.01,
      );
      expect(low.initialFraction, 0.0);
      expect(low.fraction, 0.0);

      final high = OverscanCalibrationState(
        initialFraction: 0.15,
        fraction: 0.2,
      );
      expect(high.initialFraction, 0.10);
      expect(high.fraction, 0.10);
    });

    test('adjusts without floating point drift and resets to 0.0', () {
      final start = OverscanCalibrationState(
        initialFraction: 0.05,
        fraction: 0.05,
      );
      final up = start.adjusted(OverscanCalibrationState.step);
      expect(up.fraction, 0.055);
      expect(up.formattedPercent, '5.5 %');

      final jump = up.adjusted(OverscanCalibrationState.largeStep);
      expect(jump.fraction, 0.075);

      final clamped = jump.adjusted(OverscanCalibrationState.largeStep * 4);
      expect(clamped.fraction, 0.10);

      final reset = clamped.reset();
      expect(reset.fraction, 0.0);
      expect(reset.initialFraction, 0.05);
      expect(reset.formattedPercent, '0.0 %');
      expect(
        start,
        OverscanCalibrationState(initialFraction: 0.05, fraction: 0.05),
      );
      expect(
        start.hashCode,
        OverscanCalibrationState(
          initialFraction: 0.05,
          fraction: 0.05,
        ).hashCode,
      );
    });
  });

  group('OverscanCalibrationInput', () {
    test('left/right step ±0.5%, L/R step ±2%, X resets', () {
      final container = ProviderContainer(
        overrides: [configProvider.overrideWith(_FakeConfigNotifier.new)],
      );
      addTearDown(container.dispose);
      final input = OverscanCalibrationInput(container.read(_refProvider));
      final modal = container.read(modalProvider.notifier);

      OverscanCalibrationState current() =>
          container.read(modalProvider)! as OverscanCalibrationState;

      modal.show(
        OverscanCalibrationState(initialFraction: 0.05, fraction: 0.05),
      );
      input.handle(NavKey.right, current());
      expect(current().fraction, 0.055);
      input.handle(NavKey.left, current());
      expect(current().fraction, 0.05);
      input.handle(NavKey.r, current());
      expect(current().fraction, 0.07);
      input.handle(NavKey.l, current());
      expect(current().fraction, 0.05);
      input.handle(NavKey.x, current());
      expect(current().fraction, 0.0);
    });

    test('B cancels without saving, A saves and closes modal', () async {
      final fakeConfig = _FakeConfigNotifier();
      final container = ProviderContainer(
        overrides: [configProvider.overrideWith(() => fakeConfig)],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      final input = OverscanCalibrationInput(container.read(_refProvider));
      final modal = container.read(modalProvider.notifier);

      modal.show(
        OverscanCalibrationState(initialFraction: 0.05, fraction: 0.03),
      );
      input.handle(
        NavKey.b,
        container.read(modalProvider)! as OverscanCalibrationState,
      );
      expect(container.read(modalProvider), isNull);
      expect(fakeConfig.saved, isEmpty);

      modal.show(
        OverscanCalibrationState(initialFraction: 0.05, fraction: 0.035),
      );
      input.handle(
        NavKey.a,
        container.read(modalProvider)! as OverscanCalibrationState,
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(modalProvider), isNull);
      expect(
        container
            .read(configProvider)
            .requireValue
            .settings
            .home
            .overscanSafeAreaFraction,
        0.035,
      );
    });
  });

  group('OverscanCalibrationDialog', () {
    final theme = LauncherTheme(accent: const Settings().accent);

    testWidgets('renders nothing when modal is closed', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: theme.material,
            home: LauncherScope(
              theme: theme,
              strings: const AppStrings('en'),
              assetsRoot: '',
              child: const OverscanCalibrationDialog(),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('overscan-calibration-dialog')),
        findsNothing,
      );
    });

    testWidgets('renders corner brackets and percentage when active', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(modalProvider.notifier)
          .show(
            OverscanCalibrationState(initialFraction: 0.05, fraction: 0.065),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: theme.material,
            home: LauncherScope(
              theme: theme,
              strings: const AppStrings('en'),
              assetsRoot: '',
              child: const Scaffold(body: OverscanCalibrationDialog()),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('overscan-calibration-dialog')),
        findsOneWidget,
      );
      expect(find.text('6.5 %'), findsOneWidget);
      expect(find.text('Overscan calibration'), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });
}
