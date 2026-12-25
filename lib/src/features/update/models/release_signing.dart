/// Names and signature parameters of a published release. Pure Dart:
/// `tool/release.dart` imports it too.
library;

const kReleaseArchiveName = 'switch-launcher-linux-x86_64.tar.gz';
const kReleaseChecksumName = '$kReleaseArchiveName.sha256';
const kReleaseSignatureName = '$kReleaseChecksumName.sig';

/// The SSH public key (`ssh-ed25519 AAAA…`) whose holder signs releases.
///
/// Empty: signatures are not checked (a warning is logged). Once set, an
/// unsigned or badly signed release is refused, and `tool/release.dart`
/// refuses to publish without signing.
const kReleaseSigningPublicKey =
    'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMUHv5h2WJ49qgPMlankqeqCTYXGHblYICGCpoD1py7H';

/// Principal of the signer in the `allowed_signers` file.
const kReleaseSigningIdentity = 'release@switch-launcher';

/// Bound to the version, so that a signed older release cannot be served
/// again under a newer tag.
String releaseSignatureNamespace(String version) =>
    'switch-launcher-release-v$version';

/// Content of the `allowed_signers` file of `ssh-keygen -Y verify`.
String allowedSignersLine(String publicKey, String version) =>
    '$kReleaseSigningIdentity '
    'namespaces="${releaseSignatureNamespace(version)}" $publicKey\n';
