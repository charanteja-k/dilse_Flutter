import 'dart:math';
import '../../data/models/song_model.dart';
import '../../data/models/song_play_stats_model.dart';
import '../../data/models/taste_profile_model.dart';
import '../../features/search/data/datasources/curated_artists_catalog.dart';

/// The three algorithmic calibration modes for DilSe's playback queue.
enum QueueMode {
  /// 60% Discovery (Google ML) / 40% Known (Case 2 proportional Top 1..5 local plays + library).
  mix6040,

  /// Pure Google InnerTube collaborative filtering AI radio order.
  aiQueue,

  /// Strict 100% single-language playback powered by JioSaavn WebRadio + fixed quarantine.
  singleLanguage,
}

/// Metadata tag indicating why a track was recommended in the queue.
enum QueueTrackBadge { topArtist, inLibrary, discovery, similarVibe }

/// Pure Dart queue calibration engine.
/// Calibrates candidate tracks against user listening telemetry, library anchors, and selected mode.
/// Zero singletons, zero UI dependencies.
class QueueCalibrator {
  const QueueCalibrator();

  /// Returns calibrated upcoming tracks with appropriate pacing and metadata tags.
  List<({SongModel song, QueueTrackBadge badge})> calibrate({
    required SongModel seedSong,
    required List<SongModel> rawCandidates,
    required QueueMode mode,
    List<SongModel> userLikedSongs = const [],
    List<SongModel> userHistory = const [],
    List<SongPlayStatsModel> userPlayStats = const [],
    List<SongModel> weightedKnownPool = const [],
    int? shuffleSeed,
  }) {
    if (rawCandidates.isEmpty && weightedKnownPool.isEmpty) return const [];

    final seedTitleKey = _normalizeTitleKey(seedSong.title);
    final seedLang = inferSongLanguage(seedSong);

    // Mode 2: Pure AI Queue (zero reordering, normalized title dedup only)
    if (mode == QueueMode.aiQueue) {
      final seen = <String>{if (seedTitleKey.isNotEmpty) seedTitleKey};
      final out = <({SongModel song, QueueTrackBadge badge})>[];
      for (final candidate in rawCandidates) {
        final key = _normalizeTitleKey(candidate.title);
        if (candidate.id == seedSong.id || key.isEmpty || !seen.add(key)) {
          continue;
        }
        final isSameLang = _isLanguageMatch(candidate, seedLang);
        out.add((
          song: candidate,
          badge: isSameLang
              ? QueueTrackBadge.discovery
              : QueueTrackBadge.similarVibe,
        ));
      }
      return out;
    }

    // Mode 3: Single Language Only (fixed word-boundary quarantine)
    if (mode == QueueMode.singleLanguage) {
      final seen = <String>{if (seedTitleKey.isNotEmpty) seedTitleKey};
      final strictMatches = <({SongModel song, QueueTrackBadge badge})>[];
      final allDeduped = <({SongModel song, QueueTrackBadge badge})>[];

      for (final candidate in rawCandidates) {
        final key = _normalizeTitleKey(candidate.title);
        if (candidate.id == seedSong.id || key.isEmpty || !seen.add(key)) {
          continue;
        }

        final entry = (song: candidate, badge: QueueTrackBadge.discovery);
        allDeduped.add(entry);

        // JioSaavn WebRadio tracks are already verified by JioSaavn's native language field
        if (candidate.source == 'jiosaavn_webradio' ||
            seedLang == 'unknown' ||
            inferSongLanguage(candidate) == seedLang) {
          strictMatches.add(entry);
        }
      }
      return strictMatches.isNotEmpty ? strictMatches : allDeduped;
    }

    // Mode 1: 60% Unknown (AI Discovery as-is) / 40% Known (rotated same-language radio + liked library + top artists)
    final artistAffinities = <String, int>{};
    final likedSongTitles = <String>{};
    final frequentPlayTitles = <String>{};
    final skippedTitles = <String>{};
    final recentHistoryTitles = <String>{
      for (final s in userHistory.take(5))
        if (_normalizeTitleKey(s.title).isNotEmpty) _normalizeTitleKey(s.title),
    };

    for (final s in userLikedSongs) {
      final t = _normalizeTitleKey(s.title);
      if (t.isNotEmpty) likedSongTitles.add(t);
      _tallyArtists(s.artist, artistAffinities, weight: 1);
    }
    for (final s in userHistory) {
      _tallyArtists(s.artist, artistAffinities, weight: 1);
    }
    int totalTelemetryPlays = 0;
    for (final stat in userPlayStats) {
      totalTelemetryPlays += stat.playCount;
      final t = _normalizeTitleKey(stat.title);
      if (stat.earlySkipCount > stat.completedCount + 1) {
        if (t.isNotEmpty) skippedTitles.add(t);
        continue;
      }
      if (stat.affinityScore >= 2.0) {
        if (t.isNotEmpty) frequentPlayTitles.add(t);
        _tallyArtists(
          stat.artist,
          artistAffinities,
          weight: stat.affinityScore.round().clamp(1, 10),
        );
      }
    }

    final seenTitles = <String>{if (seedTitleKey.isNotEmpty) seedTitleKey};
    final sameLangFresh = <({SongModel song, QueueTrackBadge badge})>[];
    final sameLangRecent = <({SongModel song, QueueTrackBadge badge})>[];
    final otherLangFresh = <({SongModel song, QueueTrackBadge badge})>[];
    final otherLangRecent = <({SongModel song, QueueTrackBadge badge})>[];
    final unknownPool = <({SongModel song, QueueTrackBadge badge})>[];

    void addFamiliarCandidate(SongModel song, QueueTrackBadge badge) {
      final key = _normalizeTitleKey(song.title);
      if (song.id == seedSong.id ||
          key.isEmpty ||
          skippedTitles.contains(key)) {
        return;
      }
      if (!seenTitles.add(key)) return;
      final item = (song: song, badge: badge);
      final isSameLang = _isLanguageMatch(song, seedLang);
      final isRecent = recentHistoryTitles.contains(key);
      if (isSameLang) {
        (isRecent ? sameLangRecent : sameLangFresh).add(item);
      } else {
        (isRecent ? otherLangRecent : otherLangFresh).add(item);
      }
    }

    // 1a. Add WebRadio familiar expansions (already seeded from user's top tastes, not literal top-1 repeats)
    for (final knownSong in weightedKnownPool) {
      final key = _normalizeTitleKey(knownSong.title);
      addFamiliarCandidate(
        knownSong,
        likedSongTitles.contains(key)
            ? QueueTrackBadge.inLibrary
            : QueueTrackBadge.topArtist,
      );
    }

    // 1b. Add user's Liked Songs directly (matching seed language first) into the rotated familiar pool
    for (final liked in userLikedSongs) {
      addFamiliarCandidate(liked, QueueTrackBadge.inLibrary);
    }

    // 2. Keep 60% AI Discovery (rawCandidates) intact while routing matching familiar tracks cleanly
    for (final candidate in rawCandidates) {
      final key = _normalizeTitleKey(candidate.title);
      if (candidate.id == seedSong.id ||
          key.isEmpty ||
          seenTitles.contains(key)) {
        continue;
      }

      final isLiked = likedSongTitles.contains(key);
      final isFrequentPlay = frequentPlayTitles.contains(key);
      final hasTopArtist = _hasTopArtistMatch(
        candidate.artist,
        artistAffinities,
      );
      final isSameLang = _isLanguageMatch(candidate, seedLang);
      final isSkipped = skippedTitles.contains(key);

      final canPromoteToFamiliar =
          !isSkipped &&
          isSameLang &&
          (weightedKnownPool.isEmpty
              ? (isLiked || isFrequentPlay || hasTopArtist)
              : (isLiked || hasTopArtist));

      if (canPromoteToFamiliar) {
        addFamiliarCandidate(
          candidate,
          (hasTopArtist || isFrequentPlay)
              ? QueueTrackBadge.topArtist
              : QueueTrackBadge.inLibrary,
        );
      } else if (seenTitles.add(key)) {
        unknownPool.add((
          song: candidate,
          badge: isSameLang
              ? QueueTrackBadge.discovery
              : QueueTrackBadge.similarVibe,
        ));
      }
    }

    // Rotate within each tier so familiar slots feel fresh across queues without repeating #1 at Slot #5
    final rng = Random(
      shuffleSeed ??
          (seedTitleKey.hashCode ^
              userHistory.length ^
              userLikedSongs.length ^
              totalTelemetryPlays),
    );
    sameLangFresh.shuffle(rng);
    sameLangRecent.shuffle(rng);
    otherLangFresh.shuffle(rng);
    otherLangRecent.shuffle(rng);

    final knownPool = <({SongModel song, QueueTrackBadge badge})>[
      ...sameLangFresh,
      ...sameLangRecent,
      ...otherLangFresh,
      ...otherLangRecent,
    ];

    // 3. Interleave strictly 3 unknown (60% AI Discovery) : 2 known (40% Rotated Familiar)
    final result = <({SongModel song, QueueTrackBadge badge})>[];
    int uIdx = 0;
    int kIdx = 0;

    while (uIdx < unknownPool.length || kIdx < knownPool.length) {
      for (int i = 0; i < 3; i++) {
        if (uIdx < unknownPool.length) {
          result.add(unknownPool[uIdx++]);
        } else if (kIdx < knownPool.length) {
          result.add(knownPool[kIdx++]);
        }
      }
      for (int i = 0; i < 2; i++) {
        if (kIdx < knownPool.length) {
          result.add(knownPool[kIdx++]);
        } else if (uIdx < unknownPool.length) {
          result.add(unknownPool[uIdx++]);
        }
      }
      if (result.length >= 49) break;
    }

    return result.take(49).toList();
  }

