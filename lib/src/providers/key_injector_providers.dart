import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/text_entry/application/ibus_text_input_monitor.dart';
import 'package:switch_launcher/src/features/text_entry/application/key_injector_port.dart';
import 'package:switch_launcher/src/features/text_entry/application/linux_x11_key_injector.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_input_focus_port.dart';
import 'package:switch_launcher/src/gamescope/gamescope_compositor.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

/// Port for injecting virtual keyboard events into a running external app.
final keyInjectorProvider = Provider<KeyInjectorPort>((ref) {
  if (!Platform.isLinux) return const UnavailableKeyInjector();
  final injector = LinuxX11KeyInjector(
    resolveCompositor: () {
      final compositor = ref.read(compositorBootProvider).value?.compositor;
      return compositor is GamescopeCompositor ? compositor : null;
    },
  );
  ref.onDispose(() => unawaited(injector.close()));
  return injector;
});

/// Port for observing external application text-field focus via IBus Panel.
final textInputFocusProvider = Provider<TextInputFocusPort>((ref) {
  final environment = ref.watch(compositorEnvironmentProvider);
  final TextInputFocusPort port =
      Platform.isLinux && isGamescopeSession(environment)
      ? IbusTextInputMonitor(environment: environment)
      : const UnavailableTextInputFocus();
  ref.onDispose(() => unawaited(port.close()));
  return port;
});
