# Mashin

A [Music Assistant](https://www.music-assistant.io/) client for Windows and Android.

Listen locally in lossless FLAC or Opus, or control your Music Assistant players.
Android supports background playback and Android Auto media controls.
Streaming only, no offline downloads.

When Music Assistant's pause timeout releases a local audio stream, Mashin
keeps showing the title and position as long as that item is still selected
in the server queue. Press Play to resume through Music Assistant.

## Requirements

A Music Assistant server and account. Additional server requirements:

- Local playback: the [Mashin provider](https://github.com/joie96/music-assistant-server/tree/feature/mashin_stream) from my Music Assistant fork.
- Recommendations: the [Last.fm Recommendations Enhanced provider](https://github.com/joie96/music-assistant-server/tree/feature/lastfm_recommendations_enhanced) from my Music Assistant fork.

I run Music Assistant in Docker and simply mount the two provider folders into
the container.

For recommendations, configure the provider with your own Last.fm API key and
select your Music Assistant user. No Last.fm login or ListenBrainz scrobbler is
required. Personal recommendations appear on Home; charts, genre discovery,
artist radios, moods and decades appear on Explore.

Release targets: Windows Desktop (x64/ARM64), Android Mobile (ARM64), and
Android TV (ARM64). TV shares Android's Music Assistant login and media host
and loads recommendations, favorites, playlists, and search results from the
signed-in session. See
[UI targets](scripts/README.md#ui-targets).

## Android Auto

Browse Home and Explore recommendations, access your library playlists and
control playback from Android Auto. Mood playlists have the same recognizable
symbols and colors as in the app. A connection to your Music Assistant server
is required.

Tap a track to play from that point to the end of the list. On Android Auto
systems that support custom browse actions, the three-dot menu opens options
for that track. Play it on its own, start a radio mix, queue it next or last,
or add it to or remove it from favorites.
If the car reports no support for actions next to a track, tapping the track
opens its menu directly. Choose **Ab hier Abspielen** to play from that track
through the rest of the list or **Abspielen** to play just that track.
Starting playback directly or from either menu uses Android Auto's standard
transition to the playback view. Opening the menu alone does not start playback.

Disconnecting Android Auto pauses playback on the phone. Remote speakers keep
playing. When you reconnect, Mashin shows the current title once Music Assistant
has restored the phone's queue, even if playback is paused. Connecting does not
start playback by itself; Android Auto's automatic music setting determines
whether it sends a Play command.

## Local Data

Application data lives in `%LOCALAPPDATA%/Mashin` on Windows and
`Android/data/com.joie96.mashin/files` on Android. Cached images and library
information are cleared on the first launch after an app update. Your settings
are kept.

## FFmpeg

Mashin uses FFmpeg under LGPL-2.1-or-later. App packages include the corresponding
source and license notices; preserve these when redistributing.
