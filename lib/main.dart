import 'package:audio_service/audio_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'features/albums/data/services/album_artwork_resolver.dart';
import 'features/artists/data/services/artist_image_resolver.dart';
import 'features/artists/data/services/artist_personalization_service.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/theme_transition_overlay.dart';
import 'data/datasources/local/audio_driver_factory.dart';
import 'data/datasources/local/audio_handler.dart';
import 'data/datasources/local/audio_stream_buffer_manager.dart';
import 'data/datasources/local/play_telemetry_datasource.dart';
import 'data/datasources/local/queue_manager.dart';
import 'data/datasources/local/soloud_audio_driver.dart';
import 'data/datasources/remote/cloudflare_edge_datasource.dart';
import 'data/datasources/remote/firestore_sync_datasource.dart';
import 'data/datasources/remote/github_update_datasource.dart';
import 'data/repositories/audio_repository.dart';
import 'data/repositories/audio_repository_impl.dart';
import 'data/repositories/cloud_sync_repository.dart';
import 'data/repositories/home_catalog_repository.dart';
import 'data/repositories/home_catalog_repository_impl.dart';
import 'data/repositories/telemetry_repository.dart';
import 'data/repositories/telemetry_repository_impl.dart';
import 'data/repositories/update_repository.dart';
import 'data/repositories/update_repository_impl.dart';
import 'data/datasources/local/storage_datasource.dart';
import 'core/theme/theme_viewmodel.dart';
import 'features/app_update/viewmodels/update_viewmodel.dart';
import 'features/auth/viewmodels/auth_viewmodel.dart';
import 'features/auth/views/welcome_sign_in_screen.dart';
import 'features/audio_player/viewmodels/audio_player_viewmodel.dart';
import 'features/audio_player/viewmodels/song_actions_viewmodel.dart';
import 'features/downloads/viewmodels/downloads_viewmodel.dart';
import 'features/home/viewmodels/home_viewmodel.dart';
import 'features/home/viewmodels/profile_viewmodel.dart';
import 'features/home/views/home_screen.dart';
import 'features/library/viewmodels/library_viewmodel.dart';
import 'features/onboarding/views/taste_onboarding_screen.dart';
import 'features/search/viewmodels/search_viewmodel.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Cap image memory cache to avoid OOM crashes on budget devices (AGENTS.md §3.4)
  PaintingBinding.instance.imageCache.maximumSize = 100;

  // Initialize Firebase
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Initialize AudioService on native platforms; on Web dilse_web_player.js
  // owns navigator.mediaSession cleanly while DilSeAudioHandler bridges actions.
  DilSeAudioHandler? audioHandler;
  if (kIsWeb) {
    audioHandler = DilSeAudioHandler();
  } else {
    try {
      audioHandler = await AudioService.init(
        builder: () => DilSeAudioHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.charant.dilse.playback',
          androidNotificationChannelName: 'DilSe Playback',
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: false,
          androidShowNotificationBadge: true,
          androidNotificationIcon: 'drawable/ic_stat_music',
          notificationColor: Color(0xFF121214),
        ),
      );
    } catch (e) {
      debugPrint('[AudioService] Init note: $e');
    }
  }

  runApp(DilseApp(audioHandler: audioHandler));
}

class DilseApp extends StatelessWidget {
  final DilSeAudioHandler? audioHandler;

  const DilseApp({super.key, this.audioHandler});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        if (audioHandler != null)
          Provider<DilSeAudioHandler>.value(value: audioHandler!),

        // HTTP Client
        Provider<http.Client>(
          create: (_) => http.Client(),
          dispose: (_, client) => client.close(),
        ),

        // Remote Datasource
        ProxyProvider<http.Client, CloudflareEdgeDatasource>(
          update: (context, client, previous) =>
              previous ?? CloudflareEdgeDatasourceImpl(client: client),
        ),

        // Audio Repository
        ProxyProvider<CloudflareEdgeDatasource, AudioRepository>(
          update: (context, datasource, previous) =>
              previous ?? AudioRepositoryImpl(remoteDatasource: datasource),
        ),

        // Home Catalog Repository (Charts, Nostalgic 50, Albums, Artists, 24h Live Radio)
        ProxyProvider2<
          http.Client,
          CloudflareEdgeDatasource,
          HomeCatalogRepository
        >(
          update: (context, client, datasource, previous) =>
              previous ??
              HomeCatalogRepositoryImpl(
                client: client,
                cloudflareDatasource: datasource,
              ),
        ),

