// What the graphics engines do under given choices, and what works against
// itself: one calculation for the quick menu and the game configuration.

import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';

/// MAKO acts when loaded with an output; OptiScaler when something is really
/// set. A system the machine lacks ([missing]) does nothing.
bool graphicsEngineActive(
  Enhancement engine,
  EnhancementValues values,
  EnhancementGaps missing,
) {
  if (missing.containsKey(engine.id)) return false;
  if (engine == mako) {
    return values.isOn(makoLoad) && values[makoOutput] != 'off';
  }
  if (engine == optiscaler) {
    return values[optiscalerUpscaler] != optiscalerUpscaler.initial ||
        values[optiscalerQuality] != optiscalerQuality.initial;
  }
  return false;
}

/// Conflicting upscalers or frame generators (AppStrings keys). [filter] is the
/// scaling filter in force.
List<String> graphicsWarnings({
  required ScalingFilter? filter,
  required EnhancementValues values,
  required EnhancementGaps missing,
}) {
  final frameGen = values[optiscalerFrameGen];
  return [
    if (filter == ScalingFilter.fsr &&
        graphicsEngineActive(optiscaler, values, missing))
      'Gamescope FSR is active with OptiScaler. Set Image filter to Linear to avoid stacking two upscalers.',
    if (graphicsEngineActive(mako, values, missing) &&
        !missing.containsKey(optiscaler.id) &&
        (frameGen == 'optifg' || frameGen == 'nukems'))
      'MAKO and OptiScaler frame generation are both active. Disable one to avoid double frame generation.',
  ];
}
