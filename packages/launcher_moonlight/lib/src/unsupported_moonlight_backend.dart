import 'moonlight_models.dart';
import 'moonlight_port.dart';
import 'moonlight_profile.dart';

/// Inert backend for platforms without a Moonlight implementation yet.
///
/// The catalogue stays empty rather than failing the whole launcher, local
/// applications keep working, and any explicit call (pairing, discovery,
/// streaming) reports a clear message that the UI can translate.
class UnsupportedMoonlightBackend implements MoonlightPort {
  const UnsupportedMoonlightBackend();

  static const _message = 'No Moonlight backend is available on this platform';

  Never _unsupported() => throw const MoonlightException(_message);

  @override
  Future<String> version() async => _unsupported();

  @override
  Future<String?> discoverHost() async => _unsupported();

  @override
  Future<List<MoonlightApplication>> applications(String host) async =>
      _unsupported();

  @override
  Future<MoonlightArtwork?> artwork(String host, int applicationId) async =>
      _unsupported();

  @override
  Future<void> pair(String host, {String? pin}) async => _unsupported();

  @override
  MoonlightLaunch streamLaunch({
    required String host,
    required String application,
    required MoonlightProfile profile,
  }) =>
      _unsupported();
}
