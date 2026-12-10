import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../../data/models/taste_profile_model.dart';
import '../../data/datasources/curated_artists_catalog.dart';
import '../entities/search_category.dart';

@immutable
class SmartSearchPlan {
  final String originalQuery;
  final String primaryQuery;
  final String? canonicalCorrection;
  final List<String> searchVariants;
  final List<String> instantSuggestions;

  const SmartSearchPlan({
    required this.originalQuery,
    required this.primaryQuery,
    required this.canonicalCorrection,
    required this.searchVariants,
    required this.instantSuggestions,
  });
}

/// Universal typo-tolerance, Unicode diacritic/punctuation normalizer,
/// shorthand alias expander, and fuzzy vocabulary matcher covering global
/// and regional artists, songs, and albums worldwide.
class SmartSearchQueryNormalizer {
  const SmartSearchQueryNormalizer._();

  /// Shorthand / stylized symbol aliases mapping informal user queries
  /// cleanly to canonical artist, band, or album spellings globally.
  static const Map<String, String> globalAliasMap = {
    // Indian & South Asian aliases
    'arr': 'A.R. Rahman',
    'a r rahman': 'A.R. Rahman',
    'ar rahman': 'A.R. Rahman',
    'rahman': 'A.R. Rahman',
    'dsp': 'Devi Sri Prasad',
    'devi sri': 'Devi Sri Prasad',
    'spb': 'S.P. Balasubrahmanyam',
    'balasubrahmanyam': 'S.P. Balasubrahmanyam',
    'mmk': 'M.M. Keeravaani',
    'keeravani': 'M.M. Keeravaani',
    'ysr': 'Yuvan Shankar Raja',
    'yuvan': 'Yuvan Shankar Raja',
    'krsna': r'KR$NA',
    r'kr$na': r'KR$NA',
    r'krsna$': r'KR$NA',
    'sm': 'Seedhe Maut',
    'seedhe': 'Seedhe Maut',
    'smw': 'Sidhu Moose Wala',
    'sidhu': 'Sidhu Moose Wala',
    'hmk': 'Hanumankind',
    'arijit': 'Arijit Singh',
    'arjit': 'Arijit Singh',
    'anirudh': 'Anirudh Ravichander',
    'sid sriram': 'Sid Sriram',
    'thaman': 'Thaman S',
    'shreya': 'Shreya Ghoshal',
    'diljit': 'Diljit Dosanjh',
    'ap dhillon': 'AP Dhillon',
    'nfk': 'Nusrat Fateh Ali Khan',
    'nfak': 'Nusrat Fateh Ali Khan',
    'rfak': 'Rahat Fateh Ali Khan',
    'mss': 'M.S. Subbulakshmi',
    // Global artists, stylizations & abbreviations
    'wknd': 'The Weeknd',
    'weeknd': 'The Weeknd',
    'the weekend': 'The Weeknd',
    'weekend': 'The Weeknd',
    'kdot': 'Kendrick Lamar',
    'kendrik': 'Kendrick Lamar',
    'tswift': 'Taylor Swift',
    'taytay': 'Taylor Swift',
    'asap': 'A\$AP Rocky',
    'asap rocky': 'A\$AP Rocky',
    'a\$ap': 'A\$AP Rocky',
    'joey badass': 'Joey Bada\$\$',
    'ty dolla': 'Ty Dolla \$ign',
    'ty dolla sign': 'Ty Dolla \$ign',
    'kesha': 'Kesha',
    'pink': 'P!nk',
    'jcole': 'J. Cole',
    'gnr': "Guns N' Roses",
    'rhcp': 'Red Hot Chili Peppers',
    'lp': 'Linkin Park',
    'bmth': 'Bring Me The Horizon',
    'qotsa': 'Queens of the Stone Age',
    'acdc': 'AC/DC',
    'twenty one pilots': 'Twenty One Pilots',
    '21 pilots': 'Twenty One Pilots',
    '2pac': '2Pac',
    'tupac': '2Pac',
    'biggie': 'The Notorious B.I.G.',
    'mj': 'Michael Jackson',
    'bp': 'BLACKPINK',
    'skz': 'Stray Kids',
    'fred again': 'Fred again..',
    'deadmaus': 'deadmau5',
    'tiesto': 'Tiësto',
    'beyonce': 'Beyoncé',
    'rosalia': 'Rosalía',
    'bjork': 'Björk',
    'maneskin': 'Måneskin',
    'sigur ros': 'Sigur Rós',
    'rufus du sol': 'RÜFÜS DU SOL',
  };

