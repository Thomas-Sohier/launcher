// Input service layer, Riverpod-wrapped (Annexe B).
//
// [inputServiceProvider] injects the isolate-backed evdev facade; everything
// above depends only on the derived streams below, never on FFI. Bindings are
// seeded once from config at [inputReadyProvider] boot; later re-learns are
// pushed live via [InputService.setBindings] (the shell does that) rather than
// restarting the isolate — so this layer deliberately reads config bindings
// non-reactively.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/launcher_input_inputplumber.dart';
import 'package:launcher_input_linux/launcher_input_linux.dart';
import 'package:launcher_input_windows/launcher_input_windows.dart';

import 'package:switch_launcher/src/providers/bootstrap_cancellation.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Backends d'entrée sélectionnables.
enum InputBackend { inputPlumber, evdev, xinput, manual }

/// Choix du backend : InputPlumber s'il est présent sur le bus système, sinon
/// evdev (Linux), XInput (Windows), saisie manuelle. Pur et testable.
InputBackend selectInputBackend({
  required bool isLinux,
  required bool isWindows,
  required bool inputPlumberPresent,
}) {
  if (isLinux && inputPlumberPresent) return InputBackend.inputPlumber;
  if (isLinux) return InputBackend.evdev;
  if (isWindows) return InputBackend.xinput;
  return InputBackend.manual;
}

/// Sonde d'InputPlumber sur le bus système (injectable). Faux hors Linux ;
/// aucune connexion n'est tentée ailleurs.
Future<bool> detectInputPlumber({Future<bool> Function()? probe}) async {
  if (!Platform.isLinux) return false;
  return (probe ?? probeInputPlumber)();
}

/// Résultat de la sonde, résolu une fois au démarrage (`main`) : le service
/// d'entrée est créé de façon synchrone. Faux par défaut (tests).
final inputPlumberPresentProvider = Provider<bool>((_) => false);

/// Facade d'entrée globale (singleton au niveau du ProviderScope).
final inputServiceProvider = Provider<InputService>((ref) {
  final backend = selectInputBackend(
    isLinux: Platform.isLinux,
    isWindows: Platform.isWindows,
    inputPlumberPresent: ref.watch(inputPlumberPresentProvider),
  );
  Log.input.info('input backend: ${backend.name}');
  final InputService service = switch (backend) {
    InputBackend.inputPlumber => HybridInputService(
      primary: InputPlumberInputService(
        source: DBusInputPlumberSource(),
        passiveKeys: EvdevPassiveKeySource(const [
          // Bascule de volume de la Legion Go (clavier interne, hors InputPlumber).
          PassiveKeyRule(r'^AT Translated Set 2 keyboard$', {
            keyVolumeUp: NavKey.volumeUp,
            keyVolumeDown: NavKey.volumeDown,
          }),
          // Bouton d'alimentation : logind l'ignore en session de jeu
          // (HandlePowerKey=ignore), le launcher met en veille.
          PassiveKeyRule(r'^Power Button$', {keyPower: NavKey.power}),
        ]),
      ),
      secondary: LinuxInputService(
        // Évite le doublon avec la manette virtuelle / interne gérée par InputPlumber
        // (uinput Xbox 360 et uhid DualSense sans lien physique BT/USB).
        excludeVirtualDevices: true,
        excludedDevicePatterns: const [
          r'^Microsoft X-Box 360 pad$',
          r'^Generic X-Box pad$',
          r'^InputPlumber',
          r'Legion',
        ],
      ),
    ),
    InputBackend.evdev => LinuxInputService(),
    InputBackend.xinput => WindowsInputService(),
    InputBackend.manual => ManualInputService(),
  };
  // Garantit la fermeture propre (isolate evdev, mode d'interception InputPlumber)
  ref.onDispose(service.dispose);
  return service;
});

/// Décodage sécurisé des bindings depuis la configuration.
/// En mode Kiosk, une faute de frappe dans config.toml ne doit JAMAIS faire crasher le démarrage.
List<Binding> _bindingsFor(Ref ref) {
  final settings = ref.read(settingsProvider);
  final bindings = <Binding>[];

  // 1. Décodage du bouton Guide principal
  try {
    bindings.add(Binding.decode(settings.guideBinding));
  } catch (e, st) {
    Log.input.warning(
      'Invalid guideBinding in config: "${settings.guideBinding}". Falling back to default Guide.',
      e,
      st,
    );
    bindings.add(Binding.defaultGuide); // Fallback garanti
  }

  // 2. Décodage des raccourcis clavier de secours
  for (final raw in settings.fallbackBindings) {
    try {
      bindings.add(Binding.decode(raw));
    } catch (e) {
      Log.input.warning('Ignoring invalid fallback binding: "$raw"', e);
    }
  }

  return bindings;
}

/// Démarre l'isolate d'entrée et attend qu'il soit opérationnel.
/// Awaité par le bootstrap de démarrage dans LauncherApp.
final inputReadyProvider = FutureProvider<void>((ref) async {
  final service = ref.watch(inputServiceProvider);
  final bindings = _bindingsFor(ref);
  // Disposing this provider or cancelling bootstrap aborts a start which is
  // still waiting for the worker readiness handshake.
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  ref.read(bootstrapCancellationProvider).register(service.dispose);
  Log.input.info('input start (${bindings.length} bindings)');
  await service.start(bindings);
  Log.input.info('input ready');

  // A reload or a Guide learning updates the backend without restarting evdev.
  ref.listen(inputBindingsProvider, (_, __) {
    service.setBindings(_bindingsFor(ref));
  });
});

/// Flux brut des périphériques connectés (Hotplug / Rescan).
/// Utilise StreamProvider avec gestion propre de la souscription.
final inputDevicesProvider = StreamProvider<List<InputDeviceInfo>>((ref) {
  final service = ref.watch(inputServiceProvider);
  return Stream.multi((controller) {
    final subscription = service.onDevices.listen(
      (devices) {
        Log.input.info(
          'devices: ${devices.map((d) => '${d.name}${d.isGamepad ? ' (pad)' : ''}').join(', ')}',
        );
        controller.add(devices);
      },
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.add(service.currentDevices);
    controller.onCancel = subscription.cancel;
  });
});

/// Liste filtrée des manettes logiques actives uniquement (hors cibles
/// virtuelles d'émulation).
/// Isolé pour éviter de réévaluer l'UI lors de l'ajout/retrait de claviers, souris, ou hubs USB.
final connectedGamepadsProvider = Provider<List<InputDeviceInfo>>((ref) {
  final asyncDevices = ref.watch(inputDevicesProvider);
  return asyncDevices.maybeWhen(
    data: (devices) => devices
        .where(
          (d) => d.isGamepad && d.origin != InputDeviceOrigin.virtualTarget,
        )
        .toList(growable: false),
    orElse: () => const <InputDeviceInfo>[],
  );
});

/// Nombre de manettes connectées (conduit l'écran Settings et la barre d'état).
/// Ne notifie l'UI QUE si l'entier change réellement (zéro rebuild inutile).
final gamepadCountProvider = Provider<int>((ref) {
  return ref.watch(
    connectedGamepadsProvider.select((gamepads) => gamepads.length),
  );
});

/// Indicateur booléen haute performance pour l'UI (ex: warning "Aucune manette").
final hasGamepadProvider = Provider<bool>((ref) {
  return ref.watch(gamepadCountProvider.select((count) => count > 0));
});
