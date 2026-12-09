import 'package:flutter_test/flutter_test.dart';
import 'package:dilse/data/datasources/remote/cloudflare_edge_datasource.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/repositories/audio_repository_impl.dart';

class FakeSearchDatasource implements CloudflareEdgeDatasource {
  final Map<String, List<SongModel>> responses;
  FakeSearchDatasource(this.responses);

  @override
  Future<List<SongModel>> searchSongs(
    String query, {
    int limit = 20,
    int page = 1,
  }) async {
    return responses[query] ?? const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('AudioRepositoryImpl.searchSongs Deduplication', () {
    test(
      'Deduplicates (From "...") soundtrack vs clean single even with different artist credits & preserves rank',
      () async {
        final cluttered = const SongModel(
          id: 'jio_clutter',
          title: 'Kesariya (From "Brahmastra")',
          artist: 'Pritam, Arijit Singh',
          album: 'Brahmastra (Original Motion Picture Soundtrack)',
          thumbnailUrl: 'https://img/1.jpg',
          streamUrl: '',
          duration: Duration(seconds: 268),
        );
        final clean = const SongModel(
          id: 'jio_clean',
          title: 'Kesariya',
          artist: 'Arijit Singh, Pritam, Amitabh Bhattacharya',
          album: 'Kesariya Single',
          thumbnailUrl: 'https://img/2.jpg',
          streamUrl: '',
          duration: Duration(seconds: 269), // within +/-5s
        );
        final otherSong = const SongModel(
          id: 'jio_other',
          title: 'Apna Bana Le',
          artist: 'Sachin-Jigar, Arijit Singh',
          album: 'Bhediya',
          thumbnailUrl: 'https://img/3.jpg',
          streamUrl: '',
          duration: Duration(seconds: 261),
        );

        final ds = FakeSearchDatasource({
          'Kesariya': [cluttered, otherSong, clean],
          'Pritam': const [],
        });
        final repo = AudioRepositoryImpl(remoteDatasource: ds);

        final results = await repo.searchSongs('Kesariya', limit: 35);

        // Should merge cluttered & clean, keep rank 0 for Kesariya, and replace in-place with clean version!
        expect(results.length, equals(2));
        expect(results[0].id, equals('jio_clean'));
        expect(
          results[0].title,
          equals('Kesariya'),
        ); // untouched neat UI string
        expect(results[1].id, equals('jio_other'));
      },
    );

    test(
      'Preserves genuine musical variants (Remix, Lofi, Unplugged) while deduping - From clutter',
      () async {
        final original = const SongModel(
          id: 's1',
          title: 'Pasoori',
          artist: 'Ali Sethi, Shae Gill',
          album: 'Coke Studio',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 224),
        );
        final dashFromClone = const SongModel(
          id: 's2',
          title: 'Pasoori - From "Coke Studio"',
          artist: 'Shae Gill & Ali Sethi',
          album: 'Coke Studio Season 14',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 225),
        );
        final lofiVariant = const SongModel(
          id: 's3',
          title: 'Pasoori (Lofi Mix)',
          artist: 'Ali Sethi',
          album: 'Lofi',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 224),
        );
        final remixVariant = const SongModel(
          id: 's4',
          title: 'Pasoori (Remix)',
          artist: 'Ali Sethi, DJ',
          album: 'Remixes',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 224),
        );

        final ds = FakeSearchDatasource({
          'Pasoori': [original, dashFromClone, lofiVariant, remixVariant],
          'Ali Sethi': const [],
        });
        final repo = AudioRepositoryImpl(remoteDatasource: ds);

        final results = await repo.searchSongs('Pasoori', limit: 10);
        expect(results.length, equals(3));
        expect(results.map((s) => s.id).toList(), equals(['s1', 's3', 's4']));
      },
    );

    test(
      'Enrichment loop applies same deduplication and clean-title upgrade without violating limit',
      () async {
        final clutteredMain = const SongModel(
          id: 'm1',
          title: 'Chuttamalle [From "Devara Part 1"]',
          artist: 'Shilpa Rao, Anirudh Ravichander',
          album: 'Devara Part 1',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 222),
        );
        final cleanEnrich = const SongModel(
          id: 'e1',
          title: 'Chuttamalle',
          artist: 'Anirudh Ravichander, Shilpa Rao',
          album: 'Devara',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 223),
        );
        final freshEnrich = const SongModel(
          id: 'e2',
          title: 'Fear Song',
          artist: 'Anirudh Ravichander',
          album: 'Devara',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 195),
        );

        final ds = FakeSearchDatasource({
          'Chuttamalle': [clutteredMain],
          'Shilpa Rao': [cleanEnrich, freshEnrich],
        });
        final repo = AudioRepositoryImpl(remoteDatasource: ds);

        final results = await repo.searchSongs('Chuttamalle', limit: 5);
        expect(results.length, equals(2));
        expect(results[0].id, equals('e1'));
        expect(results[0].title, equals('Chuttamalle'));
        expect(results[1].id, equals('e2'));
      },
    );

    test(
      'Does not merge songs with same base title when duration differs by > 5 seconds or artists differ',
      () async {
        final songA = const SongModel(
          id: 'a1',
          title: 'Hold On',
          artist: 'Justin Bieber',
          album: 'Justice',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 170),
        );
        final songB = const SongModel(
          id: 'b1',
          title: 'Hold On',
          artist: 'Chord Overstreet',
          album: 'Single',
          thumbnailUrl: '',
          streamUrl: '',
          duration: Duration(seconds: 198),
        );

        final ds = FakeSearchDatasource({
          'Hold On': [songA, songB],
          'Justin Bieber': const [],
        });
        final repo = AudioRepositoryImpl(remoteDatasource: ds);

        final results = await repo.searchSongs('Hold On', limit: 10);
        expect(results.length, equals(2));
      },
    );
  });
}
