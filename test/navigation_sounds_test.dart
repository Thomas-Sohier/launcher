import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

void main() {
  Future<(ProviderContainer, _RecordingSounds)> setUpShell({
    Settings settings = const Settings(),
  }) async {
    final input = ManualInputService();
    await input.start([]);
    final sounds = _RecordingSounds();
    final container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(null),
        compositorWarningProvider.overrideWithValue(null),
        soundEffectsProvider.overrideWithValue(sounds),
        settingsProvider.overrideWithValue(settings),
        sectionsProvider.overrideWithValue([
          CatalogApplicationSection(
            name: 'First',
            entries: [
              const MenuEntry(
                id: 'one',
                title: 'One',
                exec: 'one',
              ).toCatalogApplication(),
              const MenuEntry(
                id: 'two',
                title: 'Two',
                exec: 'two',
              ).toCatalogApplication(),
            ],
          ),
          CatalogApplicationSection(name: 'Second', entries: const []),
        ]),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(input.dispose);
    return (container, sounds);
  }

  test('home cursor ticks when it moves and bumps at the ends', () async {
    final (container, sounds) = await setUpShell();
    final shell = container.read(shellControllerProvider.notifier);

    shell
      ..navigate(NavKey.left)
      ..navigate(NavKey.right)
      ..navigate(NavKey.right)
      ..navigate(NavKey.r)
      ..navigate(NavKey.down)
      ..navigate(NavKey.down);

    expect(sounds.played, [
      SoundEffect.boundary,
      SoundEffect.move,
      SoundEffect.boundary,
      SoundEffect.section,
      SoundEffect.move,
      SoundEffect.boundary,
    ]);
  });

  test('a launch without Sway sounds like a refusal', () async {
    final (container, sounds) = await setUpShell();
    container.read(shellControllerProvider.notifier).navigate(NavKey.a);
    expect(sounds.played, [SoundEffect.boundary]);
  });

  test('Guide menu navigation and resume have their own sounds', () async {
    final (container, sounds) = await setUpShell();
    final shell = container.read(shellControllerProvider.notifier);
    container.read(overlayProvider.notifier).show();

    shell
      ..navigate(NavKey.down)
      ..navigate(NavKey.b);

    expect(sounds.played, [SoundEffect.move, SoundEffect.menuClose]);
  });

  test('sound preferences follow the settings', () async {
    final (container, sounds) = await setUpShell(
      settings: const Settings(
        sound: SoundSettings(effects: false, volume: .25),
      ),
    );
    container.read(shellControllerProvider.notifier);
    expect(sounds.enabled, isFalse);
    expect(sounds.volume, .25);
  });
}

/// Records requests instead of opening an audio device.
class _RecordingSounds extends SoundEffects {
  final played = <SoundEffect>[];

  @override
  void play(SoundEffect effect) => played.add(effect);
}
