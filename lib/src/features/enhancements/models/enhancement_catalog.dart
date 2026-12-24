// Every graphics enhancement the launcher knows. A new system is its
// description here, plus its backend in `providers/enhancement_providers.dart`.

import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/fsr4.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';

/// Display order, in Settings › Graphics.
const kEnhancements = <Enhancement>[fsr4, mako, optiscaler];

/// The option stored under [key]; null when this version does not know it.
EnhancementOption? enhancementOption(String key) {
  for (final system in kEnhancements) {
    for (final option in system.options) {
      if (option.key == key) return option;
    }
  }
  return null;
}

/// The system [option] belongs to.
Enhancement enhancementOf(EnhancementOption option) =>
    kEnhancements.firstWhere((system) => system.options.contains(option));
