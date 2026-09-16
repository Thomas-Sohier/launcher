import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';

final moonlightRepositoryProvider = Provider<MoonlightRepository>(
  (_) => MoonlightRepository(),
);

final moonlightHelperClientProvider = Provider<MoonlightHelperClient>(
  (_) => MoonlightHelperClient(),
);

enum MoonlightStreamOption {
  codec,
  hdr,
  rotation,
  remote,
  localAudio,
  surround,
  gameSettings,
  unsupported,
  quitAfter,
  viewOnly,
  mouseEmulation,
  windowed,
  platform,
  logLevel,
}

final moonlightExecutableProvider = Provider<String>((_) {
  final local = '${Platform.environment['HOME']}/.local/bin/moonlight';
  return File(local).existsSync() ? local : 'moonlight';
});

final moonlightClientProvider = Provider<MoonlightClient>((ref) {
  return MoonlightClient(executable: ref.read(moonlightExecutableProvider));
});

final moonlightSettingsProvider =
    AsyncNotifierProvider<MoonlightSettingsNotifier, MoonlightConfig>(
      MoonlightSettingsNotifier.new,
    );

class MoonlightSettingsNotifier extends AsyncNotifier<MoonlightConfig> {
  MoonlightRepository get _repository => ref.read(moonlightRepositoryProvider);
  Future<void> _mutationTail = Future<void>.value();

  Future<MoonlightConfig> _update(
    MoonlightConfig Function(MoonlightConfig) update,
  ) {
    final next = _mutationTail.then<MoonlightConfig>((_) async {
      final current = state.value;
      if (current == null) {
        throw StateError('Moonlight configuration is loading');
      }
      final updated = update(current);
      await _repository.save(updated);
      state = AsyncData(updated);
      return updated;
    });
    _mutationTail = next.then<void>((_) {}, onError: (_, __) {});
    return next;
  }

  @override
  Future<MoonlightConfig> build() => _repository.load();

  Future<MoonlightHost?> discoverHost() async {
    final address = await ref.read(moonlightClientProvider).discoverHost();
    if (address == null) return null;
    final existing = state.value?.hosts.where((h) => h.address == address);
    final host = existing?.isNotEmpty == true
        ? existing!.first
        : MoonlightHost(
            id: address.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
            name: address,
            address: address,
          );
    await _update((config) {
      final hosts = config.hosts.any((h) => h.id == host.id)
          ? config.hosts
          : [...config.hosts, host];
      return config.copyWith(hosts: hosts, selectedHostId: host.id);
    });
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
    if (state.value?.hosts.isEmpty ?? true) return null;
    final updated = await _update((config) {
      final current = config.hosts.indexWhere(
        (host) => host.id == config.selectedHostId,
      );
      final next = config.hosts[(current + 1) % config.hosts.length];
      return config.copyWith(selectedHostId: next.id);
    });
    return updated.selectedHost?.name;
  }

  Future<String?> selectApplication(
    List<MoonlightApplication> applications,
  ) async {
    if (applications.isEmpty || state.value == null) return null;
    final current = state.value!;
    final index = applications.indexWhere(
      (app) => app.title == current.selectedApplication,
    );
    final next = applications[(index + 1) % applications.length];
    await _update((config) => config.copyWith(selectedApplication: next.title));
    return next.title;
  }

  Future<String?> nextProfile() async {
    if (state.value?.profiles.isEmpty ?? true) return null;
    final updated = await _update((config) {
      final current = config.profiles.indexWhere(
        (profile) => profile.id == config.selectedProfileId,
      );
      final next = config.profiles[(current + 1) % config.profiles.length];
      return config.copyWith(selectedProfileId: next.id);
    });
    return updated.selectedProfile.label;
  }

  Future<MoonlightStreamOption?> cycleStreamOption(
    MoonlightStreamOption option,
  ) async {
    if (state.value == null) return null;
    await _update((config) {
      final profile = config.selectedProfile;
      final updated = switch (option) {
        MoonlightStreamOption.codec => profile.copyWith(
          codec: _next(profile.codec, MoonlightCodec.values),
        ),
        MoonlightStreamOption.hdr => profile.copyWith(hdr: !profile.hdr),
        MoonlightStreamOption.rotation => profile.copyWith(
          rotation: switch (profile.rotation) {
            0 => 90,
            90 => 180,
            180 => 270,
            _ => 0,
          },
        ),
        MoonlightStreamOption.remote => profile.copyWith(
          remote: _next(profile.remote, MoonlightRemote.values),
        ),
        MoonlightStreamOption.localAudio => profile.copyWith(
          localAudio: !profile.localAudio,
        ),
        MoonlightStreamOption.surround => profile.copyWith(
          surround: _next(profile.surround, MoonlightSurround.values),
        ),
        MoonlightStreamOption.gameSettings => profile.copyWith(
          allowGameSettings: !profile.allowGameSettings,
        ),
        MoonlightStreamOption.unsupported => profile.copyWith(
          allowUnsupported: !profile.allowUnsupported,
        ),
        MoonlightStreamOption.quitAfter => profile.copyWith(
          quitAppAfter: !profile.quitAppAfter,
        ),
        MoonlightStreamOption.viewOnly => profile.copyWith(
          viewOnly: !profile.viewOnly,
        ),
        MoonlightStreamOption.mouseEmulation => profile.copyWith(
          mouseEmulation: !profile.mouseEmulation,
        ),
        MoonlightStreamOption.windowed => profile.copyWith(
          windowed: !profile.windowed,
        ),
        MoonlightStreamOption.platform => profile.copyWith(
          platform: _next(profile.platform, MoonlightPlatform.values),
        ),
        MoonlightStreamOption.logLevel => profile.copyWith(
          logLevel: _next(profile.logLevel, MoonlightLogLevel.values),
        ),
      };
      return config.copyWith(
        profiles: [
          for (final item in config.profiles)
            if (item.id == profile.id) updated else item,
        ],
      );
    });
    return option;
  }

  T _next<T>(T current, List<T> values) =>
      values[(values.indexOf(current) + 1) % values.length];
}
