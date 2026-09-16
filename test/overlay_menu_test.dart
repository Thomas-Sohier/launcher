import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

void main() {
  testWidgets('Guide menu uses local paused actions', (tester) async {
    await tester.pumpWidget(_menu(OverlaySessionKind.localPaused));

    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('Return to home'), findsOneWidget);
    expect(find.text('Quit'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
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
    expect(find.text('Paused'), findsNothing);
  });
}

Widget _menu(OverlaySessionKind kind) => MaterialApp(
  theme: LauncherTheme(accent: Colors.cyan).material,
  home: ProviderScope(
    overrides: [
      settingsProvider.overrideWithValue(const Settings(showClock: false)),
      overlayProvider.overrideWith(() => _OverlayPreview()),
    ],
    child: OverlayMenu(appTitle: 'Session', sessionKind: kind),
  ),
);

class _OverlayPreview extends OverlayNotifier {
  @override
  OverlayChoice? build() => OverlayChoice.resume;
}
