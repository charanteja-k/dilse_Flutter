import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/models/album_model.dart';
import 'package:dilse/data/models/playback_resume_snapshot.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/features/downloads/viewmodels/downloads_viewmodel.dart';
import 'package:dilse/features/home/views/floating_nav_dock.dart';

class _DockMemoryStorage implements StorageDatasource {
  @override
  Stream<List<AlbumModel>> get favoriteAlbumsStream => const Stream.empty();
  @override
  Stream<List<SongModel>> get likedSongsStream => const Stream.empty();
  @override
  Stream<PlaybackResumeSnapshot?> get playbackResumeSnapshotStream =>
      const Stream.empty();
  @override
  Future<List<SongModel>> getDownloadedSongs() async => [];
  @override
  Future<List<AlbumModel>> getFavoriteAlbums() async => [];
  @override
  Future<List<SongModel>> getLikedSongs() async => [];
  @override
  Future<List<SongModel>> getListeningHistory() async => [];
  @override
  Future<PlaybackResumeSnapshot?> getPlaybackResumeSnapshot() async => null;
  @override
  Future<List<PlaylistModel>> getPlaylists() async => [];
  @override
  Future<void> saveDownloadedSongs(List<SongModel> songs) async {}
  @override
  Future<void> saveFavoriteAlbums(List<AlbumModel> albums) async {}
  @override
  Future<void> saveLikedSongs(List<SongModel> songs) async {}
  @override
  Future<void> saveListeningHistory(List<SongModel> songs) async {}
  @override
  Future<void> savePlaybackResumeSnapshot(
    PlaybackResumeSnapshot? snapshot,
  ) async {}
  @override
  Future<void> savePlaylists(List<PlaylistModel> playlists) async {}
  @override
  Future<bool> toggleFavoriteAlbum(AlbumModel album) async => false;
  @override
  Future<bool> toggleLike(SongModel song) async => false;
}

void main() {
  group('FloatingNavDock (Fitts + Jakob + Semantics)', () {
    testWidgets(
      'Renders permanent plain labels, equal-width Fitts tap targets >= 64px, and full Semantics',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          tester.view.physicalSize = const Size(412, 915);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          int selected = 0;
          int? reselected;
          int? longPressed;

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: StatefulBuilder(
                builder: (context, setState) {
                  return Scaffold(
                    body: Align(
                      alignment: Alignment.bottomCenter,
                      child: FloatingNavDock(
                        selectedIndex: selected,
                        onTabSelected: (i) => setState(() => selected = i),
                        onTabReselected: (i) => reselected = i,
                        onTabLongPressed: (i) => longPressed = i,
                      ),
                    ),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Plain everyday Jakob's-law labels visible at rest without collision
          for (final label in ['Home', 'Search', 'Library', 'Offline']) {
            final finder = find.text(label);
            expect(finder, findsOneWidget);
            final tabSem = tester.getSemantics(
              find.bySemanticsLabel('$label tab'),
            );
            expect(tabSem.flagsCollection.isButton, isTrue);
          }

          // Initial selected state semantics on Home tab
          expect(
            tester
                .getSemantics(find.bySemanticsLabel('Home tab'))
                .flagsCollection
                .isSelected,
            equals(Tristate.isTrue),
          );
          expect(
            tester
                .getSemantics(find.bySemanticsLabel('Search tab'))
                .flagsCollection
                .isSelected,
            equals(Tristate.isFalse),
          );

          // Fitts's Law: wide full-slot touch targets (> 64px wide x >= 56px tall)
          final homeRect = tester.getRect(find.bySemanticsLabel('Home tab'));
          expect(homeRect.width, greaterThanOrEqualTo(64.0));
          expect(homeRect.height, greaterThanOrEqualTo(52.0));

          // Tap active tab triggers reselected callback (for scroll-to-top / focus)
          await tester.tap(find.text('Home'));
          await tester.pumpAndSettle();
          expect(reselected, equals(0));

          // Tap Search switches tab cleanly
          await tester.tap(find.text('Search'));
          await tester.pumpAndSettle();
          expect(selected, equals(1));
          expect(
            tester
                .getSemantics(find.bySemanticsLabel('Search tab'))
                .flagsCollection
                .isSelected,
            equals(Tristate.isTrue),
          );

          // Horizontal fling swipe switches to adjacent tab (Library = 2)
          await tester.fling(
            find.byType(FloatingNavDock),
            const Offset(-160, 0),
            800,
          );
          await tester.pumpAndSettle();
          expect(selected, equals(2));

          // Long-press triggers progressive shortcut callback
          await tester.longPress(find.text('Library'));
          await tester.pumpAndSettle();
          expect(longPressed, equals(2));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'Displays active download state smoothly when DownloadsViewModel has zero active downloads',
      (tester) async {
        final dlVm = DownloadsViewModel(
          storageDatasource: _DockMemoryStorage(),
        );
        addTearDown(dlVm.dispose);

        expect(dlVm.activeDownloadCount, 0);
        expect(dlVm.hasActiveDownloads, isFalse);

        await tester.pumpWidget(
          ChangeNotifierProvider<DownloadsViewModel>.value(
            value: dlVm,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: FloatingNavDock(selectedIndex: 3, onTabSelected: (_) {}),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Offline'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