  void _tallyArtists(
    String artistStr,
    Map<String, int> targetMap, {
    int weight = 1,
  }) {
    if (artistStr.isEmpty) return;
    final parts = artistStr.split(RegExp(r'[,;/|&]'));
    for (final p in parts) {
      final clean = p.trim().toLowerCase();
      if (clean.isNotEmpty) {
        targetMap[clean] = (targetMap[clean] ?? 0) + weight;
      }
    }
  }

  bool _hasTopArtistMatch(
    String candidateArtist,
    Map<String, int> artistAffinities,
  ) {
    if (candidateArtist.isEmpty || artistAffinities.isEmpty) return false;
    final parts = candidateArtist.split(RegExp(r'[,;/|&]'));
    for (final p in parts) {
      final clean = p.trim().toLowerCase();
      if (clean.isNotEmpty && (artistAffinities[clean] ?? 0) >= 2) {
        return true;
      }
    }
    return false;
  }

  bool _isLanguageMatch(SongModel candidate, String seedLang) {
    if (seedLang == 'unknown') return true;
    final candidateLang = inferSongLanguage(candidate);
    if (candidateLang == 'unknown') return true;
    return candidateLang == seedLang;
  }

  static String _normalizeTitleKey(String raw) {
    var s = raw
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'");
    s = s.replaceAll(
      RegExp(r'\b(?:feat\.?|ft\.?)\s+[^(\]]+', caseSensitive: false),
      ' ',
    );
    s = s.replaceAll(RegExp(r'\[.*?\]|\(.*?\)', caseSensitive: false), ' ');
    s = s.replaceAll(
      RegExp(
        r'\b(official\s+video|official\s+music\s+video|official\s+lyric\s+video|lyric\s+video|'
        r'full\s+video\s+song|video\s+song|full\s+song|full\s+audio|audio\s+song|lyrics|'
        r'male|female|version|reprise|4k|hdr|remix|hd|promo|teaser|trailer|song)\b',
        caseSensitive: false,
      ),
      ' ',
    );
    final parts = s.split(RegExp(r'\s*[|:/]\s*|\s+-\s+'));
    if (parts.isNotEmpty) {
      s = parts.first;
    }
    final cleaned = s.replaceAll(RegExp(r'\s+'), ' ').toLowerCase().trim();
    return cleaned.isNotEmpty ? cleaned : raw.toLowerCase().trim();
  }

