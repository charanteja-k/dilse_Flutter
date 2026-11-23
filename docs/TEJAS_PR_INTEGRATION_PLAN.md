# DILSE MUSIC: MASTER ARCHITECTURAL READINESS & INTEGRATION BLUEPRINT
### Integration of Tejas's Historical PR Suite (#5, #11, #13, #14, #16, #17, #19) into Charan's App Architecture (`v1.0.0`–`v1.0.14`)

**Repository:** `dilse_Flutter` (`com.charant.dilse`)  
**Target:** Google Play Store Production Release (`.aab`)  
**Governance Protocol:** Rule #11 Two-Phase Execution Protocol (Analyze First, Work Only on Command)  
**Status:** Architecture Audited • Readiness Verified • Zero Code Implemented • Standing By for User Work Command

---

## 1. GOVERNANCE MANDATE: TWO-PHASE PROTOCOL

Per explicit directive from the Project Lead, **Rule #11** has been codified into `AGENTS.md` and `.cursorrules`:

> **Rule #11 (Two-Phase Execution Protocol — Analyze First, Work Only on Command):**  
> When the user presents references, PR data, feature designs, or architectural plans, HOLD YOUR HORSES. STRICTLY DO NOT modify, write, or refactor product code (`lib/`, `android/`, etc.). First perform thorough analysis, check readiness, and produce architectural documentation. ONLY begin implementing code when the user explicitly gives the command to work (e.g., *"Work"*, *"Implement"*, *"Proceed with coding"*).

This document serves as the **Phase 1 Master Architectural Blueprint and Readiness Audit**. Zero product code has been altered or injected in this phase.

---

## 2. ARCHITECTURAL READINESS AUDIT OF CHARAN'S NEW APP

Charan's codebase (`charan/new-ui` `v1.0.0` through `v1.0.14`) in `dilse_Flutter` has been audited for structural readiness to receive Tejas's historical PR features:

### 2.1. Structural Readiness
* **Dependency Injection & State Management:** Clean Provider tree using `MultiProvider` with `ChangeNotifierProxyProvider` in `lib/main.dart`. ViewModels are decoupled from widgets, allowing Tejas's services (like `SqliteMusicDatabase` or `AudiophileDspService`) to be injected as clean dependencies without altering widget hierarchies.
* **Audio Layer:** `AudioHandler` (`audio_service`) drives an underlying `SoLoudAudioDriver` / ExoPlayer session. Clean boundary exists between queue generation (`QueueManager`) and player presentation (`AudioPlayerViewModel`).
* **Design Token System:** `lib/core/theme/tokens/` (`app_colors.dart`, `app_sizes.dart`, `app_typography.dart`) satisfies Rule #9 (Matte Obsidian: `#161618`, `#2E2E32`, Solid Emerald `#1DB954`, Solid Ruby `#FA2D48`). Tejas's UI additions can consume these tokens directly.
* **Current Analyzer & Test Health:** `flutter analyze lib/` yields **0 errors, 0 warnings**, and all 46 test suites pass with **100% success rate**.

### 2.2. Package & Dependency Readiness
* `sqflite: ^2.4.5` & `path: ^1.9.1` &rarr; Available and ready for local library & playback history persistence.
* `http: ^1.6.0` &rarr; Available for Spotify embed/oEmbed scraping.
* `audio_service: ^0.18.18` & `just_audio: ^0.10.5` &rarr; In place for native ExoPlayer audio session and lockscreen controls.
* `in_app_update: ^4.2.3` &rarr; Target package for Google Play Store compliance to replace raw GitHub APK downloads.

---

## 3. MASTER INTEGRATION BLUEPRINT: TEJAS PR FEATURES &rarr; CHARAN'S CLEAN ARCHITECTURE

Below is the exhaustive mapping of each historical PR feature into Charan's Clean Architecture, detailing exact file placements, dependency linkages, and non-regression guarantees.

