part of 'linux_app_update.dart';

mixin _LinuxAppUpdateVerify on _LinuxAppUpdateBase {
  @override
  Future<void> install(
    AvailableUpdate update, {
    void Function(UpdateInstallStage stage, double? progress)? onProgress,
  }) async {
    if (!isSupported) throw AppUpdateException(unsupportedMessage);
    final root = _root!;
    if (!_LinuxAppUpdateBase._versionIdPattern.hasMatch(update.version)) {
      throw AppUpdateException('Invalid release version: ${update.version}');
    }
    final downloadUri = Uri.parse(
      _LinuxAppUpdateFetch._requireHttpsUrl(
        update.downloadUrl,
        kReleaseArchiveName,
      ),
    );
    final checksumUri = Uri.parse(
      _LinuxAppUpdateFetch._requireHttpsUrl(
        update.sha256Url,
        kReleaseChecksumName,
      ),
    );

    Directory? downloadDir;
    Directory? staging;
    try {
      final workDir = downloadDir = await Directory(
        root,
      ).createTemp('.switch-launcher-update-');
      // 1. Download archive + checksum file.
      final archivePath = p.join(workDir.path, kReleaseArchiveName);
      onProgress?.call(UpdateInstallStage.downloading, 0);
      final headers = <String, String>{
        'User-Agent': 'switch-launcher/${update.version}',
      };
      await _httpDownload(
        downloadUri,
        archivePath,
        headers: headers,
        onProgress: (received, total) {
          final double? fraction = (total != null && total > 0)
              ? (received / total).clamp(0.0, 1.0)
              : null;
          onProgress?.call(UpdateInstallStage.downloading, fraction);
        },
      );
      final checksumText = await _httpGet(checksumUri, headers: headers);

      // 2. Verify the signature of the checksum, then the checksum.
      onProgress?.call(UpdateInstallStage.verifying, null);
      await _verifySignature(update, checksumText, workDir.path, headers);
      final expectedHash = _parseExpectedSha256(checksumText);
      final actualHash = await _computeFileSha256(archivePath);
      if (actualHash != expectedHash) {
        throw const AppUpdateException('Checksum mismatch');
      }

      // 3. Extract beside the other versions, check, switch.
      onProgress?.call(UpdateInstallStage.installing, null);
      final extracted = staging = await Directory(
        p.join(root, 'versions'),
      ).createTemp('.staging-');
      await _runChecked([
        'tar',
        '-xzf',
        archivePath,
        '-C',
        extracted.path,
      ], failurePrefix: 'Failed to extract update archive');
      _validateBundle(extracted.path, update.version);
      await _activate(root, extracted, update.version);
    } on AppUpdateException {
      rethrow;
    } on Object catch (e) {
      throw AppUpdateException('Update installation failed: $e', cause: e);
    } finally {
      if (downloadDir != null) await _deleteDirQuietly(downloadDir);
      // Gone already when the update was activated.
      if (staging != null) await _deleteDirQuietly(staging);
    }
  }

  Future<void> _verifySignature(
    AvailableUpdate update,
    String checksumText,
    String workDir,
    Map<String, String> headers,
  ) async {
    if (_publicKey.isEmpty) {
      Log.app.warning(
        'update: no signing key in this build, the release is not '
        'authenticated',
      );
      return;
    }
    final url = update.signatureUrl;
    if (url == null) {
      throw const AppUpdateException('The release is not signed');
    }
    final signature = await _httpGet(
      Uri.parse(
        _LinuxAppUpdateFetch._requireHttpsUrl(url, kReleaseSignatureName),
      ),
      headers: headers,
    );
    final signatureFile = File(p.join(workDir, kReleaseSignatureName));
    final signersFile = File(p.join(workDir, 'allowed_signers'));
    await signatureFile.writeAsString(signature);
    await signersFile.writeAsString(
      allowedSignersLine(_publicKey, update.version),
    );
    final ProcessResult result;
    try {
      result = await _runWithStdin('ssh-keygen', [
        '-Y',
        'verify',
        '-f',
        signersFile.path,
        '-I',
        kReleaseSigningIdentity,
        '-n',
        releaseSignatureNamespace(update.version),
        '-s',
        signatureFile.path,
      ], utf8.encode(checksumText));
    } on ProcessException catch (e) {
      throw AppUpdateException(
        'ssh-keygen is needed to verify the release signature',
        cause: e,
      );
    }
    if (result.exitCode != 0) {
      throw AppUpdateException(
        'Invalid release signature',
        cause: '${result.stderr}'.trim(),
      );
    }
  }

  static String _parseExpectedSha256(String checksumText) {
    final trimmed = checksumText.trim();
    if (trimmed.isEmpty) {
      throw const AppUpdateException('Checksum file is empty');
    }
    final firstToken = trimmed.split(RegExp(r'\s+')).first.toLowerCase();
    if (!_LinuxAppUpdateBase._sha256Pattern.hasMatch(firstToken)) {
      throw const AppUpdateException('Invalid SHA-256 checksum format');
    }
    return firstToken;
  }

  static Future<String> _computeFileSha256(String filePath) async {
    final digest = await sha256.bind(File(filePath).openRead()).first;
    return digest.toString().toLowerCase();
  }

  static void _validateBundle(String bundleDir, String version) {
    for (final entry in kRequiredBundleEntries) {
      final type = FileSystemEntity.typeSync(p.join(bundleDir, entry.path));
      final expected = entry.isDirectory
          ? FileSystemEntityType.directory
          : FileSystemEntityType.file;
      if (type != expected) {
        throw AppUpdateException(
          'Incomplete update bundle: missing ${entry.path}',
        );
      }
    }
    final declared = File(
      p.join(bundleDir, 'VERSION'),
    ).readAsStringSync().trim();
    final parsed = AppVersion.tryParse(declared);
    if (parsed == null || parsed != AppVersion.tryParse(version)) {
      throw AppUpdateException(
        'The archive holds version $declared, not $version',
      );
    }
  }
}
