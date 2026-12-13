<div align="center">

<a href="https://github.com/charanteja-k/dilse_Flutter">
  <img src="assets/dilse_logo.png" alt="DilSe Music — Suno Dil Se" width="124" height="124" style="border-radius: 26px;" />
</a>

<br/><br/>

# DilSe Music

### *Suno Dil Se.*
**A Sovereign, Tactile, High-Resolution Audio Streaming & Discovery Engine**  
*Pure Monochrome Edition &bull; Built on Flutter 3 & Dual-Deck Hardware Audio*

<br/>

[![Version](https://img.shields.io/badge/Release-v1.0.30-000000?style=flat-square&color=FFFFFF&labelColor=000000)](https://github.com/charanteja-k/dilse_Flutter)
[![Flutter](https://img.shields.io/badge/Flutter-3.x-000000?style=flat-square&logo=flutter&logoColor=ffffff)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-^3.12.2-000000?style=flat-square&logo=dart&logoColor=ffffff)](https://dart.dev)
[![Cloudflare Edge](https://img.shields.io/badge/Cloudflare_Worker-V8_Edge-000000?style=flat-square&logo=cloudflare&logoColor=ffffff)](https://workers.cloudflare.com)
[![Audio](https://img.shields.io/badge/Audio-320kbps_Direct_Streams-000000?style=flat-square&color=18181B&labelColor=000000)](#core-highlights)
[![Offline Tests](https://img.shields.io/badge/Offline_Tests-191%2F191_Passing-000000?style=flat-square&color=18181B&labelColor=000000)](#verification-quality-gate)
[![Platform](https://img.shields.io/badge/Android-API_24%2B_%7C_.AAB_%26_APK-000000?style=flat-square&logo=android&logoColor=ffffff)](#android-release--play-store-readiness)
[![License: MIT](https://img.shields.io/badge/License-MIT-000000?style=flat-square)](https://opensource.org/licenses/MIT)

<br/>

<p align="center">
  <b>On-device 320kbps stream resolution, dual-deck gapless crossfades, synchronized Romanized lyrics, global-first taste personalization, 24-hour live-synced radio, and an uncompromising Pure Monochrome Carbon Obsidian interface.</b>
</p>

[Core Highlights](#core-highlights) &nbsp;&bull;&nbsp;
[Philosophy & Identity](#the-dilse-identity--architectural-philosophy) &nbsp;&bull;&nbsp;
[System Architecture](#system-architecture) &nbsp;&bull;&nbsp;
[Design System](#pure-monochrome-design-system) &nbsp;&bull;&nbsp;
[Project Layout](#project-layout) &nbsp;&bull;&nbsp;
[Getting Started](#getting-started) &nbsp;&bull;&nbsp;
[Verification Gate](#verification-quality-gate)

---

</div>

## Core Highlights

- **Direct On-Device Edge Streaming ($0 Media Proxy)**: Audio URLs resolve natively on the client device using residential and cellular routing. Zero audio bytes pass through centralized relays, removing proxy bottlenecks and eliminating bandwidth overhead.
- **Multi-Tier Failover Cascade**: Automatically prioritizes **JioSaavn 320kbps AAC** decrypted edge streams and falls back seamlessly through **YouTube Music / InnerTube** streams while preserving canonical studio track identity (`SongIdentity` / `CanonicalSongDedup`).
- **Dual-Deck Equal-Power Crossfade & AI Song Sync**: Synchronized dual players (`_playerA` & `_playerB`) with standby pre-buffering, lockscreen & Android MediaSession controls (`audio_service`), and configurable crossfade or smart transition windows.
- **Kinetic Cold-Start & 4-Step Taste Onboarding**: Branded `"d"`-note trace animation into a 4-stage interactive taste flow covering Global & Regional Languages, City Hub selection, curated Genres, real-portrait Artist constellations with live search, and a live initial mix preview.
- **Universal Global + Regional Discovery Engine**: Clean separation between **Global Top Charts** and **Regional Charts**, behavioral affinity artist ranking (`0.92^days` recency decay), acoustic-intent 6-mood discovery (*All*, *Chill*, *Focus*, *Workout*, *Night*, *Party*) with strict `<15%` cross-mood overlap, and multi-language round-robin balancing.
- **Complete Artist Discographies & Smart Search**: 3-tier artist resolution cascade combining official catalog endpoints, multi-page search, album track extraction, and YTM expansion across paginated 30-track slides (`240`-track / `60`-album ceiling), plus typo-tolerant live suggestions and `500x500` square cover upgrading (`TrackSquareArtUpgrader` & `AlbumArtworkResolver`).
- **Rotating Vinyl Mini-Player & Flagship Player**: Magnetic floating vinyl disc dock, full-screen studio player with live lyrics, and a multi-tier lyrics pipeline (**Cloudflare Edge &rarr; LRCLIB &rarr; YouTube Music &rarr; JioSaavn**) with automatic Romanized Indic script transliteration.
- **Sovereign Privacy & Optional Cloud Delta Sync**: Play telemetry, skip penalties, and listening insights run 100% locally on-device; signed-in Google accounts gain incremental, tombstone-aware Firestore backup for liked songs, playlists, telemetry, and taste profiles.

---

## The DilSe Identity & Architectural Philosophy

> **Suno Dil Se.** *(Hindi: "Listen from the Heart")*
>
> The **DilSe** emblem — a sculpted monochrome **"d"** eighth-note mark — distills music down to pure geometry, contrast, and acoustic clarity:
>
> - **Pure Monochrome Restraint**: Zero loud neon glows, zero attention-seeking gradients, and zero clutter. Just deep OLED black (`#000000`) and crisp studio white (`#FFFFFF`) that let album artwork breathe.
> - **Sovereign On-Device Intelligence**: From `QueueCalibrator` and `ListeningInsights` to local offline storage, your taste graph stays under your control rather than inside opaque black-box ad brokers.

---

## System Architecture

### 1. Strict 4-Zone Separation & Distributed Dataflow

DilSe enforces strict separation of concerns across four architectural boundaries so visual craftsmanship in Presentation (`Zone A`) can evolve rapidly without risking Audio Core (`Zone C`) stability:

```mermaid
%%{init: {
  'theme': 'base',
  'themeVariables': {
    'primaryColor': '#121214',
    'primaryTextColor': '#FFFFFF',
    'primaryBorderColor': '#FFFFFF',
    'lineColor': '#A1A1AA',
    'secondaryColor': '#161618',
    'secondaryTextColor': '#FFFFFF',
    'secondaryBorderColor': '#52525B',
    'tertiaryColor': '#09090B',
    'tertiaryTextColor': '#E4E4E7',
    'tertiaryBorderColor': '#3F3F46',
    'edgeLabelBackground': '#000000'
  }
}}%%
flowchart TD
    subgraph ZoneA ["Zone A — Presentation Layer (UI & Motion)"]
        UI["HomeScreen / PlayerScreen / SearchScreen\nTasteOnboardingScreen / VinylDock / ArtistDetailScreen"]
    end

    subgraph ZoneB ["Zone B — Application Services & Discovery"]
        VMs["Provider ViewModels\n(HomeVM, SearchVM, ArtistDetailVM, AudioPlayerVM, AuthVM)"]
        Intel["On-Device Intelligence\n(QueueCalibrator, ListeningInsights, CrossoverEngine,\nTrackSquareArtUpgrader, AlbumArtworkResolver)"]
        CloudSync["Optional Delta Cloud Sync\n(CloudSyncEngine + Firestore)"]
    end

    subgraph ZoneC ["Zone C — Core Audio Engine (Architecturally Immutable)"]
        AudioDriver["SoLoud / Dual-Deck Player Driver\n(_playerA + _playerB + Equal-Power Crossfade)"]
        MediaSession["QueueManager + DilSeAudioHandler\n(Android Foreground MediaSession & Stream Buffer)"]
    end

    subgraph ZoneD ["Zone D — Edge & CDN Infrastructure"]
        CF["Cloudflare Edge Worker (V8 Isolates)\n/jio/* &bull; /ytm/* &bull; /lyrics &bull; /dilse/radio"]
        CDN["Direct On-Device Media CDNs\n(JioSaavn 320kbps AAC &bull; YouTube Music InnerTube)"]
        LocalDB[("Device Persistence\nSharedPreferences + Local Offline Cache")]
    end

    UI -->|Intent & Commands| VMs
    VMs --> Intel
    VMs --> CloudSync
    VMs -->|Public Play/Queue Contracts| MediaSession
    MediaSession --> AudioDriver
    VMs -->|Metadata / Search / Radio Queries| CF
    AudioDriver -->|Direct Byte-Range Streams| CDN
    MediaSession --> LocalDB
    Intel --> LocalDB
```

---

### 2. Multi-Stage Audio Resolution & Dual-Deck Crossfade

Every song transition operates across dual standby decks (`_playerA` and `_playerB`). When transitioning, outgoing energy follows a cosine attenuation curve while incoming standby audio follows an orthogonal sine curve, keeping perceived loudness mathematically flat:

$$\text{Vol}_{\text{out}}(t) = \cos\left(\frac{\pi t}{2T}\right), \quad \text{Vol}_{\text{in}}(t) = \sin\left(\frac{\pi t}{2T}\right) \implies \text{Vol}_{\text{out}}^2(t) + \text{Vol}_{\text{in}}^2(t) = 1.0$$

Why direct client resolution outperforms centralized media relays:

$$\text{Client Device} \xrightarrow[\quad\text{Residential / Cellular IP}\quad]{\text{Direct HTTPS Byte-Range Request}} \text{CDN Edge} \quad (\text{Proxy Egress} = 0)$$

Edge workers transfer lightweight JSON search, catalog, and lyric payloads only; the audio payload itself streams directly from edge CDNs to the device decoder.

---

### 3. On-Device Personalization & Multi-Language Calibration

Candidate pools from Global Charts, Regional Trending, `/ytm/radio`, and category resolvers pass through three deterministic on-device guards before reaching any screen or playback queue:

1. **Behavioral & Taste Scoring (`QueueCalibrator` + `PlayTelemetry`)**: Combines play count, full completions, liked affinity, time-decayed recency ($0.92^{\text{days}}$), onboarding loves/likes, and early-skip penalties (`<20s`).
2. **Canonical Deduplication & Anti-Spam (`SongIdentity` / `CanonicalSongDedup`)**: Collapses duplicate soundtrack vs. compilation releases and strips slowed/reverb, karaoke, ringtone, trailer, and literal keyword traps.
3. **Round-Robin Multi-Language Balancing**: Allocates balanced quotas across active selected languages with a sliding-window artist fatigue cap (`max 2 songs per artist in any 4-track window`).

---

## Pure Monochrome Design System

DilSe strictly adheres to **Absolute Monochrome Dark & Light Dual Surfaces** (`lib/core/theme/tokens/app_colors.dart`) — **zero gradients, zero neon glows, zero clutter**:

| Token | OLED Dark Mode | Clean Light Mode | Architectural Role |
| :--- | :--- | :--- | :--- |
| **Root Canvas** | `#000000` | `#FFFFFF` | Pure OLED & editorial canvas backgrounds |
| **Card Surface** | `#121214` | `#F5F5F7` | Tiles, search capsules, chips, onboarding cards |
| **Container Surface** | `#161618` | `#EFEFF4` | Elevated sheets, placeholders, segmented headers |
| **Floating Dock** | `#141416` | `#FFFFFF` | Navigation dock & mini-player chrome |
| **Hairline Border** | `#242428` | `#E5E5EA` | Crisp `1px` matte borders and dividers |
| **Primary Accent** | `#FFFFFF` | `#000000` | Active pills, primary CTAs, track playheads |
| **Primary Text** | `#FFFFFF` | `#000000` | Headings, song titles, active typography |
| **Secondary Text** | `#8E8E93` | `#6E6E73` | Artists, album subtitles, durations |
| **Destructive / Error** | `#FF453A` | `#FF3B30` | Deletions, critical warnings |

---

## Subsystem Specifications

| Subsystem | Module / Layer | Core Technology | Key Guarantee |
| :--- | :--- | :--- | :--- |
| **Playback Core** | `Zone C` (`data/datasources/local`) | `just_audio` + `audio_service` | Dual-deck gapless pre-buffering, equal-power crossfade, Android MediaSession |
| **Edge Catalog** | `Zone B/D` (`CloudflareEdgeDatasource`) | Cloudflare V8 Edge + HTTP | Direct JioSaavn 320k resolution, YTM InnerTube search & `/ytm/radio` automix |
| **Art Upgraders** | `core/utils` + `features/albums,artists` | `TrackSquareArtUpgrader`, `AlbumArtworkResolver`, `ArtistImageResolver` | Upgrades `ytimg.com` & low-res thumbnails to `500x500` square studio art |
| **Mood & Discovery** | `features/home` + `features/search` | `ResolveCategorySongsUseCase`, `HomeViewModel` | Acoustic-intent 6-mood discovery (`<15%` overlap), global/regional split, adaptive search |
| **Lyrics Pipeline** | `core/services` + `audio_player` | LRCLIB &bull; YTM &bull; JioSaavn | Multi-tier synced `.lrc` fetching + offline Romanized Indic script transliteration |
| **Taste & Identity** | `features/onboarding` + `auth` | `TasteOnboardingViewModel`, `CloudSyncEngine` | 4-step taste capture, Firestore delta backup with tombstones, multi-account isolation |

---

## Project Layout

```text
assets/
├── dilse_logo.png                        # Primary solid "d"-note brand emblem
└── dilse_logo_mark.png                   # Transparent tintable monochrome glyph

lib/
├── core/                                 # Theme tokens, extensions, audio & shared engines
│   ├── audio/                            # Immutable audio configuration & helpers
│   ├── constants/                        # API & worker route constants
│   ├── edge/                             # Edge infrastructure helpers
│   ├── extensions/                       # Context theme token accessors (colors, spacing, sizes)
│   ├── models/                           # Shared core domain types
│   ├── services/                         # QueueCalibrator, CloudSyncEngine, Transliteration, AI Song Sync
│   ├── theme/                            # Pure Monochrome Dark/Light ThemeData & tokens
│   ├── updater/                          # Update core helpers
│   ├── utils/                            # ImageUtils, SongIdentity, TrackSquareArtUpgrader
│   └── widgets/                          # DilSeLogo, DilSeNotification, shared chrome
│
├── data/                                 # Datasources, immutable models & repositories
│   ├── datasources/
│   │   ├── local/                        # AudioHandler, QueueManager, SoLoudAudioDriver, Storage, Telemetry
│   │   └── remote/                       # CloudflareEdgeDatasource, GithubUpdateDatasource
│   ├── models/                           # SongModel, AlbumModel, ArtistModel, TasteProfile, SyncModels
│   └── repositories/                     # Audio, HomeCatalog, CloudSync, Telemetry & Update repositories
│
├── features/                             # Zone A Presentation & Zone B ViewModels
│   ├── albums/                           # AlbumArtworkResolver
│   ├── app_update/                       # Release notes & update hub bottom sheet
│   ├── artists/                          # ArtistImageResolver, ArtistPersonalizationService, NameNormalizer
│   ├── audio_player/                     # PlayerScreen, MiniPlayer, FloatingVinyl, AnimatedLyrics, QueueSheet
│   ├── auth/                             # WelcomeSignInScreen (kinetic "d" reveal), AuthViewModel
│   ├── downloads/                        # DownloadsScreen & offline cache manager
│   ├── home/                             # HomeScreen, CitySelector, CollectionDetail, ListeningInsights, CrossoverEngine
│   ├── library/                          # LibraryScreen, Liked Songs & custom playlists
│   ├── onboarding/                       # 4-step TasteOnboardingScreen, PreviewMix & ViewModel
│   └── search/                           # SearchScreen, ArtistDetailScreen (3-tier + slides), AlbumDetailScreen
│
├── firebase_options.dart                 # FlutterFire configuration
└── main.dart                             # App bootstrap, AudioService init, Provider & Auth gate

test/                                     # 32 offline unit/widget test suites + 3 live integration suites
```

---

## Getting Started

### Prerequisites

- **Flutter SDK**: `3.x` (`Dart SDK ^3.12.2` per [`pubspec.yaml`](pubspec.yaml))
- **Android SDK**: Android Gradle toolchain with Java 17 (`minSdk = 24`)
- **Git**

### Installation & Local Execution

1. **Clone the repository:**
   ```bash
   git clone https://github.com/charanteja-k/dilse_Flutter.git
   cd dilse_Flutter
   ```

2. **Install Dart & Flutter packages:**
   ```bash
   flutter pub get
   ```

3. **Run on a connected Android device or emulator:**
   ```bash
   flutter run
   ```

4. **Build release artifacts:**
   ```bash
   # Release APK (sideload / local QA verification)
   flutter build apk --release

   # Release Android App Bundle (.aab for Google Play Console)
   flutter build appbundle --release
   ```

---

## Verification Quality Gate

Every commit targeting `main` must pass all formatting, static analysis, and automated test gates:

```bash
# 1. Verify zero formatting drift across lib/ and test/
dart format --output=none --set-exit-if-changed lib/ test/

# 2. Static analysis with zero errors, warnings, or infos
flutter analyze lib/
dart analyze test/

# 3. Execute automated offline unit & widget suites (191/191 passing across 32 offline suites)
flutter test test/cloud_sync_test.dart test/taste_onboarding_test.dart test/mood_vibe_engine_test.dart test/search_category_discovery_test.dart test/artist_profile_catalog_test.dart test/queue_calibrator_test.dart
```

*(Note: Live-network endpoint suites — `audio_fetch_test.dart`, `mobile_player_queue_test.dart`, and `rapid_mobile_queue_switch_test.dart` — require active outbound internet access and are executed outside offline sandboxes.)*

---

## Android Release & Play Store Readiness

- **Application ID / Namespace**: `com.charant.dilse`
- **Minimum SDK**: `24` (Android 7.0+) with foreground media playback (`FOREGROUND_SERVICE` & `FOREGROUND_SERVICE_MEDIA_PLAYBACK`) and `POST_NOTIFICATIONS` support.
- **ProGuard / R8 Rules**: Maintained in [`android/app/proguard-rules.pro`](android/app/proguard-rules.pro) for release builds.
- **Sideload vs. Play Store Track Note**: GitHub release checking (`UpdateRepositoryImpl`) and `ota_update` declarations (`REQUEST_INSTALL_PACKAGES`) in `AndroidManifest.xml` support direct APK updates on sideload builds; remove `REQUEST_INSTALL_PACKAGES` and OTA self-install providers when cutting Play Store `.aab` submissions via Google Play In-App Updates.

---

## Engineering Roadmap

- [x] **Pure Monochrome Dual Theme**: OLED `#000000` Dark & `#FFFFFF` Light token system with zero gradients or neon clutter.
- [x] **Kinetic Cold-Start & 4-Step Taste Onboarding**: Branded `"d"`-note entrance, city hub picker, genre artwork cards, and live artist search constellation.
- [x] **Dual-Deck Gapless & Crossfade Engine**: Synchronized `_playerA`/`_playerB` transitions with native lockscreen controls.
- [x] **Universal Global Discovery**: Regional/Global chart separation, `TrackSquareArtUpgrader`, `AlbumArtworkResolver`, and complete 240-track artist discography slides.
- [x] **Multi-Tier Lyrics & Romanized Transliteration**: Synchronized `.lrc` playback with automatic Indic script transliteration.
- [x] **Optional Firestore Delta Cloud Sync**: Incremental tombstone sync for liked songs, custom playlists, telemetry, and taste profiles.
- [ ] **Play Store In-App Updates Track**: Dedicated build flavor separating Play In-App Updates (`.aab`) from direct GitHub OTA APK updates.
- [ ] **Android Auto & Head-Unit Media Browser**: Full `MediaBrowserService` browse tree exposure for automotive displays.

---

## Disclaimer & DMCA Notice

**DilSe Music** is an independent, non-commercial, open-source engineering project built strictly for research, personal use, and educational purposes.

- **Zero Media Hosting**: DilSe does **not** host, store, mirror, or redistribute copyrighted audio files on central or proxy servers. All metadata is queried via lightweight edge workers and all playable media streams resolve client-side from publicly reachable third-party CDNs via standard HTTP requests.
- **Strictly Non-Commercial**: Free software with zero ads, zero paywalls, and zero commercial tracking.
- **Intellectual Property**: All track metadata, trademarks, and recordings remain the sole property of their respective copyright holders and labels.

---

## License & Acknowledgements

Licensed under the [**MIT License**](https://opensource.org/licenses/MIT).

- [`just_audio`](https://pub.dev/packages/just_audio) & [`audio_service`](https://pub.dev/packages/audio_service) by Ryan Heise — Native audio playback and Android MediaSession integration.
- [Cloudflare Workers](https://workers.cloudflare.com) — Edge catalog, lyrics, and radio orchestration.
- [Firebase Auth](https://firebase.google.com/docs/auth) & [Cloud Firestore](https://firebase.google.com/docs/firestore) — Authentication and incremental user vault sync.
- [LRCLIB](https://lrclib.net) — Community-maintained time-synced lyrics database.

---

<div align="center">

<a href="https://github.com/charanteja-k/dilse_Flutter">
  <img src="assets/dilse_logo.png" alt="DilSe Logo" width="60" height="60" style="border-radius: 14px;" />
</a>

<br/><br/>

**DilSe Music** &nbsp;&bull;&nbsp; *Suno Dil Se.* &nbsp;&bull;&nbsp; Crafted by [Charan Teja Kondakalla](https://github.com/charanteja-k) & [Tejas Yadav](https://github.com/tejasssxo)

</div>
