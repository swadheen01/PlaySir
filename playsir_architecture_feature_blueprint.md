# PlaySir — Mobile Music Player Blueprint (Flutter)

**PlaySir** is a lightweight, local-first mobile music player built with Flutter. It is designed around a minimal, clutter-free UI, deep theme customization, universal audio format support, and smart listening statistics.

---

## 1. Core Architecture & Flutter Tech Stack

To play every audio format (MP3, FLAC, WAV, AAC, OGG, M4A, Opus) smoothly without stuttering when the screen turns off, split the app into three distinct layers:

*   **Audio Engine (`just_audio` + `audio_service` + `audio_session`):**
    *   `just_audio`: Handles decoding across formats, gapless playback, pitch/speed control, and audio clipping.
    *   `audio_service`: Keeps playback alive in the background and hooks into Android notifications, iOS Control Center, lock-screen controls, Bluetooth headsets, and Android Auto.
    *   `audio_session`: Manages audio focus—automatically pausing or lowering volume ("ducking") when a phone call, navigation prompt, or notification arrives.
*   **File Scanner & Metadata (`audio_metadata_reader` + `permission_handler`):**
    *   Scans device storage for audio files and extracts embedded ID3/Vorbis tags (title, artist, album, duration, track number, and album artwork).
*   **Local Database (`isar` or `drift` / `sqflite`):**
    *   Caches scanned song metadata so the app opens instantaneously without rescanning storage on every launch.
    *   Stores user-specific data: **play counts**, **total listening time**, **favorites**, **custom playlists**, and **last playback position**.
*   **State Management (`flutter_riverpod`):**
    *   Connects audio streams (current position, buffered state, active track) to the UI without unnecessary widget rebuilds.

---

## 2. UI/UX & Theme Customization

A minimal UI works best when controls are predictable, thumb-friendly, and uncluttered:

*   **Three-Tab Navigation:** Keep top-level navigation to **Library** (Songs, Albums, Artists, Folders), **Playlists & Smart Lists** (Favorites, Most Played, Recently Added), and **Stats / Settings**.
*   **Persistent Mini-Player:** A slim bar above the navigation bar showing album art, track title, play/pause, and skip—tapping expands it into the full **Now Playing** screen via a smooth hero transition.
*   **Full Now Playing Screen:** Large rounded album art, clean scrubber bar, core transport controls (Shuffle, Previous, Play/Pause, Next, Repeat), and a subtle action row for **Favorite**, **Sleep Timer**, **Equalizer**, and **Queue**.
*   **Customizable Theme Engine:**
    *   **Base Modes:** Light, Dark, and **AMOLED Pure Black** (`#000000`) to save battery on OLED displays.
    *   **Accent Colors:** User-selectable primary color swatches plus an optional **"Dynamic Album Art Tint"** mode (extracting dominant colors from the active song's cover art using `palette_generator`).
    *   **Layout Density & Corner Radius:** Toggle between compact or spacious list rows, and sharp or rounded UI cards.

---

## 3. Essential & Custom Features Blueprint

### Core Requested Features
*   **Total Music Playing Time Counter:**
    *   Track active playback seconds using a periodic listener while `player.playing == true` (ignoring paused or buffering states).
    *   Persist cumulative seconds in the local database and display lifetime listening hours/minutes, daily/weekly streaks, and top listened artists on a dedicated **Stats Card**.
*   **Most Played Music List:**
    *   Increment a `playCount` integer on a track record once a user listens past a threshold (e.g., 30 seconds or 50% of track length) to avoid counting accidental skips.
    *   Query `ORDER BY playCount DESC LIMIT 50` to generate an auto-updating smart playlist.
*   **Favorites List:**
    *   A boolean `isFavorite` flag on each song in the local DB, toggled with a single heart icon tap on the Now Playing screen, Mini-Player, or track list.
*   **Sleep Timer:**
    *   Offer quick presets (`15m`, `30m`, `45m`, `60m`, `End of Current Track`, or `Custom`).
    *   Run a `Timer` inside the `AudioHandler` (not just the UI widget) so it reliably triggers even when the screen is locked.
    *   Gradually fade out volume over the final 10 seconds before calling `pause()` so silence doesn't startle a sleeping listener.

### Standard "Must-Have" Music Player Features

| Category | Features to Include |
| :--- | :--- |
| **Playback & Audio** | Gapless playback, crossfade between tracks, playback speed control (0.5x–2.0x), built-in Equalizer (`AndroidEqualizer` via `just_audio`), and ReplayGain/volume normalization. |
| **Queue Management** | Drag-to-reorder active queue, "Play Next" and "Add to Queue" actions, and saving the current queue as a playlist. |
| **Library & Browsing** | Instant search across songs/albums/artists, folder-based browsing (crucial for users who organize MP3/FLACs manually), and filtering out short audio clips (e.g., hide files under 15 seconds like ringtones/voice notes). |
| **Lyrics & Tags** | Synced `.lrc` file support (auto-scrolling lyrics) and a built-in **Tag Editor** to fix missing song titles, artist names, or cover art. |
| **Smart Conveniences** | Resume playback on Bluetooth/headset connect, auto-pause on disconnect, and playlist backup/restore (export/import `.m3u` or JSON files). |

---

## 4. Recommended Project Folder Structure

```text
lib/
├── core/
│   ├── audio/          # AudioHandler, background service, sleep timer logic
│   ├── database/       # Local DB schemas (Songs, Playlists, ListeningStats)
│   ├── theme/          # ThemeProvider, AMOLED mode, dynamic color extraction
│   └── utils/          # Duration formatters, file permission helpers
├── features/
│   ├── library/        # Songs, Albums, Artists, Folders, Search
│   ├── player/         # Full Now Playing screen, Mini-Player, Queue sheet, Equalizer
│   ├── playlists/      # Custom playlists, Favorites, Most Played
│   └── stats/          # Total playing time counter & listening insights
└── main.dart
```

---

## 5. Practical Build Roadmap

1.  **Phase 1 — Foundation:** Set up `just_audio` + `audio_service`, request storage permissions (`READ_MEDIA_AUDIO` on Android 13+), scan device files, and display a basic scrollable song list with playback.
2.  **Phase 2 — Database & Smart Lists:** Cache scanned tracks in Isar/Drift, implement Favorites, Play Count tracking (Most Played), and the Total Playing Time counter.
3.  **Phase 3 — Now Playing & Sleep Timer:** Build the expandable Now Playing UI, Queue reordering, lock-screen media controls, and the background Sleep Timer with volume fade-out.
4.  **Phase 4 — Polish & Customization:** Add the theme customizer (Dark/AMOLED/Dynamic colors), Equalizer, folder view, and `.m3u` playlist export.