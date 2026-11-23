# DILSE MUSIC: MASTER UPDATE LOG & FEATURE ARCHITECTURE SPECIFICATION

**Repository:** `dilse_Flutter` (`com.charant.dilse`)  
**Target:** Google Play Store Production Release (`.aab`)  
**Generated Date:** November 23, 2026  
**Status:** All Commits Synced • 100% Tests Passing • 0 Analyzer Issues

---

## 1. EXECUTIVE SUMMARY & REPOSITORY CHRONOLOGY

DilSe Music is transitioning from an APK-sideloaded architecture into a **Google Play Store production application** distributed via **Android App Bundle (`.aab`)**. The codebase represents a high-performance, tactile Flutter UI powered by a sovereign dual-deck audio engine, on-device machine learning, and a 14-endpoint Cloudflare Edge Worker.

```
61ecbd5 (Initial Scaffold with Firebase)
   │
   ├─────────────────────────────────────────────────┐
   ▼ (Tejas / Planning Branch)                       ▼ (Charan / Feature Branch: charan/new-ui)
a0cefe6 Ingest Play Store Blueprint & Governance    bd4b515 Architecture contract & tokens
74283a6 Architectural Specification & Guidelines    4a4f3c1 Home feed parity & ExoPlayer driver
   │                                                 9a63aa6 [v1.0.0]  GitHub updater target
   │                                                 43a0c6b [v1.0.1]  Flagship player & vinyl mode
   │                                                 5bae15a [v1.0.2]  Transliteration & lyrics
   │                                                 0e2a79b [v1.0.3]  Android 13+ audio permissions
   │                                                 964457d [v1.0.4]  50-song Google ML automix
   │                                                 33735f3 [v1.0.5]  Search UI & automix queue
   │                                                 9070a7e [v1.0.6]  B&W theme, Library & Downloads
   │                                                 2aaaea9 [v1.0.7]  56px island dock & bespoke glyphs
   │                                                 28b1eff [v1.0.8]  Auto-hiding scroll dock
   │                                                 0405db8 [v1.0.9]  Editorial Spotlight Search
   │                                                 c961f48 [v1.0.10] Draggable rotating vinyl mini-player
   │                                                 fe5cf3c [v1.0.11] 35-song search & deduplication
   │                                                 048f182 [v1.0.12] Dedicated Albums & Artists sections
   │                                                 eb514af [v1.0.13] Discography profile tabs
   │                                                 63dca1f [v1.0.14] Release bump v1.0.14
   ├─────────────────────────────────────────────────┘
   ▼
1ded918 Merge charan/new-ui into tejas_updates (Full conflict resolution)
9228a73 Initialize core services, UI architecture, and audio player features
2f29acf Overhaul README with architecture, design standards, and Play Store guidelines
```

---

## 2. GRANULAR COMMIT-BY-COMMIT UPDATE HISTORY

### Phase 1: Governance & Master Architecture Blueprint (Tejas)
* **`a0cefe6` — `docs: ingest DilSe Play Store edition master blueprint, AGENTS.md governance, and design tokens`**
  * Established the **4-Zone Architectural Separation** (Zone A: Presentation, Zone B: Application Services, Zone C: Core Engine, Zone D: Infrastructure).
  * Enforced **Rule #9 (Matte Obsidian Design Standard)**: `#161618` base, `#2E2E32` matte borders, Solid Emerald `#1DB954`, Solid Ruby `#FA2D48`, Solid Amber `#F59E0B`, Solid Crimson `#EF4444`.
  * Enforced **Rule #10 (Remote Git Push Governance)**: strictly local development and explicit authorization before remote pushes.
  * Audited Play Store compliance: stripped `REQUEST_INSTALL_PACKAGES` and OTA providers.
* **`74283a6` — `docs: add architectural specification and update guidelines`**
  * Registered the 14-endpoint Cloudflare Edge Worker API table.
  * Formulated the dual-deck equal-power crossfade mathematics:
    $$V_{\text{out}}(t) = \cos\left(\frac{\pi}{2} \cdot \frac{t}{T}\right), \quad V_{\text{in}}(t) = \sin\left(\frac{\pi}{2} \cdot \frac{t}{T}\right)$$
  * Formulated the dynamic anti-clipping equalizer headroom cut:
    $$\text{Headroom Cut} = \max(0, \max(\text{Gains}) - 1.5\text{ dB})$$

