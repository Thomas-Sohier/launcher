// Images the tiles can show, recognised by their first bytes rather than by
// their name: a cache file or a renamed cover must still decode.

/// Bigger files are refused before being read: no cover needs more, and a
/// mislabelled disk image must not be loaded whole.
const maxArtworkBytes = 16 * 1024 * 1024;

const _png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

/// Whether [bytes] is within [maxArtworkBytes] and decodes as PNG, JPEG or
/// WebP.
bool isValidArtworkBytes(List<int> bytes) =>
    bytes.length <= maxArtworkBytes && isDisplayableImage(bytes);

/// PNG, JPEG or WebP, from at least the first 12 bytes of the file.
bool isDisplayableImage(List<int> head) =>
    isPng(head) ||
    _startsWith(head, const [0xff, 0xd8, 0xff]) ||
    (_startsWith(head, 'RIFF'.codeUnits) &&
        head.length >= 12 &&
        String.fromCharCodes(head.sublist(8, 12)) == 'WEBP');

bool isPng(List<int> head) => _startsWith(head, _png);

bool _startsWith(List<int> bytes, List<int> prefix) {
  if (bytes.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[i] != prefix[i]) return false;
  }
  return true;
}
