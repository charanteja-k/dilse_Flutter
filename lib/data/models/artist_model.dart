import 'package:meta/meta.dart';
import '../../features/search/data/datasources/curated_artists_catalog.dart';

/// Pure immutable domain model representing an Artist.
/// Zero Flutter UI dependencies (strictly adheres to AGENTS.md Invariant 3).
@immutable
class ArtistModel {
  final String id;
  final String name;
  final String role;
  final String thumbnailUrl;

  const ArtistModel({
    required this.id,
    required this.name,
    required this.role,
    required this.thumbnailUrl,
  });

  factory ArtistModel.fromJson(Map<String, dynamic> json) {
    final upgraded = PlaylistArtistFilter.upgradeArtistImageUrl(
      (json['image'] ?? json['thumbnailUrl'] ?? '').toString(),
    );
    final cleanArt = PlaylistArtistFilter.isLegitimateArtistImage(upgraded)
        ? upgraded
        : '';

    return ArtistModel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? json['title'] ?? 'Unknown Artist').toString(),
      role: (json['role'] ?? json['description'] ?? 'Artist').toString(),
      thumbnailUrl: cleanArt,
    );
  }

  Map<String, dynamic> toJson() {
    return {'id': id, 'name': name, 'role': role, 'thumbnailUrl': thumbnailUrl};
  }
}