### Phase 2: Core Engine & Feature Construction (Charan: `v1.0.0` &rarr; `v1.0.14`)
* **`bd4b515` — Architecture Contract & Design Tokens**:
  * Set up `lib/core/theme/tokens/` (`app_colors.dart`, `app_radius.dart`, `app_sizes.dart`, `app_spacing.dart`, `app_typography.dart`).
  * Structured models (`SongModel`, `AlbumModel`, `ArtistModel`, `PlaylistModel`).
* **`4a4f3c1` — Home Feed Parity, ExoPlayer Driver & Updater**:
  * Built `audio_handler.dart` integrating `audio_service` with Android ExoPlayer.
  * Built `cloudflare_edge_datasource.dart` handling direct 320k JioSaavn streaming and YouTube Explode fallbacks.
* **`9a63aa6` (`v1.0.0`) — Updater Repository Linkage**:
  * Connected update checker to `dilse_Flutter` repository.
* **`43a0c6b` (`v1.0.1`) — Flagship Player, Lyrics, Vinyl Mode & EQ**:
  * Implemented `player_screen.dart` with dual-deck audio coordination.
  * Built `animated_lyrics.dart`, `vinyl_record_player.dart`, and `equalizer_bottom_sheet.dart`.
* **`5bae15a` (`v1.0.2`) — Lockscreen Controls & Indic Transliteration**:
  * Added `lyrics_transliteration_service.dart` converting Telugu and Devanagari Brahmic scripts into phonetically accurate Romanized English.
  * Built floating mini-player HUD.
* **`0e2a79b` (`v1.0.3`) — Android 13+ Notification & Lock Screen Fixes**:
  * Created `notification_permission_service.dart` for Android 13+ (`POST_NOTIFICATIONS`) runtime prompts.
  * Set public notification channel visibility for lock screen controls (`com.charant.dilse.playback`).
* **`964457d` (`v1.0.4`) & `33735f3` (`v1.0.5`) — 50-Song Google ML Automix**:
  * Integrated Google Music Neural Collaborative Filtering graph (`/ytm/radio?v=`).
  * Dynamic auto-queue generation maintaining 50 songs with artist fatigue protection.
* **`9070a7e` (`v1.0.6`) & `2aaaea9` (`v1.0.7`) — B&W Theme & 56px Balanced Island Dock**:
  * High-contrast monochrome theme with OLED blacks.
  * Compact 56px floating dock with bespoke navigation icons and tactile haptics.
* **`28b1eff` (`v1.0.8`) — Auto-Hiding Scroll Dock**:
  * Added scroll velocity and direction detection in `HomeScreen`: scrolling down slides dock down; scrolling up or reaching top/bottom bounds slides it back.
* **`0405db8` (`v1.0.9`) — Editorial Spotlight Search**:
  * Added editorial search banners, live suggestions (<80ms), and concurrency-safe queue mutations.
* **`c961f48` (`v1.0.10`) — Draggable Rotating Vinyl CD Mini-Player**:
  * Interactive vinyl disc dock (`floating_vinyl_disc.dart`) with rotational spin on playback, drag gestures, and magnetic screen-edge docking.
* **`fe5cf3c` (`v1.0.11`) — 35-Song Search Limit & Deduplication**:
  * Cleaned duplicate remix/karaoke tags and prioritized 320kbps master tracks.
* **`048f182` (`v1.0.12`) & `eb514af` (`v1.0.13`) — Dedicated Discography & Profiles**:
  * Built `album_detail_screen.dart` and `artist_detail_screen.dart` with segmented tabs (*Popular*, *Albums*, *Singles & EPs*).
* **`63dca1f` (`v1.0.14`) — Release v1.0.14**:
  * Production version bump and dependency cleanup.

