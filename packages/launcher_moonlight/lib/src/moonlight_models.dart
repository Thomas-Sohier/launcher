import 'dart:typed_data';

/// Values the Moonlight contract is written in.
///
/// Deliberately poor in technical detail: no file paths, no `file:` URIs, no
/// CLI flags, no helper JSON, no exit codes. A backend translates its own layer
/// into these types (and back), so the catalogue, Settings and the shell never
/// handle a protocol artefact — and swapping the backend never means rewriting
/// the callers. See AGENTS.md §Portabilité.

/// Failure of a Moonlight operation, in the contract's own vocabulary.
///
/// Implementations translate whatever their layer produced (helper JSON,
/// missing binary, refused pair, non-zero exit) into this single type; callers
/// only ever catch this one.
class MoonlightException implements Exception {
  const MoonlightException(this.message, {this.exitCode});

  final String message;
  final int? exitCode;

  @override
  String toString() => 'MoonlightException: $message';
}

/// One application advertised by a host.
///
/// Only what a tile needs. Whether box art exists, and where it lives, is the
/// port's business ([MoonlightPort.artwork]).
class MoonlightApplication {
  const MoonlightApplication({required this.id, required this.title});

  final int id;
  final String title;

  @override
  bool operator ==(Object other) =>
      other is MoonlightApplication && id == other.id && title == other.title;

  @override
  int get hashCode => Object.hash(id, title);
}

/// A Sunshine host reported by a discovery lookup.
class DiscoveredMoonlightHost {
  const DiscoveredMoonlightHost({required this.address, required this.name});

  final String address;
  final String name;
}

/// Box art of one application, as data.
///
/// Bytes rather than a path or a location: the backend may have downloaded it
/// to a temporary file, decoded it in memory or received it over a socket, and
/// none of that reaches the caller. Caching, validating and locating the image
/// are application concerns.
class MoonlightArtwork {
  const MoonlightArtwork(this.bytes);

  final Uint8List bytes;
}
