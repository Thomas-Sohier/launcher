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

  /// Whether the machine has what the system needs; read each time a menu
  /// opens. Never throws.
  Future<EnhancementStatus> status();

  /// The same for what [option] needs on top (`requirement`).
  Future<EnhancementStatus> statusOf(EnhancementOption option);

  /// Why the system cannot act on a program started by [spec] under [values],
  /// as an AppStrings key; null when it can. Never throws.
  Future<String?> obstacle(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  );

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
  Future<EnhancementStatus> status() async => EnhancementStatus.unsupported;

  @override
  Future<EnhancementStatus> statusOf(EnhancementOption option) => status();

  @override
  Future<String?> obstacle(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => EnhancementStatus.unsupported.label;

  @override
  Future<ApplicationLaunchSpec> prepare(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => spec;

  @override
  Future<void> update(EnhancementValues values) async {}
}