        // Audio Stream Buffer Manager (Native disk cache on mobile, no-op on Web)
        ProxyProvider<http.Client, AudioStreamBufferManager>(
          update: (context, client, previous) =>
              previous ?? createAudioStreamBufferManager(client: client),
        ),

        // Audio Driver (JustAudioDriverImpl on Native, WebAudioDriverImpl on Web)
        ProxyProvider<AudioStreamBufferManager, SoLoudAudioDriver>(
          update: (context, bufferManager, previous) =>
              previous ?? createPlatformAudioDriver(audioHandler: audioHandler),
          dispose: (context, driver) => driver.dispose(),
        ),

        // Storage Datasource (Library, Downloads, and Player Liked State)
        Provider<StorageDatasource>(create: (_) => StorageDatasourceImpl()),

        // Play Telemetry Datasource & Repository (Swap Local -> Firestore cleanly here)
        Provider<PlayTelemetryDatasource>(
          create: (_) => LocalPlayTelemetryDatasourceImpl(),
        ),
        ProxyProvider<PlayTelemetryDatasource, TelemetryRepository>(
          update: (context, ds, previous) =>
              previous ?? TelemetryRepositoryImpl(datasource: ds),
        ),

        // Cloud Firestore Sync Datasource & Repository (Offline-First Delta Merge)
        Provider<CloudSyncDatasource>(
          create: (_) => FirestoreSyncDatasourceImpl(
            firestore: FirebaseFirestore.instance,
          ),
        ),
        ProxyProvider3<
          StorageDatasource,
          PlayTelemetryDatasource,
          CloudSyncDatasource,
          CloudSyncRepository
        >(
          update: (_, storage, telemetry, cloud, previous) =>
              previous ??
              CloudSyncRepository(
                storageDatasource: storage,
                telemetryDatasource: telemetry,
                cloudDatasource: cloud,
              ),
        ),

        // Queue Manager
        Provider<QueueManager>(create: (_) => QueueManager()),

        // Auth ViewModel (Google Sign-In + Auto Cloud Sync)
        ChangeNotifierProxyProvider<CloudSyncRepository, AuthViewModel>(
          create: (context) => AuthViewModel(
            firebaseAuth: FirebaseAuth.instance,
            googleSignIn: GoogleSignIn(scopes: const ['email']),
            cloudSyncRepository: context.read<CloudSyncRepository>(),
          ),
          update: (_, syncRepo, previous) =>
              previous ??
              AuthViewModel(
                firebaseAuth: FirebaseAuth.instance,
                googleSignIn: GoogleSignIn(scopes: const ['email']),
                cloudSyncRepository: syncRepo,
              ),
        ),

        // ViewModels
        ChangeNotifierProxyProvider6<
          SoLoudAudioDriver,
          QueueManager,
          AudioRepository,
          StorageDatasource,
          TelemetryRepository,
          AuthViewModel,
          AudioPlayerViewModel
        >(
          create: (context) {
            final authVm = context.read<AuthViewModel>();
            return AudioPlayerViewModel(
              audioDriver: context.read<SoLoudAudioDriver>(),
              queueManager: context.read<QueueManager>(),
              audioRepository: context.read<AudioRepository>(),
              storageDatasource: context.read<StorageDatasource>(),
              telemetryRepository: context.read<TelemetryRepository>(),
              isAuthenticated: () => FirebaseAuth.instance.currentUser != null,
              onSyncDataChanged: () => authVm.scheduleBackgroundSync(),
              audioHandler: audioHandler,
            );
          },
          update:
              (_, driver, queue, repo, storage, telemetry, authVm, previous) =>
                  previous ??
                  AudioPlayerViewModel(
                    audioDriver: driver,
                    queueManager: queue,
                    audioRepository: repo,
                    storageDatasource: storage,
                    telemetryRepository: telemetry,
                    isAuthenticated: () =>
                        FirebaseAuth.instance.currentUser != null,
                    onSyncDataChanged: () => authVm.scheduleBackgroundSync(),
                    audioHandler: audioHandler,
                  ),
        ),

        ChangeNotifierProxyProvider2<
          http.Client,
          AudioRepository,
          AlbumArtworkResolver
        >(
          create: (context) => AlbumArtworkResolver(
            client: context.read<http.Client>(),
            audioRepository: context.read<AudioRepository>(),
          ),
          update: (_, client, repo, previous) =>
              previous ??
              AlbumArtworkResolver(client: client, audioRepository: repo),
        ),

