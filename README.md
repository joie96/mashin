# Mashin

A [Music Assistant](https://www.music-assistant.io/) client for Windows, Android, and Android TV.

Stream to this device in lossless FLAC or in Opus, or control your Music Assistant
players. Android supports background playback. Mashin streams music without
downloading it for offline use.

## Supported platforms

- Windows Desktop (x64 and ARM64)
- Android Mobile (ARM64)
- Android TV (ARM64)

See [Releases](https://github.com/joie96/mashin/releases) for builds and
[UI targets](scripts/README.md#ui-targets) for development instructions.

## Screenshots

### Windows Desktop

![Mashin Home on Windows, showing a featured recommendation, genre tiles, and playback controls](docs/screenshots/desktop-home.png)

| Explore | Playlist |
| --- | --- |
| ![Mashin Explore on Windows, showing artist mixes and global track charts](docs/screenshots/desktop-explore.png) | ![Mashin playlist on Windows, showing cover art, track details, and playback controls](docs/screenshots/desktop-playlist.png) |

## Requirements

You need a Music Assistant server and account. Install these providers on the
server for the features you want:

- Local playback: the [Mashin provider](https://github.com/joie96/music-assistant-server/tree/feature/mashin_stream) from my Music Assistant fork.
- Recommendations: the [Last.fm Recommendations Enhanced provider](https://github.com/joie96/music-assistant-server/tree/feature/lastfm_recommendations_enhanced) from my Music Assistant fork.

If you run Music Assistant in Docker, you can mount the provider folders into
the container.

For recommendations, configure the provider with your own Last.fm API key and
select your Music Assistant user. Since December 2026, full
[Last.fm API access](https://www.last.fm/api) requires a paid Last.fm Pro
subscription. Mashin currently supports recommendations only through my
Last.fm Recommendations Enhanced provider for Music Assistant.

## Local Data

Application data lives in `%LOCALAPPDATA%/Mashin` on Windows and
`Android/data/com.joie96.mashin/files` on Android. Cached images and library
information are cleared on the first launch after an app update. Your settings
are kept.

## FFmpeg

Mashin uses FFmpeg under LGPL-2.1-or-later. App packages include the corresponding
source and license notices; preserve these when redistributing.
