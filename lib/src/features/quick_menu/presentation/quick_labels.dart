// Words for the values of a performance profile (English, translated by
// `AppStrings.text`), shared by the quick menu and the launch notice.

import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

/// Short name of the performance mode [id]; an unknown one is shown as is.
String quickModeLabel(AppStrings strings, String id) => switch (id) {
  'low-power' => strings.text('Eco'),
  'balanced' => strings.text('Balanced'),
  'performance' => strings.text('Perf'),
  'custom' => strings.customModeShort,
  _ => id,
};

const quickFilterLabels = <ScalingFilter, String>{
  ScalingFilter.linear: 'Smooth',
  ScalingFilter.nearest: 'Sharp pixels',
  ScalingFilter.fsr: 'FSR',
  ScalingFilter.nis: 'NIS',
  ScalingFilter.pixel: 'Pixel art',
};

const quickStatsLabels = <PerfOverlayLevel, String>{
  PerfOverlayLevel.off: 'HUD hidden',
  PerfOverlayLevel.fps: 'FPS',
  PerfOverlayLevel.compact: 'Compact',
  PerfOverlayLevel.detail: 'Detailed',
};
