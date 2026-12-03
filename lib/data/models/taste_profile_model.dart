import 'dart:convert';
import 'package:meta/meta.dart';

/// Genre definition used during login Taste Onboarding and [TasteMatrixScorer] calibration.
@immutable
class TasteGenreOption {
  final String id;
  final String label;
  final String tagline;
  final List<String> keywords;

  const TasteGenreOption({
    required this.id,
    required this.label,
    required this.tagline,
    required this.keywords,
  });
}

/// Curated artist seed tagged with primary languages and genres so onboarding
/// displays culturally relevant artists whose portraits resolve live via catalog search.
@immutable
class TasteArtistSeed {
  final String name;
  final List<String> languages;
  final List<String> genreIds;

  const TasteArtistSeed({
    required this.name,
    required this.languages,
    required this.genreIds,
  });
}

/// Persisted user taste profile gathered during login onboarding.
@immutable
class TasteProfile {
  final String? cityId;
  final List<String> languages;
  final List<String> lovedGenres;
  final List<String> likedGenres;
  final List<String> dislikedGenres;
  final List<String> lovedArtists;
  final List<String> likedArtists;
  final List<String> preferredVibes;
  final int completedAtMs;

  const TasteProfile({
    this.cityId,
    this.languages = const [],
    this.lovedGenres = const [],
    this.likedGenres = const [],
    this.dislikedGenres = const [],
    this.lovedArtists = const [],
    this.likedArtists = const [],
    this.preferredVibes = const [],
    this.completedAtMs = 0,
  });

  static const TasteProfile empty = TasteProfile();

  bool get isEmpty =>
      languages.isEmpty &&
      lovedGenres.isEmpty &&
      likedGenres.isEmpty &&
      lovedArtists.isEmpty &&
      likedArtists.isEmpty &&
      preferredVibes.isEmpty;

  Map<String, dynamic> toJson() => {
    'cityId': cityId,
    'languages': languages,
    'lovedGenres': lovedGenres,
    'likedGenres': likedGenres,
    'dislikedGenres': dislikedGenres,
    'lovedArtists': lovedArtists,
    'likedArtists': likedArtists,
    'preferredVibes': preferredVibes,
    'completedAtMs': completedAtMs,
  };

  factory TasteProfile.fromJson(Map<String, dynamic> json) {
    List<String> strList(String key) {
      final raw = json[key];
      if (raw is! List) return const [];
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }

    return TasteProfile(
      cityId: json['cityId']?.toString(),
      languages: strList('languages').map((e) => e.toLowerCase()).toList(),
      lovedGenres: strList('lovedGenres'),
      likedGenres: strList('likedGenres'),
      dislikedGenres: strList('dislikedGenres'),
      lovedArtists: strList('lovedArtists'),
      likedArtists: strList('likedArtists'),
      preferredVibes: strList('preferredVibes'),
      completedAtMs: (json['completedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  String encode() => jsonEncode(toJson());

  static TasteProfile? tryDecode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is Map) {
        return TasteProfile.fromJson(Map<String, dynamic>.from(map));
      }
    } catch (_) {}
    return null;
  }
}

/// Curated multi-regional genre and artist catalog powering the login Taste Onboarding wizard.
class TasteCatalog {
  TasteCatalog._();

  static const List<({String id, String label, String scriptHint})> languages =
      [
        (id: 'telugu', label: 'Telugu', scriptHint: 'తెలుగు'),
        (id: 'hindi', label: 'Hindi', scriptHint: 'हिन्दी'),
        (id: 'tamil', label: 'Tamil', scriptHint: 'தமிழ்'),
        (id: 'punjabi', label: 'Punjabi', scriptHint: 'ਪੰਜਾਬੀ'),
        (id: 'english', label: 'English', scriptHint: 'Global'),
        (id: 'kannada', label: 'Kannada', scriptHint: 'ಕನ್ನಡ'),
        (id: 'malayalam', label: 'Malayalam', scriptHint: 'മലയാളം'),
        (id: 'bengali', label: 'Bengali', scriptHint: 'বাংলা'),
        (id: 'marathi', label: 'Marathi', scriptHint: 'मराठी'),
      ];

