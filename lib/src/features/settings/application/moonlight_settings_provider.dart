import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';

final moonlightRepositoryProvider = Provider<MoonlightRepository>(
  (_) => MoonlightRepository(),
);

final moonlightHelperClientProvider =
    Provider<MoonlightHelperClient>((_) => MoonlightHelperClient());

final moonlightClientProvider = Provider<MoonlightClient>((_) {
  final local = '${Platform.environment['HOME']}/.local/bin/moonlight';
  return MoonlightClient(
    executable: File(local).existsSync() ? local : 'moonlight',
  );
});

final moonlightSettingsProvider =
    AsyncNotifierProvider<MoonlightSettingsNotifier, MoonlightConfig>(
  MoonlightSettingsNotifier.new,
);

class MoonlightSettingsNotifier extends AsyncNotifier<MoonlightConfig> {
  MoonlightRepository get _repository => ref.read(moonlightRepositoryProvider);

  @override
  Future<MoonlightConfig> build() => _repository.load();

  Future<MoonlightHost?> discoverHost() async {
    final address = await ref.read(moonlightClientProvider).discoverHost();
    if (address == null) return null;
    final config = state.value ?? MoonlightConfig(hosts: const []);
    for (final host in config.hosts) {
      if (host.address == address) {
        await _save(config.copyWith(selectedHostId: host.id));
        return host;
      }
    }
    final id = address.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    final host = MoonlightHost(id: id, name: address, address: address);
    await _save(config.copyWith(
      hosts: [...config.hosts, host],
      selectedHostId: host.id,
    ));
    return host;
  }

  Future<void> pairSelectedHost(String pin) async {
    final host = state.value?.selectedHost;
    if (host == null) {
      throw const MoonlightException('Discover or select a host first');
    }
    await ref.read(moonlightHelperClientProvider).pair(host.address, pin);
  }

  Future<String?> nextHost() async {
    final config = state.value;
    if (config == null || config.hosts.isEmpty) return null;
    final current = config.hosts.indexWhere(
      (host) => host.id == config.selectedHostId,
    );
    final next = config.hosts[(current + 1) % config.hosts.length];
    await _save(MoonlightConfig(
      hosts: config.hosts,
      profiles: config.profiles,
      selectedHostId: next.id,
      selectedProfileId: config.selectedProfileId,
      selectedApplication: config.selectedApplication,
    ));
    return next.name;
  }

  Future<String?> selectApplication(
      List<MoonlightApplication> applications) async {
    final config = state.value;
    if (config == null || applications.isEmpty) return null;
    final current = applications
        .indexWhere((app) => app.title == config.selectedApplication);
    final next = applications[(current + 1) % applications.length];
    await _save(config.copyWith(selectedApplication: next.title));
    return next.title;
  }

  Future<String?> nextProfile() async {
    final config = state.value;
    if (config == null || config.profiles.isEmpty) return null;
    final current = config.profiles.indexWhere(
      (profile) => profile.id == config.selectedProfileId,
    );
    final next = config.profiles[(current + 1) % config.profiles.length];
    await _save(MoonlightConfig(
      hosts: config.hosts,
      profiles: config.profiles,
      selectedHostId: config.selectedHostId,
      selectedProfileId: next.id,
      selectedApplication: config.selectedApplication,
    ));
    return next.label;
  }

  Future<String?> cycleStreamOption(String option) async {
    final config = state.value;
    if (config == null) return null;
    final profile = config.selectedProfile;
    final updated = switch (option) {
      'codec' =>
        profile.copyWith(codec: _next(profile.codec, MoonlightCodec.values)),
      'hdr' => profile.copyWith(hdr: !profile.hdr),
      'rotation' => profile.copyWith(
            rotation: switch (profile.rotation) {
          0 => 90,
          90 => 180,
          180 => 270,
          _ => 0
        }),
      'remote' =>
        profile.copyWith(remote: _next(profile.remote, MoonlightRemote.values)),
      'localAudio' => profile.copyWith(localAudio: !profile.localAudio),
      'surround' => profile.copyWith(
          surround: _next(profile.surround, MoonlightSurround.values)),
      'gameSettings' =>
        profile.copyWith(allowGameSettings: !profile.allowGameSettings),
      'unsupported' =>
        profile.copyWith(allowUnsupported: !profile.allowUnsupported),
      'quitAfter' => profile.copyWith(quitAppAfter: !profile.quitAppAfter),
      'viewOnly' => profile.copyWith(viewOnly: !profile.viewOnly),
      'mouseEmulation' =>
        profile.copyWith(mouseEmulation: !profile.mouseEmulation),
      'windowed' => profile.copyWith(windowed: !profile.windowed),
      'platform' => profile.copyWith(
          platform: _next(profile.platform, MoonlightPlatform.values)),
      'logLevel' => profile.copyWith(
          logLevel: _next(profile.logLevel, MoonlightLogLevel.values)),
      _ => profile,
    };
    final profiles = [
      for (final item in config.profiles)
        if (item.id == profile.id) updated else item
    ];
    await _save(MoonlightConfig(
      hosts: config.hosts,
      profiles: profiles,
      selectedHostId: config.selectedHostId,
      selectedProfileId: config.selectedProfileId,
      selectedApplication: config.selectedApplication,
    ));
    return option;
  }

  T _next<T>(T current, List<T> values) =>
      values[(values.indexOf(current) + 1) % values.length];

  Future<void> _save(MoonlightConfig config) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await _repository.save(config);
      return config;
    });
  }
}