### Phase 3: Repository Merging & Production Readiness (Tejas)
* **`1ded918` — Merge Charan's Branch**:
  * Merged all 17 commits from `origin/charan/new-ui` into `tejas_updates`.
  * Cleanly resolved bootstrap in `main.dart` with `AudioService`, Firebase, and MVVM providers.
* **`9228a73` — Formatting & Lint Cleanup**:
  * Applied `dart format lib/ test/`.
  * Fixed flow control syntax in `queue_manager.dart` to achieve **0 analyzer warnings**.
* **`2f29acf` — Comprehensive README Documentation**:
  * Documented architecture, 4 zones, design standards, quality gates, and Play Store instructions.

---

## 3. HOME SCREEN ARCHITECTURE & DEEP LOGIC BREAKDOWN

The Home Screen (`lib/features/home/views/home_screen.dart`) and its ViewModel (`lib/features/home/viewmodels/home_viewmodel.dart`) execute a multi-tier, reactive content pipeline.

### 3.1. Top Bar & Contextual Greeting
* **Wall-Clock Time Greeting**:
  * `00:00 - 11:59` &rarr; `GOOD MORNING,`
  * `12:00 - 16:59` &rarr; `GOOD AFTERNOON,`
  * `17:00 - 23:59` &rarr; `GOOD EVENING,`
* **Language Switcher**:
  * Supports 5 primary Indic & Global languages: `Telugu`, `Hindi`, `Tamil`, `English`, `Punjabi`.
  * Tapping a language chip triggers `HomeViewModel.loadHomeFeed(language: selected)`.
  * Flushes the localized vibe cache and increments `_loadEpoch` to prevent stale HTTP payload race conditions.

### 3.2. Smart Playback Quick Resume Banner
* **Trigger Condition**: Displayed only when **no active playback is loaded** in `AudioPlayerViewModel` and a valid resume candidate exists.
* **Dismissible**: Users can dismiss the banner; dismissal state persists in the view model session.
* **Action**: One-tap resume initializes queue playback directly on the last listened song.

### 3.3. The 2x3 Minimalist Quick Access Grid
Presents 6 quick-launch tiles with custom gradient tinting and iconography:
1. **Daily Mix 1** (Icon: Shuffle, Seed: `{Language} Mix`): Primary dynamic playlist.
2. **Liked Songs** (Icon: Heart, Color: Mix Purple): User's on-device hearted collection.
3. **Daily Mix 2** (Icon: Equalizer, Seed: `{Language} Acoustic Chill`): Mellow secondary mix.
4. **Nostalgic** (Icon: Sparkles, Seed: `{Language} Retro Classics 90s 2000s`): Deep cuts and retro classics.
5. **Top Charts India** (Icon: Trending Up, Seed: `Top Charts India {Language}`): Official regional charts.
6. **Trending Now** (Icon: Fire/Hot, Seed: `{Language} Trending Hits`): Viral high-momentum tracks.

### 3.4. Dynamic Circadian Time-of-Day Context Engine
Calculated by `CircadianContext.fromHour(DateTime.now().hour, primaryLanguage)`:

| Time Interval | Mode Tag | Title | Emoji | Generated Query |
|---|---|---|---|---|
| **05:00 – 11:59** | `MORNING` | Morning Melodies | 🌅 | `{Language} Morning Acoustic Hits` |
| **12:00 – 16:59** | `AFTERNOON` | Afternoon Energy | ⚡ | `{Language} Trending Hits` |
| **17:00 – 21:59** | `EVENING` | Evening Chill | 🌆 | `{Language} Soulful Hits` |
| **22:00 – 04:59** | `NIGHT` | Late Night Vibes | 🌙 | `{Language} Late Night Lo-Fi` |

The shelf dynamically updates subtitle copy and musical selection to match the user's biological clock.

