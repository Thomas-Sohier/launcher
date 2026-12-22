// Contract of one graphics enhancement on this platform. It speaks of a game
// about to start and of the player's choices; environment variables, wrappers
// and configuration files stay in the implementation.

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';

/// A choice could not be handed to the system. [message] is an AppStrings key.
class EnhancementException implements Exception {
  const EnhancementException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class EnhancementPort {
  Enhancement get system;

  /// Whether the machine has what the system needs; cheap, read each time a
  /// menu opens.
  EnhancementStatus get status;

  /// The same for what [option] needs on top (`requirement`).
  EnhancementStatus statusOf(EnhancementOption option);

  /// Why the system cannot act on a program started by [spec] under [values],
  /// as an AppStrings key; null when it can.
  String? obstacle(ApplicationLaunchSpec spec, EnhancementValues values);

  /// [spec] with the system in it, or [spec] itself when [values] leave it
  /// out. Only for a [spec] without [obstacle]. Throws [EnhancementException].
  Future<ApplicationLaunchSpec> prepare(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  );

  /// Hands the live options to the game [prepare] was called for. Throws
  /// [EnhancementException].
  Future<void> update(EnhancementValues values);
}

/// Fallback of a platform without a backend: listed as missing, never applied.
class UnsupportedEnhancement implements EnhancementPort {
  const UnsupportedEnhancement(this.system);

  @override
  final Enhancement system;

  @override
  EnhancementStatus get status => EnhancementStatus.unsupported;

  @override
  EnhancementStatus statusOf(EnhancementOption option) => status;

  @override
  String? obstacle(ApplicationLaunchSpec spec, EnhancementValues values) =>
      status.label;

  @override
  Future<ApplicationLaunchSpec> prepare(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => spec;

  @override
  Future<void> update(EnhancementValues values) async {}
}
