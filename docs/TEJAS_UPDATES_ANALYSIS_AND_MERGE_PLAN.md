# Analysis & Merge Guide: `origin/tejas_updates` vs. `charan/new-ui` (`347db36`)

> **Reference Snapshot:**  
> - **Our Current Head:** `charan/new-ui` at `347db36` (`feat(web,queue): Web/Android architecture separation, browser audio engine & 60/40 queue rotation`)  
> - **Common Ancestor (`merge-base`):** `82cc092` (`v1.0.30`)  
> - **Remote Branch Analyzed:** `remotes/origin/tejas_updates` (tip `33bfbf4`) — **155 files changed** (`+42,543` / `-7,893` lines since `82cc092`)  
> - **Dry-Run Merge Check (`git merge-tree HEAD origin/tejas_updates`):** 146 files auto-merge; **9 files have merge conflicts**.

---

## 1. Simulated Walkthrough: How Tejas’s App Behaves for a User

If you install and open `origin/tejas_updates` from scratch:

1. **Login & Compulsory 4-Step Setup (`TasteOnboardingScreen`)**:
   * After signing in with Google, `DilSeAuthGate` checks `SharedPreferences` and Firestore (`fetchTasteOnboardingStatus`).
   * New accounts (and existing accounts that have not completed `v2` onboarding) are guided through a 4-step **Taste Setup** before reaching Home:
     * **Step 1 — Languages & City (`_buildLanguagesAndCityStep`)**: Pick preferred languages and a city card (`city_selector_sheet.dart`). If none are picked yet, it checks the device locale to suggest defaults.
     * **Step 2 — Genres (`_buildGenresBentoStep`)**: 2-column Bento genre cards with cover artwork.
     * **Step 3 — Artists (`_buildArtistsBlendStep`)**: Select favorite artists with 300ms debounced live artist search.
     * **Step 4 — Vibes & Preview (`_buildVibesAndPreviewStep`)**: Shows initial mix preview cards before entering `HomeScreen`.
   * Users who tap **"Login Later"** skip onboarding and go straight to `HomeScreen` with English/Global defaults.

2. **Home Screen (`home_viewmodel.dart`, `home_screen.dart`, `home_catalog_repository_impl.dart`)**:
   * **Global vs. Regional Split**: Top Charts and Featured Albums are split into **Global** and **Regional** (Global first by default for cold starts).
   * **6 Mood Tabs + Mood Language Filter**: Switches vibes (`All`, etc.) with language filtering inside moods.
   * **Personalized Mix Shelves (`listening_insights.dart`, `made_for_you_crossover_engine.dart`)**: Adds album-style mix cards (**On Repeat**, **Rediscover**, and **Made For You Crossovers**).
   * **Caching & Background Enrichment**: Adds 3–4 minute TTL in-memory request caching + in-flight request deduplication in `AudioRepositoryImpl` and `HomeCatalogRepositoryImpl`, while `AlbumArtworkResolver` and `ArtistImageResolver` backfill missing artwork/portraits asynchronously (max 3 concurrent album requests, 4s artist lookup timeout).

3. **Search Tab & Artist Profiles (`lib/features/search/`, `lib/features/artists/`)**:
   * Typing triggers live **Search Autocomplete Suggestions** via Cloudflare `/jio/suggestions`.
   * Browse view has **2 tabs (`SearchBrowseTabs`)**: **Categories** and **Artists**.
   * **Categories**: Curated genre discovery (`ResolveCategorySongsUsecase`) with category TTL caching, **"Refresh Mix"**, and **"Load More"**.
   * **Artists**: Personalized + curated artist shelves (`CuratedArtistsCatalog`, `ArtistPersonalizationService`). Opening an artist opens **`ArtistDetailScreen`** with top songs, albums, and **"Start Radio"** (`AudioPlayerViewModel.startRadioFromSeeds`, which blends 2–3 artist top songs into a queue).

4. **Player, Vault & Theme Extras**:
   * Dark/Light switch runs a **60fps center circular reveal animation** (`ThemeTransitionOverlay`).
   * **Share Card sheet** (`share_card_sheet.dart`) and **Swipe-to-Play-Next** tiles (`swipe_to_play_next_tile.dart`).
   * **My Vault (`LibraryViewModel`, `LibraryScreen`)**: Adds **playlist rename**, **track reordering**, and **M3U8 export**, while keeping Vault Albums restricted to favourited albums.
   * **Profile Side Panel (`ProfileScreen`)**: Adds **"Re-tune Mix"** to reopen `TasteOnboardingScreen(isEditMode: true)`.

