import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dilse/core/services/cloud_sync_engine.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/data/models/sync_models.dart';

void main() {
  test(
    'Legacy hardcoded inbuilt_playlists.json bundle is removed and legacy 600+ seeded likes are purged',
    () async {
      final file = File('assets/inbuilt_playlists.json');
      expect(
        file.existsSync(),
        isFalse,
        reason:
            'Deprecated 600+ song inbuilt_playlists.json must not ship in APK assets',
      );

      const legacySpotifySong1 = SongModel(
        id: '6yKJ79xxOazt97C09GvxSK',
        title: 'Old Seeded Track 1',
        artist: 'Seed Artist',
        album: 'Seed Album',
        thumbnailUrl: '',
        streamUrl: '',
        duration: Duration(seconds: 210),
        source: 'spotify_import',
      );
      const legacySpotifySong2 = SongModel(
        id: '4u2Ao0pxwnKN7YwueqQnh2',
        title: 'Old Seeded Track 2',
        artist: 'Seed Artist 2',
        album: 'Seed Album 2',
        thumbnailUrl: '',
        streamUrl: '',
        duration: Duration(seconds: 195),
        source: 'jiosaavn', // Even if source was defaulted on Firestore pull
      );
      const realUserLiked = SongModel(
        id: 'gZsIAUmO',
        title: 'Samajavaragamana - Male',
        artist: 'Sid Sriram',
        album: 'Ala Vaikunthapurramuloo',
        thumbnailUrl: 'https://c.saavncdn.com/517/test-500x500.jpg',
        streamUrl: '',
        duration: Duration(seconds: 204),
        source: 'jiosaavn',
      );

      SharedPreferences.setMockInitialValues({
        'dilse_liked_songs_v2': [
          jsonEncode(legacySpotifySong1.toJson()),
          jsonEncode(legacySpotifySong2.toJson()),
          jsonEncode(realUserLiked.toJson()),
        ],
      });

      final storage = StorageDatasourceImpl();
      final liked = await storage.getLikedSongs();
      expect(liked.map((s) => s.id), equals(['gZsIAUmO']));

      // Verify persisted preferences were stripped too
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('dilse_liked_songs_v2')!.length, equals(1));

      // Verify CloudSyncEngine rejects incoming hardcoded songs from Firestore and deletes them
      final merge = CloudSyncEngine.mergeLikedSongs(
        localSongs: liked,
        localUpdatedAtMs: const {'gZsIAUmO': 1000},
        localTombstonesMs: const {},
        cloudDeltas: const [
          SyncedLikedSong(
            song: legacySpotifySong2,
            likedAtMs: 500,
            updatedAtMs: 500,
            deleted: false,
          ),
        ],
        nowMs: 2000,
      );
      expect(merge.mergedLocalSongs.map((s) => s.id), equals(['gZsIAUmO']));
      expect(merge.legacyIdsToDelete, contains(legacySpotifySong2.id));
      expect(
        merge.toPushToCloud.any((d) => d.song.id == legacySpotifySong2.id),
        isFalse,
      );
    },
  );
}
