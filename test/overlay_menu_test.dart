import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/features/overlay/presentation/pause_overlay.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

void main() {
  testWidgets('Guide menu uses local paused actions', (tester) async {
    await tester.pumpWidget(_menu(OverlaySessionKind.localPaused));

    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('Return to home'), findsOneWidget);
    expect(find.text('Quit'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Power'), findsOneWidget);
    expect(find.text('Return to stream'), findsNothing);
    expect(find.text('Disconnect'), findsNothing);
  });

  testWidgets('Guide menu uses Moonlight actions without paused wording', (
    tester,
  ) async {
    await tester.pumpWidget(_menu(OverlaySessionKind.moonlightActive));

    expect(find.text('Active stream'), findsOneWidget);
    expect(find.text('Return to stream'), findsOneWidget);
    expect(find.text('Disconnect'), findsOneWidget);
    expect(find.text('Power'), findsOneWidget);
    expect(find.text('Paused'), findsNothing);
  });

  testWidgets('the Power menu stacks above the Guide menu', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: LauncherTheme(accent: Colors.cyan).material,
        home: ProviderScope(
          overrides: [
            settingsProvider.overrideWithValue(
              const Settings(showClock: false),
            ),
            overlayProvider.overrideWith(_OverlayPreview.new),
            powerMenuProvider.overrideWithValue(PowerAction.sleep),
            lifecycleSnapshotProvider.overrideWith((ref) => Stream.value(null)),
          ],
          child: const LauncherScopeHost(child: PauseOverlay()),
        ),
      ),
    );

    // The Guide menu stays mounted underneath, the modal sits on top.
    expect(find.text('Power options'), findsOneWidget);
    expect(find.text('Sleep'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);
  });
}

Widget _menu(OverlaySessionKind kind) => MaterialApp(
  theme: LauncherTheme(accent: Colors.cyan).material,
  home: ProviderScope(
    overrides: [
      settingsProvider.overrideWithValue(const Settings(showClock: false)),
      overlayProvider.overrideWith(() => _OverlayPreview()),
    ],
    child: LauncherScopeHost(
      child: OverlayMenu(appTitle: 'Session', sessionKind: kind),
    ),
  ),
);

class _OverlayPreview extends OverlayNotifier {
  @override
  OverlayChoice? build() => OverlayChoice.resume;
}