  static const List<TasteGenreOption> genres = [
    TasteGenreOption(
      id: 'melody',
      label: 'Acoustic & Melody',
      tagline: 'Warm vocal melodies',
      keywords: ['acoustic', 'unplugged', 'melody', 'love', 'romantic'],
    ),
    TasteGenreOption(
      id: 'film_ost',
      label: 'Film OST & Mass',
      tagline: 'Cinema soundtracks & anthems',
      keywords: ['from', 'soundtrack', 'mass', 'theme', 'title'],
    ),
    TasteGenreOption(
      id: 'hip_hop',
      label: 'Hip-Hop & Rap',
      tagline: 'Bars, 808s & flow',
      keywords: ['rap', 'hip hop', 'freestyle', 'drill', 'trap'],
    ),
    TasteGenreOption(
      id: 'indie',
      label: 'Indie & Alt',
      tagline: 'Independent & fresh voices',
      keywords: ['indie', 'alternative', 'singer', 'alt'],
    ),
    TasteGenreOption(
      id: 'lofi',
      label: 'Lofi & Focus',
      tagline: 'Chillhop & instrumental',
      keywords: ['lofi', 'instrumental', 'piano', 'flute', 'ambient'],
    ),
    TasteGenreOption(
      id: 'rnb_soul',
      label: 'R&B & Soul',
      tagline: 'Midnight grooves & velvet',
      keywords: ['r&b', 'soul', 'night', 'slow'],
    ),
    TasteGenreOption(
      id: 'pop',
      label: 'Pop & Synth',
      tagline: 'Hooks & synthwave shine',
      keywords: ['pop', 'synth', 'dance pop', 'hit'],
    ),
    TasteGenreOption(
      id: 'electronic',
      label: 'Electronic & Club',
      tagline: 'Festival bass & synth',
      keywords: ['electronic', 'edm', 'house', 'club', 'dj'],
    ),
    TasteGenreOption(
      id: 'bhangra',
      label: 'Punjabi & Bhangra',
      tagline: 'Dhol, urban bass & drive',
      keywords: ['bhangra', 'jatt', 'punjab', 'gabru', 'brown'],
    ),
    TasteGenreOption(
      id: 'sufi_folk',
      label: 'Sufi & Folk',
      tagline: 'Rooted classics & ghazals',
      keywords: ['sufi', 'folk', 'classical', 'qawwali', 'ghazal'],
    ),
    TasteGenreOption(
      id: 'rock',
      label: 'Rock & Classic',
      tagline: 'Guitars, riffs & legends',
      keywords: ['rock', 'guitar', 'classic', 'band'],
    ),
    TasteGenreOption(
      id: 'devotional',
      label: 'Sacred & Calm',
      tagline: 'Peaceful devotional chants',
      keywords: ['stotra', 'bhakti', 'devotional', 'mantra', 'chalisa'],
    ),
  ];

  static const List<({String id, String label, String subtitle})> vibes = [
    (
      id: 'chill',
      label: 'Acoustic & Chill',
      subtitle: 'Unwind & acoustic vibes',
    ),
    (id: 'focus', label: 'Deep Focus', subtitle: 'Study & instrumentals'),
    (id: 'workout', label: 'High Energy', subtitle: 'Mass beats & workout'),
    (id: 'night', label: 'Midnight Drives', subtitle: 'Late-night R&B & soul'),
    (id: 'party', label: 'Club & Party', subtitle: 'Upbeat floor anthems'),
  ];

