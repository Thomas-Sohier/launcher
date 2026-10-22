// Profile picture of the kiosk user (§5.1), chosen in Settings › Profile and
// kept in `avatar` in config.toml.
//
// Three things can be shown: the initial on the colour derived from the name
// (the default), the initial on one of the preset colours, or a picture of the
// player's own. The configuration stores one string, so the key stays readable
// and editable by hand:
//
//   avatar = "#E6553F"              a preset colour, initial on top of it
//   avatar = "photos/me.png"        a picture, relative to the config file
//   (absent)                        automatic

import 'dart:ui' show Color;

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

/// What the round profile picture on the status bar shows.
sealed class ProfileAvatar {
  const ProfileAvatar();
}

/// The initial on a colour derived from the user name: the default.
class AutomaticAvatar extends ProfileAvatar {
  const AutomaticAvatar();

  @override
  bool operator ==(Object other) => other is AutomaticAvatar;

  @override
  int get hashCode => 0;
}

/// The initial on a fixed colour, written `#RRGGBB` in the configuration.
class ColourAvatar extends ProfileAvatar {
  const ColourAvatar(this.color);

  final Color color;

  @override
  bool operator ==(Object other) =>
      other is ColourAvatar && other.color == color;

  @override
  int get hashCode => color.hashCode;
}

/// The player's own picture, a path absolute or relative to the config file.
class ImageAvatar extends ProfileAvatar {
  const ImageAvatar(this.path);

  final String path;

  @override
  bool operator ==(Object other) => other is ImageAvatar && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// Colours offered by Settings, painted under the initial.
const profileAvatarPresets = <({String label, Color color})>[
  (label: 'Coral', color: Color(0xFFE6553F)),
  (label: 'Amber', color: Color(0xFFF2A230)),
  (label: 'Green', color: Color(0xFF3FB56A)),
  (label: 'Blue', color: Color(0xFF2F9BE0)),
  (label: 'Violet', color: Color(0xFF7A5BE0)),
  (label: 'Pink', color: Color(0xFFE05B9B)),
];

/// Reads the `avatar` setting: absent or empty is [AutomaticAvatar], a
/// `#RRGGBB` value a [ColourAvatar], anything else a picture.
ProfileAvatar parseProfileAvatar(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return const AutomaticAvatar();
  if (value.startsWith('#')) {
    return ColourAvatar(parseColor(value, profileAvatarPresets.first.color));
  }
  return ImageAvatar(value);
}

/// The `avatar` setting for [avatar]; null for [AutomaticAvatar], so the key
/// leaves the configuration and the picture goes back to the name's colour.
String? encodeProfileAvatar(ProfileAvatar avatar) => switch (avatar) {
  AutomaticAvatar() => null,
  ColourAvatar(:final color) => _hex(color),
  ImageAvatar(:final path) => path,
};

/// The next avatar in the row's cycle: automatic, the presets in order, then
/// automatic again. A picture has no place in the cycle, so A on it goes back
/// to [AutomaticAvatar].
ProfileAvatar nextProfileAvatar(ProfileAvatar current) {
  const presets = profileAvatarPresets;
  if (current is ImageAvatar) return const AutomaticAvatar();
  final index = current is ColourAvatar
      ? presets.indexWhere((preset) => preset.color == current.color)
      : -1;
  // Automatic, and a colour outside the presets, restart the cycle.
  if (index < 0) return ColourAvatar(presets.first.color);
  if (index == presets.length - 1) return const AutomaticAvatar();
  return ColourAvatar(presets[index + 1].color);
}

/// What the *Picture* row reads: the preset's name, `Automatic`, or the
/// picture's file name.
String profileAvatarLabel(ProfileAvatar avatar, AppStrings strings) =>
    switch (avatar) {
      AutomaticAvatar() => strings.text('Automatic'),
      ColourAvatar(:final color) =>
        profileAvatarPresets
                .where((preset) => preset.color == color)
                .map((preset) => strings.text(preset.label))
                .firstOrNull ??
            strings.text('Custom'),
      ImageAvatar(:final path) => p.basename(path),
    };

String _hex(Color c) {
  String h(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0');
  return '#${h(c.r)}${h(c.g)}${h(c.b)}'.toUpperCase();
}