        ChangeNotifierProxyProvider2<
          http.Client,
          AudioRepository,
          ArtistImageResolver
        >(
          create: (context) {
            final audioRepo = context.read<AudioRepository>();
            return ArtistImageResolver(
              client: context.read<http.Client>(),
              edgeArtistLookup: (name) =>
                  audioRepo.searchArtists(name, limit: 5),
              enableDeezerFallback: true,
              enableWikimediaFallback: true,
            )..loadPersistedCache();
          },
          update: (_, client, audioRepo, previous) =>
              previous ??
              (ArtistImageResolver(
                client: client,
                edgeArtistLookup: (name) =>
                    audioRepo.searchArtists(name, limit: 5),
                enableDeezerFallback: true,
                enableWikimediaFallback: true,
              )..loadPersistedCache()),
        ),

        ChangeNotifierProxyProvider3<
          ArtistImageResolver,
          StorageDatasource,
          PlayTelemetryDatasource,
          ArtistPersonalizationService
        >(
          create: (context) => ArtistPersonalizationService(
            imageResolver: context.read<ArtistImageResolver>(),
            storageDatasource: context.read<StorageDatasource>(),
            telemetryDatasource: context.read<PlayTelemetryDatasource>(),
          )..loadOnboardingPreferences(),
          update: (_, resolver, storage, telemetry, previous) =>
              previous ??
              (ArtistPersonalizationService(
                imageResolver: resolver,
                storageDatasource: storage,
                telemetryDatasource: telemetry,
              )..loadOnboardingPreferences()),
        ),

        ChangeNotifierProxyProvider6<
          AudioRepository,
          HomeCatalogRepository,
          StorageDatasource,
          PlayTelemetryDatasource,
          ArtistImageResolver,
          ArtistPersonalizationService,
          HomeViewModel
        >(
          create: (context) => HomeViewModel(
            audioRepository: context.read<AudioRepository>(),
            homeCatalogRepository: context.read<HomeCatalogRepository>(),
            storageDatasource: context.read<StorageDatasource>(),
            telemetryDatasource: context.read<PlayTelemetryDatasource>(),
            artistImageResolver: context.read<ArtistImageResolver>(),
            artistPersonalizationService: context
                .read<ArtistPersonalizationService>(),
            albumArtworkResolver: context.read<AlbumArtworkResolver>(),
          ),
          update:
              (
                context,
                audioRepo,
                homeRepo,
                storage,
                telemetry,
                resolver,
                personalization,
                previous,
              ) =>
                  previous ??
                  HomeViewModel(
                    audioRepository: audioRepo,
                    homeCatalogRepository: homeRepo,
                    storageDatasource: storage,
                    telemetryDatasource: telemetry,
                    artistImageResolver: resolver,
                    artistPersonalizationService: personalization,
                    albumArtworkResolver: context.read<AlbumArtworkResolver>(),
                  ),
        ),

        ChangeNotifierProxyProvider6<
          AudioRepository,
          StorageDatasource,
          PlayTelemetryDatasource,
          HomeCatalogRepository,
          ArtistImageResolver,
          ArtistPersonalizationService,
          SearchViewModel
        >(
          create: (context) => SearchViewModel(
            audioRepository: context.read<AudioRepository>(),
            storageDatasource: context.read<StorageDatasource>(),
            telemetryDatasource: context.read<PlayTelemetryDatasource>(),
            homeCatalogRepository: context.read<HomeCatalogRepository>(),
            artistImageResolver: context.read<ArtistImageResolver>(),
            artistPersonalizationService: context
                .read<ArtistPersonalizationService>(),
          ),
          update:
              (
                _,
                repo,
                storage,
                telemetry,
                homeCatalog,
                resolver,
                personalization,
                previous,
              ) =>
                  previous ??
                  SearchViewModel(
                    audioRepository: repo,
                    storageDatasource: storage,
                    telemetryDatasource: telemetry,
                    homeCatalogRepository: homeCatalog,
                    artistImageResolver: resolver,
                    artistPersonalizationService: personalization,
                  ),
        ),

