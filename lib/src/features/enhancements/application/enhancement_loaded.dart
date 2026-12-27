// Whether a system was put into a running game, kept up to date while a screen
// shows it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';

final enhancementLoadedProvider = Provider.autoDispose
    .family<bool, (Enhancement, String)>((ref, key) {
      final (system, appId) = key;
      final session = ref.watch(enhancementSessionProvider);
      ref.onDispose(session.addListener(ref.invalidateSelf));
      return session.isLoaded(system, appId);
    });
