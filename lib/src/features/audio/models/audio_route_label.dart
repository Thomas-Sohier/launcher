// How an audio output is named and drawn wherever it is chosen (quick menu,
// Settings): what it is first, the name of the device only to tell two apart.

import 'package:flutter/widgets.dart';
import 'package:launcher_ui/launcher_ui.dart' show LucideIcons;
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

IconData audioRouteIcon(AudioRouteKind kind) => switch (kind) {
  AudioRouteKind.speakers => LucideIcons.speaker,
  AudioRouteKind.headphones => LucideIcons.headphones,
  AudioRouteKind.display => LucideIcons.monitor,
  AudioRouteKind.bluetooth => LucideIcons.bluetooth,
  AudioRouteKind.usb || AudioRouteKind.other => LucideIcons.volume2,
};

/// `Speakers`, `HDMI / DisplayPort`…; the name of the device when its kind is
/// unknown.
String audioRouteLabel(AudioRoute route, AppStrings strings) =>
    switch (route.kind) {
      AudioRouteKind.speakers => strings.text('Speakers'),
      AudioRouteKind.headphones => strings.text('Headphones'),
      AudioRouteKind.display => 'HDMI / DisplayPort',
      AudioRouteKind.bluetooth => strings.text('Bluetooth'),
      AudioRouteKind.usb => strings.text('USB audio'),
      AudioRouteKind.other => route.name,
    };

/// The name of the device behind [audioRouteLabel]; null when it adds nothing.
String? audioRouteDetail(AudioRoute route) =>
    route.kind == AudioRouteKind.other || route.name.isEmpty
    ? null
    : route.name;

/// [audioRouteLabel] of every route of [routes] in one word each, followed by
/// the device where two are of the same kind.
List<String> audioRouteLabels(List<AudioRoute> routes, AppStrings strings) => [
  for (final route in routes)
    [
      audioRouteLabel(route, strings),
      if (routes.where((other) => other.kind == route.kind).length > 1)
        ?audioRouteDetail(route),
    ].join(' · '),
];
