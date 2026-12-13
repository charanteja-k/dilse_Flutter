import 'package:flutter/material.dart';

/// Immutable curated editorial category for Search Browse discovery.
@immutable
class SearchCategory {
  final String id;
  final String title;
  final String subtitle;
  final String query;
  final int accentColorValue;
  final IconData icon;
  final String thumbnailUrl;

  /// `true` for regional hubs (`bollywood`, `telugu`, `punjabi`, `tamil`, `malayalam`);
  /// `false` for universal multi-language genre/mood hubs (`lofi`, `rock_metal`, etc.).
  final bool isRegionalCategory;

  /// Primary language code when [isRegionalCategory] is `true`.
  final String? primaryLanguage;

  /// Curated editorial playlist search queries used by Level 1 discovery.
  final List<String> editorialPlaylists;

  /// Multi-language signature artist & composer names defining this genre.
  /// Keys are normalized languages (`english`, `hindi`, `telugu`, `tamil`,
  /// `punjabi`, `malayalam`, `kannada`, `bengali`, `marathi`, `global`).
  final Map<String, List<String>> signatureArtists;

  /// High-precision artist/soundtrack archetype queries tagged by language.
  final List<({String language, String query})> searchArchetypes;

  /// Positive metadata cues boosted during acoustic/genre ranking.
  final List<String> positiveGenreCues;

  /// Negative metadata cues penalized during acoustic/genre ranking.
  final List<String> negativeGenreCues;

  final int minDurationSec;
  final int maxDurationSec;

  const SearchCategory({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.query,
    required this.accentColorValue,
    required this.icon,
    this.thumbnailUrl = '',
    this.isRegionalCategory = false,
    this.primaryLanguage,
    this.editorialPlaylists = const [],
    this.signatureArtists = const {},
    this.searchArchetypes = const [],
    this.positiveGenreCues = const [],
    this.negativeGenreCues = const [],
    this.minDurationSec = 75,
    this.maxDurationSec = 660,
  });

  Color get accentColor => Color(accentColorValue);

  /// Clean representative query for resolving safe non-spam category card art.
  String get artworkSeedQuery {
    if (searchArchetypes.isNotEmpty) {
      return searchArchetypes.first.query;
    }
    if (signatureArtists.isNotEmpty) {
      final firstGroup = signatureArtists.values.first;
      if (firstGroup.isNotEmpty) return firstGroup.first;
    }
    return query;
  }

  SearchCategory copyWith({String? thumbnailUrl}) {
    return SearchCategory(
      id: id,
      title: title,
      subtitle: subtitle,
      query: query,
      accentColorValue: accentColorValue,
      icon: icon,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      isRegionalCategory: isRegionalCategory,
      primaryLanguage: primaryLanguage,
      editorialPlaylists: editorialPlaylists,
      signatureArtists: signatureArtists,
      searchArchetypes: searchArchetypes,
      positiveGenreCues: positiveGenreCues,
      negativeGenreCues: negativeGenreCues,
      minDurationSec: minDurationSec,
      maxDurationSec: maxDurationSec,
    );
  }

