import 'dart:convert';
import 'package:meta/meta.dart';

/// Genre definition used during login Taste Onboarding and [TasteMatrixScorer] calibration.
@immutable
class TasteGenreOption {
  final String id;
  final String label;
  final String tagline;
  final List<String> keywords;
  final String previewQuery;

  const TasteGenreOption({
    required this.id,
    required this.label,
    required this.tagline,
    required this.keywords,
    this.previewQuery = '',
  });
}

/// Curated artist seed tagged with primary languages and genres so onboarding
/// displays culturally relevant + global artists with live portrait resolution.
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

  bool get hasGenreSelection =>
      lovedGenres.isNotEmpty || likedGenres.isNotEmpty;

  bool get hasArtistSelection =>
      lovedArtists.isNotEmpty || likedArtists.isNotEmpty;

  bool get isComplete =>
      languages.isNotEmpty &&
      hasGenreSelection &&
      hasArtistSelection &&
      preferredVibes.isNotEmpty;

  bool get isEmpty =>
      languages.isEmpty &&
      lovedGenres.isEmpty &&
      likedGenres.isEmpty &&
      lovedArtists.isEmpty &&
      likedArtists.isEmpty &&
      preferredVibes.isEmpty;

  TasteProfile copyWith({
    String? cityId,
    List<String>? languages,
    List<String>? lovedGenres,
    List<String>? likedGenres,
    List<String>? dislikedGenres,
    List<String>? lovedArtists,
    List<String>? likedArtists,
    List<String>? preferredVibes,
    int? completedAtMs,
  }) {
    return TasteProfile(
      cityId: cityId ?? this.cityId,
      languages: languages ?? this.languages,
      lovedGenres: lovedGenres ?? this.lovedGenres,
      likedGenres: likedGenres ?? this.likedGenres,
      dislikedGenres: dislikedGenres ?? this.dislikedGenres,
      lovedArtists: lovedArtists ?? this.lovedArtists,
      likedArtists: likedArtists ?? this.likedArtists,
      preferredVibes: preferredVibes ?? this.preferredVibes,
      completedAtMs: completedAtMs ?? this.completedAtMs,
    );
  }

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

/// Curated multi-regional & global genre and artist catalog powering login Taste Onboarding.
class TasteCatalog {
  TasteCatalog._();

