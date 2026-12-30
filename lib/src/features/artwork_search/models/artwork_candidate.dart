import 'package:flutter/foundation.dart';

/// Online provider that returned an [ArtworkCandidate].
enum ArtworkProviderKind { steamGridDb, steamStore }

/// A downloadable cover image candidate returned by an online artwork provider.
@immutable
class ArtworkCandidate {
  const ArtworkCandidate({
    required this.id,
    required this.title,
    required this.thumbnailUrl,
    required this.imageUrl,
    required this.provider,
    this.fallbackImageUrl,
    this.steamAppId,
    this.steamGridDbId,
    this.releaseYear,
    this.width,
    this.height,
  });

  final String id;
  final String title;
  final Uri thumbnailUrl;
  final Uri imageUrl;
  final Uri? fallbackImageUrl;
  final ArtworkProviderKind provider;
  final int? steamAppId;
  final int? steamGridDbId;
  final int? releaseYear;
  final int? width;
  final int? height;

  @override
  bool operator ==(Object other) =>
      other is ArtworkCandidate &&
      other.id == id &&
      other.title == title &&
      other.thumbnailUrl == thumbnailUrl &&
      other.imageUrl == imageUrl &&
      other.fallbackImageUrl == fallbackImageUrl &&
      other.provider == provider &&
      other.steamAppId == steamAppId &&
      other.steamGridDbId == steamGridDbId &&
      other.releaseYear == releaseYear &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    thumbnailUrl,
    imageUrl,
    fallbackImageUrl,
    provider,
    steamAppId,
    steamGridDbId,
    releaseYear,
    width,
    height,
  );
}