  /// Iconic worldwide artists & classic albums forming the baseline typo-correction
  /// vocabulary alongside [CuratedArtistsCatalog], [TasteCatalog], and [SearchCategory].
  static const List<String> _globalBaselineEntities = [
    'A.R. Rahman',
    'Devi Sri Prasad',
    r'KR$NA',
    'The Weeknd',
    'Taylor Swift',
    'Kendrick Lamar',
    'Drake',
    'Travis Scott',
    'Billie Eilish',
    'Dua Lipa',
    'Bruno Mars',
    'Ed Sheeran',
    'Coldplay',
    'Ariana Grande',
    'Sabrina Carpenter',
    'Justin Bieber',
    'Post Malone',
    'Lana Del Rey',
    'SZA',
    'Frank Ocean',
    'Tyler, The Creator',
    'J. Cole',
    'Eminem',
    'Kanye West',
    'Metro Boomin',
    'A\$AP Rocky',
    'Beyoncé',
    'Bad Bunny',
    'Karol G',
    'Shakira',
    'Rosalía',
    'BTS',
    'BLACKPINK',
    'Jungkook',
    'NewJeans',
    'Stray Kids',
    'YOASOBI',
    'Kenshi Yonezu',
    'Linkin Park',
    'Metallica',
    'Queen',
    'Nirvana',
    'Arctic Monkeys',
    'AC/DC',
    "Guns N' Roses",
    'Red Hot Chili Peppers',
    'Radiohead',
    'Green Day',
    'Imagine Dragons',
    'Daft Punk',
    'Calvin Harris',
    'David Guetta',
    'Avicii',
    'Swedish House Mafia',
    'Fred again..',
    'Tiësto',
    'Stromae',
    'Ludovico Einaudi',
    'Max Richter',
    'Yiruma',
    'Cigarettes After Sex',
    'Norah Jones',
    'John Mayer',
    'Joji',
    'Keshi',
    'Lauv',
    'Nujabes',
    'DIVINE',
    'Seedhe Maut',
    'Hanumankind',
    'Karan Aujla',
    'Sidhu Moose Wala',
    'Shubh',
    'AP Dhillon',
    'Diljit Dosanjh',
    'Arijit Singh',
    'Shreya Ghoshal',
    'Pritam',
    'Anirudh Ravichander',
    'Sid Sriram',
    'Thaman S',
    'Sushin Shyam',
    'Thaikkudam Bridge',
    'The Local Train',
    'Anuv Jain',
    'Prateek Kuhad',
    'When Chai Met Toast',
    'Nusrat Fateh Ali Khan',
    'Jagjit Singh',
    'Hariprasad Chaurasia',
    // Landmark global & regional albums
    'After Hours',
    'Random Access Memories',
    'Thriller',
    'Abbey Road',
    'Midnights',
    'DAMN.',
    'Blonde',
    'Meteora',
    'Bohemian Rhapsody',
    'Moosetape',
    'Aashiqui 2',
    'Rockstar',
    'Ala Vaikunthapurramuloo',
  ];

  static final List<String> _defaultVocab = _buildDefaultVocab();

  static List<String> _buildDefaultVocab() {
    final out = <String>[];
    final seen = <String>{};
    void add(String raw) {
      final clean = raw.trim();
      if (clean.length >= 2 && seen.add(clean.toLowerCase())) {
        out.add(clean);
      }
    }

    for (final v in _globalBaselineEntities) {
      add(v);
    }
    for (final e in CuratedArtistsCatalog.entries) {
      add(e.name);
    }
    for (final a in TasteCatalog.artists) {
      add(a.name);
    }
    for (final cat in SearchCategory.curatedCategories) {
      for (final list in cat.signatureArtists.values) {
        for (final name in list) {
          add(name);
        }
      }
    }
    return List.unmodifiable(out);
  }

