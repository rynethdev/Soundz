<div align="center">

<img src="docs/logo.png" alt="Soundz logo" width="128" height="128">

# Soundz

**Ambience and music for your macOS menu bar, with independent volumes.**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)
![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF)
![No dependencies](https://img.shields.io/badge/dependencies-none-7FB24A?style=flat)
![Version](https://img.shields.io/badge/version-v0.2.1-B5D68C?style=flat)

[Download](#download) · [Features](#features) · [Usage](#usage) · [Build](#build) · [Verify](#verify) · [Design](#design--resource-usage) · [Project layout](#project-layout)

</div>

---

Soundz is a small native menu bar app. It plays background ambience (rain, ocean, fire, noise) and streams music at the same time, and each one has its own volume slider.

It's built with **Swift, SwiftUI, AppKit and AVFoundation**. There's no Electron, no WebView, no local server and no third-party Swift packages. [yt-dlp](https://github.com/yt-dlp/yt-dlp) runs only while you search or pick a track and exits when it's done, so the stream is handled by the native player.

## Download

**[⬇️ Download Soundz v0.2.1 for macOS (Apple Silicon)](https://github.com/rynethdev/Soundz/releases/latest)**

1. Download `Soundz-v0.2.1-macOS-arm64.zip` from the latest release and unzip it.
2. Move `Soundz.app` to your Applications folder.
3. The app is ad-hoc signed, not notarized. The first time, **right-click → Open**, or run:
   ```sh
   xattr -dr com.apple.quarantine /Applications/Soundz.app
   ```

<details>
<summary><b>Requirements for the downloaded app</b></summary>

- **Mac:** macOS 14 or later on Apple Silicon. On Intel Macs, [build from source](#build).
- **Ambience:** Soundz uses the Background Sounds already installed on your Mac. If the six sounds don't show up, open **System Settings → Accessibility → Audio**, turn on **Background Sounds** once and let macOS download them.
- **Music:** yt-dlp is bundled, but it needs Python 3.11+ and a JavaScript runtime (`brew install deno`, or an existing Node or Bun).

</details>

## Features

### 🌿 Ambience
- **Six local soundscapes** use the original macOS *Background Sounds* files: **Rain, Ocean, Fire, Brown, Pink and White noise**. They aren't synthesized or re-encoded.
- Tap a soundscape to play or pause it. The top button resumes the last one you picked.

### 🎵 Music
- **Search or paste a link** and press <kbd>Return</kbd>. Pick a result to play it.
- **Arrow keys** step through the search results or the selected recents list. When a track ends, the next one in that list starts.
- **Play all** plays the results in order. Playlist links load up to 50 tracks.
- **Queue** shows the upcoming tracks, and you can jump to any of them.

### 📻 Radio
- **Radio** keeps playing YouTube Mix recommendations based on the current song. The radio icon next to each result starts radio from that song.
- The queue refills automatically when two tracks remain, seeded by what's playing now.
- Radio skips anything from the last 300 entries and keeps only a small history in memory.
- Turning radio off lets the prepared list finish. Pausing cancels any pending requests.
- If YouTube or your connection fails, you can retry.

### 🎚️ Playback details
- **Accurate timeline:** Soundz uses the duration reported for each song and falls back to the player's estimate only when that's missing. Live streams show as **LIVE**.
- **HLS preferred for YouTube:** AVFoundation handles HLS duration and seeking correctly, which avoids the wrong estimates it can produce with DASH M4A.
- **Two volume sliders,** a leaf for ambience and a music note for music, control each layer separately.
- **Remembers** your volumes, your ambience and your last 8 tracks. It always launches paused.

## Usage

1. Open `Soundz.app` and click the **waveform icon** in the menu bar. It doesn't appear in the Dock.
2. Closing the panel keeps the audio playing. **Pause all** stops everything.
3. **Right-click** the menu bar icon to pause or quit.

## Build

**Requirements:** macOS 14 or later and the Xcode Command Line Tools. You don't need an Xcode project.

```sh
xcode-select --install                  # if you don't have the tools yet
brew install yt-dlp deno                # only needed for music
python3 scripts/update-extractor.py     # optional: bundle the official compact yt-dlp
python3 scripts/import-apple-sounds.py  # import the original sounds from this Mac's catalog
bash scripts/build.sh                   # builds dist/Soundz.app
bash scripts/install.sh                 # installs to ~/Applications
```

<details>
<summary><b>Build notes</b></summary>

- **JavaScript runtime:** yt-dlp needs one. Soundz finds Deno, or an existing Node or Bun install.
- **Where it looks for tools:** Homebrew, `/usr/local/bin`, your `PATH` and the app's `Contents/Helpers`. Nothing is installed or updated automatically.
- **Bundled yt-dlp:** `update-extractor.py` downloads the official compact binary, checks it against the published SHA-256 and stores it in `.tools/`. The next build bundles it with its licenses. That variant needs Python 3.11 or later.
- **Signing:** the build targets your Mac's architecture and uses a local ad-hoc signature. You can copy `dist/Soundz.app` to Applications yourself.
- **External dependencies:** Python and the JavaScript runtime are always external. yt-dlp is bundled only if you ran the extractor script above.
- **Ambient audio:** the Apple sounds are imported for your local build only. They're stored in `.local-audio/` and kept out of version control. `provenance.json` records each clip's source and SHA-256.

</details>

## Verify

```sh
bash scripts/test.sh
.build/release/Soundz --diagnostics
.build/release/Soundz --probe       'https://www.youtube.com/watch?v=ID'
.build/release/Soundz --probe-radio 'https://www.youtube.com/watch?v=ID'
```

| Command | What it checks |
|---|---|
| `scripts/test.sh` | The six audio files, metadata, inputs, processes, queue order and size, auto-advance with the panel closed, and radio cancellation on pause. |
| `--diagnostics` | Shows where yt-dlp, Python and the JavaScript runtime were found, and whether each ambient clip is imported. |
| `--probe` | Search, extraction and real stream playback through AVFoundation at zero volume. Needs internet. |
| `--probe-radio` | Two batches of recommendations, de-duplication and playback of a radio track. Needs internet. |

## Design & resource usage

- **One clip at a time:** a single original M4A plays through `AVAudioPlayer` with native looping. Preparation happens off the main thread, and pausing stops playback.
- **Small memory footprint:** clips stay compressed. Soundz doesn't load a full PCM library into memory.
- **Idle when hidden:** music progress updates only while the panel is open.
- **Bounded processes:** older searches are cancelled, and every process has a 50-second timeout.
- **No downloads:** yt-dlp checks the format with a small temporary fragment and deletes it afterwards. Full songs are never written to disk.

### Music sources

Music works with the sites supported by [yt-dlp](https://github.com/yt-dlp/yt-dlp).

- **Preferred streams:** audio-only formats that AVFoundation can play, such as M4A, MP3 or HLS.
- **Video fallback:** if a site only offers MP4 with audio and video, Soundz uses the lowest quality and doesn't show the video. This uses more data than an audio-only stream.
- **Not supported:** links that only offer **Opus/WebM**.
- **No sign-in:** Soundz doesn't import browser cookies or log in. Some sources may require authentication, block requests or need a newer yt-dlp.
- **Radio depends on YouTube:** it keeps working only as long as YouTube offers new recommendations.

## Project layout

```
Sources/Soundz/
├── main.swift            # Entry point + CLI diagnostics/probes
├── AppDelegate.swift     # Anchors the panel to the menu bar
├── AppModel.swift        # App state, search
├── Views.swift           # SwiftUI panel
├── AmbientEngine.swift   # Locates and plays the original ambience clips
├── MusicPlayer.swift     # AVPlayer, queue and radio
├── PlaybackQueue.swift   # Queue logic
├── YTDLP.swift           # Extraction and cancellable processes
└── Models.swift
Support/                  # Info.plist and the icon generator
Tests/                    # SoundzChecks
scripts/                  # build, install, test, import & extractor helpers
```

<div align="center">
<sub>Made for focus, with nothing in the Dock and nothing running in the background.</sub>
</div>
