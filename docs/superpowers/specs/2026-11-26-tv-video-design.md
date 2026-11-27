# Sapoche on TV: a video app for Android TV and Google TV

Date: 2026-11-26. Status: draft for approval.

## Why

The owner wants to watch YouTube on their TV without ads, in an app that feels like YouTube's own TV app: sit on the
couch, see their real YouTube home page, subscriptions and history, pick a video with the remote and watch it full screen.
Sapoche already fetches YouTube streams itself (so no ads are ever loaded), already plays music videos up to 4K, and already
starts from the Android TV home screen. What it lacks is a screen made for a TV and a remote, and everything that is
YouTube rather than YouTube Music: videos of any kind, channels, and the owner's account.

## What was decided (by the owner)

- **Device:** Android TV / Google TV (Chromecast with Google TV, Shield, Mi Box, Sony, TCL…). Not Samsung Tizen or LG webOS.
- **Phones and tablets do not change.** When the app runs on a TV it opens a new video-first interface; on a phone or
  tablet it is the music app it is today. Both share the native playback and stream code.
- **Sign in with the owner's Google account** to see their real YouTube home page, subscriptions and watch history.
- **Write back to the account:** what is watched on the TV goes into the YouTube watch history (with resume points), and
  likes, subscribe / unsubscribe and Save to Watch later change the real account.
- **Sign-in by a code on the TV** (approach A below).
- **Look:** the layout and feel of YouTube's TV app; Sapoche's own name, logo and colours, never YouTube's branding.
- The owner accepts that this goes against YouTube's terms of service and that the account may be flagged or limited by
  YouTube for use from an unofficial app.

## Goals

1. On a TV, the app opens on a home screen of rows of video thumbnails, moved through with the remote's arrows.
2. Signed in, the rows are the owner's real YouTube home page; Subscriptions, History, Watch later and their playlists are
   one press away.
3. Any public YouTube video plays full screen, without ads, at the best quality the link and the TV allow, HDR included,
   with remote controls for play/pause, seeking, quality, speed and captions.
4. Watching on the TV updates the account's history and resume points; likes and subscriptions made on the TV are real.
5. Search by on-screen keyboard and, where the TV offers it, by voice.
6. Channel pages: the channel's videos and playlists, with Subscribe.
7. English and Vietnamese, like the rest of the app.

## Non-goals (for this version)

- Rooms, chat and the music features on the TV screen (the phone app keeps them).
- Samsung / LG TVs, Apple TV, Fire TV-specific work (Fire TV may work as Android, but is not a target).
- A vertical Shorts feed. Shorts appear as ordinary videos in rows when YouTube puts them there.
- Videos the anonymous stream client cannot play (decided by the owner): age-restricted, members-only, private videos in
  the owner's own playlists or Watch later, Premium-only. They appear in rows like any other; opening one says it cannot
  be played here. A signed-in stream path is a later step, if these turn out to be common.
- Live streams (*my call, override if wanted*): today `InnertubePlayer.parse` refuses live videos. Live videos are shown in
  rows like any other, and opening one says it cannot be played yet. Adding HLS live playback is a later step.
- More than one Google account on the TV at once (*my call*): one account, with Sign out; switching accounts is a later step.
- Comments in the TV player (*my call*): the phone has them; on a TV they are rarely read. Later, if wanted.
- Casting from a phone to the TV (the "Link with TV code" of YouTube). Later, if wanted.

## Anti-goals (would make this a failure even if it works)

- Ads, sponsored slots or tracking pixels being loaded or shown.
- Anything that makes the phone music app worse, slower, or different.
- Storing the Google sign-in in plain text, logging it, sending it anywhere but Google, or putting it in a backup.
- Using YouTube's name or logo as the app's own.
- A remote that gets "lost": a screen where no element has focus, or Back that leaves the app unexpectedly.

## Constraints

- Flutter UI (`app/lib`), Kotlin native side (`app/android/.../kotlin/app/sapoche`), plain Kotlin libraries for YouTube and
  sync (`native/core`, `native/sync`), as today. The TV interface is Android only; the iOS build must keep compiling (the
  Dart UI is shared with iOS, so TV code must not break it).
- The app already declares `android.software.leanback` (not required) and `LEANBACK_LAUNCHER` in `AndroidManifest.xml`.
- Streams come from the anonymous visionOS InnerTube client in `InnertubePlayer.kt`, which needs no sign-in and no
  proof-of-origin token. Playback stays anonymous; the account is used only for browsing and write-back.
- Video plays through the existing `PlaybackService` / ExoPlayer path with `VideoManifest` (one DASH manifest per video, so
  quality changes without reloading) and is drawn in Flutter through `videoSurface()`.
- The project's existing test style: parsers tested on recorded JSON fixtures (`native/core/src/test/resources`), Flutter
  widget tests against a fake backend, `flutter analyze` clean.
- TV hardware is modest (2 GB RAM, slow CPUs on cheap sticks): rows must load images lazily and keep frame times smooth.