### 3.5. Horizontal Mood & Activity Filter Chips (Vibe Radio Hub)
Provides instant situational filtering without typing:
* **All Hits** (Default): Displays the full home feed (Circadian Shelf, Top Charts India, Blockbuster Soundtracks, Made For You).
* **Energetic**: High-tempo power anthems (`{Language} Fast Hits`).
* **Chill & Relax**: Acoustic melodies (`{Language} Melodies`).
* **Focus & Code**: Non-distracting beats (`Lofi Instrumental Chill Beats`).
* **Workout**: Adrenaline-pumping mass tracks (`{Language} Mass Hits`).
* **Sleep**: Peaceful soundscapes (`{Language} Slow Melodies`).
* **Party Hits**: Dancefloor crowd-pleasers (`{Language} Party Hits`).

**Vibe Caching & Epoch Guard:**
* Every mood's query result is cached in `_vibeCache[moodIndex]` in memory.
* When toggling moods, cached data displays instantly (<10ms).
* If not cached, background fetch runs guarded by `_vibeEpoch` to discard out-of-order network responses.

### 3.6. Standard Home Feed Shelves (When Mood = 0)
1. **Circadian Context Shelf**: Contextual time-of-day songs.
2. **Top Charts: India**: Official regional top charts updated daily.
3. **Blockbuster Soundtracks & Albums**: Original motion picture soundtracks (OSTs) and compilations.
4. **Made For You**: Algorithmic recommendation radar using Cloudflare Edge recommendation endpoints.

### 3.7. Auto-Hiding Floating Navigation Dock
* Managed by `NotificationListener<ScrollNotification>` on the root `ListView`.
* **Scroll Down (Reverse)**: Navigation dock and MiniPlayer slide down out of view with a cubic curve (`Curves.easeInOutCubic`, 240ms).
* **Scroll Up (Forward)**: Instantly reveals the dock.
* **Edge Snapping**: At top (`pixels <= 20`) or bottom (`pixels >= maxScroll - 20`), the dock automatically surfaces.
* **Keyboard Inset Guard**: If the software keyboard opens (`viewInsets.bottom > 50`), the dock automatically hides to prevent viewport overflow.

---

## 4. CURRENTLY ACTIVE LOGIC & NEW FEATURES IN PROGRESS

```text
┌────────────────────────────────────────────────────────────────────────┐
│ FEATURE DOMAIN         │ IMPLEMENTATION STATUS   │ ACTIVE CAPABILITY   │
├────────────────────────┼─────────────────────────┼─────────────────────┤
│ 320k Direct Streaming  │ ✅ Production Ready     │ JioSaavn 320k + YT  │
│ Dual-Deck ExoPlayer    │ ✅ Production Ready     │ AudioService Driver │
│ Indic Transliteration  │ ✅ Production Ready     │ Telugu/Devanagari   │
│ Draggable Vinyl Mini   │ ✅ Production Ready     │ Gesture edge-dock   │
│ 50-Song Automix Queue  │ ✅ Production Ready     │ Google ML Graph     │
│ Artist & Album Shelves │ ✅ Production Ready     │ Segmented tabs      │
│ Home Circadian Engine  │ ✅ Production Ready     │ 4-quadrant clock    │
│ Vibe Radio Filtering   │ ✅ Production Ready     │ 7 situation moods   │
├────────────────────────┼─────────────────────────┼─────────────────────┤
│ Local Database Cache   │ 🔄 In Progress / Stage 1 │ SQLite Favorites    │
│ Play Store In-App Upd  │ 🔄 Ready for Wiring     │ Replaces GitHub OTA │
│ Audiophile Anti-Clip   │ 🔄 Architecture Ready   │ DSP Headroom Math   │
└────────────────────────────────────────────────────────────────────────┘
```

### Upcoming / New Logic Being Added:
1. **Persistent Local Database for Quick Access Slot #2**:
   * Currently, Slot 2 (*Liked Songs*) points to an in-memory placeholder.
   * Wiring `StorageDatasource` (SQLite) to dynamically supply user's actual favorite tracks and count.
2. **True Playback History Tracking for Quick Resume**:
   * Storing the last played track ID, timestamp, and position into persistent storage on song completion or pause.
   * Upon app cold boot, the Quick Resume banner populates with the actual last played song.
3. **Play Store In-App Updates Integration**:
   * Replacing GitHub OTA release downloads with Google Play In-App Updates API (`package:in_app_update`) to comply with Google Play Store policies.
