import 'package:meta/meta.dart';
import '../../../artists/domain/utils/artist_name_normalizer.dart';

/// Verified catalog entry holding a real 500x500 artist portrait URL, genre tag,
/// language affinity, and editorial badge.
@immutable
class CuratedArtistEntry {
  final String id;
  final String name;
  final String genre;
  final String imageUrl;
  final String language;
  final String defaultBadge;

  const CuratedArtistEntry({
    required this.id,
    required this.name,
    required this.genre,
    required this.imageUrl,
    required this.language,
    required this.defaultBadge,
  });
}

/// Normalizes shorthand aliases, rejects record labels/spam credits, and
/// validates whether an image URL is a legitimate artist portrait (never
/// song/album cover art or JioSaavn's silhouette placeholder).
class PlaylistArtistFilter {
  PlaylistArtistFilter._();

  static final RegExp _numberedSaavnCoverPattern = RegExp(
    r'^https?://[^/]*saavncdn\.com/\d+/',
    caseSensitive: false,
  );

  /// Splits raw credit strings (`"Sid Sriram, Anirudh Ravichander feat. X"`).
  static List<String> extractArtistNames(String raw) =>
      ArtistNameNormalizer.extractCleanArtists(
        raw,
        catalogMatcher: (c) => CuratedArtistsCatalog.findByName(c)?.name,
      );

  static bool isNoiseOrLabel(String raw) =>
      !ArtistNameNormalizer.isValidArtistName(raw);

  static String? normalizeArtistName(String raw) =>
      ArtistNameNormalizer.resolveCanonicalName(
        raw,
        catalogMatcher: (c) => CuratedArtistsCatalog.findByName(c)?.name,
      );

  static String canonicalKey(String name) =>
      ArtistNameNormalizer.canonicalKey(name);

  static String upgradeArtistImageUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    return trimmed
        .replaceFirst(RegExp(r'^http://'), 'https://')
        .replaceAll('50x50', '500x500')
        .replaceAll('150x150', '500x500');
  }

  static final RegExp _posterOrSongPathPattern = RegExp(
    r'(?:/image/thumb/music\d*/|poster|soundtrack|album[-_]?cover|movie[-_]?art|logo|\.svg(?:\?|$))',
    caseSensitive: false,
  );

  /// Returns `true` only when [url] is an HTTPS portrait image and NOT a
  /// JioSaavn default silhouette, album/song cover (`c.saavncdn.com/<num>/`),
  /// or Apple Music song cover (`mzstatic.com/image/thumb/music...`).
  static bool isLegitimateArtistImage(String url) {
    final lower = url.trim().toLowerCase();
    if (lower.isEmpty || !lower.startsWith('https://')) return false;
    if (lower.contains('artist-default') ||
        lower.contains('default_artist') ||
        lower.contains('ui-avatars.com') ||
        lower.contains('d41d8cd98f00b204e9800998ecf8427e')) {
      return false;
    }
    // Real JioSaavn song/album artwork lives under numbered path prefixes
    // (e.g. c.saavncdn.com/259/Ethir-Neechal-...), whereas artist portraits live
    // under c.saavncdn.com/artists/...
    if (_numberedSaavnCoverPattern.hasMatch(lower)) {
      return false;
    }
    // Reject Apple Music / iTunes song/album covers and non-portrait posters
    if (_posterOrSongPathPattern.hasMatch(lower)) {
      return false;
    }
    return true;
  }
}

/// Verified multi-regional & global artist portrait catalog (500x500 HTTPS).
class CuratedArtistsCatalog {
  CuratedArtistsCatalog._();

