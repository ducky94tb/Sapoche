# YouTube mode for phones, with a swipe-driven player

Date: 2026-11-29. Status: approved by the owner in conversation ("chế độ riêng, mở app là thấy YouTube"; "làm cả bộ").
The owner is away until it is all done; calls marked *(builder's call)* were made without them.

## Why

The TV interface already gives an ad-free YouTube (Home, Search, Subscriptions, Library, channels, sign-in by code). The
owner wants the same on a phone, laid out the way YouTube's phone app is, as a mode of its own: when chosen, the app
opens straight on YouTube. Its player is driven by swipes as well as taps.

## Decided with the owner

- A separate mode: opening the app shows YouTube. The music app stays; the mode is switched in Settings.
- The whole gesture set:
  - Upright: swipe the video down to shrink it to a mini player at the bottom that keeps playing while browsing; swipe
    up (or tap) on the mini player to open it again; swipe the mini player sideways to close it. Swipe the video up for
    full screen.
  - Full screen (landscape): vertical swipe on the left half sets brightness, on the right half volume; horizontal swipe
    seeks, showing the target time, applied on release; swipe down leaves full screen.
  - Double tap on the left / right side seeks −10 s / +10 s, further taps in a row add 10 s each (as on the TV); double
    tap in the middle pauses / plays. One tap shows or hides the controls.

## Approaches

1. **A Flutter screen around a native player drawing into a Flutter texture** (chosen). The video is an ExoPlayer on
   the Android side, built from the same parts as the TV player (stream cache, DASH manifest, picture selector), drawing
   into a `SurfaceProducer` texture as the music player's video already does. Flutter owns everything around it: the
   page, the mini player, the gestures. The only way to have a mini player over Flutter pages.
2. Reuse the TV's `TvPlayerActivity` for phones. Cheapest, but an activity cannot shrink to a mini player over the app;
   rejected.
3. Flutter's `video_player` plugin. It cannot read the app's `sapoche:` stream addresses and DASH manifests; rejected.

## Design

- **Mode.** `InterfaceMode.youtube`, Android only (the YouTube side is Kotlin). `main.dart` starts `TubeApp` for it.
  The choice appears in the phone app's Settings, the TV's Settings and the YouTube mode's own Settings; changing it
  reopens the app on the new interface (as Phone ↔ TV does).
- **Data.** The TV's `TvBackend` (channel `app.sapoche/tv`) as it is, plus `watch(videoId)`: title, channel, date and
  the related rows, for the watch page.
- **Pages** (`lib/tube/`): a bottom bar with Home, Subscriptions and You; Search from the top bar's search icon.
  - Home and search results: a vertical feed of full-width video cards; rows of shorts, channels or playlists stay as
    horizontal rows. The next page loads near the end.
  - Subscriptions: the channels as a strip of round avatars on top (red dot for new videos), the feed below.
  - You: the account (Sign in with a code shown on the phone, with buttons to copy it and open the sign-in page),
    the Library rows (history, watch later, liked, playlists) and Settings (interface, video quality ceiling).
  - Channel and playlist pages as on the TV, laid out for a phone.
- **Player.** Kotlin `TubePlayer` behind the channel `app.sapoche/tube` (methods) and `app.sapoche/tube/events`
  (state: playing, buffering, position, duration, size, ended, error). One player for the mode; the texture lives as
  long as the player. A video YouTube refuses (made for kids) opens the TV's embedded YouTube player (`TvEmbedActivity`)
  full screen instead. Brightness is the window's; volume the media stream's. Playback pauses when the app goes to the
  background and pauses the music player when it starts.
- **Watch sheet.** Over the whole shell; its expansion (0 = mini, 1 = page) follows the finger and settles by distance
  and speed. Back: full screen → page → mini → the pages' own back.
- **Gesture rules in pure Dart** (`tube_gestures.dart`), unit-tested: what a drag is (by where it starts and its first
  direction past the touch slop), and how far a drag moves the time, volume or brightness. The double-tap streak follows
  the TV's `TvTaps` rules.

## Not done *(builder's call)*

Captions, a quality menu in the player, playback speed, background audio, picture-in-picture, comments, Shorts as a
vertical swiper (shorts play in the same player), iOS.
