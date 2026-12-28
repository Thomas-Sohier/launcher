part of 'linux_app_update.dart';

mixin _LinuxAppUpdateFetch on _LinuxAppUpdateBase {
  @override
  Future<AvailableUpdate?> checkLatest(
    String currentVersion, {
    UpdateChannel channel = UpdateChannel.stable,
  }) async {
    if (!_LinuxAppUpdateBase._repoPattern.hasMatch(_repo)) {
      throw AppUpdateException('Invalid update repository: $_repo');
    }
    final current = AppVersion.tryParse(currentVersion);
    if (current == null) {
      throw AppUpdateException('Invalid current version: $currentVersion');
    }

    final beta = channel == UpdateChannel.beta;
    final uri = Uri.https(
      'api.github.com',
      '/repos/$_repo/releases${beta ? '' : '/latest'}',
      beta ? const {'per_page': '30'} : null,
    );
    final String body;
    try {
      body = await _httpGet(
        uri,
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'switch-launcher/$currentVersion',
        },
      );
    } on AppUpdateHttpException catch (e) {
      // Nothing published yet.
      if (e.statusCode == HttpStatus.notFound) return null;
      rethrow;
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException catch (e) {
      throw AppUpdateException('Invalid release response JSON', cause: e);
    }

    final Map<String, Object?> release;
    final AppVersion latest;
    if (beta) {
      if (decoded is! List<Object?>) {
        throw const AppUpdateException('Invalid release response format');
      }
      final published = <({AppVersion version, Map<String, Object?> release})>[
        for (final item in decoded)
          if (item is Map<String, Object?> && item['draft'] != true)
            if (item['tag_name'] case final String tag)
              if (AppVersion.tryParse(tag) case final version?)
                (version: version, release: item),
      ]..sort((a, b) => b.version.compareTo(a.version));
      if (published.isEmpty) return null;
      latest = published.first.version;
      release = published.first.release;
    } else {
      if (decoded is! Map<String, Object?>) {
        throw const AppUpdateException('Invalid release response format');
      }
      final tag = decoded['tag_name'];
      if (tag is! String || tag.trim().isEmpty) {
        throw const AppUpdateException('Release response missing tag_name');
      }
      final version = AppVersion.tryParse(tag);
      if (version == null) {
        throw AppUpdateException('Invalid release version tag: $tag');
      }
      release = decoded;
      latest = version;
    }
    if (latest.compareTo(current) <= 0) return null;

    final rawNotes = release['body'];
    var notes = rawNotes is String ? rawNotes : '';
    if (notes.length > kMaxReleaseNotesLength) {
      notes = '${notes.substring(0, kMaxReleaseNotesLength)}…';
    }
    final rawAssets = release['assets'];
    if (rawAssets is! List<Object?>) {
      throw const AppUpdateException('Release response missing assets');
    }

    Map<String, Object?>? findAsset(String name) {
      for (final item in rawAssets) {
        if (item is Map<String, Object?> && item['name'] == name) {
          return item;
        }
      }
      return null;
    }

    Map<String, Object?> requireAsset(String name) =>
        findAsset(name) ??
        (throw AppUpdateException('Release is missing $name'));

    final archive = requireAsset(kReleaseArchiveName);
    final checksum = requireAsset(kReleaseChecksumName);
    final signature = findAsset(kReleaseSignatureName);
    final size = archive['size'];
    final tagName = release['tag_name'];

    return AvailableUpdate(
      version: latest.toString(),
      tagName: tagName is String ? tagName : 'v$latest',
      notes: notes,
      downloadUrl: _requireHttpsUrl(
        archive['browser_download_url'],
        kReleaseArchiveName,
      ),
      sha256Url: _requireHttpsUrl(
        checksum['browser_download_url'],
        kReleaseChecksumName,
      ),
      signatureUrl: signature == null
          ? null
          : _requireHttpsUrl(
              signature['browser_download_url'],
              kReleaseSignatureName,
            ),
      sizeBytes: size is int ? size : null,
    );
  }

  static String _requireHttpsUrl(Object? raw, String assetName) {
    if (raw is! String || raw.trim().isEmpty) {
      throw AppUpdateException('Missing download URL for $assetName');
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw AppUpdateException('Invalid download URL for $assetName');
    }
    return raw;
  }
}

Future<HttpClientResponse> _open(
  HttpClient client,
  Uri uri,
  Map<String, String> headers,
) async {
  final request = await client
      .getUrl(uri)
      .timeout(_LinuxAppUpdateBase._httpTimeout);
  request.followRedirects = true;
  request.maxRedirects = 5;
  for (final entry in headers.entries) {
    request.headers.set(entry.key, entry.value);
  }
  final response = await request.close().timeout(
    _LinuxAppUpdateBase._httpTimeout,
  );
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw AppUpdateHttpException(
      'HTTP ${response.statusCode} while contacting ${uri.host}',
      response.statusCode,
    );
  }
  return response;
}

Future<String> _defaultHttpGet(
  Uri uri, {
  Map<String, String> headers = const {},
}) async {
  final client = HttpClient()
    ..connectionTimeout = _LinuxAppUpdateBase._httpTimeout;
  try {
    final response = await _open(client, uri, headers);
    final bytes = BytesBuilder(copy: false);
    await receiveBounded(response, bytes.add, maxBytes: kMaxTextBytes);
    return utf8.decode(bytes.takeBytes());
  } on AppUpdateException {
    rethrow;
  } on Object catch (e) {
    throw AppUpdateException('Network request failed: $e', cause: e);
  } finally {
    client.close(force: true);
  }
}

Future<void> _defaultHttpDownload(
  Uri uri,
  String destinationPath, {
  Map<String, String> headers = const {},
  void Function(int receivedBytes, int? totalBytes)? onProgress,
}) async {
  final client = HttpClient()
    ..connectionTimeout = _LinuxAppUpdateBase._httpTimeout;
  try {
    final response = await _open(client, uri, headers);
    final sink = File(destinationPath).openWrite();
    try {
      await receiveBounded(
        response,
        sink.add,
        maxBytes: kMaxArchiveBytes,
        totalBytes: response.contentLength > 0 ? response.contentLength : null,
        onProgress: onProgress,
      );
      await sink.flush();
    } finally {
      await sink.close();
    }
  } on AppUpdateException {
    rethrow;
  } on Object catch (e) {
    throw AppUpdateException('Download failed: $e', cause: e);
  } finally {
    client.close(force: true);
  }
}