  static const List<({String id, String label, String scriptHint})> languages =
      [
        (id: 'english', label: 'English', scriptHint: 'Global'),
        (id: 'spanish', label: 'Spanish', scriptHint: 'Español'),
        (id: 'korean', label: 'Korean', scriptHint: '한국어'),
        (id: 'japanese', label: 'Japanese', scriptHint: '日本語'),
        (id: 'hindi', label: 'Hindi', scriptHint: 'हिन्दी'),
        (id: 'telugu', label: 'Telugu', scriptHint: 'తెలుగు'),
        (id: 'tamil', label: 'Tamil', scriptHint: 'தமிழ்'),
        (id: 'punjabi', label: 'Punjabi', scriptHint: 'ਪੰਜਾਬੀ'),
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
      previewQuery: 'Ed Sheeran Sam Smith Acoustic',
    ),
    TasteGenreOption(
      id: 'film_ost',
      label: 'Cinema & Soundtracks',
      tagline: 'Orchestral scores & themes',
      keywords: ['from', 'soundtrack', 'score', 'theme', 'title'],
      previewQuery: 'Hans Zimmer Interstellar Oppenheimer OST',
    ),
    TasteGenreOption(
      id: 'hip_hop',
      label: 'Hip-Hop & Rap',
      tagline: 'Bars, 808s & flow',
      keywords: ['rap', 'hip hop', 'freestyle', 'drill', 'trap'],
      previewQuery: 'Kendrick Lamar DAMN',
    ),
    TasteGenreOption(
      id: 'indie',
      label: 'Indie & Alt',
      tagline: 'Independent & fresh voices',
      keywords: ['indie', 'alternative', 'singer', 'alt'],
      previewQuery: 'Phoebe Bridgers Vance Joy Indie',
    ),
    TasteGenreOption(
      id: 'lofi',
      label: 'Lofi & Focus',
      tagline: 'Chillhop & instrumental',
      keywords: ['lofi', 'instrumental', 'piano', 'flute', 'ambient'],
      previewQuery: 'Ludovico Einaudi Experience',
    ),
    TasteGenreOption(
      id: 'rnb_soul',
      label: 'R&B & Soul',
      tagline: 'Midnight grooves & velvet',
      keywords: ['r&b', 'soul', 'night', 'slow'],
      previewQuery: 'The Weeknd After Hours',
    ),
    TasteGenreOption(
      id: 'pop',
      label: 'Pop & Synth',
      tagline: 'Hooks & synthwave shine',
      keywords: ['pop', 'synth', 'dance pop', 'hit'],
      previewQuery: 'Dua Lipa Future Nostalgia',
    ),
    TasteGenreOption(
      id: 'electronic',
      label: 'Electronic & Club',
      tagline: 'Festival bass & synth',
      keywords: ['electronic', 'edm', 'house', 'club', 'dj'],
      previewQuery: 'Fred again Delilah',
    ),
    TasteGenreOption(
      id: 'bhangra',
      label: 'Afrobeats & Bhangra',
      tagline: 'Global groove, bass & drive',
      keywords: ['afrobeats', 'bhangra', 'reggaeton', 'rhythm', 'groove'],
      previewQuery: 'Rema Burna Boy Diljit Dosanjh',
    ),
    TasteGenreOption(
      id: 'sufi_folk',
      label: 'Acoustic Folk & Sufi',
      tagline: 'Soulful roots & timeless poetry',
      keywords: ['folk', 'sufi', 'classical', 'qawwali', 'ghazal'],
      previewQuery: 'Hozier Mumford Sons Kun Faya Kun',
    ),
    TasteGenreOption(
      id: 'rock',
      label: 'Rock & Alt',
      tagline: 'Guitars, riffs & legends',
      keywords: ['rock', 'guitar', 'classic', 'band'],
      previewQuery: 'Coldplay Viva La Vida',
    ),
    TasteGenreOption(
      id: 'classical',
      label: 'Classical',
      tagline: 'Timeless strings & piano',
      keywords: ['classical', 'piano', 'orchestra', 'strings', 'violin'],
      previewQuery: 'Max Richter Vivaldi Four Seasons',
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
    // Global Chart-Toppers (English & Worldwide first)
    TasteArtistSeed(
      name: 'The Weeknd',
      languages: ['english'],
      genreIds: ['rnb_soul', 'pop', 'electronic'],
    ),
    TasteArtistSeed(
      name: 'Taylor Swift',
      languages: ['english'],
      genreIds: ['pop', 'indie'],
    ),
    TasteArtistSeed(
      name: 'Drake',
      languages: ['english'],
      genreIds: ['hip_hop', 'rnb_soul'],
    ),
    TasteArtistSeed(
      name: 'Kendrick Lamar',
      languages: ['english'],
      genreIds: ['hip_hop'],
    ),
    TasteArtistSeed(
      name: 'Billie Eilish',
      languages: ['english'],
      genreIds: ['indie', 'pop', 'lofi'],
    ),
    TasteArtistSeed(
      name: 'Travis Scott',
      languages: ['english'],
      genreIds: ['hip_hop', 'electronic'],
    ),
    TasteArtistSeed(
      name: 'Dua Lipa',
      languages: ['english'],
      genreIds: ['pop', 'electronic'],
    ),
    TasteArtistSeed(
      name: 'Post Malone',
      languages: ['english'],
      genreIds: ['hip_hop', 'pop', 'rock'],
    ),
    TasteArtistSeed(
      name: 'Sabrina Carpenter',
      languages: ['english'],
      genreIds: ['pop'],
    ),
    TasteArtistSeed(
      name: 'Bruno Mars',
      languages: ['english'],
      genreIds: ['pop', 'rnb_soul'],
    ),
    TasteArtistSeed(
      name: 'Coldplay',
      languages: ['english'],
      genreIds: ['rock', 'indie', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Lana Del Rey',
      languages: ['english'],
      genreIds: ['indie', 'rnb_soul'],
    ),
    TasteArtistSeed(
      name: 'SZA',
      languages: ['english'],
      genreIds: ['rnb_soul', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Ed Sheeran',
      languages: ['english'],
      genreIds: ['melody', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Justin Bieber',
      languages: ['english'],
      genreIds: ['pop', 'rnb_soul'],
    ),
    TasteArtistSeed(
      name: 'Metro Boomin',
      languages: ['english'],
      genreIds: ['hip_hop', 'electronic'],
    ),
    TasteArtistSeed(
      name: 'Fred again..',
      languages: ['english'],
      genreIds: ['electronic', 'lofi'],
    ),
    TasteArtistSeed(
      name: 'Charlie Puth',
      languages: ['english'],
      genreIds: ['pop', 'rnb_soul'],
    ),
    TasteArtistSeed(
      name: 'Imagine Dragons',
      languages: ['english'],
      genreIds: ['rock', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Ariana Grande',
      languages: ['english'],
      genreIds: ['pop', 'rnb_soul'],
    ),
    TasteArtistSeed(
      name: 'Frank Ocean',
      languages: ['english'],
      genreIds: ['rnb_soul', 'indie'],
    ),
    TasteArtistSeed(
      name: 'Hans Zimmer',
      languages: ['english'],
      genreIds: ['lofi', 'classical', 'film_ost'],
    ),
    TasteArtistSeed(
      name: 'Tame Impala',
      languages: ['english'],
      genreIds: ['indie', 'electronic', 'rock'],
    ),
    TasteArtistSeed(
      name: 'Bad Bunny',
      languages: ['spanish'],
      genreIds: ['hip_hop', 'pop', 'bhangra'],
    ),
    TasteArtistSeed(
      name: 'BTS',
      languages: ['korean', 'english'],
      genreIds: ['pop', 'hip_hop'],
    ),
    TasteArtistSeed(
      name: 'Chappell Roan',
      languages: ['english'],
      genreIds: ['pop', 'indie'],
    ),
    TasteArtistSeed(
      name: 'Eminem',
      languages: ['english'],
      genreIds: ['hip_hop'],
    ),
    TasteArtistSeed(
      name: 'Olivia Rodrigo',
      languages: ['english'],
      genreIds: ['pop', 'rock', 'indie'],
    ),
    TasteArtistSeed(
      name: 'Hozier',
      languages: ['english'],
      genreIds: ['sufi_folk', 'indie', 'melody'],
    ),

    // South India (Telugu, Tamil, Kannada, Malayalam)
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
      name: 'A.R. Rahman',
      languages: ['tamil', 'hindi', 'telugu', 'malayalam'],
      genreIds: ['film_ost', 'sufi_folk', 'melody', 'classical'],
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
      genreIds: ['film_ost', 'sufi_folk', 'classical'],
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
      name: 'Santhosh Narayanan',
      languages: ['tamil', 'telugu'],
      genreIds: ['indie', 'film_ost', 'hip_hop'],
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
      name: 'K.S. Chithra',
      languages: ['malayalam', 'telugu', 'tamil'],
      genreIds: ['melody', 'classical'],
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
    TasteArtistSeed(
      name: 'Armaan Malik',
      languages: ['telugu', 'hindi', 'kannada'],
      genreIds: ['melody', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Ilaiyaraaja',
      languages: ['tamil', 'telugu', 'malayalam'],
      genreIds: ['classical', 'melody', 'film_ost'],
    ),
    TasteArtistSeed(
      name: 'Ram Miriyala',
      languages: ['telugu'],
      genreIds: ['sufi_folk', 'indie'],
    ),

    // Hindi, Punjabi, Bengali, Marathi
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
      genreIds: ['melody', 'sufi_folk', 'classical'],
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
      name: 'Sachin-Jigar',
      languages: ['hindi'],
      genreIds: ['film_ost', 'melody', 'pop'],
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
      name: 'Seedhe Maut',
      languages: ['hindi'],
      genreIds: ['hip_hop'],
    ),
    TasteArtistSeed(
      name: 'King',
      languages: ['hindi'],
      genreIds: ['hip_hop', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Badshah',
      languages: ['hindi', 'punjabi'],
      genreIds: ['hip_hop', 'pop'],
    ),
    TasteArtistSeed(
      name: 'Sonu Nigam',
      languages: ['hindi', 'kannada'],
      genreIds: ['melody', 'classical'],
    ),
    TasteArtistSeed(
      name: 'Sunidhi Chauhan',
      languages: ['hindi'],
      genreIds: ['pop', 'film_ost'],
    ),
    TasteArtistSeed(
      name: 'KK',
      languages: ['hindi'],
      genreIds: ['rock', 'melody'],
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
    TasteArtistSeed(
      name: 'Guru Randhawa',
      languages: ['punjabi', 'hindi'],
      genreIds: ['pop', 'bhangra'],
    ),
  ];
}