---

## 2. Key Differences Between `origin/tejas_updates` and Our Branch (`347db36`)

| Area | Our Branch (`charan/new-ui` @ `347db36`) | Tejas’s Branch (`origin/tejas_updates`) |
| :--- | :--- | :--- |
| **60/40 Queue Logic (`QueueCalibrator`, `AudioRepositoryImpl`, `AudioPlayerViewModel`)** | Keeps 60% AI Discovery intact, rotates the 40% familiar songs matched to the seed song’s language, hides early-skipped songs, and prevents autoplay (`isAutoAdvance: true`) from inflating play counts. | Keeps the older `82cc092` 60/40 logic (still puts Top #1 played song first in the 40% bucket and increments play counts on autoplay). Adds fallback in `inferSongLanguage` flipping unknown ASCII/YTM tracks to `'english'`. |
| **Web Audio Engine & Crossfade** | Includes `web/dilse_web_player.js` + `WebAudioDriverImpl` (browser dual-deck crossfade, silent background keepalive, MediaSession lockscreen controls) + `audio_driver_factory*`. | Not present. |
| **Website vs. Android Separation** | Routes Album, Artist, Playlist, WebRadio, Search PID, and YTM radio calls through Cloudflare Worker on `kIsWeb` while keeping Android (`!kIsWeb`) direct; splits `AudioStreamBufferManager` (`dart:io`) cleanly for Web; hides APK Updater & Download actions on Web. | Not present. Calls `jiosaavn.com` (`search.getAlbumResults`, `webradio.*`, `search.getPlaylistResults`, `lyrics.getLyrics`) and `music.youtube.com` directly without `kIsWeb` Worker proxying (blocked by CORS in browsers). |
| **Artist Portrait Proxy** | Uses deployed Cloudflare `/jio/proxy?__call=search.getArtistResults` on Web. | Adds `cloudflare/dilse_artist_proxy.js` calling `/jio/artists` and `/deezer/artist` (not yet deployed on live `dilse-edge-stream` Worker) plus Deezer/Wikimedia/iTunes fallbacks. |
| **Default Catalog Language** | Keeps `'hindi'` / `'telugu'` cold-start defaults. | Switched cold-start defaults (`jioRecommendationsUri`, `jioTrendingUri`, `jioChartsUri`, `getRecommendations`) to `'english'` / Global Top Charts first. |
| **Google Sign-In SHA-1 (`android/app/google-services.json`)** | Contains Charan’s SHA-1 certificate entries. | Keeps existing entries and adds Tejas’s SHA-1 (`33cac6657ce2d6ce431cab7194b7f33d4ddce8a8`). |

---

## 3. Core Integrity Audit (Does It Corrupt Core Logic or Break Rules?)

* **Audio Engine (`soloud_audio_driver.dart`, `audio_handler.dart`, `queue_manager.dart`) — SAFE:**  
  Dual-deck `_playerA` / `_playerB`, crossfade math, foreground service handling, and `QueueManager` remain intact (diffs in these files are almost entirely `dart format` whitespace changes).
* **Monochrome Theme & Zero Singletons — MOSTLY SAFE:**  
  * `static ... instance` singleton scan on `origin/tejas_updates`: **0 found**.
  * `AppColors` (`lib/core/theme/tokens/app_colors.dart`): preserves strict **Pure Monochrome B&W** (`#000000` / `#FFFFFF` / `#121214` / `#F5F5F7`).
  * Minor token violations exist in new UI code (e.g., `_OnboardingCheckSplash` in `lib/main.dart` hardcodes `Color(0xFF000000)` / `Colors.white`; `SearchBrowseTabs` hardcodes `48.0`, `14.0`, `4.0`, `1.0`).
* **Vault / Cloud Sync (`cloud_sync_engine.dart`, `library_viewmodel.dart`) — SAFE:**  
  Legacy Spotify purge, tombstone sync, Last-Write-Wins, and Vault "favourited albums only" rules are intact, with additive Firestore fields for Taste Onboarding status.
* **Three Critical Risks If Merged Blindly:**
  1. **Tracks an Outdated `AGENTS.md` + `.cursorrules`:** Tejas committed an older `AGENTS.md` (with Ruby `#FA2D48` / Emerald `#1DB954` references and Play Store `.aab` rules against OTA updaters) plus `.cursorrules`. On `charan/new-ui`, `AGENTS.md` is gitignored (`.gitignore` line 48) and enforces Monochrome B&W + Provider/MVVM rules.
  2. **Overwrites Our New Work Without Conflict Resolution:** Would revert/conflict with our Web Audio Engine, Web/Android separation, and rotated 60/40 queue logic.
  3. **Web Runtime Breaks / Missing Worker Routes:** Un-proxied `jiosaavn.com` / `music.youtube.com` calls and non-deployed `/jio/artists` + `/deezer/artist` endpoints will fail CORS / 404 on Web unless bridged through our deployed Worker.

---

## 4. Safe-to-Merge vs. Conflicting Changes

### A. Safe Changes (Auto-Merge Cleanly — 146 Files)

**Recommended to Include:**
* **My Vault Playlist Enhancements (`LibraryViewModel`, `LibraryScreen`)**: Rename playlists, reorder tracks, export M3U8.
* **Taste Onboarding & Firestore Persistence (`TasteOnboardingViewModel`, `TasteOnboardingScreen`, `TasteProfile`, `AuthViewModel`, `CloudSyncRepository`, `FirestoreSyncDatasource`, `google-services.json`)**: Cross-device taste profile sync + `"Re-tune Mix"` entry in `ProfileScreen`.
* **Request Coalescing & TTL Caching (`AudioRepositoryImpl`, `HomeCatalogRepositoryImpl`)**: 3–4 minute cache & duplicate in-flight request protection.
* **Home & Search Modules (`ListeningInsights`, `MadeForYouCrossoverEngine`, `ArtistPersonalizationService`, `ArtistImageResolver`, `AlbumArtworkResolver`, `ResolveCategorySongsUsecase`, `CuratedArtistsCatalog`, `CitySelectorSheet`, `SearchBrowseTabs`, `ArtistDetailScreen`)**.
* **UI Polish (`ThemeTransitionOverlay`, `ShareCardSheet`, `SwipeToPlayNextTile`)**.

**No Git Conflict, But Skip or Adapt:**
* **Skip** `AGENTS.md` and `.cursorrules` from `origin/tejas_updates`.
* **Adapt** `cloudflare/dilse_artist_proxy.js`: either deploy `/jio/artists` + `/deezer/artist` to `dilse-edge-stream` OR map artist portrait proxy calls cleanly to our already-live `/jio/proxy?__call=search.getArtistResults`.

---

### B. Conflicting Files (9 Files Flagged by `git merge-tree`)

| # | File | How to Resolve During Merge |
| :--- | :--- | :--- |
| 1 | `lib/core/services/queue_calibrator.dart` | **Keep our `347db36` rotated 60/40 queue & skip/recent handling.** Carefully review Tejas’s YTM→`'english'` fallback so untagged regional/Indian tracks aren't misclassified as `'english'`. |
| 2 | `lib/data/datasources/local/audio_stream_buffer_manager.dart` | **Keep our conditional native/web split** (`_native.dart` + `_web.dart`) so Web builds stay free of runtime `dart:io` usage. |
| 3 | `lib/data/datasources/remote/cloudflare_edge_datasource.dart` | **Keep our `if (kIsWeb)` Cloudflare proxy routing** across Albums, Artists, Playlists, WebRadio, Search PID, and YTM Radio; **take Tejas’s** `fetchSearchSuggestions`, `getPlaylistDetails`, and improved artist/album parsing using `/jio/proxy` on `kIsWeb`. |
| 4 | `lib/data/models/album_model.dart` | **Keep our `'artwork'` thumbnail fallback** alongside any new fields/parsers from Tejas. |
| 5 | `lib/features/audio_player/viewmodels/audio_player_viewmodel.dart` | **Keep our `isAutoAdvance` telemetry fix & `familiarSeedStats` selection**; **merge in Tejas’s `startRadioFromSeeds`** cleanly. |
| 6 | `lib/features/audio_player/views/song_options_bottom_sheet.dart` | **Keep our `if (!kIsWeb)` guard hiding `Download`** on Website; merge any new sheet actions cleanly. |
| 7 | `lib/features/downloads/views/downloads_screen.dart` | **Keep our `if (kIsWeb)` empty-state text** (`Available in Android app`). |
| 8 | `lib/main.dart` | **Keep our `kIsWeb` audio driver (`WebAudioDriverImpl`), `AudioHandler`, and `AudioStreamBufferManager` wiring**; **add Tejas’s** new providers (`ArtistImageResolver`, `AlbumArtworkResolver`, `ArtistPersonalizationService`), `ThemeTransitionOverlay`, and Taste Onboarding route/gate (based on your preference below). |
| 9 | `test/queue_calibrator_test.dart` | **Keep our 60/40 rotation & skip tests** and add Tejas’s new test cases so both behaviors stay verified. |

---

## 5. Improvement Suggestions for Tejas’s Changes When Integrating

1. **Web Safety (`kIsWeb` + Clean Conditional Imports):**
   * `share_card_sheet.dart` and `library_screen.dart` import `dart:io` directly (only guarded at runtime with `if (!kIsWeb)`). Refactor file-export/share-image IO helpers into conditional `_native.dart` / `_web.dart` files matching our `AudioStreamBufferManager` pattern.
   * Route all new JioSaavn, Artist, Playlist, Lyrics, and YTM calls through our Cloudflare Worker when `kIsWeb` is true so Website never fails with browser CORS errors.
2. **Make Taste Onboarding Non-Blocking or Smart for Existing Users:**
   * Currently `AuthViewModel` forces *every* signed-in account without `dilse_taste_onboarding_done_v2_<uid>` through all 4 onboarding steps.
   * **Suggestion:** Add a **"Skip for now"** button on Step 1, or auto-complete onboarding silently for returning accounts that already have liked songs / play telemetry in Firestore.
3. **Verify Cold-Start Language Default (`'english'` vs. `'hindi'`/`'telugu'`):**
   * Tejas switched `ApiEndpoints` and `HomeCatalogRepositoryImpl` defaults to `'english'` (`Global Top Charts` first). Decide before merging whether brand-new / signed-out users should default to Global English or Indian Regional charts.
4. **Fix Remaining Design-Token Hardcoding (`AGENTS.md` Invariant 2):**
   * Replace hardcoded sizes/colors in Tejas’s new UI widgets (e.g., `SearchBrowseTabs` literal dimensions `48.0`, `14.0`, `4.0`, `1.0`, and `_OnboardingCheckSplash` `Color(0xFF000000)` / `Colors.white`) with `context.sizes`, `context.spacing`, `context.radius`, and `context.colors`.
5. **Decompose `HomeViewModel` (`+3,541` Lines):**
   * Break out Mood vibe fetching, Global/Regional split orchestration, and background art enrichment into smaller helper services (mirroring `ListeningInsights` / `MadeForYouCrossoverEngine`) so `HomeViewModel` stays maintainable and easy to test.
6. **Guard `QueueCalibrator.inferSongLanguage` Against False `'english'` Tagging:**
   * Test and tighten Tejas’s fallback that maps unknown YTM/ASCII tracks to `'english'` so Indian songs with English titles (e.g., movie tracks without `"Hindi"`/`"Telugu"` markers) don't get misrouted into English queues.
7. **Cap Background Artwork/Portrait Requests:**
   * Keep tight timeouts (3–4s) and bounded concurrency on `ArtistImageResolver` / `AlbumArtworkResolver` so Home startup stays smooth on budget Android phones and offline tests remain stubbed cleanly.

---

## 6. Decisions Needed Before Merging Later

1. **Taste Onboarding Behavior:** Mandatory for all newly signed-in users, optional with a **"Skip"** button, or skipped automatically if the account already has Firestore likes/history?
2. **Cold-Start Default Language:** Keep **English / Global Top Charts** first (Tejas) or **Hindi / Telugu** first (ours)?
3. **Artist Proxy Strategy on Web:** Rely strictly on our live `/jio/proxy` (JioSaavn portraits) or also deploy `/deezer/artist` from `cloudflare/dilse_artist_proxy.js`?
4. **Scope:** Merge all modules (Home Redesign + Moods + Crossovers + Search Categories + Artist Detail + Taste Onboarding + Vault Playlist Tools + Share Card) or pick a subset first?