## Approaches considered

**A. Sign in on the TV with a code, and talk to YouTube the way its TV app does. (Chosen.)**
The TV shows a short code; the owner enters it on Google's device page (`https://www.google.com/device`, checked 2026-11-27) on their phone or computer and approves. The
app keeps a refresh token and reads the same data YouTube's TV app reads (home, subscriptions, history, playlists, channel
pages, search, related videos), and sends the same write-backs (like, subscribe, watch later, watch-history reports).
Sign-in suits a remote; the token lasts for months; YouTube's TV answers are already shaped as rows. SmartTube, a
long-running open-source Android TV app, works this way and is the main reference. Cost: it is not an official API and it
uses the TV app's sign-in identity, so YouTube can change or block it; fixes then take days.

**B. Sign in on the phone, and pass the session to the TV by QR code.** Uses YouTube's web data (best documented). Rejected:
a web session is the whole Google account (Gmail, Drive), so a leak costs far more; Google rotates or cancels sessions that
appear on a new device, so sign-in would be needed often.

**Ruled out: the official YouTube Data API.** It is the only sanctioned route, but it has no home-page recommendations and
no watch history (both removed years ago), so it cannot do what the owner asked.

## Design

### 1. Knowing it is a TV

`MainActivity` / `SapocheBridge` reports at start whether the device is a TV (`UiModeManager.currentModeType ==
UI_MODE_TYPE_TELEVISION`, or the `android.software.leanback` feature). The Dart entry point then builds a `TvShell` instead
of `HomeShell`. A hidden setting (Settings > Advanced) can force either interface, for testing on an emulator or a tablet.

On a TV, start-up skips what only the music app needs: rooms, chat, stickers, room sync and the room-server
connection (*my call*). The TV runs the owner's own build, with the key from `sapoche.properties` built in, so the in-app
updater (`UpdateClient`, which reads new APKs through the room server with that key) keeps working and fixes reach the TV
like they reach the phone; the TV gets a simple update screen (version, what is new, Install) that works with the remote.
The public GitHub build without a key, which needs a setup QR code scanned by a camera, is not a target for the TV (*my
call*).

### 2. The account (native/core, new)

- **Device-code sign-in** against Google's OAuth device flow with the YouTube TV app's client: request a code, show it,
  poll until approved, keep the refresh token, refresh the access token when it expires, sign out (revoke and forget).
  The client id and secret are read at run time from YouTube's TV web app, as SmartTube does, rather than written into the
  code, so a change on YouTube's side does not need a new build (*builder may choose to cache the last good pair*).
- **Storage:** the refresh token is encrypted with a key in the Android Keystore, kept out of `LibraryBackup` and out of
  logs (`EventLog`, `CrashLog` must never print it).
- **Signed out** is a normal state: the TV still works for search, channels and playback. YouTube's signed-out TV home
  has no rows (checked 2026-11-26: it answers only "Make YouTube your own… sign in… or search", and the old Trending and
  Explore pages are gone), so Home then shows that message with Sign in and Search.

### 3. YouTube TV data (native/core, new `TvClient` + `TvParser`)

InnerTube requests as YouTube's TV client (`TVHTML5`), with the access token when signed in:

| Screen | Data |
|---|---|
| Home | the home browse, as shelves of videos (and its continuation for more rows) |
| Subscriptions | the subscriptions feed; the list of subscribed channels |
| Library | history, Watch later, liked videos, the owner's playlists |
| Channel | channel header (name, avatar, subscribers, subscribed?), its video and playlist shelves |
| Search | suggestions while typing, results with continuation |
| Player | the next/related answer: title, channel, views, date, description, like state, related videos, captions list |

`TvParser` turns the TV answers into plain models (`VideoCard`, `Shelf`, `ChannelInfo`, `VideoDetails`), tested on recorded
fixtures like `MusicParser`. Shelves are lazy: the next row and the rest of a row load as focus nears them.

### 4. Write-back (native/core)

- **Like / dislike / remove rating, subscribe / unsubscribe, add to / remove from Watch later**: InnerTube actions with the
  access token. The UI changes at once and rolls back with a message if YouTube refuses.
- **Watch history and resume points**: a signed-in `player` request (TV client) for the video gives its playback-tracking
  addresses; the app reports start, periodic watch time and the position, as YouTube's TV app does. The stream itself still
  comes from the anonymous client. If the signed-in player request fails, playback goes on and only the report is skipped
  (logged, never shown as an error).
- **Resume**: a video with a resume point (from the history or home answers) starts there, with "Start over" in the controls.

### 5. Playback (Android, mostly existing)

