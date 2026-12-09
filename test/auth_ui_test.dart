import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/data/datasources/local/storage_datasource.dart';
import 'package:dilse/data/models/playlist_model.dart';
import 'package:dilse/data/models/song_model.dart';
import 'package:dilse/features/auth/viewmodels/auth_viewmodel.dart';
import 'package:dilse/features/auth/views/google_sign_in_sheet.dart';
import 'package:dilse/features/auth/views/welcome_sign_in_screen.dart';
import 'package:dilse/features/auth/views/widgets/google_brand_mark.dart';

void main() {
  const sampleSong = SongModel(
    id: 'song_emai',
    title: 'Emai Poyave',
    artist: 'Sid Sriram',
    album: 'Padi Padi Leche Manasu',
    thumbnailUrl: '',
    streamUrl: '',
    duration: Duration(seconds: 215),
  );

  group('StorageDatasourceImpl test-device cleanup', () {
    test(
      'getPlaylists removes legacy inbuilt_ playlists while keeping custom ones',
      () async {
        final legacy = PlaylistModel(
          id: 'inbuilt_liked1',
          title: 'liked1',
          songs: const [sampleSong],
          createdAt: DateTime(2026, 1, 1),
        );
        final custom = PlaylistModel(
          id: 'user_chill_1',
          title: 'Late Night Telugu',
          songs: const [sampleSong],
          createdAt: DateTime(2026, 12, 2),
        );

        SharedPreferences.setMockInitialValues({
          'dilse_custom_playlists_v2': [
            jsonEncode(legacy.toJson()),
            jsonEncode(custom.toJson()),
          ],
        });

        final storage = StorageDatasourceImpl();
        final result = await storage.getPlaylists();

        expect(result.map((p) => p.id), equals(['user_chill_1']));

        // Also verify prefs was cleaned persistently on disk
        final prefs = await SharedPreferences.getInstance();
        final persisted = prefs.getStringList('dilse_custom_playlists_v2')!;
        expect(persisted.length, equals(1));
      },
    );
  });

  group(
    'WelcomeSignInScreen & GoogleSignInSheet Monochrome + Light/Dark Tests',
    () {
      testWidgets(
        'WelcomeSignInScreen renders kinetic intro, song marquees & Login Later in Dark and Light modes',
        (tester) async {
          for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
            final authVm = AuthViewModel();
            addTearDown(authVm.dispose);

            await tester.pumpWidget(
              ChangeNotifierProvider<AuthViewModel>.value(
                value: authVm,
                child: MaterialApp(
                  key: ValueKey(theme.brightness),
                  theme: theme,
                  home: const WelcomeSignInScreen(),
                ),
              ),
            );

            // Advance past the 3.15s intro choreography
            await tester.pump(const Duration(milliseconds: 1600));
            await tester.pump(const Duration(milliseconds: 1700));

            expect(find.byType(GoogleBrandMark), findsOneWidget);
            expect(find.text('ilSe'), findsOneWidget);
            expect(find.text('Continue with Google'), findsOneWidget);
            expect(find.text('Login Later'), findsOneWidget);

            // Tapping Login Later sets deferred welcome state
            await tester.tap(find.text('Login Later'));
            await tester.pump();
            expect(authVm.hasDeferredWelcome, isTrue);
          }
        },
      );

      testWidgets(
        'GoogleSignInSheet adapts surface and primary text contrast cleanly across Dark and Light modes',
        (tester) async {
          for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
            final authVm = AuthViewModel();
            addTearDown(authVm.dispose);

            await tester.pumpWidget(
              ChangeNotifierProvider<AuthViewModel>.value(
                value: authVm,
                child: MaterialApp(
                  key: ValueKey(theme.brightness),
                  theme: theme,
                  home: const Scaffold(
                    body: GoogleSignInSheet(requestedSong: sampleSong),
                  ),
                ),
              ),
            );
            await tester.pump();

            expect(find.text('Sign in with Google to Play'), findsOneWidget);
            expect(
              find.text('Requested: Emai Poyave • Sid Sriram'),
              findsOneWidget,
            );
            expect(
              find.text('Uninterrupted 320kbps streaming'),
              findsOneWidget,
            );
            expect(
              find.text('Instant sync for Liked Songs & Playlists'),
              findsOneWidget,
            );
            expect(find.text('Continue with Google'), findsOneWidget);
            expect(find.text('Not now'), findsOneWidget);

            final titleText = tester.widget<Text>(
              find.text('Sign in with Google to Play'),
            );
            final expectedTitleColor = theme.brightness == Brightness.dark
                ? Colors.white
                : Colors.black;
            expect(titleText.style?.color, equals(expectedTitleColor));

            final ctaText = tester.widget<Text>(
              find.text('Continue with Google'),
            );
            final expectedCtaTextColor = theme.brightness == Brightness.dark
                ? Colors.black
                : Colors.white;
            expect(ctaText.style?.color, equals(expectedCtaTextColor));
          }
        },
      );
    },
  );
}