  /// 16 curated global & regional categories putting Worldwide / English hubs
  /// at the forefront while keeping regional spotlights available.
  static const List<SearchCategory> curatedCategories = [
    SearchCategory(
      id: 'pop_global',
      title: 'Pop & Global',
      subtitle: 'Global Top 50 & Chartbusters',
      query: 'The Weeknd Dua Lipa Sabrina Carpenter Pop Anthems',
      accentColorValue: 0xFF27856A,
      icon: Icons.public_rounded,
      editorialPlaylists: [
        'Today Top Hits Global 2025 2026',
        'Pop Rising Global',
        'Hot Hits Global Chartbusters',
      ],
      signatureArtists: {
        'english': [
          'The Weeknd',
          'Taylor Swift',
          'Dua Lipa',
          'Sabrina Carpenter',
          'Bruno Mars',
          'Billie Eilish',
          'Ed Sheeran',
          'Ariana Grande',
        ],
        'global': [
          'BTS',
          'BLACKPINK',
          'Bad Bunny',
          'Coldplay',
          'Stromae',
          'Rema',
        ],
        'hindi': ['Armaan Malik', 'Shreya Ghoshal', 'King'],
        'punjabi': ['Diljit Dosanjh', 'AP Dhillon'],
      },
      searchArchetypes: [
        (language: 'english', query: 'The Weeknd Blinding Lights Starboy'),
        (language: 'english', query: 'Sabrina Carpenter Espresso Dua Lipa'),
        (language: 'english', query: 'Bruno Mars Die With A Smile'),
        (language: 'global', query: 'BTS Jungkook Seven Coldplay'),
        (language: 'global', query: 'Rema Calm Down Bad Bunny'),
        (language: 'hindi', query: 'King Maan Meri Jaan Tu Aake'),
      ],
      positiveGenreCues: ['pop', 'synth', 'dance-pop', 'chart', 'single'],
      negativeGenreCues: ['karaoke', 'tribute', 'cover', 'instrumental'],
    ),
    SearchCategory(
      id: 'hip_hop',
      title: 'Hip-Hop & Rap',
      subtitle: 'Bars, Trap & 808s',
      query: 'Kendrick Lamar Drake Travis Scott Rap',
      accentColorValue: 0xFFBA5D07,
      icon: Icons.mic_external_on_rounded,
      editorialPlaylists: [
        'RapCaviar Global 2025 2026',
        'Global Hip-Hop Rap Hits',
        'Rap 91 Desi Hip Hop',
      ],
      signatureArtists: {
        'english': [
          'Kendrick Lamar',
          'Drake',
          'Travis Scott',
          'J. Cole',
          'Eminem',
          'Metro Boomin',
          'Tyler, The Creator',
          'Future',
          'Playboi Carti',
        ],
        'hindi': [
          'DIVINE',
          r'KR$NA',
          'Seedhe Maut',
          'Raftaar',
          'Ikka',
          'Karma',
          'MC Stan',
        ],
        'punjabi': ['Karan Aujla', 'Sidhu Moose Wala', 'Shubh', 'AP Dhillon'],
        'tamil': ['Hiphop Tamizha', 'Asal Kolaar', 'Paal Dabba'],
        'malayalam': ['Hanumankind', 'Dabzee', 'Fejo', 'Vedan'],
        'kannada': ['Brodha V'],
        'telugu': ['Roll Rida', 'Noel Sean'],
      },
      searchArchetypes: [
        (language: 'english', query: 'Kendrick Lamar Not Like Us HUMBLE'),
        (language: 'english', query: 'Travis Scott FEIN Drake God Plan'),
        (language: 'english', query: 'Kendrick Lamar GNX luther Metro Boomin'),
        (language: 'hindi', query: 'DIVINE Kohinoor Seedhe Maut Khatta Flow'),
        (language: 'hindi', query: r'KR$NA Prarthana Raftaar Mantoiyat'),
        (
          language: 'punjabi',
          query: 'Karan Aujla Making Memories Sidhu Moose Wala',
        ),
        (language: 'malayalam', query: 'Hanumankind Big Dawgs Dabzee'),
        (language: 'tamil', query: 'Hiphop Tamizha Vaadi Pulla Asal Kolaar'),
      ],
      positiveGenreCues: ['rap', 'bars', 'drill', 'trap', 'cypher', 'gully'],
      negativeGenreCues: [
        'type beat',
        'freestyle instrumental',
        'karaoke',
        'bhajan',
        'ramayana',
        'mangal rang',
        'fifa',
        'world cup',
        'brazil 2014',
        'bappi lahiri',
        'devotional',
        'rap song)',
      ],
    ),
    SearchCategory(
      id: 'workout',
      title: 'Workout Energy',
      subtitle: 'High BPM & Motivation',
      query: 'Eminem Imagine Dragons Kendrick Power Hits',
      accentColorValue: 0xFFE91429,
      icon: Icons.bolt_rounded,
      editorialPlaylists: [
        'Beast Mode English',
        'Global Workout Power Hits',
        'Power Workout Bollywood',
      ],
      signatureArtists: {
        'english': [
          'Eminem',
          'Imagine Dragons',
          'Kanye West',
          'Metro Boomin',
          'Kendrick Lamar',
        ],
        'hindi': ['DIVINE', r'KR$NA', 'Vishal-Shekhar', 'Pritam'],
        'punjabi': [
          'Sidhu Moose Wala',
          'Karan Aujla',
          'Shubh',
          'Diljit Dosanjh',
        ],
        'telugu': ['Thaman S', 'Devi Sri Prasad'],
        'tamil': ['Anirudh Ravichander', 'Hiphop Tamizha'],
        'malayalam': ['Sushin Shyam', 'Jakes Bejoy'],
      },
      searchArchetypes: [
        (language: 'english', query: 'Eminem Till I Collapse Lose Yourself'),
        (language: 'english', query: 'Imagine Dragons Believer Bones'),
        (language: 'hindi', query: 'DIVINE Sher Aaya Zinda Bhaag Milkha'),
        (language: 'punjabi', query: 'Sidhu Moose Wala 295 Shubh Elevated'),
        (language: 'tamil', query: 'Anirudh Hukum Vikram Beast Mode'),
        (language: 'telugu', query: 'Thaman S Akhanda Bheemla Nayak'),
        (language: 'malayalam', query: 'Sushin Shyam Aavesham Illuminati'),
      ],
      positiveGenreCues: ['anthem', 'power', 'beast', 'bass', 'rockstar'],
      negativeGenreCues: ['sleep', 'lullaby', 'bhajan', 'meditation', 'piano'],
    ),
    SearchCategory(
      id: 'lofi',
      title: 'Lo-Fi & Chill',
      subtitle: 'Focus, Relax & Study',
      query: 'Joji Keshi Lauv Acoustic Chill',
      accentColorValue: 0xFF477D95,
      icon: Icons.bedtime_rounded,
      editorialPlaylists: [
        'Late Night Acoustic English',
        'Global Lo-Fi Chill',
        'Midnight Unplugged Hindi',
      ],
      signatureArtists: {
        'english': ['Joji', 'Keshi', 'Lauv', 'Cigarettes After Sex', 'Nujabes'],
        'hindi': ['Anuv Jain', 'Prateek Kuhad', 'Mitraz', 'Osho Jain', 'AUR'],
        'telugu': ['Sid Sriram', 'Karthik', 'Chinmayi'],
        'tamil': ['Yuvan Shankar Raja', 'Pradeep Kumar', 'Anirudh Ravichander'],
        'malayalam': [
          'When Chai Met Toast',
          'Job Kurian',
          'Vineeth Sreenivasan',
        ],
        'bengali': ['Anupam Roy'],
        'kannada': ['Sanjith Hegde'],
      },
      searchArchetypes: [
        (language: 'english', query: 'Joji Glimpse of Us Keshi Limbo'),
        (language: 'english', query: 'Nujabes Luv sic Lauv I Like Me Better'),
        (language: 'hindi', query: 'Anuv Jain Baarishein Husn'),
        (language: 'hindi', query: 'Mitraz Akhiyaan Gulaab AUR Tu Hai Kahan'),
        (language: 'telugu', query: 'Sid Sriram Adiga Priyathama Acoustic'),
        (language: 'tamil', query: 'Pradeep Kumar Aagayam Theepiditha'),
        (language: 'malayalam', query: 'When Chai Met Toast Khoj Joy'),
      ],
      positiveGenreCues: [
        'unplugged',
        'acoustic',
        'chill',
        'joji',
        'keshi',
        'anuv jain',
        'prateek kuhad',
      ],
      negativeGenreCues: [
        'club',
        'dj',
        'mass',
        'item',
        'metal',
        'workout',
        'party',
      ],
    ),
    SearchCategory(
      id: 'party',
      title: 'Party & Dance',
      subtitle: 'Club Nights & EDM',
      query: 'Calvin Harris Dua Lipa Avicii Dance Hits',
      accentColorValue: 0xFFBD6B52,
      icon: Icons.celebration_rounded,
      editorialPlaylists: [
        'Club Nights EDM',
        'Global Dance Floor Hits',
        'Bollywood Dance Hits',
      ],
      signatureArtists: {
        'english': [
          'Calvin Harris',
          'David Guetta',
          'Dua Lipa',
          'The Weeknd',
          'Fred again..',
          'Avicii',
        ],
        'hindi': ['Badshah', 'Vishal-Shekhar', 'Sachin-Jigar', 'Pritam'],
        'punjabi': [
          'Diljit Dosanjh',
          'Karan Aujla',
          'Harrdy Sandhu',
          'Yo Yo Honey Singh',
        ],
        'telugu': ['Devi Sri Prasad', 'Thaman S'],
        'tamil': ['Anirudh Ravichander'],
        'malayalam': ['Sushin Shyam', 'Gopi Sundar'],
      },
      searchArchetypes: [
        (language: 'english', query: 'Calvin Harris Summer Avicii Wake Me Up'),
        (
          language: 'english',
          query: 'Dua Lipa Levitating David Guetta Titanium',
        ),
        (language: 'hindi', query: 'Badshah Kar Gayi Chull Kala Chashma'),
        (
          language: 'punjabi',
          query: 'Diljit Dosanjh Naina Karan Aujla Tauba Tauba',
        ),
        (language: 'telugu', query: 'Devi Sri Prasad Oo Antava Ramuloo'),
        (language: 'tamil', query: 'Anirudh Arabic Kuthu Vaathi Coming'),
      ],
      positiveGenreCues: ['party', 'dance', 'disco', 'kuthu', 'bhangra'],
      negativeGenreCues: [
        'ibiza',
        'mallorca',
        'marbella',
        'pump up',
        'workout music',
      ],
    ),
    SearchCategory(
      id: 'romance',
      title: 'Romance & Love',
      subtitle: 'Soulful & Melodies',
      query: 'Ed Sheeran Bruno Mars Taylor Swift Love',
      accentColorValue: 0xFF8C1932,
      icon: Icons.favorite_rounded,
      editorialPlaylists: [
        'Global Love Ballads English',
        'Acoustic Romance Hits',
        'Best of Romance Hindi',
      ],
      signatureArtists: {
        'english': ['Ed Sheeran', 'Lana Del Rey', 'Bruno Mars', 'Taylor Swift'],
        'hindi': [
          'Arijit Singh',
          'Shreya Ghoshal',
          'Atif Aslam',
          'Armaan Malik',
        ],
        'telugu': ['Sid Sriram', 'Karthik', 'Chinmayi', 'Devi Sri Prasad'],
        'tamil': ['A.R. Rahman', 'Harris Jayaraj', 'Yuvan Shankar Raja'],
        'punjabi': ['Satinder Sartaaj', 'Harrdy Sandhu', 'Diljit Dosanjh'],
        'malayalam': [
          'K.S. Chithra',
          'Vineeth Sreenivasan',
          'Hesham Abdul Wahab',
        ],
        'marathi': ['Ajay-Atul'],
        'kannada': ['Sonu Nigam', 'Sanjith Hegde'],
      },
      searchArchetypes: [
        (
          language: 'english',
          query: 'Ed Sheeran Perfect Bruno Mars Just The Way',
        ),
        (language: 'english', query: 'Taylor Swift Lover Lana Del Rey Video'),
        (language: 'hindi', query: 'Arijit Singh Tum Hi Ho Agar Tum Saath Ho'),
        (language: 'telugu', query: 'Sid Sriram Inkem Inkem Butta Bomma'),
        (language: 'tamil', query: 'A.R. Rahman Munbe Vaa Ennavale'),
        (language: 'malayalam', query: 'Hesham Abdul Wahab Darshana Hridayam'),
        (
          language: 'punjabi',
          query: 'Satinder Sartaaj Udaarian Ammy Virk Qismat',
        ),
      ],
      positiveGenreCues: [
        'love',
        'romantic',
        'melody',
        'ishq',
        'pyaar',
        'prema',
      ],
      negativeGenreCues: ['metal', 'workout', 'gym', 'speech', 'dj remix'],
    ),
    SearchCategory(
      id: 'indie',
      title: 'Indie & Acoustic',
      subtitle: 'Raw, Unplugged & Vibe',
      query: 'Vance Joy John Mayer Phoebe Bridgers Indie',
      accentColorValue: 0xFF608108,
      icon: Icons.audiotrack_rounded,
      editorialPlaylists: [
        'Fresh Indie Acoustic Global',
        'Folk & Acoustic English',
        'Indie India Radar',
      ],
      signatureArtists: {
        'english': ['Vance Joy', 'John Mayer', 'Phoebe Bridgers', 'Bon Iver'],
        'hindi': [
          'Prateek Kuhad',
          'Anuv Jain',
          'The Local Train',
          'Ritviz',
          'Lucky Ali',
          'Agnee',
        ],
        'malayalam': ['When Chai Met Toast', 'Thaikkudam Bridge', 'Job Kurian'],
        'tamil': ['Pradeep Kumar', 'Santhosh Narayanan'],
        'telugu': ['Vivek Sagar', 'Karthik'],
        'bengali': ['Anupam Roy', 'Fossils'],
        'kannada': ['Raghu Dixit'],
      },
      searchArchetypes: [
        (
          language: 'english',
          query: 'Vance Joy Riptide John Mayer Slow Dancing',
        ),
        (language: 'english', query: 'Bon Iver Skinny Love Hozier Take Me'),
        (language: 'hindi', query: 'The Local Train Choo Lo Aaftaab'),
        (language: 'hindi', query: 'Prateek Kuhad Kasoor Ritviz Udd Gaye'),
        (language: 'malayalam', query: 'When Chai Met Toast Firefly Ocean'),
        (
          language: 'telugu',
          query: 'Vivek Sagar Ee Nagaraniki Emaindi Pelli Choopulu',
        ),
        (language: 'bengali', query: 'Anupam Roy Amake Amar Moto'),
      ],
      positiveGenreCues: ['indie', 'acoustic', 'unplugged', 'folk', 'singer'],
      negativeGenreCues: ['dj', 'club', 'remix', 'megamix'],
    ),
    SearchCategory(
      id: 'rock_metal',
      title: 'Rock & Metal',
      subtitle: 'Riffs & Anthems',
      query: 'Linkin Park Queen Metallica Nirvana',
      accentColorValue: 0xFFB0283B,
      icon: Icons.electric_bolt_rounded,
      editorialPlaylists: [
        'Rock Classics Global',
        'All New Rock Alternative 2025',
        'Indian Rock Band Classics',
      ],
      signatureArtists: {
        'english': [
          'Linkin Park',
          'Queen',
          'Metallica',
          'AC/DC',
          'Nirvana',
          'Arctic Monkeys',
          'Green Day',
          'Radiohead',
          'Imagine Dragons',
        ],
        'hindi': ['The Local Train', 'Indian Ocean', 'Bloodywood', 'Agnee'],
        'malayalam': ['Thaikkudam Bridge'],
        'bengali': ['Fossils'],
        'kannada': ['Raghu Dixit'],
        'tamil': ['Anirudh Ravichander', 'Yuvan Shankar Raja'],
        'telugu': ['Devi Sri Prasad', 'Thaman S'],
      },
      searchArchetypes: [
        (language: 'english', query: 'Linkin Park Numb In The End Faint'),
        (
          language: 'english',
          query: 'Queen Bohemian Rhapsody Metallica Sandman',
        ),
        (
          language: 'english',
          query: 'Nirvana Smells Like Teen Spirit Arctic Monkeys',
        ),
        (language: 'english', query: 'AC/DC Back In Black Green Day Boulevard'),
        (language: 'hindi', query: 'A.R. Rahman Sadda Haq Nadaan Parindey'),
        (language: 'malayalam', query: 'Thaikkudam Bridge Navarasam Fish Rock'),
        (language: 'bengali', query: 'Fossils Hasnuhana Ekla Ghar'),
      ],
      positiveGenreCues: [
        'linkin',
        'metallica',
        'queen',
        'nirvana',
        'guitar',
        'rockstar',
      ],
      negativeGenreCues: [
        'rock metal',
        'proyect rock',
        'creador',
        'kendo beatz',
        'alec koff',
        'milla muse',
        'royalty free',
      ],
    ),
    SearchCategory(
      id: 'sleep',
      title: 'Sleep & Relax',
      subtitle: 'Ambient & Calm',
      query: 'Ludovico Einaudi Max Richter Yiruma Peaceful',
      accentColorValue: 0xFF1E3264,
      icon: Icons.nightlight_round,
      minDurationSec: 90,
      maxDurationSec: 900,
      editorialPlaylists: [
        'Peaceful Piano Classics',
        'Calm Night Acoustic',
        'Indian Classical Flute Ragas',
      ],
      signatureArtists: {
        'english': [
          'Ludovico Einaudi',
          'Max Richter',
          'Yiruma',
          'Cigarettes After Sex',
          'Norah Jones',
          'Bon Iver',
        ],
        'hindi': [
          'Hariprasad Chaurasia',
          'Pandit Ravi Shankar',
          'Prateek Kuhad',
          'Zakir Hussain',
        ],
        'tamil': ['Ilaiyaraaja', 'A.R. Rahman', 'Pradeep Kumar'],
        'telugu': ['Sid Sriram', 'Karthik'],
        'malayalam': ['K.J. Yesudas', 'K.S. Chithra'],
        'kannada': ['S.P. Balasubrahmanyam'],
      },
      searchArchetypes: [
        (
          language: 'english',
          query: 'Ludovico Einaudi Nuvole Bianche Experience',
        ),
        (language: 'english', query: 'Yiruma River Flows In You Max Richter'),
        (
          language: 'english',
          query: 'Cigarettes After Sex Apocalypse Norah Jones',
        ),
        (language: 'hindi', query: 'Hariprasad Chaurasia Bansuri Flute Raga'),
        (language: 'hindi', query: 'Prateek Kuhad Cold Mess Lucky Ali'),
        (language: 'tamil', query: 'Ilaiyaraaja Thendral Vanthu Instrumental'),
        (language: 'malayalam', query: 'K.J. Yesudas Harimuraleeravam Night'),
      ],
      positiveGenreCues: [
        'piano',
        'flute',
        'bansuri',
        'raga',
        'acoustic',
        'einaudi',
        'chaurasia',
      ],
      negativeGenreCues: [
        'sleep music',
        'cat music',
        'baby music',
        'schlaflieder',
        'rain makers',
        'white noise',
        'mindfulness',
      ],
    ),
    SearchCategory(
      id: 'bollywood',
      title: 'Bollywood Hits',
      subtitle: 'Top Trending & Classics',
      query: 'Arijit Singh Pritam Hindi Hits',
      accentColorValue: 0xFFE13300,
      icon: Icons.whatshot_rounded,
      isRegionalCategory: true,
      primaryLanguage: 'hindi',
      editorialPlaylists: [
        'India Superhits Top 50',
        'Bollywood Central',
        'Hindi Chartbusters',
      ],
      signatureArtists: {
        'hindi': [
          'Arijit Singh',
          'Pritam',
          'Shreya Ghoshal',
          'Vishal-Shekhar',
          'A.R. Rahman',
          'Atif Aslam',
          'Sachin-Jigar',
          'Amit Trivedi',
        ],
      },
      searchArchetypes: [
        (language: 'hindi', query: 'Arijit Singh Pritam Kesariya'),
        (language: 'hindi', query: 'Vishal-Shekhar Shah Rukh Hits'),
        (language: 'hindi', query: 'A.R. Rahman Rockstar Hindi'),
        (language: 'hindi', query: 'Sachin-Jigar Stree Teri Baaton'),
      ],
      positiveGenreCues: ['hindi', 'bollywood', 'pritam', 'arijit', 't-series'],
      negativeGenreCues: ['bhojpuri', 'dj remix', 'karaoke'],
    ),
    SearchCategory(
      id: 'punjabi',
      title: 'Punjabi Hits',
      subtitle: 'Bhangra, Dhol & Bass',
      query: 'Diljit Dosanjh Karan Aujla Punjabi',
      accentColorValue: 0xFF5B5F7A,
      icon: Icons.speaker_group_rounded,
      isRegionalCategory: true,
      primaryLanguage: 'punjabi',
      editorialPlaylists: [
        'Punjabi Superhits',
        'Top Punjabi Pop',
        'Punjabi 101',
      ],
      signatureArtists: {
        'punjabi': [
          'Diljit Dosanjh',
          'Karan Aujla',
          'AP Dhillon',
          'Sidhu Moose Wala',
          'Shubh',
          'Talwiinder',
          'Harrdy Sandhu',
          'Gurdas Maan',
        ],
      },
      searchArchetypes: [
        (language: 'punjabi', query: 'Diljit Dosanjh Lover G.O.A.T'),
        (language: 'punjabi', query: 'Karan Aujla Tauba Tauba Softly'),
        (language: 'punjabi', query: 'AP Dhillon Brown Munde Excuses'),
        (language: 'punjabi', query: 'Shubh Cheques Sidhu Moose Wala'),
      ],
      positiveGenreCues: ['punjabi', 'diljit', 'aujla', 'shubh', 'dhillon'],
      negativeGenreCues: ['dj remix', '8d audio'],
    ),
    SearchCategory(
      id: 'telugu',
      title: 'Telugu Beats',
      subtitle: 'Groove, Melodies & Mass',
      query: 'Devi Sri Prasad Thaman S Telugu Hits',
      accentColorValue: 0xFFB06239,
      icon: Icons.music_note_rounded,
      isRegionalCategory: true,
      primaryLanguage: 'telugu',
      editorialPlaylists: [
        'Telugu Superhits',
        'Tollywood Top 50',
        'Telugu Mass & Melodies',
      ],
      signatureArtists: {
        'telugu': [
          'Devi Sri Prasad',
          'Thaman S',
          'Anirudh Ravichander',
          'Sid Sriram',
          'M.M. Keeravaani',
          'Karthik',
          'S.P. Balasubrahmanyam',
          'Armaan Malik',
        ],
      },
      searchArchetypes: [
        (language: 'telugu', query: 'Devi Sri Prasad Pushpa Telugu'),
        (language: 'telugu', query: 'Thaman S Guntur Kaaram Ala'),
        (language: 'telugu', query: 'Sid Sriram Samajavaragamana Inkem'),
        (language: 'telugu', query: 'Anirudh Ravichander Devara Jersey'),
      ],
      positiveGenreCues: ['telugu', 'tollywood', 'dsp', 'thaman', 'sid sriram'],
      negativeGenreCues: ['hindi version', 'dubbed'],
    ),
    SearchCategory(
      id: 'tamil',
      title: 'Tamil Hits',
      subtitle: 'Kollywood & Folk Melodies',
      query: 'Anirudh A.R. Rahman Ilaiyaraaja Tamil',
      accentColorValue: 0xFFD16A1E,
      icon: Icons.music_note_rounded,
      isRegionalCategory: true,
      primaryLanguage: 'tamil',
      editorialPlaylists: [
        'Tamil Top 50',
        'Kollywood Chartbusters',
        'Tamil Evergreen Melodies',
      ],
      signatureArtists: {
        'tamil': [
          'Anirudh Ravichander',
          'A.R. Rahman',
          'Yuvan Shankar Raja',
          'Harris Jayaraj',
          'Ilaiyaraaja',
          'G.V. Prakash Kumar',
          'Santhosh Narayanan',
          'Sid Sriram',
        ],
      },
      searchArchetypes: [
        (language: 'tamil', query: 'Anirudh Ravichander Leo Vikram Jailer'),
        (
          language: 'tamil',
          query: 'A.R. Rahman Alaipayuthey Roja Vinnaithaandi',
        ),
        (language: 'tamil', query: 'Yuvan Shankar Raja Rowdy Baby Paiyaa'),
        (language: 'tamil', query: 'Santhosh Narayanan Enjoy Enjaami Kabali'),
      ],
      positiveGenreCues: ['tamil', 'kollywood', 'anirudh', 'yuvan', 'rahman'],
      negativeGenreCues: ['telugu dubbed', 'hindi version'],
    ),
    SearchCategory(
      id: 'malayalam',
      title: 'Malayalam',
      subtitle: 'Soulful Melodies & Cinema',
      query: 'Sushin Shyam K.S. Chithra Yesudas Malayalam',
      accentColorValue: 0xFF186048,
      icon: Icons.nature_people_rounded,
      isRegionalCategory: true,
      primaryLanguage: 'malayalam',
      editorialPlaylists: [
        'Malayalam Superhits',
        'Mollywood Top 50',
        'Malayalam Melodies',
      ],
      signatureArtists: {
        'malayalam': [
          'Sushin Shyam',
          'K.S. Chithra',
          'K.J. Yesudas',
          'Vineeth Sreenivasan',
          'Hesham Abdul Wahab',
          'Gopi Sundar',
          'Shaan Rahman',
          'Job Kurian',
        ],
      },
      searchArchetypes: [
        (language: 'malayalam', query: 'Sushin Shyam Manjummel Boys Romancham'),
        (language: 'malayalam', query: 'Hesham Abdul Wahab Hridayam'),
        (language: 'malayalam', query: 'Vineeth Sreenivasan Premam Malare'),
        (
          language: 'malayalam',
          query: 'K.J. Yesudas Chithra Malayalam Classics',
        ),
      ],
      positiveGenreCues: [
        'malayalam',
        'mollywood',
        'sushin',
        'yesudas',
        'chithra',
      ],
      negativeGenreCues: ['tamil dubbed', 'hindi dubbed'],
    ),
    SearchCategory(
      id: 'ghazals',
      title: 'Ghazals & Sufi',
      subtitle: 'Timeless Poetry',
      query: 'Nusrat Fateh Ali Khan Jagjit Singh Sufi',
      accentColorValue: 0xFF50505A,
      icon: Icons.menu_book_rounded,
      minDurationSec: 90,
      maxDurationSec: 900,
      editorialPlaylists: [
        'Classic Ghazals & Qawwali',
        'Sufi Soul Legends',
        'Mehfil-e-Ghazal',
      ],
      signatureArtists: {
        'hindi': [
          'Nusrat Fateh Ali Khan',
          'Rahat Fateh Ali Khan',
          'Jagjit Singh',
          'Ghulam Ali',
          'Mehdi Hassan',
          'Pankaj Udhas',
          'Kailash Kher',
          'Abida Parveen',
          'Wadali Brothers',
          'Rekha Bhardwaj',
        ],
        'punjabi': [
          'Nusrat Fateh Ali Khan',
          'Satinder Sartaaj',
          'Wadali Brothers',
        ],
      },
      searchArchetypes: [
        (language: 'hindi', query: 'Jagjit Singh Hoshwalon Ko Khabar Tum Itna'),
        (language: 'hindi', query: 'Nusrat Fateh Ali Khan Afreen Mere Rashke'),
        (language: 'hindi', query: 'A.R. Rahman Kun Faya Kun Khwaja'),
        (language: 'hindi', query: 'Rahat Fateh Ali Khan O Re Piya Teri Meri'),
        (language: 'punjabi', query: 'Wadali Brothers Tu Mane Ya Na Mane'),
        (language: 'hindi', query: 'Kailash Kher Teri Deewani Allah Ke Bande'),
      ],
      positiveGenreCues: ['ghazal', 'sufi', 'qawwali', 'jagjit', 'nusrat'],
      negativeGenreCues: ['op.', 'alessandra', 'karaoke', 'dj remix'],
    ),
    SearchCategory(
      id: 'devotional',
      title: 'Devotional',
      subtitle: 'Sacred, Gospel & Bhakti',
      query: 'Kirk Franklin Shankar Mahadevan Hariharan Spiritual',
      accentColorValue: 0xFFA87452,
      icon: Icons.spa_rounded,
      minDurationSec: 90,
      maxDurationSec: 900,
      editorialPlaylists: [
        'Global Gospel & Sacred Classics',
        'Bhakti Sagar Classics',
        'Carnatic & Sanskrit Chants',
      ],
      signatureArtists: {
        'english': [
          'Kirk Franklin',
          'Maverick City Music',
          'Elevation Worship',
          'Lauren Daigle',
        ],
        'hindi': [
          'Hariharan',
          'Shankar Mahadevan',
          'Anuradha Paudwal',
          'Jubin Nautiyal',
          'Pandit Jasraj',
        ],
        'telugu': [
          'S.P. Balasubrahmanyam',
          'Ghantasala',
          'M.S. Subbulakshmi',
          'P. Susheela',
        ],
        'tamil': ['M.S. Subbulakshmi', 'Bombay Jayashri', 'Unnikrishnan'],
        'malayalam': ['K.J. Yesudas', 'K.S. Chithra'],
        'punjabi': ['Satinder Sartaaj', 'Diljit Dosanjh'],
        'marathi': ['Ajay-Atul', 'Lata Mangeshkar'],
      },
      searchArchetypes: [
        (language: 'english', query: 'Elevation Worship Lauren Daigle Gospel'),
        (language: 'hindi', query: 'Hariharan Hanuman Chalisa Shankara'),
        (
          language: 'telugu',
          query: 'S.P. Balasubrahmanyam Annamayya Keerthana',
        ),
        (language: 'tamil', query: 'M.S. Subbulakshmi Suprabhatam Vishnu'),
        (language: 'malayalam', query: 'K.J. Yesudas Harivarasanam Ayyappa'),
        (language: 'marathi', query: 'Ajay-Atul Mauli Mauli Ganesh Aarti'),
        (language: 'punjabi', query: 'Satinder Sartaaj Sai Ik Onkar'),
      ],
      positiveGenreCues: [
        'gospel',
        'worship',
        'stotram',
        'bhajan',
        'aarti',
        'chalisa',
        'keerthana',
      ],
      negativeGenreCues: ['dj remix', 'rock metal', 'club', 'nairobi'],
    ),
  ];
}