- **Native video surface (decided by the owner).** On the TV, video is drawn on Android's own `SurfaceView` (ExoPlayer
  renders to it directly), not through the Flutter texture of `videoSurface()`, with the Flutter controls laid over it
  (decided while planning: a native player activity whose overlay controls are native Android views, as HDR through a
  Flutter platform view or a transparent Flutter layer is unreliable; the browsing screens stay in Flutter). This gives HDR (HDR10, HLG, and VP9.2 / AV1 HDR where the TV decodes them) and
  smooth 4K on weak sticks. `VideoPicker` gets a TV mode that offers HDR streams when the display reports HDR support
  (`Display.getHdrCapabilities`) and caps height at what the display and the decoder support; the phone's picking is
  unchanged.
- The TV plays a video as a single item of its own, not as a song in the music queue: a `TvPlayback` entry on
  `SapocheBridge` that reuses `PlaybackService`, `ExoPlayerPort`, `VideoManifest` and `VideoPicker` with video on, and
  does not touch the music queue, rooms, scrobbling or listening history (`ListenHistory`, `Taste`).
- Long videos (hours) must work: check `StreamCache` / `ChunkedDataSource` and downloads assumptions sized for songs.
- **Captions (new):** the caption tracks from the player answer, shown with ExoPlayer's text output; a choice in the player
  menu (off, the video's languages, auto-generated). The choice is remembered.
- **Up next:** when a video ends, the first related video plays after a short countdown that the remote can cancel.

### 6. The TV interface (Flutter, new folder `app/lib/tv/`)

```
┌────┬──────────────────────────────────────────────┐
│ ⌂  │  Recommended                                 │
│ 🔍 │  [▓▓▓▓▓▓] [▓▓▓▓▓▓] [▓▓▓▓▓▓] [▓▓▓▓▓▓] [▓▓▓ →   │
│ ▤  │  title     title     title     title         │
│ 👤 │  Subscriptions                               │
│ ⚙  │  [▓▓▓▓▓▓] [▓▓▓▓▓▓] [▓▓▓▓▓▓] [▓▓▓▓▓▓] [▓▓▓ →   │
└────┴──────────────────────────────────────────────┘
```

- **Side menu**: Home, Search, Subscriptions, Library, Account / Settings. Left from the first card opens it; it narrows to
  icons when focus leaves it.
- **Rows**: ↑↓ between rows, ←→ along a row; the focused card grows and is outlined in the accent colour; the row scrolls
  so the focused card stays in view. A card shows thumbnail, duration, a red resume bar, title, channel, views and age.
- **Player**: full screen. OK pauses / plays; ←→ seeks 10 s (held: faster); ↓ shows the progress bar and buttons (like,
  subscribe, Watch later, captions, quality, speed, Start over); a further ↓ shows the related row. Back hides controls,
  then leaves the player. Media keys on the remote work.
- **Channel page**: header with Subscribe, then rows.
- **Search**: an on-screen keyboard grid with suggestions beside it; a microphone button uses Android's speech recognizer
  where the TV has one.
- **Sign-in screen**: the code in large type, the address to visit, and a QR code that opens that address on a phone; it
  waits and moves on by itself when approved.
- Focus is never lost: every screen sets an initial focus, and Back always goes one level up, then to Home, then asks
  before leaving the app.
- Strings in `strings.dart`, English and Vietnamese. Theme: Sapoche's dark theme and the owner's accent colour.

### 7. Testing

- `TvParser`: recorded fixtures for every screen in the table, signed in and signed out. The repository is public, so
  signed-in fixtures are scrubbed before they are committed (*my call*): the owner's name, email, avatar, channel ids,
  history, playlists and tokens are replaced with made-up values, and a test fails if a fixture holds anything that looks
  like a token, an email address or the owner's channel id. Raw recordings stay outside the repository. Signed-out answers are scrubbed too: YouTube's TV search answer embeds
  pre-fetched stream addresses that carry the requester's IP address.
- Account: the device flow and token refresh against a fake HTTP transport; the token is never printed.
- Flutter: widget tests for D-pad movement (no focus loss, Back behaviour) against a fake backend.
- By hand: an Android TV emulator (API 34, 1080p) and the owner's own TV; the phone app unchanged (`flutter test`, the
  existing suites still pass).

## Risks

- YouTube changes the TV answers or blocks the TV sign-in client: the parser and the sign-in are isolated in `native/core`
  so a fix is one place; signed-out browsing and playback keep working without the account.
- The account is flagged for unofficial use (accepted by the owner). Write-back reports keep to the rate YouTube's TV app
  uses, no faster.
- The anonymous stream client is retired by YouTube: this already affects the music app and is handled there.

## Phases

1. Watch without an account: TV detection and screens, search, channels, the native HDR player, settings and updates.
2. Sign-in by code, and the account's Home, Subscriptions and Library.
3. Write-back: history and resume points, likes, subscriptions, Watch later.

Each phase has its own plan in `docs/superpowers/plans/` and leaves the app releasable.

## Left to the builder

- How the Kotlin side is split into classes and how Dart talks to it (new channel methods on `SapocheBridge`, following the
  existing pattern), how rows are cached, image loading, animation details, exact focus visuals.
- Order of work, as long as each step leaves the phone app working and releasable.