        // Library & Downloads ViewModels
        ChangeNotifierProxyProvider3<
          StorageDatasource,
          HomeCatalogRepository,
          AuthViewModel,
          LibraryViewModel
        >(
          create: (context) {
            final authVm = context.read<AuthViewModel>();
            return LibraryViewModel(
              storageDatasource: context.read<StorageDatasource>(),
              homeCatalogRepository: context.read<HomeCatalogRepository>(),
              onPlaylistsMutated: () => authVm.triggerBackgroundSync(),
              onLikesMutated: () => authVm.scheduleBackgroundSync(),
            );
          },
          update: (_, storage, homeCatalog, authVm, previous) =>
              previous ??
              LibraryViewModel(
                storageDatasource: storage,
                homeCatalogRepository: homeCatalog,
                onPlaylistsMutated: () => authVm.triggerBackgroundSync(),
                onLikesMutated: () => authVm.scheduleBackgroundSync(),
              ),
        ),

        ChangeNotifierProxyProvider3<
          StorageDatasource,
          AudioRepository,
          http.Client,
          DownloadsViewModel
        >(
          create: (context) => DownloadsViewModel(
            storageDatasource: context.read<StorageDatasource>(),
            audioRepository: context.read<AudioRepository>(),
            httpClient: context.read<http.Client>(),
          ),
          update: (_, storage, audioRepo, client, previous) =>
              previous ??
              DownloadsViewModel(
                storageDatasource: storage,
                audioRepository: audioRepo,
                httpClient: client,
              ),
        ),

        ChangeNotifierProxyProvider<AudioRepository, SongActionsViewModel>(
          create: (context) => SongActionsViewModel(
            audioRepository: context.read<AudioRepository>(),
          ),
          update: (_, audioRepo, previous) =>
              previous ?? SongActionsViewModel(audioRepository: audioRepo),
        ),

        // GitHub App Updates Layer
        ProxyProvider<http.Client, GithubUpdateDatasource>(
          update: (context, client, previous) =>
              previous ?? GithubUpdateDatasourceImpl(client: client),
        ),

        ProxyProvider<GithubUpdateDatasource, UpdateRepository>(
          update: (context, datasource, previous) =>
              previous ?? UpdateRepositoryImpl(remoteDatasource: datasource),
        ),

        ChangeNotifierProxyProvider<UpdateRepository, UpdateViewModel>(
          create: (context) => UpdateViewModel(
            updateRepository: context.read<UpdateRepository>(),
          ),
          update: (_, repo, previous) =>
              previous ?? UpdateViewModel(updateRepository: repo),
        ),

        ChangeNotifierProxyProvider<PlayTelemetryDatasource, ProfileViewModel>(
          create: (context) => ProfileViewModel(
            telemetryDatasource: context.read<PlayTelemetryDatasource>(),
          ),
          update: (_, telemetry, previous) =>
              previous ?? ProfileViewModel(telemetryDatasource: telemetry),
        ),

        // Application Theme ViewModel (OLED Dark <-> Clean Light mode)
        ChangeNotifierProvider<ThemeViewModel>(
          create: (_) => ThemeViewModel()..loadThemePreference(),
        ),
      ],
      child: Consumer<ThemeViewModel>(
        builder: (context, themeVm, _) {
          return MaterialApp(
            title: 'DilSe',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeVm.themeMode,
            themeAnimationDuration: Duration.zero,
            builder: (context, child) => ThemeTransitionOverlay(
              themeViewModel: themeVm,
              child: child ?? const SizedBox.shrink(),
            ),
            home: const DilSeAuthGate(),
          );
        },
      ),
    );
  }
}

/// Root auth-gate widget displaying the kinetic [WelcomeSignInScreen] only
/// when the user is signed out at launch, or transitioning directly to
/// [HomeScreen] once signed in or after tapping "Login Later".
class DilSeAuthGate extends StatelessWidget {
  const DilSeAuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final authVm = context.watch<AuthViewModel>();
    final Widget destination = authVm.shouldShowWelcomeGate
        ? const WelcomeSignInScreen(key: ValueKey('welcome_gate'))
        : authVm.isCheckingTasteOnboarding
        ? const _OnboardingCheckSplash(key: ValueKey('onboarding_check_gate'))
        : authVm.shouldShowTasteOnboarding
        ? const TasteOnboardingScreen(key: ValueKey('taste_onboarding_gate'))
        : const HomeScreen(key: ValueKey('home_main'));

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: destination,
    );
  }
}

class _OnboardingCheckSplash extends StatelessWidget {
  const _OnboardingCheckSplash({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFF000000),
      body: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
