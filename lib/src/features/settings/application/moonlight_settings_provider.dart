import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';

final moonlightRepositoryProvider = Provider<MoonlightRepository>(
  (_) => MoonlightRepository(),
);

final moonlightSettingsProvider =
    AsyncNotifierProvider<MoonlightSettingsNotifier, MoonlightConfig>(
  MoonlightSettingsNotifier.new,
);

class MoonlightSettingsNotifier extends AsyncNotifier<MoonlightConfig> {
  MoonlightRepository get _repository => ref.read(moonlightRepositoryProvider);

  @override
  Future<MoonlightConfig> build() => _repository.load();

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

  Future<void> _save(MoonlightConfig config) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await _repository.save(config);
      return config;
    });
  }
}
