# Prompt for Claude — Build "PlaySir" Flutter Music Player

Copy and paste the prompt below into Claude (ideally using Claude Code or a project workspace where you can iterate file-by-file):

---

```text
Act as a Senior Flutter Engineer and UI/UX Architect. Build a complete, production-ready offline mobile music player app named **"PlaySir"** using Flutter (Dart) targeting Android and iOS.

### 1. Core Design Philosophy & UI
- **Minimal, Modern, Thumb-Friendly UI:** Clean Material 3 design with zero visual clutter.
- **Navigation:** 3 bottom tabs (`Library`, `Playlists`, `Stats & Settings`) + a persistent expandable **Mini-Player** sitting directly above the navigation bar that expands smoothly into a full-screen **Now Playing** view.
- **Customizable Theme Engine:**
  - Support Light Mode, Dark Mode, and **AMOLED Pure Black (`#000000`)**.
  - Allow the user to pick custom accent colors OR toggle **"Dynamic Album Art Color"** (extracting dominant colors from the currently playing song's cover art).
  - Persist all theme preferences locally.

### 2. Required Technical Stack
- **Audio & Background Playback:** `just_audio`, `audio_service`, and `audio_session` (must support MP3, FLAC, WAV, AAC, OGG, M4A, Opus, gapless playback, lock-screen controls, Bluetooth media buttons, and audio focus handling).
- **State Management:** `flutter_riverpod` (clean separation between audio streams and UI).
- **Local Storage & Caching:** `drift` or `isar` (or `sqflite` + `shared_preferences` for zero build-runner friction—choose whichever compiles cleanly out of the box) to cache scanned tracks, play counts, total listening time, favorites, and custom playlists.
- **Device Scanning & Metadata:** `permission_handler` (handle Android 13+ `READ_MEDIA_AUDIO` and legacy `READ_EXTERNAL_STORAGE`) + `audio_metadata_reader` to extract title, artist, album, duration, and embedded cover art.

### 3. Mandatory Features to Implement
1. **Total Music Playing Time Counter:**
   - Track active playback seconds accurately (only increment when audio is actively playing, not paused).
   - Persist cumulative lifetime listening seconds in local storage and display formatted hours/minutes on the `Stats` tab along with top played tracks/artists.
2. **Most Played Music List:**
   - Increment a song's `playCount` only after the user listens to at least 30 seconds (or 50%) of the track so accidental skips don't skew stats.
   - Auto-generate a dynamic "Most Played" smart playlist sorted by `playCount DESC`.
3. **Favorites List:**
   - One-tap heart toggle on track tiles, the Mini-Player, and the Now Playing screen, feeding a "Favorites" smart playlist.
4. **Sleep Timer (Background-Safe):**
   - Presets (`15m`, `30m`, `45m`, `60m`, `End of Current Track`, and `Custom minutes`).
   - Run the countdown inside the `AudioHandler` so it executes reliably when the screen is off.
   - Gradually fade volume down over the final 10 seconds before pausing playback.
5. **Standard Music Player Essentials:**
   - **Library Tabs:** Songs, Albums, Artists, Folders, and instant search bar (with a setting to filter out short audio clips under 15 seconds).
   - **Now Playing Controls:** Seek bar with current/total timestamps, Shuffle, Previous, Play/Pause, Next, Repeat (Off/All/One), Playback Speed (`0.5x`–`2.0x`), Built-in Equalizer bottom sheet, and a drag-to-reorder active Queue sheet ("Play Next", "Add to Queue").
   - **Custom Playlists:** Create, rename, delete playlists, and add/remove songs.

### 4. Folder Architecture
Organize the codebase cleanly using a feature-first structure:
- `lib/core/audio/` (AudioHandler, background service, sleep timer with fade-out, listening time tracker)
- `lib/core/database/` (Local persistence for songs, playlists, stats)
- `lib/core/theme/` (Theme provider, AMOLED black theme, dynamic album palette)
- `lib/features/library/` (Storage scanner, Songs/Albums/Artists/Folders views, Search)
- `lib/features/player/` (Mini-player, Full Now Playing screen, Queue sheet, Equalizer)
- `lib/features/playlists/` (Favorites, Most Played, User Playlists)
- `lib/features/stats/` (Total playing time dashboard & Settings)

### 5. Execution Instructions
Start by:
1. Providing the exact `pubspec.yaml` dependencies and required `AndroidManifest.xml` / `Info.plist` permissions & background service declarations.
2. Building the project step-by-step in modular, complete files without placeholder `// TODO` comments. Ask me to confirm after each phase (Phase 1: Setup & Audio Engine, Phase 2: Database & Scanner, Phase 3: UI & Now Playing, Phase 4: Stats, Sleep Timer & Theme Customizer) so no code gets truncated.
```