  /// Folds Unicode Latin diacritics (`Beyoncé` -> `beyonce`, `Tiësto` -> `tiesto`),
  /// stylized symbols (`$` -> `s`, `@` -> `a`), and strips separating punctuation
  /// (`A.R. Rahman` -> `ar rahman`, `KR$NA` -> `krsna`).
  static String normalizeFolded(String raw) {
    final buffer = StringBuffer();
    for (final rune in raw.toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      buffer.write(_foldChar(ch));
    }
    return buffer
        .toString()
        .replaceAll('.', '')
        .replaceAll("'", '')
        .replaceAll('’', '')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _foldChar(String ch) {
    switch (ch) {
      case 'á':
      case 'à':
      case 'â':
      case 'ä':
      case 'ã':
      case 'å':
      case '@':
        return 'a';
      case 'é':
      case 'è':
      case 'ê':
      case 'ë':
        return 'e';
      case 'í':
      case 'ì':
      case 'î':
      case 'ï':
      case '!':
        return 'i';
      case 'ó':
      case 'ò':
      case 'ô':
      case 'ö':
      case 'õ':
      case 'ø':
        return 'o';
      case 'ú':
      case 'ù':
      case 'û':
      case 'ü':
        return 'u';
      case 'ñ':
        return 'n';
      case 'ç':
      case 'ć':
      case 'č':
        return 'c';
      case 'ś':
      case 'š':
      case r'$':
        return 's';
      case 'ž':
      case 'ź':
        return 'z';
      case 'ł':
        return 'l';
      case 'ý':
      case 'ÿ':
        return 'y';
      case 'ß':
        return 'ss';
      default:
        return ch;
    }
  }

  /// Normalizes condensed alphanumeric-only form (`a.r. rahman` -> `arrahman`).
  static String _skeleton(String raw) =>
      normalizeFolded(raw).replaceAll(' ', '');

  /// Expands shorthand aliases or exact punctuation/diacritic variants
  /// anywhere in [rawQuery] (e.g., `arr`, `dsp`, `krsna`, `weeknd`).
  static String? resolveAlias(String rawQuery) {
    final folded = normalizeFolded(rawQuery);
    if (folded.isEmpty) return null;

    final direct =
        globalAliasMap[folded] ?? globalAliasMap[_skeleton(rawQuery)];
    if (direct != null) return direct;

    // Multi-word partial alias expansion (e.g., "arr songs" -> "A.R. Rahman songs",
    // "kendrik lamar" -> "Kendrick Lamar") skipping tokens already covered by expansion.
    final words = folded.split(' ');
    if (words.length >= 2) {
      var changed = false;
      final rebuilt = <String>[];
      var i = 0;
      while (i < words.length) {
        final w = words[i];
        final mapped = globalAliasMap[w];
        if (mapped != null) {
          rebuilt.add(mapped);
          changed = true;
          final expandedWords = normalizeFolded(mapped).split(' ').toSet();
          i++;
          while (i < words.length && expandedWords.contains(words[i])) {
            i++;
          }
        } else {
          rebuilt.add(w);
          i++;
        }
      }
      if (changed) return rebuilt.join(' ');
    }
    return null;
  }

  /// Computes a comprehensive search plan with typo-tolerant corrections,
  /// deduplicated multi-variant search queries, and instant ranked suggestions.
  static SmartSearchPlan buildSearchPlan(
    String rawQuery, {
    Iterable<String> extraCandidates = const [],
    int maxSuggestions = 8,
  }) {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) {
      return const SmartSearchPlan(
        originalQuery: '',
        primaryQuery: '',
        canonicalCorrection: null,
        searchVariants: [],
        instantSuggestions: [],
      );
    }

    final folded = normalizeFolded(trimmed);
    final alias = resolveAlias(trimmed);

    // Build unified vocab for fuzzy correction & autocomplete
    final vocab = <String>[..._defaultVocab];
    final seenLower = vocab.map((v) => v.toLowerCase()).toSet();
    for (final extra in extraCandidates) {
      final c = extra.trim();
      if (c.length >= 2 && seenLower.add(c.toLowerCase())) {
        vocab.add(c);
      }
    }

    // Score fuzzy matches against folded query
    final scoredMatches =
        <({String label, double score, bool isExactFolded})>[];
    if (folded.length >= 2) {
      for (final candidate in vocab) {
        final candFolded = normalizeFolded(candidate);
        if (candFolded.isEmpty) continue;
        final s = _similarityScore(folded, candFolded);
        if (s >= 0.62 ||
            candFolded.startsWith(folded) ||
            candFolded.contains(folded)) {
          final isExact = candFolded == folded;
          final effective = candFolded.startsWith(folded)
              ? math.max(s, 0.92 - (candFolded.length - folded.length) * 0.005)
              : (candFolded.contains(folded) ? math.max(s, 0.78) : s);
          scoredMatches.add((
            label: candidate,
            score: effective,
            isExactFolded: isExact,
          ));
        }
      }
      scoredMatches.sort((a, b) => b.score.compareTo(a.score));
    }

    String? canonicalCorrection = alias;
    if (canonicalCorrection == null && scoredMatches.isNotEmpty) {
      final top = scoredMatches.first;
      // Trigger typo/diacritic correction when top match is strong fuzzy fit (>= 0.72)
      // or exact folded match whose punctuation/diacritic differs from raw input.
      if (top.isExactFolded &&
          top.label.toLowerCase() != trimmed.toLowerCase()) {
        canonicalCorrection = top.label;
      } else if (!top.isExactFolded &&
          top.score >= 0.72 &&
          folded.length >= 4) {
        canonicalCorrection = top.label;
      }
    }

    final variants = <String>[];
    final seenVar = <String>{};
    void addVariant(String? q) {
      final clean = (q ?? '').trim();
      if (clean.isNotEmpty && seenVar.add(clean.toLowerCase())) {
        variants.add(clean);
      }
    }

    addVariant(trimmed);
    if (canonicalCorrection != null) addVariant(canonicalCorrection);
    if (folded.isNotEmpty && folded != trimmed.toLowerCase()) {
      addVariant(folded);
    }

    final suggestions = <String>[];
    final seenSug = <String>{};
    void addSug(String? s) {
      final clean = (s ?? '').trim();
      if (clean.length >= 2 && seenSug.add(clean.toLowerCase())) {
        suggestions.add(clean);
      }
    }

    if (canonicalCorrection != null) addSug(canonicalCorrection);
    for (final m in scoredMatches) {
      if (suggestions.length >= maxSuggestions) break;
      addSug(m.label);
    }

    return SmartSearchPlan(
      originalQuery: trimmed,
      primaryQuery: canonicalCorrection ?? trimmed,
      canonicalCorrection:
          (canonicalCorrection != null &&
              canonicalCorrection.toLowerCase() != trimmed.toLowerCase())
          ? canonicalCorrection
          : null,
      searchVariants: variants.take(3).toList(),
      instantSuggestions: suggestions.take(maxSuggestions).toList(),
    );
  }