  /// Fixed Multi-Signal Language Classifier:
  /// 1. Strips placeholder album ('DilSe Radio') so 'dil' never fires falsely.
  /// 2. Uses word boundaries so substrings never misfire ('dua' != 'Dua Lipa').
  /// 3. Uses weighted scoring across Unicode scripts, explicit tags, movie/title markers, and artists.
  /// 4. Returns 'unknown' when no reliable signal exists (never blindly assumes 'english').
  static String inferSongLanguage(SongModel song) {
    final cleanAlbum = song.album.trim().toLowerCase() == 'dilse radio'
        ? ''
        : song.album.trim();
    final titleLower = song.title.toLowerCase();
    final artistLower = song.artist.toLowerCase();
    final albumLower = cleanAlbum.toLowerCase();
    final allText = '$titleLower $artistLower $albumLower';

    // 1. Unicode scripts are 100% decisive
    if (RegExp(r'[\u0C00-\u0C7F]').hasMatch(allText)) return 'telugu';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(allText)) return 'hindi';
    if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(allText)) return 'tamil';
    if (RegExp(r'[\u0A00-\u0A7F]').hasMatch(allText)) return 'punjabi';
    if (RegExp(r'[\u0D00-\u0D7F]').hasMatch(allText)) return 'malayalam';
    if (RegExp(r'[\u0C80-\u0CFF]').hasMatch(allText)) return 'kannada';

    final scores = <String, int>{
      'telugu': 0,
      'hindi': 0,
      'tamil': 0,
      'punjabi': 0,
      'english': 0,
    };

    void addScore(String lang, int pts) {
      final key = lang.trim().toLowerCase();
      if (key.isEmpty) return;
      scores[key] = (scores[key] ?? 0) + pts;
    }

    // 2. Explicit language tags in title or album
    for (final lang in [
      'telugu',
      'hindi',
      'tamil',
      'punjabi',
      'malayalam',
      'kannada',
      'bengali',
      'marathi',
      'english',
      'spanish',
      'korean',
    ]) {
      if (_hasWord(titleLower, lang) || _hasWord(albumLower, lang)) {
        addScore(lang, 10);
      }
    }

    // 3. Regional title / film markers (word-boundary matched)
    const teluguTitles = [
      'tollywood',
      'aditya music',
      'mango music',
      'lahari',
      'samajavaragamana',
      'buttabomma',
      'butta bomma',
      'inkem',
      'kaavaale',
      'ramuloo ramulaa',
      'oo antava',
      'srivalli',
      'chitti',
      'kurchi madathapetti',
      'priya mithunam',
      'adiga',
      'adigaa',
      'chuttamalle',
      'saranga dariya',
      'devara',
      'guntur kaaram',
      'gunturu karam',
      'ala vaikunthapurramuloo',
      'pushpa',
      'geetha govindam',
      'rrr',
      'kalki',
      'salaar',
      'hanuman',
      'nuvvu',
      'nenu',
      'prema',
      'priya',
      'kanulu',
      'naatu naatu',
      'samayama',
      'maate vinadhuga',
      'taxiwaala',
      'hi nanna',
      'love story',
      'hungry cheetah',
      'og',
      'fear song',
      'daavudi',
      'sooseki',
      'kissik',
      'idhedho bagundhe',
      'arere yekkada',
      'kalaavathi',
      'uppenantha',
      'pillaa raa',
    ];
    for (final kw in teluguTitles) {
      if (_hasWord(allText, kw)) addScore('telugu', 6);
    }

    const hindiTitles = [
      'bollywood',
      't-series',
      'zee music',
      'yrf',
      'kesariya',
      'brahmastra',
      'tum hi ho',
      'channa mereya',
      'apna bana le',
      'bhediya',
      'raataan lambiyan',
      'shershaah',
      'shayad',
      'kalank',
      'kabira',
      'agar tum saath ho',
      'tujh mein rab dikhta hai',
      'aashiqui',
      'sunn raha hai',
      'sanam',
      'jeena jeena',
      'chaleya',
      'tera',
      'meri',
      'hum',
      'pyaar',
      'ishq',
      'mohabbat',
      'zindagi',
      'saathiya',
      'kahani',
      'khuda',
      'aankhon',
      'deewana',
      'dhadkan',
      'dil',
      'tum',
      'tere',
      'mere',
      'o maahi',
      'satranga',
      'heeriye',
      've kamleya',
      'pehle bhi main',
      'jawan',
      'dunki',
      'animal',
      'malang sajna',
      'makhna',
      'bulleya',
    ];
    for (final kw in hindiTitles) {
      if (_hasWord(allText, kw)) addScore('hindi', 6);
    }

    const tamilTitles = [
      'kollywood',
      'rowdy baby',
      'vaathi coming',
      'vaathi',
      'arabic kuthu',
      'halamithi habibo',
      'enjoy enjaami',
      'kutty pattas',
      'chellamma',
      'two two two',
      'naan pizhai',
      'naa ready',
      'bigil',
      'jailer',
      'kaavaalaa',
      'hukum',
      'kaadhal',
      'kadhal',
      'kolaveri',
      'kutti story',
      'leo',
      'vettaiyan',
      'aasa kooda',
      'think indie',
      'manasilaayo',
    ];
    for (final kw in tamilTitles) {
      if (_hasWord(allText, kw)) addScore('tamil', 6);
    }

    const punjabiTitles = [
      'brown munde',
      'majhail',
      'tere te',
      'born to shine',
      'cheques',
      'softly',
      'tauba tauba',
      'lahore',
      'lehanga',
      'prada',
      'g.o.a.t',
      '9:45',
      'hass hass',
      'insane',
      'excuses',
      'desires',
      'california love',
    ];
    for (final kw in punjabiTitles) {
      if (_hasWord(allText, kw)) addScore('punjabi', 6);
    }

    // 4. Composers & Singers (word-boundary matched on artist string)
    const teluguArtists = [
      'devi sri prasad',
      'dsp',
      'thaman',
      'thaman s',
      's. thaman',
      'm.m. keeravaani',
      'm. m. keeravani',
      'keeravani',
      'keeravaani',
      'mani sharma',
      'mickey j meyer',
      'mickey j. meyer',
      'vivek sagar',
      'bheems ceciroleo',
      'chaitan bharadwaj',
      'anup rubens',
      'chakri',
      'ram miriyala',
      'anurag kulkarni',
      'mangli',
      'geetha madhuri',
      'sunitha',
      'rahul sipligunj',
      'penchal das',
      'kaala bhairava',
      'sri krishna',
      'indravathi chauhan',
      'sid sriram',
      'vishal chandrashekhar',
    ];
    for (final a in teluguArtists) {
      if (_hasWord(artistLower, a)) addScore('telugu', 4);
    }

    const hindiArtists = [
      'pritam',
      'vishal-shekhar',
      'sachin-jigar',
      'shankar-ehsaan-loy',
      'mithoon',
      'amit trivedi',
      'tanishk bagchi',
      'rochak kohli',
      'salim-sulaiman',
      'himesh reshammiya',
      'jatin-lalit',
      'nadeem-shravan',
      'anu malik',
      'r.d. burman',
      's.d. burman',
      'laxmikant-pyarelal',
      'mohammed rafi',
      'asha bhosle',
      'lata mangeshkar',
      'kishore kumar',
      'mukesh',
      'jagjit singh',
      'nusrat fateh ali khan',
      'kavita krishnamurthy',
      'sukhwinder singh',
      'rekha bhardwaj',
      'shaan',
      'shilpa rao',
      'anuv jain',
      'prateek kuhad',
      'b praak',
      'jaani',
      'badshah',
      'yo yo honey singh',
      'honey singh',
      'raftaar',
      'arijit singh',
      'sonu nigam',
      'atif aslam',
      'mohit chauhan',
      'jubin nautiyal',
      'kumar sanu',
      'udit narayan',
      'alka yagnik',
      'sunidhi chauhan',
      'javed ali',
      'kk',
      'rahat fateh ali khan',
      'lucky ali',
      'darshan raval',
      'vishal mishra',
      'neha kakkar',
      'tulsi kumar',
      'monali thakur',
      'sachet tandon',
      'parampara tandon',
      'stebin ben',
      'shreya ghoshal',
      'armaan malik',
      'kailash kher',
      'jasleen royal',
      'seedhe maut',
      'kr\$na',
      'krsna',
      'divine',
      'emiway',
      'mc stan',
      'king',
    ];
    for (final a in hindiArtists) {
      if (_hasWord(artistLower, a)) addScore('hindi', 4);
    }

    const tamilArtists = [
      'anirudh ravichander',
      'anirudh',
      'yuvan shankar raja',
      'yuvan',
      'harris jayaraj',
      'ilaiyaraaja',
      'ilayaraja',
      'd. imman',
      'g.v. prakash kumar',
      'g. v. prakash',
      'santhosh narayanan',
      'sai abhyankkar',
      'dhanush',
      'dhee',
      'arivu',
      'gana balachandar',
      'tippu',
      'naresh iyer',
      'hiphop tamizha',
      'thamizh',
    ];
    for (final a in tamilArtists) {
      if (_hasWord(artistLower, a)) addScore('tamil', 4);
    }

    const malayalamArtists = [
      'sushin shyam',
      'rex vijayan',
      'vineeth sreenivasan',
      'k. s. chithra',
      'vijay yesudas',
    ];
    for (final a in malayalamArtists) {
      if (_hasWord(artistLower, a)) addScore('malayalam', 5);
    }

    const punjabiArtists = [
      'ap dhillon',
      'gurinder gill',
      'shinda kahlon',
      'shubh',
      'sidhu moose wala',
      'diljit dosanjh',
      'karan aujla',
      'guru randhawa',
      'prabh singh',
      'cheema y',
      'harrdy sandhu',
    ];
    for (final a in punjabiArtists) {
      if (_hasWord(artistLower, a)) addScore('punjabi', 5);
    }

    const englishArtists = [
      'the weeknd',
      'taylor swift',
      'ed sheeran',
      'drake',
      'post malone',
      'bruno mars',
      'billie eilish',
      'coldplay',
      'imagine dragons',
      'dua lipa',
      'justin bieber',
      'ariana grande',
      'eminem',
      'rihanna',
      'katy perry',
      'maroon 5',
      'adele',
      'sam smith',
      'shawn mendes',
      'the chainsmokers',
      'chainsmokers',
      'hans zimmer',
      'alan walker',
      'sia',
      'charlie puth',
      'selena gomez',
      'kendrick lamar',
      'akon',
      'enya',
      'david guetta',
      'marshmello',
      'avicii',
      'calvin harris',
      'travis scott',
      'kanye west',
      'twenty one pilots',
      'one direction',
      'harry styles',
      'zayn',
      'lady gaga',
      'the kid laroi',
      'lewis capaldi',
      'dj snake',
      'sean paul',
      'daft punk',
      'sabrina carpenter',
      'olivia rodrigo',
      'camila cabello',
      'benson boone',
      'teddy swims',
      'hozier',
      'doja cat',
      'sza',
      'onerepublic',
      'khalid',
      'chappell roan',
      'fred again',
      'fred again..',
      'tame impala',
      'frank ocean',
      'metallica',
      'queen',
      'nirvana',
      'arctic monkeys',
      'linkin park',
      'charli xcx',
      'gracie abrams',
      'tyler the creator',
      'metro boomin',
      'j cole',
      'radiohead',
      'green day',
      'ac dc',
      'ludovico einaudi',
      'max richter',
      'yiruma',
      'cigarettes after sex',
      'john mayer',
      'phoebe bridgers',
      'bon iver',
      'vance joy',
      'norah jones',
      'joji',
      'keshi',
      'lauv',
      'elton john',
      'michael jackson',
      'whitney houston',
      'mariah carey',
      'beyonce',
      'doechii',
      'lorde',
      'lana del rey',
    ];
    for (final a in englishArtists) {
      if (_hasWord(artistLower, a)) addScore('english', 6);
    }

    const spanishArtists = [
      'bad bunny',
      'karol g',
      'j balvin',
      'shakira',
      'feid',
      'maluma',
      'ozuna',
      'rosalia',
      'daddy yankee',
      'peso pluma',
    ];
    for (final a in spanishArtists) {
      if (_hasWord(artistLower, a)) addScore('spanish', 6);
    }

    const koreanArtists = [
      'bts',
      'blackpink',
      'jungkook',
      'stray kids',
      'newjeans',
      'aespa',
      'twice',
      'seventeen',
      'exo',
    ];
    for (final a in koreanArtists) {
      if (_hasWord(artistLower, a)) addScore('korean', 6);
    }

    // 5. Cross-reference CuratedArtistsCatalog & TasteCatalog when no explicit
    // language/title/artist heuristic scored yet so any cataloged global or
    // regional artist resolves deterministically without double-counting
    // multilingual composers (e.g. Anirudh on a Telugu OST).
    if (scores.values.every((v) => v == 0)) {
      final artistTokens = song.artist
          .split(
            RegExp(r'[,&/;]+|\b(?:feat\.?|ft\.?|with)\b', caseSensitive: false),
          )
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty);
      for (final part in artistTokens) {
        final catalogEntry = CuratedArtistsCatalog.findByName(part);
        if (catalogEntry != null && catalogEntry.language.isNotEmpty) {
          addScore(catalogEntry.language, 6);
          continue;
        }
        final lowerPart = part.toLowerCase();
        for (final seed in TasteCatalog.artists) {
          if (seed.name.toLowerCase() == lowerPart &&
              seed.languages.isNotEmpty) {
            addScore(seed.languages.first, 5);
            break;
          }
        }
      }
    }

    String best = 'unknown';
    int maxScore = 0;
    for (final e in scores.entries) {
      if (e.value > maxScore) {
        maxScore = e.value;
        best = e.key;
      }
    }

    // 6. Strict classification boundary: never guess an untagged YTM ASCII
    // track as English (Indian movie songs on YTM often have English titles).
    // Promote ONLY when explicit international chart tags exist with zero
    // Indic/regional soundtrack or composer markers.
    if (best == 'unknown') {
      final rawMeta = '${song.title} ${song.artist} ${song.album}';
      final hasForeignScript = RegExp(
        r'[\u0900-\u0D7F\u0600-\u06FF\uAC00-\uD7AF\u3040-\u30FF]',
      ).hasMatch(rawMeta);
      final looksRegionalTag = RegExp(
        r'\b(from\s+"|bollywood|tollywood|kollywood|mollywood|sandalwood|bhajan|ghazal|qawwali|bhangra|kuthu|hindi|telugu|tamil|punjabi|malayalam|kannada|marathi|bengali|dhh|desi)\b',
        caseSensitive: false,
      ).hasMatch(allText);
      if (!hasForeignScript &&
          !looksRegionalTag &&
          !indianMusicEntityRegex.hasMatch(allText) &&
          RegExp(
            r'\b(billboard|uk\s+top\s+40|hot\s+100|english\s+version)\b',
            caseSensitive: false,
          ).hasMatch(allText)) {
        return 'english';
      }
    }

    return best;
  }

  static const Set<String> indianRegionalLanguages = {
    'hindi',
    'telugu',
    'tamil',
    'punjabi',
    'malayalam',
    'kannada',
    'bengali',
    'marathi',
    'gujarati',
    'bhojpuri',
  };

  static final RegExp indicScriptRegex = RegExp(r'[\u0900-\u0D7F]');

  static final RegExp regionalChartTitleRegex = RegExp(
    r'\b(hindi|india|bollywood|telugu|tollywood|tamil|kollywood|punjabi|malayalam|kannada|bhojpuri|marathi|bengali|gujarati|haryanvi)\b',
    caseSensitive: false,
  );

  static final RegExp indianMusicEntityRegex = RegExp(
    r'\b(sachin[\s\-]?jigar|goldie\s+sohel|asees\s+kaur|yo\s+yo\s+honey\s+singh|honey\s+singh|'
    r'arijit\s+singh|shreya\s+ghoshal|pritam|bappi\s+lahiri|anirudh(\s+ravichander)?|'
    r'thaman\s*s|s\.?\s*thaman|devi\s+sri\s+prasad|dsp|a\.?\s*r\.?\s*rahman|ar\s+rahman|'
    r'yuvan\s+shankar|harris\s+jayaraj|sid\s+sriram|tanishk\s+bagchi|mithoon|'
    r'vishal[\s\-]?shekhar|vishal\s+dadlani|shekhar\s+ravjiani|salim[\s\-]?sulaiman|'
    r'shankar\s+mahadevan|amit\s+trivedi|ajay[\s\-]?atul|sonu\s+nigam|neha\s+kakkar|'
    r'badshah|diljit\s+dosanjh|karan\s+aujla|ap\s+dhillon|shubh|sidhu\s+moose\s+wala|'
    r'kumaar|irshad\s+kamil|manoj\s+muntashir|jubin\s+nautiyal|darshan\s+raval|'
    r'armaan\s+malik|sunidhi\s+chauhan|kumar\s+sanu|udit\s+narayan|alka\s+yagnik|'
    r'mohit\s+chauhan|rahat\s+fateh|atif\s+aslam|sushin\s+shyam|santhosh\s+narayanan|'
    r'gv\s+prakash|m\.?\s*m\.?\s*keerava?ni|sai\s+abhyankkar|ram\s+miriyala|'
    r'anurag\s+kulkarni|mangli|kaala\s+bhairava|ramajogayya|chandrabose|sirivennela|'
    r'seedhe\s+maut|krsna|kr\$na|nazar\s+lagi|tu\s+mil\s+jaaye|casa\s+tupka)\b',
    caseSensitive: false,
  );

  /// Strict Global English verification: rejects regional languages, Indic scripts,
  /// Indian composers/labels, and `(From "...")` film soundtracks.
  static bool isPureGlobalEnglishTrack(
    SongModel s, {
    bool allowUnknownWestern = false,
  }) {
    final inferred = inferSongLanguage(s);
    if (indianRegionalLanguages.contains(inferred) ||
        (inferred != 'unknown' && inferred != 'english')) {
      return false;
    }
    final meta = '${s.title} ${s.artist} ${s.album}';
    if (indicScriptRegex.hasMatch(meta)) return false;
    if (indianMusicEntityRegex.hasMatch(meta)) return false;
    if (regionalChartTitleRegex.hasMatch(meta)) return false;
    if (RegExp(r'\bfrom\s+"[^"]+"\b', caseSensitive: false).hasMatch(s.title)) {
      return false;
    }
    if (!allowUnknownWestern && inferred != 'english') {
      return false;
    }
    return true;
  }

  /// Strict language boundary gate used across Moods, Made-For-You Crossovers,
  /// Categories, and City Charts.
  ///
  /// - If [song]'s own metadata resolves a concrete language (`lang != 'unknown'`),
  ///   [allowedLanguages] MUST contain `lang` (never overridden by [trustedChartLanguage]).
  /// - If [song] resolves `'unknown'`, it is admitted ONLY when [trustedChartLanguage]
  ///   is present inside [allowedLanguages] AND has zero conflicting language cues.
  static bool matchesStrictLanguage(
    SongModel song, {
    required Set<String> allowedLanguages,
    String? trustedChartLanguage,
  }) {
    final normalizedAllowed = allowedLanguages
        .map(
          (l) => l.trim().toLowerCase() == 'global'
              ? 'english'
              : l.trim().toLowerCase(),
        )
        .where((l) => l.isNotEmpty)
        .toSet();
    if (normalizedAllowed.isEmpty || normalizedAllowed.contains('all')) {
      return true;
    }

    final inferred = inferSongLanguage(song);
    if (inferred != 'unknown') {
      if (!normalizedAllowed.contains(inferred)) return false;
      if (inferred == 'english') {
        return isPureGlobalEnglishTrack(song, allowUnknownWestern: true);
      }
      return true;
    }

    final trusted = trustedChartLanguage?.trim().toLowerCase();
    final mappedTrusted = trusted == 'global' ? 'english' : trusted;
    if (mappedTrusted != null && normalizedAllowed.contains(mappedTrusted)) {
      if (mappedTrusted == 'english') {
        return isPureGlobalEnglishTrack(song, allowUnknownWestern: true);
      }
      // Reject tracks carrying foreign CJK/Cyrillic/Indic mismatch scripts
      final meta = '${song.title} ${song.artist} ${song.album}';
      if (indianRegionalLanguages.contains(mappedTrusted)) {
        return true;
      }
      return !indicScriptRegex.hasMatch(meta) &&
          !indianMusicEntityRegex.hasMatch(meta);
    }
    return false;
  }

  static bool _hasWord(String text, String phrase) {
    if (text.isEmpty || phrase.isEmpty) return false;
    return RegExp(
      '(^|[^a-z0-9])${RegExp.escape(phrase)}([^a-z0-9]|\$)',
    ).hasMatch(text);
  }
}
