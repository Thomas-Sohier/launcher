import 'package:flutter/foundation.dart';

/// Semantic version (`major.minor.patch`) with optional prerelease and build
/// metadata, used to compare installed and published launcher releases.
@immutable
final class AppVersion implements Comparable<AppVersion> {
  const AppVersion(
    this.major,
    this.minor,
    this.patch, {
    this.preRelease,
    this.build,
  });

  final int major;
  final int minor;
  final int patch;
  final String? preRelease;
  final String? build;

  static final _pattern = RegExp(
    r'^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+([0-9A-Za-z.-]+))?$',
  );

  static final _digitsOnly = RegExp(r'^\d+$');

  /// Parses [raw] with an optional leading `v`/`V`, `-prerelease`, and `+build`.
  /// Returns `null` if [raw] is not a valid `major.minor.patch` version.
  static AppVersion? tryParse(String raw) {
    var input = raw.trim();
    if (input.isEmpty) return null;
    if (input.startsWith('v') || input.startsWith('V')) {
      input = input.substring(1);
    }
    final match = _pattern.firstMatch(input);
    if (match == null) return null;

    final major = int.tryParse(match.group(1)!);
    final minor = int.tryParse(match.group(2)!);
    final patch = int.tryParse(match.group(3)!);
    if (major == null || minor == null || patch == null) return null;

    return AppVersion(
      major,
      minor,
      patch,
      preRelease: match.group(4),
      build: match.group(5),
    );
  }

  @override
  int compareTo(AppVersion other) {
    final majorCmp = major.compareTo(other.major);
    if (majorCmp != 0) return majorCmp;
    final minorCmp = minor.compareTo(other.minor);
    if (minorCmp != 0) return minorCmp;
    final patchCmp = patch.compareTo(other.patch);
    if (patchCmp != 0) return patchCmp;

    final a = preRelease;
    final b = other.preRelease;
    if (a == null && b == null) return 0;
    if (a == null) return 1; // Stable > prerelease for the same x.y.z.
    if (b == null) return -1;

    final aParts = a.split('.');
    final bParts = b.split('.');
    final len = aParts.length < bParts.length ? aParts.length : bParts.length;
    for (var i = 0; i < len; i++) {
      final ai = aParts[i];
      final bi = bParts[i];
      if (ai == bi) continue;

      final aNum = _digitsOnly.hasMatch(ai) ? int.tryParse(ai) : null;
      final bNum = _digitsOnly.hasMatch(bi) ? int.tryParse(bi) : null;
      if (aNum != null && bNum != null) {
        final cmp = aNum.compareTo(bNum);
        if (cmp != 0) return cmp;
      } else if (aNum != null) {
        return -1; // Numeric identifiers have lower precedence than text.
      } else if (bNum != null) {
        return 1;
      } else {
        final cmp = ai.compareTo(bi);
        if (cmp != 0) return cmp;
      }
    }
    return aParts.length.compareTo(bParts.length);
  }

  @override
  bool operator ==(Object other) =>
      other is AppVersion &&
      major == other.major &&
      minor == other.minor &&
      patch == other.patch &&
      preRelease == other.preRelease;

  @override
  int get hashCode => Object.hash(major, minor, patch, preRelease);

  @override
  String toString() {
    final buffer = StringBuffer('$major.$minor.$patch');
    if (preRelease != null) buffer.write('-$preRelease');
    if (build != null) buffer.write('+$build');
    return buffer.toString();
  }
}

/// Metadata for a newer launcher release available for installation.
@immutable
final class AvailableUpdate {
  const AvailableUpdate({
    required this.version,
    required this.tagName,
    required this.notes,
    required this.downloadUrl,
    required this.sha256Url,
    this.signatureUrl,
    this.sizeBytes,
  });

  final String version;
  final String tagName;
  final String notes;
  final String downloadUrl;
  final String sha256Url;

  /// Signature of the checksum file; null for an unsigned release.
  final String? signatureUrl;
  final int? sizeBytes;

  @override
  bool operator ==(Object other) =>
      other is AvailableUpdate &&
      version == other.version &&
      tagName == other.tagName &&
      notes == other.notes &&
      downloadUrl == other.downloadUrl &&
      sha256Url == other.sha256Url &&
      signatureUrl == other.signatureUrl &&
      sizeBytes == other.sizeBytes;

  @override
  int get hashCode => Object.hash(
    version,
    tagName,
    notes,
    downloadUrl,
    sha256Url,
    signatureUrl,
    sizeBytes,
  );

  @override
  String toString() => 'AvailableUpdate($tagName)';
}

/// Progress stages during an in-place launcher update.
enum UpdateInstallStage { downloading, verifying, installing, restarting }

/// State machine for self-update checks and installations.
@immutable
sealed class AppUpdateState {
  const AppUpdateState();
}

final class AppUpdateIdle extends AppUpdateState {
  const AppUpdateIdle();

  @override
  bool operator ==(Object other) => other is AppUpdateIdle;

  @override
  int get hashCode => runtimeType.hashCode;
}

final class AppUpdateChecking extends AppUpdateState {
  const AppUpdateChecking();

  @override
  bool operator ==(Object other) => other is AppUpdateChecking;

  @override
  int get hashCode => runtimeType.hashCode;
}

final class AppUpdateUpToDate extends AppUpdateState {
  const AppUpdateUpToDate();

  @override
  bool operator ==(Object other) => other is AppUpdateUpToDate;

  @override
  int get hashCode => runtimeType.hashCode;
}

final class AppUpdateAvailable extends AppUpdateState {
  const AppUpdateAvailable(this.update);

  final AvailableUpdate update;

  @override
  bool operator ==(Object other) =>
      other is AppUpdateAvailable && update == other.update;

  @override
  int get hashCode => Object.hash(runtimeType, update);
}

final class AppUpdateInstalling extends AppUpdateState {
  const AppUpdateInstalling(this.update, {required this.stage, this.progress});

  final AvailableUpdate update;
  final UpdateInstallStage stage;
  final double? progress;

  @override
  bool operator ==(Object other) =>
      other is AppUpdateInstalling &&
      update == other.update &&
      stage == other.stage &&
      progress == other.progress;

  @override
  int get hashCode => Object.hash(runtimeType, update, stage, progress);
}

final class AppUpdateError extends AppUpdateState {
  const AppUpdateError(this.message, {this.update});

  final String message;

  /// Preserved when installation fails so the user can retry without
  /// re-checking for updates first.
  final AvailableUpdate? update;

  @override
  bool operator ==(Object other) =>
      other is AppUpdateError &&
      message == other.message &&
      update == other.update;

  @override
  int get hashCode => Object.hash(runtimeType, message, update);
}
