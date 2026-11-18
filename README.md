<div align="center">

# DilSe Music

### *Suno Dil Se.*
**High-Performance, Tactile, Sovereign Audio Streaming & Playback Engine**  
*Google Play Store Production Edition (`.aab`)*

[![Flutter](https://img.shields.io/badge/Flutter-3.47+-000000?style=flat-square&logo=flutter&logoColor=ffffff)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13+-000000?style=flat-square&logo=dart&logoColor=ffffff)](https://dart.dev)
[![Target](https://img.shields.io/badge/Android-API_34%2B_%7C_.AAB-000000?style=flat-square&logo=android&logoColor=ffffff)](#google-play-store-compliance)
[![Cloudflare Edge](https://img.shields.io/badge/Cloudflare_Worker-Edge_v8-000000?style=flat-square&logo=cloudflare&logoColor=ffffff)](https://workers.cloudflare.com)
[![Audio Engine](https://img.shields.io/badge/Audio-320kbps_Studio_Master-000000?style=flat-square&color=1DB954&labelColor=000000)](#core-highlights)
[![Tests Passing](https://img.shields.io/badge/Tests-100%25_Passing-000000?style=flat-square&color=FA2D48&labelColor=000000)](#verification-quality-gate)
[![License: MIT](https://img.shields.io/badge/License-MIT-000000?style=flat-square)](LICENSE)

<br/>

<p align="center">
  <b>Direct on-device audio streaming, dynamic 50-track neural automix queues, real-time transliterated lyrics, audiophile anti-clipping DSP, and an ultra-tactile matte obsidian UI.</b>
</p>

[Core Highlights](#core-highlights) &nbsp;&bull;&nbsp; 
[System Architecture](#system-architecture) &nbsp;&bull;&nbsp; 
[Design Standard](#design-standard-rule-9) &nbsp;&bull;&nbsp; 
[Project Layout](#project-layout) &nbsp;&bull;&nbsp; 
[Getting Started](#getting-started) &nbsp;&bull;&nbsp; 
[Verification Quality Gate](#verification-quality-gate) &nbsp;&bull;&nbsp; 
[Play Store Compliance](#google-play-store-compliance)

---

</div>

## Core Highlights

* **Direct 320kbps Edge Streaming**: Audio streams resolve on-device via regional client IPs without routing audio through centralized proxies, eliminating latency and server bandwidth egress costs.
* **Smart Failover Cascade**: Multi-tier stream resolution automatically cascades from **JioSaavn 320k Studio Master** to YouTube Explode (**Format 18 MP4 AAC** &rarr; **Opus 251** &rarr; **AudioOnly 140**) with zero playback stalls.
* **Flagship Player & Rotating Vinyl Dock**:
  * Immersive full-screen player with live canvas visualizer and waveform scrubber.
  * Draggable rotating vinyl mini-player with magnetic edge docking and gesture expansion.
  * Synchronized 3-tier lyrics pipeline (LRCLIB &rarr; YouTube Music &rarr; JioSaavn) featuring automatic Romanized transliteration for Indic scripts (Telugu, Devanagari, etc.).
* **Neural Collaborative Automix (50-Song Queue)**: Dynamic queue generation powered by collaborative acoustic affinity graphs, continuously maintaining a smart 50-track queue with artist fatigue prevention.
* **Dedicated Discography & Entity Shelves**:
  * Rich artist profiles with segmented tabs (*Popular*, *Albums*, *Singles & EPs*).
  * Comprehensive album viewports with instant high-bitrate playback.
  * Editorial Spotlight search with real-time suggestions and smart deduplication.
* **Audiophile DSP & Anti-Clipping Headroom**:
  * Integrated multi-band hardware equalizer.
  * Negative pre-cut dynamic headroom compensation preventing harmonic digital distortion when boosting EQ bands above 0 dBFS.
* **Lock Screen & Media Notification**: Native Android ExoPlayer driver via `audio_service`, featuring interactive seekbars, playback actions, and artwork integration.
* **Sovereign Privacy**: Zero telemetry, zero cloud surveillance, and zero third-party tracking pixels. Preferences, listening histories, and cached tracks remain strictly on-device.

---

## System Architecture

DilSe follows a strict **4-Zone Separation** model to guarantee maintainability and core engine immutability:

```text
┌────────────────────────────────────────────────────────────────────────┐
│ ZONE A — PRESENTATION (Full Authority)                                 │
│ Flutter screens, tactile widgets, gestures, haptics, theme tokens.     │
│ (HomeScreen, PlayerScreen, SearchScreen, AnimatedLyrics, VinylDock)   │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │ Public ViewModels & Contracts Only
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│ ZONE B — APPLICATION SERVICES (Controlled Extension)                   │
│ ViewModels, Repositories, Providers, Notification & Transliteration.   │
│ (AudioPlayerViewModel, SearchViewModel, AudioRepository, Storage)      │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│ ZONE C — CORE ENGINE (Architecturally Immutable)                       │
│ ExoPlayer audio driver, QueueManager, AudioStreamBufferManager.        │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │
                                    ▼
┌────────────────────────────────────────────────────────────────────────┐
│ ZONE D — INFRASTRUCTURE (Protected Boundary)                           │
│ Cloudflare Edge Worker (14 endpoints), JioSaavn CDN, YouTube Explode.  │
└────────────────────────────────────────────────────────────────────────┘
```

---

## Design Standard (Rule #9)

DilSe enforces a **Minimalist Matte & Solid Color Design Standard**:
* **ZERO** bright neon glows, fluorescent lighting, rainbow accents, or loud gradients.
* Refined, static flat/solid palette tones with crisp typography and clean matte borders:

| Token | Hex Value | Purpose |
|---|---|---|
| **Obsidian Deep** | `#121214` / `#161618` | Root viewport & container background |
| **Obsidian Surface** | `#18181B` / `#222226` | Card backgrounds, search bars, sheets |
| **Matte Border** | `#2E2E32` | 1px tactile borders and dividers |
| **Solid Emerald** | `#1DB954` | High bitrate pills, downloads, success states |
| **Solid Ruby** | `#FA2D48` | Brand accent, active playhead, favorites |
| **Solid Amber** | `#F59E0B` | Warnings, offline indicators |
| **Solid Crimson** | `#EF4444` | Deletions, queue dismiss actions |
| **Solid Slate** | `#94A3B8` / `#64748B` | Subtitles, secondary metadata, unselected icons |

---

## Project Layout

```text
lib/
├── core/                         # Constants, extensions, theme & core services
│   ├── constants/                (API endpoints, worker URLs)
│   ├── services/                 (Lyrics transliteration, permissions)
│   ├── theme/                    (Matte obsidian palette, tokens, typography)
│   └── widgets/                  (In-app notifications, shared components)
│
├── data/                         # Data layer (Zone C & D)
│   ├── datasources/
│   │   ├── local/                (AudioHandler, QueueManager, SoLoudDriver, Storage)
│   │   └── remote/               (CloudflareEdgeDatasource, GithubUpdateDatasource)
│   ├── models/                   (SongModel, AlbumModel, ArtistModel, PlaylistModel)
│   └── repositories/             (AudioRepository, UpdateRepository)
│
├── features/                     # Feature modules (Zone A presentation & viewmodels)
│   ├── audio_player/             (PlayerScreen, MiniPlayer, AnimatedLyrics, Equalizer)
│   ├── downloads/                (DownloadsScreen, DownloadsViewModel)
│   ├── home/                     (HomeScreen, FloatingNavDock, HomeViewModel)
│   ├── library/                  (LibraryScreen, LibraryViewModel)
│   └── search/                   (SearchScreen, AlbumDetailScreen, ArtistDetailScreen)
│
├── firebase_options.dart         # FlutterFire credentials
└── main.dart                     # App bootstrap, AudioService init & Provider tree
```

---

## Getting Started

### Prerequisites
* **Flutter SDK**: `^3.47.0` (Dart `^3.12.0`)
* **Android SDK**: API 34+ (Android 14+) with Java 17 toolchain
* **Git**

### Installation & Run

1. **Clone the repository:**
   ```bash
   git clone https://github.com/charanteja-k/dilse_Flutter.git
   cd dilse_Flutter
   ```

2. **Install dependencies:**
   ```bash
   flutter pub get
   ```

3. **Run on an Android device or emulator:**
   ```bash
   flutter run
   ```

---

## Verification Quality Gate

Before pushing any commit or declaring a task complete, every change must strictly pass the 3-step verification gate:

1. **Format Check**:
   ```bash
   dart format lib/ test/
   ```
   *(Must report 0 unformatted files)*

2. **Static Analysis**:
   ```bash
   flutter analyze lib/
   ```
   *(Must report 0 errors, 0 warnings, 0 issues)*

3. **Automated Unit & Integration Tests**:
   ```bash
   flutter test
   ```
   *(All 46+ test suites must pass 100%)*

---

## Google Play Store Compliance

This repository is configured specifically for **Google Play Store (.aab)** distribution:
* **Package / Namespace**: `com.charant.dilse`
* **Target SDK**: API 35 (`compileSdk = 35`, `targetSdk = 35`, `minSdk = 24`)
* **Prohibited Permissions**: Zero `REQUEST_INSTALL_PACKAGES` declarations.
* **Background Audio**: Fully compliant `FOREGROUND_SERVICE` & `FOREGROUND_SERVICE_MEDIA_PLAYBACK` declarations for Android 14+ background playback.
* **Build App Bundle Command**:
  ```bash
  flutter build appbundle --release
  ```

---

## License

This project is licensed under the [MIT License](LICENSE).
