import 'package:switch_launcher/src/config/config_value.dart';

/// The player's profile (Settings › Profile).
class UserSettings extends ConfigValue {
  const UserSettings({this.name = 'Kiosk', this.avatar});

  /// `user_name`.
  final String name;

  /// Profile picture of [name]: a `#RRGGBB` colour or a path to a picture,
  /// relative to the config file; null derives the colour from the name.
  /// Read by `features/profile/models/profile_avatar.dart`.
  final String? avatar;

  factory UserSettings.fromMap(Map<String, dynamic> m) => UserSettings(
    name: (m['user_name'] as String?) ?? 'Kiosk',
    avatar: switch (m['avatar']) {
      final String avatar when avatar.trim().isNotEmpty => avatar.trim(),
      _ => null,
    },
  );

  UserSettings copyWith({
    String? name,
    String? avatar,

    /// Drops [avatar] (back to the name-derived colour) instead of keeping it.
    bool clearAvatar = false,
  }) => UserSettings(
    name: name ?? this.name,
    avatar: clearAvatar ? null : (avatar ?? this.avatar),
  );

  @override
  List<Object?> get values => [name, avatar];
}