  static const List<CuratedArtistEntry> entries = [
    // Global English Icons
    CuratedArtistEntry(
      id: '568707',
      name: 'The Weeknd',
      genre: 'Synth-Pop • After Hours',
      imageUrl:
          'https://c.saavncdn.com/artists/The_Weeknd_002_20241003071400_500x500.jpg',
      language: 'english',
      defaultBadge: 'STARBOY',
    ),
    CuratedArtistEntry(
      id: '464932',
      name: 'Taylor Swift',
      genre: 'Pop • Storytelling',
      imageUrl:
          'https://c.saavncdn.com/artists/Taylor_Swift_003_20200226074119_500x500.jpg',
      language: 'english',
      defaultBadge: 'ERAS',
    ),
    CuratedArtistEntry(
      id: '511657',
      name: 'Drake',
      genre: 'Hip-Hop • R&B Hits',
      imageUrl:
          'https://c.saavncdn.com/artists/Drake_006_20260520062317_500x500.jpg',
      language: 'english',
      defaultBadge: 'OVO',
    ),
    CuratedArtistEntry(
      id: '578407',
      name: 'Kendrick Lamar',
      genre: 'West Coast Hip-Hop',
      imageUrl: 'https://c.saavncdn.com/artists/Kendrick_Lamar_500x500.jpg',
      language: 'english',
      defaultBadge: 'LYRICIST',
    ),
    CuratedArtistEntry(
      id: '2404132',
      name: 'Billie Eilish',
      genre: 'Alt-Pop • Atmospheric',
      imageUrl:
          'https://c.saavncdn.com/artists/Billie_Eilish_20190211151539_500x500.jpg',
      language: 'english',
      defaultBadge: 'ALT POP',
    ),
    CuratedArtistEntry(
      id: '1274170',
      name: 'Dua Lipa',
      genre: 'Dance-Pop • Disco',
      imageUrl:
          'https://c.saavncdn.com/artists/Dua_Lipa_004_20231120090922_500x500.jpg',
      language: 'english',
      defaultBadge: 'DISCO',
    ),
    CuratedArtistEntry(
      id: '466680',
      name: 'Ed Sheeran',
      genre: 'Acoustic Pop • Ballads',
      imageUrl:
          'https://c.saavncdn.com/artists/Ed_Sheeran_002_20250625073038_500x500.jpg',
      language: 'english',
      defaultBadge: 'ACOUSTIC',
    ),
    CuratedArtistEntry(
      id: '892425',
      name: 'Post Malone',
      genre: 'Pop Rap • Melodic',
      imageUrl:
          'https://c.saavncdn.com/artists/Post_Malone_004_20190911070147_500x500.jpg',
      language: 'english',
      defaultBadge: 'DIAMOND',
    ),
    CuratedArtistEntry(
      id: '459792',
      name: 'Bruno Mars',
      genre: 'Funk • Pop • R&B',
      imageUrl:
          'https://c.saavncdn.com/artists/Bruno_Mars_003_20260324060413_500x500.jpg',
      language: 'english',
      defaultBadge: '24K MAGIC',
    ),
    CuratedArtistEntry(
      id: '465193',
      name: 'Coldplay',
      genre: 'Arena Rock • Indie',
      imageUrl:
          'https://c.saavncdn.com/artists/Coldplay_002_20241003070447_500x500.jpg',
      language: 'english',
      defaultBadge: 'ANTHEMS',
    ),
    CuratedArtistEntry(
      id: '568711',
      name: 'Lana Del Rey',
      genre: 'Dream Pop • Indie',
      imageUrl:
          'https://c.saavncdn.com/artists/Lana_Del_Rey_003_20260420101058_500x500.jpg',
      language: 'english',
      defaultBadge: 'CINEMA',
    ),
    CuratedArtistEntry(
      id: '882848',
      name: 'SZA',
      genre: 'R&B • Neo-Soul',
      imageUrl: 'https://c.saavncdn.com/artists/SZA_20200218144820_500x500.jpg',
      language: 'english',
      defaultBadge: 'SOUL',
    ),
    CuratedArtistEntry(
      id: '698988',
      name: 'Travis Scott',
      genre: 'Trap • Psychedelic Rap',
      imageUrl:
          'https://c.saavncdn.com/artists/Travis_Scott_20190823072138_500x500.jpg',
      language: 'english',
      defaultBadge: 'UTOPIA',
    ),
    CuratedArtistEntry(
      id: '458931',
      name: 'Justin Bieber',
      genre: 'Pop • R&B Favorites',
      imageUrl:
          'https://c.saavncdn.com/artists/Justin_Bieber_005_20201127112218_500x500.jpg',
      language: 'english',
      defaultBadge: 'POP ICON',
    ),
    CuratedArtistEntry(
      id: '551366',
      name: 'Ariana Grande',
      genre: 'Pop • R&B Vocals',
      imageUrl:
          'https://c.saavncdn.com/artists/Ariana_Grande_007_20260616180049_500x500.jpg',
      language: 'english',
      defaultBadge: 'VOCALS',
    ),
    CuratedArtistEntry(
      id: '603814',
      name: 'Sabrina Carpenter',
      genre: 'Synth-Pop • Global Chart',
      imageUrl:
          'https://c.saavncdn.com/artists/Sabrina_Carpenter_001_20250313025519_500x500.jpg',
      language: 'english',
      defaultBadge: 'ESPRESSO',
    ),
    CuratedArtistEntry(
      id: '3680991',
      name: 'Chappell Roan',
      genre: 'Alt-Pop • Anthems',
      imageUrl:
          'https://c.saavncdn.com/artists/Chappell_Roan_000_20250806082533_500x500.jpg',
      language: 'english',
      defaultBadge: 'POP ICON',
    ),
    CuratedArtistEntry(
      id: '610240',
      name: 'Eminem',
      genre: 'Hip-Hop • Lyricist',
      imageUrl:
          'https://c.saavncdn.com/artists/Eminem_003_20240403152835_500x500.jpg',
      language: 'english',
      defaultBadge: 'LEGEND',
    ),
    CuratedArtistEntry(
      id: '2255753',
      name: 'Olivia Rodrigo',
      genre: 'Pop-Rock • Alt',
      imageUrl:
          'https://c.saavncdn.com/artists/Olivia_Rodrigo_003_20261113143145_500x500.jpg',
      language: 'english',
      defaultBadge: 'GUTS',
    ),
    CuratedArtistEntry(
      id: '755042',
      name: 'Charlie Puth',
      genre: 'Pop • Production',
      imageUrl:
          'https://c.saavncdn.com/artists/Charlie_Puth_004_20221012071125_500x500.jpg',
      language: 'english',
      defaultBadge: 'HITMAKER',
    ),
    CuratedArtistEntry(
      id: '727680',
      name: 'Hozier',
      genre: 'Indie Folk • Soul',
      imageUrl:
          'https://c.saavncdn.com/artists/Hozier_004_20240822130716_500x500.jpg',
      language: 'english',
      defaultBadge: 'FOLK SOUL',
    ),

    // Telugu & South Indian Voices
    CuratedArtistEntry(
      id: '456269',
      name: 'Sid Sriram',
      genre: 'Telugu • Tamil Soul',
      imageUrl:
          'https://c.saavncdn.com/artists/Sid_Sriram_005_20240425180600_500x500.jpg',
      language: 'telugu',
      defaultBadge: 'SOUL VOICE',
    ),
    CuratedArtistEntry(
      id: '455125',
      name: 'Devi Sri Prasad',
      genre: 'Tollywood Mass • OST',
      imageUrl:
          'https://c.saavncdn.com/artists/Devi_Sri_Prasad_008_20250619062824_500x500.jpg',
      language: 'telugu',
      defaultBadge: 'ROCKSTAR',
    ),
    CuratedArtistEntry(
      id: '456195',
      name: 'Thaman S',
      genre: 'Telugu Score • High BPM',
      imageUrl:
          'https://c.saavncdn.com/artists/Thaman_S__007_20231106094011_500x500.jpg',
      language: 'telugu',
      defaultBadge: 'HITMAKER',
    ),
    CuratedArtistEntry(
      id: '455130',
      name: 'S.P. Balasubrahmanyam',
      genre: 'Evergreen Classics',
      imageUrl:
          'https://c.saavncdn.com/artists/S_P_Balasubrahmanyam_500x500.jpg',
      language: 'telugu',
      defaultBadge: 'LEGEND',
    ),
    CuratedArtistEntry(
      id: '455782',
      name: 'Armaan Malik',
      genre: 'Romantic • Telugu & Hindi',
      imageUrl:
          'https://c.saavncdn.com/artists/Armaan_Malik_006_20260813132832_500x500.jpg',
      language: 'telugu',
      defaultBadge: 'MELODY',
    ),
    CuratedArtistEntry(
      id: '455109',
      name: 'Karthik',
      genre: 'Melodies • South OST',
      imageUrl: 'https://c.saavncdn.com/artists/Karthik_500x500.jpg',
      language: 'telugu',
      defaultBadge: 'CLASSICS',
    ),
    CuratedArtistEntry(
      id: '456117',
      name: 'Chinmayi',
      genre: 'Acoustic • Soulful',
      imageUrl:
          'https://c.saavncdn.com/artists/Chinmayi_Sripada_002_20241206081603_500x500.jpg',
      language: 'telugu',
      defaultBadge: 'ACOUSTIC',
    ),
    CuratedArtistEntry(
      id: '813721',
      name: 'M.M. Keeravaani',
      genre: 'Tollywood Epic • Classical',
      imageUrl:
          'https://c.saavncdn.com/artists/M__M__Keeravani_002_20240129101710_500x500.jpg',
      language: 'telugu',
      defaultBadge: 'MAESTRO',
    ),
    CuratedArtistEntry(
      id: '457536',
      name: 'Ilaiyaraaja',
      genre: 'Golden Classics • Maestro',
      imageUrl:
          'https://c.saavncdn.com/artists/Ilaiyaraaja_001_20251020081419_500x500.jpg',
      language: 'tamil',
      defaultBadge: 'LEGEND',
    ),

    // Tamil Icons
    CuratedArtistEntry(
      id: '455663',
      name: 'Anirudh Ravichander',
      genre: 'Tamil Mass • Electronic',
      imageUrl:
          'https://c.saavncdn.com/artists/Anirudh_Ravichander_003_20260121134149_500x500.jpg',
      language: 'tamil',
      defaultBadge: 'ROCKSTAR',
    ),
    CuratedArtistEntry(
      id: '456269_arr',
      name: 'A.R. Rahman',
      genre: 'Soundtrack • Sufi Maestro',
      imageUrl:
          'https://c.saavncdn.com/artists/AR_Rahman_002_20210120084455_500x500.jpg',
      language: 'tamil',
      defaultBadge: 'MAESTRO',
    ),
    CuratedArtistEntry(
      id: '455132',
      name: 'Yuvan Shankar Raja',
      genre: 'Kollywood • Late Night',
      imageUrl:
          'https://c.saavncdn.com/artists/Yuvan_Shankar_Raja_002_20180802174245_500x500.jpg',
      language: 'tamil',
      defaultBadge: 'DRIFT',
    ),
    CuratedArtistEntry(
      id: '456323',
      name: 'G.V. Prakash Kumar',
      genre: 'Tamil Melodies & OST',
      imageUrl:
          'https://c.saavncdn.com/artists/G_V__Prakash_Kumar_003_20251113063655_500x500.jpg',
      language: 'tamil',
      defaultBadge: 'COMPOSER',
    ),
    CuratedArtistEntry(
      id: '455110',
      name: 'Harris Jayaraj',
      genre: 'Breeze • Synth Melodies',
      imageUrl:
          'https://c.saavncdn.com/artists/Harris_Jayaraj_002_20230718071330_500x500.jpg',
      language: 'tamil',
      defaultBadge: 'TIMELESS',
    ),

    // Hindi Icons
    CuratedArtistEntry(
      id: '459320',
      name: 'Arijit Singh',
      genre: 'Hindi Romantic • Soul',
      imageUrl:
          'https://c.saavncdn.com/artists/Arijit_Singh_004_20241118063717_500x500.jpg',
      language: 'hindi',
      defaultBadge: 'SOUL KING',
    ),
    CuratedArtistEntry(
      id: '455136',
      name: 'Shreya Ghoshal',
      genre: 'Classical • Bollywood OST',
      imageUrl:
          'https://c.saavncdn.com/artists/Shreya_Ghoshal_007_20241101074144_500x500.jpg',
      language: 'hindi',
      defaultBadge: 'ICON',
    ),
    CuratedArtistEntry(
      id: '456320',
      name: 'Pritam',
      genre: 'Bollywood Chartbusters',
      imageUrl:
          'https://c.saavncdn.com/artists/Pritam_Chakraborty-20170711073326_500x500.jpg',
      language: 'hindi',
      defaultBadge: 'HITMAKER',
    ),
    CuratedArtistEntry(
      id: '881158',
      name: 'Jubin Nautiyal',
      genre: 'Hindi Acoustic • Lo-Fi',
      imageUrl:
          'https://c.saavncdn.com/artists/Jubin_Nautiyal_003_20231130204020_500x500.jpg',
      language: 'hindi',
      defaultBadge: 'ROMANTIC',
    ),
    CuratedArtistEntry(
      id: '456863',
      name: 'Vishal-Shekhar',
      genre: 'Bollywood Dance & Club',
      imageUrl:
          'https://c.saavncdn.com/artists/Vishal-Shekhar_20191130071357_500x500.jpg',
      language: 'hindi',
      defaultBadge: 'PARTY',
    ),

    // Punjabi
    CuratedArtistEntry(
      id: '455785',
      name: 'Diljit Dosanjh',
      genre: 'Punjabi Pop • Global',
      imageUrl:
          'https://c.saavncdn.com/artists/Diljit_Dosanjh_005_20231025073054_500x500.jpg',
      language: 'punjabi',
      defaultBadge: 'G.O.A.T.',
    ),
    CuratedArtistEntry(
      id: '485956',
      name: 'Karan Aujla',
      genre: 'Punjabi Hip-Hop • Bass',
      imageUrl:
          'https://c.saavncdn.com/artists/Karan_Aujla_005_20260925061936_500x500.jpg',
      language: 'punjabi',
      defaultBadge: 'TAUBA',
    ),
    CuratedArtistEntry(
      id: '1647295',
      name: 'AP Dhillon',
      genre: 'Synthwave • Punjabi',
      imageUrl:
          'https://c.saavncdn.com/artists/AP_Dhillon_004_20251023102150_500x500.jpg',
      language: 'punjabi',
      defaultBadge: 'WAVE',
    ),
    CuratedArtistEntry(
      id: '2200308',
      name: 'Sidhu Moose Wala',
      genre: 'Punjabi Rap • Anthems',
      imageUrl:
          'https://c.saavncdn.com/artists/Sidhu_Moose_Wala_004_20250617183705_500x500.jpg',
      language: 'punjabi',
      defaultBadge: 'LEGEND',
    ),
    CuratedArtistEntry(
      id: '702452',
      name: 'B Praak',
      genre: 'Soulful Punjabi Ballads',
      imageUrl:
          'https://c.saavncdn.com/artists/B_Praak_001_20191118112005_500x500.jpg',
      language: 'punjabi',
      defaultBadge: 'SOUL',
    ),

    // Malayalam
    CuratedArtistEntry(
      id: '1316375',
      name: 'Sushin Shyam',
      genre: 'Malayalam OST • Electronic',
      imageUrl:
          'https://c.saavncdn.com/artists/Sushin_Shyam_002_20250707125538_500x500.jpg',
      language: 'malayalam',
      defaultBadge: 'SONIC',
    ),
    CuratedArtistEntry(
      id: '455124',
      name: 'K.J. Yesudas',
      genre: 'Classical • Malayalam Gold',
      imageUrl: 'https://c.saavncdn.com/artists/KJ_Yesudas_500x500.jpg',
      language: 'malayalam',
      defaultBadge: 'MAESTRO',
    ),
    CuratedArtistEntry(
      id: '455143',
      name: 'K.S. Chithra',
      genre: 'South Melodies • Classics',
      imageUrl:
          'https://c.saavncdn.com/artists/K_S_Chithra_002_20190906071921_500x500.jpg',
      language: 'malayalam',
      defaultBadge: 'NIGHTINGALE',
    ),
  ];

  static final Map<String, CuratedArtistEntry> _byKey = {
    for (final entry in entries)
      PlaylistArtistFilter.canonicalKey(entry.name): entry,
  };

  static CuratedArtistEntry? findByName(String rawName) {
    final key = PlaylistArtistFilter.canonicalKey(rawName);
    if (key.isEmpty) return null;
    return _byKey[key];
  }

  static String? verifiedImageUrlFor(String rawName) {
    final direct = findByName(rawName);
    if (direct != null) return direct.imageUrl;
    final normalized = PlaylistArtistFilter.normalizeArtistName(rawName);
    if (normalized == null) return null;
    return findByName(normalized)?.imageUrl;
  }
}
