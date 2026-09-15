import 'package:meta/meta.dart';

import 'moonlight_host.dart';
import 'moonlight_profile.dart';

@immutable
class MoonlightConfig {
  MoonlightConfig({
    required List<MoonlightHost> hosts,
    List<MoonlightProfile>? profiles,
    this.selectedHostId,
    this.selectedProfileId = '1080p60',
    this.selectedApplication = 'Desktop',
  })  : hosts = List.unmodifiable(hosts),
        profiles = List.unmodifiable(profiles ?? MoonlightProfile.presets) {
    _validateUniqueIds(this.hosts.map((host) => host.id), 'host');
    _validateUniqueIds(this.profiles.map((profile) => profile.id), 'profile');
  }

  final List<MoonlightHost> hosts;
  final List<MoonlightProfile> profiles;
  final String? selectedHostId;
  final String selectedProfileId;
  final String selectedApplication;

  @override
  bool operator ==(Object other) =>
      other is MoonlightConfig &&
      _listEquals(hosts, other.hosts) &&
      _listEquals(profiles, other.profiles) &&
      selectedHostId == other.selectedHostId &&
      selectedProfileId == other.selectedProfileId &&
      selectedApplication == other.selectedApplication;

  @override
  int get hashCode => Object.hash(
      Object.hashAll(hosts),
      Object.hashAll(profiles),
      selectedHostId,
      selectedProfileId,
      selectedApplication);

  MoonlightHost? get selectedHost {
    for (final host in hosts) {
      if (host.id == selectedHostId) return host;
    }
    return null;
  }

  MoonlightConfig copyWith({
    List<MoonlightHost>? hosts,
    List<MoonlightProfile>? profiles,
    String? selectedHostId,
    String? selectedProfileId,
    String? selectedApplication,
  }) =>
      MoonlightConfig(
        hosts: hosts ?? this.hosts,
        profiles: profiles ?? this.profiles,
        selectedHostId: selectedHostId ?? this.selectedHostId,
        selectedProfileId: selectedProfileId ?? this.selectedProfileId,
        selectedApplication: selectedApplication ?? this.selectedApplication,
      );

  MoonlightProfile get selectedProfile {
    for (final profile in profiles) {
      if (profile.id == selectedProfileId) return profile;
    }
    return profiles.first;
  }

  factory MoonlightConfig.fromMap(Map<String, dynamic> map) {
    final rawHosts = map['host'] as List? ?? const [];
    final rawProfiles = map['profile'] as List?;
    return MoonlightConfig(
      hosts: rawHosts
          .map((host) =>
              MoonlightHost.fromMap((host as Map).cast<String, dynamic>()))
          .toList(),
      profiles: rawProfiles
          ?.map((profile) =>
              _profileFromMap((profile as Map).cast<String, dynamic>()))
          .toList(),
      selectedHostId: map['selected_host'] as String?,
      selectedProfileId: (map['selected_profile'] as String?) ?? '1080p60',
      selectedApplication:
          (map['selected_application'] as String?) ?? 'Desktop',
    );
  }

  Map<String, dynamic> toMap() => {
        if (selectedHostId != null) 'selected_host': selectedHostId,
        'selected_profile': selectedProfileId,
        'selected_application': selectedApplication,
        'host': hosts.map((host) => host.toMap()).toList(),
        'profile': profiles.map(_profileToMap).toList(),
      };

  static MoonlightProfile _profileFromMap(Map<String, dynamic> map) {
    String requiredString(String key) {
      final value = map[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Moonlight profile requires $key');
      }
      return value.trim();
    }

    int requiredInt(String key) {
      final value = map[key];
      if (value is! int || value <= 0) {
        throw FormatException('Moonlight profile requires positive $key');
      }
      return value;
    }

    final codecName = (map['codec'] as String?) ?? 'auto';
    final codec = MoonlightCodec.values.where((item) => item.name == codecName);
    if (codec.isEmpty) {
      throw FormatException('Unsupported Moonlight codec "$codecName"');
    }
    return MoonlightProfile(
      id: requiredString('id'),
      label: requiredString('label'),
      width: requiredInt('width'),
      height: requiredInt('height'),
      fps: requiredInt('fps'),
      bitrateKbps: requiredInt('bitrate_kbps'),
      codec: codec.first,
      hdr: (map['hdr'] as bool?) ?? false,
      rotation: (map['rotation'] as int?) ?? 0,
      remote: _enumValue(
          MoonlightRemote.values, map['remote'], MoonlightRemote.auto),
      localAudio: (map['local_audio'] as bool?) ?? false,
      surround: _enumValue(
          MoonlightSurround.values, map['surround'], MoonlightSurround.off),
      allowGameSettings: (map['allow_game_settings'] as bool?) ?? true,
      allowUnsupported: (map['allow_unsupported'] as bool?) ?? true,
      quitAppAfter: (map['quit_app_after'] as bool?) ?? true,
      viewOnly: (map['view_only'] as bool?) ?? false,
      mouseEmulation: (map['mouse_emulation'] as bool?) ?? true,
      windowed: (map['windowed'] as bool?) ?? false,
      platform: _enumValue(
          MoonlightPlatform.values, map['platform'], MoonlightPlatform.auto),
      logLevel: _enumValue(
          MoonlightLogLevel.values, map['log_level'], MoonlightLogLevel.normal),
    );
  }

  static Map<String, dynamic> _profileToMap(MoonlightProfile profile) => {
        'id': profile.id,
        'label': profile.label,
        'width': profile.width,
        'height': profile.height,
        'fps': profile.fps,
        'bitrate_kbps': profile.bitrateKbps,
        'codec': profile.codec.name,
        'hdr': profile.hdr,
        'rotation': profile.rotation,
        'remote': profile.remote.name,
        'local_audio': profile.localAudio,
        'surround': profile.surround.name,
        'allow_game_settings': profile.allowGameSettings,
        'allow_unsupported': profile.allowUnsupported,
        'quit_app_after': profile.quitAppAfter,
        'view_only': profile.viewOnly,
        'mouse_emulation': profile.mouseEmulation,
        'windowed': profile.windowed,
        'platform': profile.platform.name,
        'log_level': profile.logLevel.name,
      };

  static T _enumValue<T extends Enum>(List<T> values, Object? raw, T fallback) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return fallback;
  }

  static void _validateUniqueIds(Iterable<String> ids, String kind) {
    final seen = <String>{};
    for (final id in ids) {
      if (!seen.add(id)) {
        throw FormatException('Duplicate Moonlight $kind id "$id"');
      }
    }
  }
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
