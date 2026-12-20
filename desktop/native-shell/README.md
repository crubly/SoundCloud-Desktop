# SoundCloud — native macOS shell (SwiftUI)

Native replacement for the React/WebView frontend. The Rust core in
`../src-tauri` is linked as a static library (`--features native`, no Tauri):
same audio engine, auth, track cache, `scapi` local API and data directories
(`~/Library/Application Support/com.soundcloud.desktop`), so the session,
likes, playlists and caches are shared with the Tauri build.

## Build & run

```bash
native-shell/scripts/bundle.sh release      # cargo + swift build + SoundCloud.app
open native-shell/build/SoundCloud.app
```

Requires the Command Line Tools; the script builds against the macOS 26.5 SDK
(the 27 SDK's SwiftUI `@State` macro plugin ships only with full Xcode).
Override with `SC_SDK=/path/to/sdk`.

## Layout

- `Sources/CScCore` — C header for the core ABI (`src-tauri/src/native/ffi.rs`).
- `Core/` — bridge (`invoke` + events), local API client, stores that read/write
  the same zustand-persist JSON files as the React app, i18n over `src/i18n/locales`.
- `Player/` — port of `stores/player.ts` + `lib/audio.ts` orchestration.
- `Design/` — tokens from `index.css`, lucide icons rendered from the same SVG
  paths (`scripts/gen-icons.mjs` regenerates `LucideData.swift`).
- `Shell/` — sidebar, titlebar, now-playing dock, queue, EQ/tuning, fullscreen lyrics.
- `Screens/` — pages.

## Dev aids

- `SC_SNAPSHOT_DIR=/tmp/shots [SC_SNAPSHOT_ONLY=home,track] SC_SNAPSHOT_QUIT=1`
  walks routes and writes PNGs of the window.
- `SC_DEBUG_PLAY=1` plays a liked track and logs the playback clock.