  static double _similarityScore(String query, String candidate) {
    if (query == candidate) return 1.0;
    final skQ = query.replaceAll(' ', '');
    final skC = candidate.replaceAll(' ', '');
    if (skQ == skC) return 0.99;

    final levFull = _levenshteinRatio(query, candidate);
    final levSkel = _levenshteinRatio(skQ, skC);
    final dice = _bigramDice(query, candidate);

    // Best word match when user types one misspelled token (e.g. "arijt" vs "Arijit Singh")
    var bestTokenSim = 0.0;
    final qTokens = query.split(' ');
    final cTokens = candidate.split(' ');
    if (qTokens.length == 1 && cTokens.length > 1) {
      for (final ct in cTokens) {
        if (ct.length < 3) continue;
        final ratio = _levenshteinRatio(qTokens.first, ct);
        if (ratio > bestTokenSim) bestTokenSim = ratio;
      }
    }

    return math.max(
      math.max(levFull, levSkel),
      math.max(dice * 0.95, bestTokenSim * 0.92),
    );
  }

  static double _levenshteinRatio(String a, String b) {
    if (a == b) return 1.0;
    if (a.isEmpty || b.isEmpty) return 0.0;
    final m = a.length;
    final n = b.length;
    var prev = List<int>.generate(n + 1, (j) => j);
    var curr = List<int>.filled(n + 1, 0);
    for (var i = 1; i <= m; i++) {
      curr[0] = i;
      for (var j = 1; j <= n; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    final maxLen = math.max(m, n);
    return maxLen == 0 ? 1.0 : 1.0 - (prev[n] / maxLen);
  }

  static double _bigramDice(String a, String b) {
    if (a.length < 2 || b.length < 2) return 0.0;
    final bigramsA = <String>{
      for (var i = 0; i < a.length - 1; i++) a.substring(i, i + 2),
    };
    final bigramsB = <String>{
      for (var i = 0; i < b.length - 1; i++) b.substring(i, i + 2),
    };
    if (bigramsA.isEmpty || bigramsB.isEmpty) return 0.0;
    var intersection = 0;
    for (final bg in bigramsA) {
      if (bigramsB.contains(bg)) intersection++;
    }
    return (2.0 * intersection) / (bigramsA.length + bigramsB.length);
  }
}