  static const List<TasteArtistSeed> artists = [
    // Telugu / South India
    TasteArtistSeed(
      name: 'Sid Sriram',
      languages: ['telugu', 'tamil'],
      genreIds: ['melody', 'rnb_soul', 'film_ost'],
    ),
    TasteArtistSeed(
      name: 'Anirudh Ravichander',
      languages: ['tamil', 'telugu', 'hindi'],
      genreIds: ['film_ost', 'electronic', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Devi Sri Prasad',
      languages: ['telugu', 'tamil'],
      genreIds: ['film_ost', 'melody'],
    ),
    TasteArtistSeed(
      name: 'Thaman S',
      languages: ['telugu', 'tamil'],
      genreIds: ['film_ost', 'electronic'],
    ),
    TasteArtistSeed(
      name: 'M.M. Keeravaani',
      languages: ['telugu', 'hindi'],
      genreIds: ['film_ost', 'sufi_folk'],
    ),
    TasteArtistSeed(
      name: 'Mickey J Meyer',
      languages: ['telugu'],
      genreIds: ['melody', 'indie'],
    ),
    TasteArtistSeed(
      name: 'Anurag Kulkarni',
      languages: ['telugu'],
      genreIds: ['melody', 'film_ost'],
    ),
    TasteArtistSeed(
      name: 'A.R. Rahman',
      languages: ['tamil', 'hindi', 'telugu', 'malayalam'],
      genreIds: ['film_ost', 'sufi_folk', 'melody'],
    ),
    TasteArtistSeed(
      name: 'Yuvan Shankar Raja',
      languages: ['tamil'],
      genreIds: ['melody', 'rnb_soul', 'film_ost'],
    ),
    TasteArtistSeed(
      name: 'Harris Jayaraj',
      languages: ['tamil', 'telugu'],
      genreIds: ['melody', 'film_ost'],
    ),
    TasteArtistSeed(
      name: 'G.V. Prakash Kumar',
      languages: ['tamil', 'telugu'],
      genreIds: ['melody', 'rock'],
    ),
    TasteArtistSeed(
      name: 'Sushin Shyam',
      languages: ['malayalam'],
      genreIds: ['electronic', 'film_ost', 'indie'],
    ),
    TasteArtistSeed(
      name: 'Vineeth Sreenivasan',
      languages: ['malayalam'],
      genreIds: ['melody', 'indie'],
    ),
    TasteArtistSeed(
      name: 'Vijay Prakash',
      languages: ['kannada', 'telugu', 'hindi'],
      genreIds: ['melody', 'sufi_folk'],
    ),
    TasteArtistSeed(
      name: 'Sanjith Hegde',
      languages: ['kannada'],
      genreIds: ['indie', 'melody'],
    ),
    // Hindi / Pan-India
    TasteArtistSeed(
      name: 'Arijit Singh',
      languages: ['hindi', 'bengali'],
      genreIds: ['melody', 'sufi_folk', 'film_ost'],
    ),
    TasteArtistSeed(
      name: 'Pritam',
      languages: ['hindi', 'bengali'],
      genreIds: ['film_ost', 'melody', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Shreya Ghoshal',
      languages: [
        'hindi',
        'bengali',
        'telugu',
        'tamil',
        'kannada',
        'malayalam',
        'marathi',
      ],
      genreIds: ['melody', 'sufi_folk'],
    ),
    TasteArtistSeed(
      name: 'Atif Aslam',
      languages: ['hindi', 'punjabi'],
      genreIds: ['melody', 'sufi_folk', 'rock'],
    ),
    TasteArtistSeed(
      name: 'Vishal-Shekhar',
      languages: ['hindi'],
      genreIds: ['pop', 'film_ost', 'electronic'],
    ),
    TasteArtistSeed(
      name: 'Amit Trivedi',
      languages: ['hindi'],
      genreIds: ['indie', 'sufi_folk', 'rock'],
    ),
    TasteArtistSeed(
      name: 'Anuv Jain',
      languages: ['hindi'],
      genreIds: ['indie', 'melody', 'lofi'],
    ),
    TasteArtistSeed(
      name: 'Ritviz',
      languages: ['hindi'],
      genreIds: ['electronic', 'indie', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Ajay-Atul',
      languages: ['marathi', 'hindi'],
      genreIds: ['film_ost', 'sufi_folk'],
    ),
    TasteArtistSeed(
      name: 'Anupam Roy',
      languages: ['bengali', 'hindi'],
      genreIds: ['indie', 'melody'],
    ),
    // Punjabi
    TasteArtistSeed(
      name: 'Diljit Dosanjh',
      languages: ['punjabi', 'hindi'],
      genreIds: ['bhangra', 'pop', 'hip_hop'],
    ),
    TasteArtistSeed(
      name: 'AP Dhillon',
      languages: ['punjabi'],
      genreIds: ['hip_hop', 'rnb_soul', 'bhangra'],
    ),
    TasteArtistSeed(
      name: 'Karan Aujla',
      languages: ['punjabi'],
      genreIds: ['hip_hop', 'bhangra'],
    ),
    TasteArtistSeed(
      name: 'Shubh',
      languages: ['punjabi'],
      genreIds: ['hip_hop', 'bhangra'],
    ),
    // Global / English
    TasteArtistSeed(
      name: 'The Weeknd',
      languages: ['english'],
      genreIds: ['rnb_soul', 'pop', 'electronic'],
    ),
    TasteArtistSeed(
      name: 'Kendrick Lamar',
      languages: ['english'],
      genreIds: ['hip_hop'],
    ),
    TasteArtistSeed(
      name: 'Frank Ocean',
      languages: ['english'],
      genreIds: ['rnb_soul', 'indie'],
    ),
    TasteArtistSeed(
      name: 'Drake',
      languages: ['english'],
      genreIds: ['hip_hop', 'rnb_soul'],
    ),
    TasteArtistSeed(
      name: 'Dua Lipa',
      languages: ['english'],
      genreIds: ['pop', 'electronic'],
    ),
    TasteArtistSeed(
      name: 'Coldplay',
      languages: ['english'],
      genreIds: ['rock', 'indie', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Hans Zimmer',
      languages: ['english'],
      genreIds: ['lofi', 'film_ost'],
    ),
    TasteArtistSeed(
      name: 'Tame Impala',
      languages: ['english'],
      genreIds: ['indie', 'electronic', 'rock'],
    ),
  ];
}
