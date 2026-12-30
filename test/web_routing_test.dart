import 'package:flutter_test/flutter_test.dart';
import 'package:dilse/core/constants/api_endpoints.dart';
import 'package:dilse/data/models/album_model.dart';

void main() {
  group('Web vs Native Endpoint Separation Tests', () {
    test('Worker album & Web proxy URIs encode parameters cleanly', () {
      final albumsUri = ApiEndpoints.jioWorkerAlbumsUri(
        query: 'Devara Part 1',
        limit: 10,
      );
      expect(albumsUri.path, equals('/jio/albums'));
      expect(albumsUri.queryParameters['q'], equals('Devara Part 1'));
      expect(albumsUri.queryParameters['limit'], equals('10'));

      final albumUri = ApiEndpoints.jioWorkerAlbumDetailsUri(
        albumId: '63657330',
      );
      expect(albumUri.path, equals('/jio/album'));
      expect(albumUri.queryParameters['id'], equals('63657330'));

      final proxyUri = ApiEndpoints.jioWebProxyUri(
        callName: 'artist.getArtistPageDetails',
        params: {'artistId': '459320', '_format': 'json'},
      );
      expect(proxyUri.path, equals('/jio/proxy'));
      expect(
        proxyUri.queryParameters['__call'],
        equals('artist.getArtistPageDetails'),
      );
      expect(proxyUri.queryParameters['artistId'], equals('459320'));
    });

    test(
      'AlbumModel.fromJson parses Cloudflare Worker artwork key cleanly',
      () {
        final album = AlbumModel.fromJson({
          'id': '63657330',
          'title': 'Devara Part 1 Ost',
          'artist': 'Anirudh Ravichander',
          'artwork': 'https://c.saavncdn.com/326/devara-500x500.jpg',
          'year': '2025',
          'language': 'telugu',
          'songCount': 16,
        });

        expect(album.id, equals('63657330'));
        expect(
          album.thumbnailUrl,
          equals('https://c.saavncdn.com/326/devara-500x500.jpg'),
        );
        expect(album.songCount, equals(16));
        expect(album.language, equals('telugu'));
      },
    );
  });
}
