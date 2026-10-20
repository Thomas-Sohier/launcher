import 'moonlight_models.dart';
import 'moonlight_profile.dart';

/// One launchable stream: what to run and with which argv.
///
/// The application only ever needs this pair to build a launch spec; how the
/// arguments are produced (Moonlight Embedded syntax here, something else for a
/// future backend) stays behind [MoonlightPort].
class MoonlightLaunch {
  const MoonlightLaunch({required this.executable, required this.arguments});

  final String executable;
  final List<String> arguments;
}

/// Contract of the Moonlight backend: streaming, discovery, pairing and
/// artwork, expressed as intentions **and in its own vocabulary**.
///
/// Everything that crosses this boundary is a [MoonlightApplication],
/// [MoonlightArtwork], [MoonlightLaunch], a host address or a failure — never a
/// file path, a CLI flag, helper JSON or an internal exception type. Each
/// implementation translates its layer both ways, which is what keeps the
/// catalogue, Settings and the shell independent from the current client.
///
/// Failures raise [MoonlightException]; consumers show them through
/// `AppStrings`.
abstract interface class MoonlightPort {
  /// Version of the client, or a `MoonlightException` when it is missing.
  Future<String> version();

  /// First Sunshine host found by the client's own mDNS lookup, if any.
  Future<String?> discoverHost();

  /// Applications advertised by [host].
  Future<List<MoonlightApplication>> applications(String host);

  /// Box art of [applicationId] on [host], as data; `null` when the host has
  /// none. Caching and validation belong to the caller, not to the backend.
  Future<MoonlightArtwork?> artwork(String host, int applicationId);

  /// Pairing with a four-digit [pin]; throws when the client cannot confirm it.
  Future<void> pair(String host, {String? pin});

  /// Executable and argv for streaming [application] from [host].
  MoonlightLaunch streamLaunch({
    required String host,
    required String application,
    required MoonlightProfile profile,
  });
}
