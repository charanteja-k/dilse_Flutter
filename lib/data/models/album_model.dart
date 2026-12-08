import 'package:meta/meta.dart';
import '../../core/utils/image_utils.dart';

/// Pure immutable domain model representing an Album.
/// Zero Flutter UI dependencies (strictly adheres to AGENTS.md Invariant 3).
@immutable
class AlbumModel {
  final String id;
  final String title;
  final String subtitle;
  final String artist;
  final String year;
  final String language;
  final String thumbnailUrl;
  final int songCount;

  const AlbumModel({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.artist,
    required this.year,
    required this.language,
    required this.thumbnailUrl,
    required this.songCount,
  });

  AlbumModel copyWith({
    String? id,
    String? title,
    String? subtitle,
    String? artist,
    String? year,
    String? language,
    String? thumbnailUrl,
    int? songCount,
  }) {
    return AlbumModel(
      id: id ?? this.id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      artist: artist ?? this.artist,
      year: year ?? this.year,
      language: language ?? this.language,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      songCount: songCount ?? this.songCount,
    );
  }

  factory AlbumModel.fromJson(Map<String, dynamic> json) {
    final moreInfo = json['more_info'] is Map ? json['more_info'] as Map : {};
    final rawCount =
        moreInfo['song_count'] ??
        json['song_count'] ??
        json['songCount'] ??
        '0';
    final count = rawCount is int
        ? rawCount
        : (int.tryParse(rawCount.toString()) ?? 0);

    final rawArt = ImageUtils.extractRawImageCandidate(json);
    final cleanArt = ImageUtils.sanitizeAndUpgradeArtworkUrl(rawArt);

    var resolvedTitle = ImageUtils.decodeHtmlEntities(
      (json['title'] ?? json['name'] ?? 'Unknown Album').toString(),
    );
    if (resolvedTitle.isEmpty) resolvedTitle = 'Unknown Album';

    if (ImageUtils.hasIndicUnicode(resolvedTitle) && cleanArt.isNotEmpty) {
      final romanized = ImageUtils.extractRomanizedSlugFromSaavnUrl(cleanArt);
      if (romanized != null && romanized.isNotEmpty) {
        resolvedTitle = romanized;
      }
    }

    final resolvedSubtitle = ImageUtils.decodeHtmlEntities(
      (json['subtitle'] ?? '').toString(),
    );
    final resolvedArtist = ImageUtils.decodeHtmlEntities(
      (moreInfo['music'] ??
              json['artist'] ??
              json['subtitle'] ??
              'DilSe Artist')
          .toString(),
    );

    return AlbumModel(
      id: (json['id'] ?? '').toString(),
      title: resolvedTitle,
      subtitle: resolvedSubtitle,
      artist: resolvedArtist,
      year: (json['year'] ?? moreInfo['year'] ?? '').toString(),
      language: (json['language'] ?? moreInfo['language'] ?? '').toString(),
      thumbnailUrl: cleanArt,
      songCount: count,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'subtitle': subtitle,
      'artist': artist,
      'year': year,
      'language': language,
      'thumbnailUrl': thumbnailUrl,
      'songCount': songCount,
    };
  }
}