```
┌─────────────────────────────────────────────────────────────────────────────────────────────────┐
│ TEJAS HISTORICAL PR DOMAIN        │ CHARAN'S ARCHITECTURE TARGET       │ INTEGRATION MECHANISM  │
├───────────────────────────────────┼────────────────────────────────────┼────────────────────────┤
│ PR #13, #17: SQLite Persistence   │ lib/core/storage/                  │ Hook into HomeViewModel│
│ Liked Songs & Cold Boot Resume    │ sqlite_music_database.dart         │ Slot #2 & Resume Banner│
├───────────────────────────────────┼────────────────────────────────────┼────────────────────────┤
│ PR #17: Spotify Playlist Import   │ lib/features/library/data/         │ Action card in         │
│ oEmbed & HTML Scraper (No API Key)│ datasources/spotify_import_...dart │ LibraryScreen          │
├───────────────────────────────────┼────────────────────────────────────┼────────────────────────┤
│ PR #19: Playlist Enrichment Suite │ lib/features/library/presentation/ │ Embedded drawer in     │
│ In-Situ Live Search Tray & Mosaic │ widgets/playlist_enrichment_...dart│ PlaylistDetailScreen   │
├───────────────────────────────────┼────────────────────────────────────┼────────────────────────┤
│ PR #5: Audiophile DSP Anti-Clip   │ lib/features/player/data/services/ │ Dynamic preamp cut in  │
│ Headroom Preamp Attenuation       │ audiophile_dsp_service.dart        │ EqualizerBottomSheet   │
├───────────────────────────────────┼────────────────────────────────────┼────────────────────────┤
│ PR #19: Smart Artist Shuffle      │ lib/data/datasources/local/        │ Sorting strategy inside│
│ Fisher-Yates with >=4 Separation  │ queue_manager.dart                 │ QueueManager           │
├───────────────────────────────────┼────────────────────────────────────┼────────────────────────┤
│ Play Store Compliance In-App Upd  │ lib/core/updater/                  │ Replaces raw GitHub OTA│
│ Google Play InAppUpdate Service   │ google_play_update_service.dart    │ in UpdateViewModel     │
└───────────────────────────────────┴────────────────────────────────────┴────────────────────────┘
```

---

### Feature 1: SQLite Persistence for Liked Songs & Cold-Boot Resume (PR #13, PR #17)
* **Target File:** `lib/core/storage/sqlite_music_database.dart`
* **Mechanics:**
  * Creates two SQLite tables: `liked_songs` and `playback_history` (LRU indexing by `last_played_epoch_ms DESC`).
  * `toggleLike(song)` inserts/deletes from `liked_songs`.
  * `recordPlay(song)` updates last played epoch and increments play count on tracks played $\ge 30$ seconds.
* **Non-Regression Hook into Charan's Logic:**
  * **Quick Access Slot #2 (Liked Songs):** Currently displays placeholder text in `HomeViewModel`. Hooking `getLikedSongsCount()` dynamically updates the tile's subtitle with actual liked song count.
  * **Smart Playback Quick Resume Banner:** Currently uses a fallback candidate. Hooking `getRecentHistory(limit: 1)` populates the banner on cold boot with the exact last song the user was playing.
  * **HomeScreen UI Impact:** **ZERO UI CHANGE.** Charan's 2x3 grid and banner render identically, but are now powered by real on-device SQLite data.

---

### Feature 2: Spotify Playlist Import Engine (PR #17)
* **Target Files:**
  * Datasource: `lib/features/library/data/datasources/spotify_import_datasource.dart`
  * Model: `ImportedSpotifyTrack`, `SpotifyImportResult`
* **Mechanics:**
  * Parses `open.spotify.com/playlist/{id}` and `spotify:playlist:{id}`.
  * Fetches playlist title & cover art via public Spotify oEmbed (`https://open.spotify.com/oembed?url=...`).
  * Scrapes public Spotify embed HTML (`https://open.spotify.com/embed/playlist/{id}`) extracting `__NEXT_DATA__` JSON or row aria-labels.
  * Zero Spotify API credentials or developer accounts required from the user.
  * Resolves each track on-device via JioSaavn 320k match $\to$ YouTube residential IP fallback.
* **Non-Regression Hook into Charan's Logic:**
  * Exposed cleanly as an "Import from Spotify" button/card in `LibraryScreen`.
  * Does not interfere with local downloads, library tabs, or playback queues.

---

### Feature 3: Playlist Enrichment Suite & 4-Track Mosaic Banner (PR #19)
* **Target Files:**
  * Widget: `lib/features/library/presentation/widgets/playlist_enrichment_tray.dart`
  * Banner: `lib/features/library/presentation/widgets/playlist_mosaic_banner.dart`
* **Mechanics:**
  * **Enrichment Tray:** In-situ search drawer embedded at the bottom of playlist screens with 300ms debounce. Search results display with 1-tap `[+]` add buttons that trigger haptic feedback and add songs directly to the open playlist without navigating away.
  * **4-Track Mosaic Banner:** If playlist contains $\ge 4$ unique tracks, dynamically renders a $2\times2$ image collage of the first 4 album covers. If $< 4$ tracks, falls back to the standard single cover.
* **Non-Regression Hook into Charan's Logic:**
  * Additive widget placed inside `PlaylistDetailScreen`.
  * Uses Charan's palette tokens (`#161618` background, `#2E2E32` border, `#1DB954` Emerald).

---

### Feature 4: Audiophile DSP Anti-Clipping Headroom Engine (PR #5)
* **Target File:** `lib/features/player/data/services/audiophile_dsp_service.dart`
* **Mechanics:**
  * In digital audio, boosting EQ bands above 0 dBFS creates digital harsh clipping against the ceiling.
  * Formula:
    $$\text{PreampGainDb} = \begin{cases} 0.0 & \text{if } \max(\text{bandGains}) \le 0 \\ -(\max(\text{bandGains}) + 1.5) & \text{if } \max(\text{bandGains}) > 0 \end{cases}$$
  * Normalizes and clamps band levels to native Android millibels (`-1500 mB` to `+1500 mB`).
* **Non-Regression Hook into Charan's Logic:**
  * **Charan's `EqualizerBottomSheet` UI remains 100% UNTOUCHED.**
  * The calculation occurs purely under the hood in the audio service layer before passing levels to the native equalizer.

---

### Feature 5: Smart Artist-Fatigue Shuffle (PR #19)
* **Target File:** `lib/data/datasources/local/queue_manager.dart`
* **Mechanics:**
  * Mathematical Fisher-Yates shuffle with an artist clustering constraint: ensures tracks by the same primary artist are spaced at least 4 tracks apart wherever mathematically possible.
* **Non-Regression Hook into Charan's Logic:**
  * Works harmoniously with Charan's 50-song Google ML automix (`/ytm/radio?v=`).
  * Only activates when the user toggles the shuffle button; sequential playback and automix replenishment remain untouched.

---

### Feature 6: Google Play Store In-App Updates Migration
* **Target Files:**
  * `lib/core/updater/google_play_update_service.dart`
  * Removal of raw APK downloader and `REQUEST_INSTALL_PACKAGES` permission in `AndroidManifest.xml`.
* **Mechanics:**
  * Uses `package:in_app_update` to query the Google Play Store directly.
  * High-priority updates ($\ge 4$) trigger immediate full-screen updates; standard priority triggers flexible background downloads.
  * 100% compliant with Google Play Developer Policies.

---

## 4. NON-REGRESSION VERIFICATION CHECKLIST (MANDATORY CHECKS)

When the user gives the explicit command to work, every checkpoint below will be verified:

1. [ ] **Circadian Time Engine:** Opening app between 05:00 and 11:59 renders `GOOD MORNING,` with Morning Melodies.
2. [ ] **5-Language Switcher:** Tapping any language chip updates the query, flushes the vibe cache, and prevents network race conditions via `_loadEpoch`.
3. [ ] **7-Mood Vibe Radio:** Tapping mood chips filters the feed instantly from `_vibeCache` without stalls.
4. [ ] **Auto-Hiding Island Dock:** 56px dock smoothly slides down on downward scrolls and surfaces on upward scrolls or list bounds.
5. [ ] **Draggable Rotating Vinyl:** Vinyl mini-player disc continues to spin on playback, supports drag gestures, and docks magnetically.
6. [ ] **Dual-Deck Audio & Automix:** 50-song Google ML automix queue maintains continuous uninterrupted playback.
7. [ ] **Verification Gate:** `dart format`, `flutter analyze`, and `flutter test` must pass 100%.

---

## 5. STANDING BY FOR USER COMMAND

In strict observance of **Rule #11**, no code implementation will begin until you review this plan and explicitly instruct:
> **"Work"** or **"Implement"**
