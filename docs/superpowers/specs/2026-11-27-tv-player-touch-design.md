# TV player: touch controls and a Next button

Date: 2026-11-27. Status: approved by the owner (small change).

## Why

The TV player (`TvPlayerActivity`) is driven only by the remote. On the emulator, a phone, a touch TV or with a mouse,
touching the picture does nothing, and there is no on-screen way to go to the next video. The owner wants the player
usable by touch as well, without changing anything the remote does.

## Decided

- **One tap on the picture** shows or hides the controls (like ↓ / Back); in the Quality, Speed or Captions menu it closes
  the menu. The controls still hide by themselves after 4 s.
- **Double tap on the left or right third** seeks −10 s / +10 s; further taps on the same side within 0.7 s each add
  another 10 s, and a short "−10 s" / "+20 s" label shows on that side. **Double tap in the middle** pauses / plays.
- **Tap or drag on the progress bar** moves to that point of the video.
- **A "Next" button** ("Tiếp theo") in the button row plays the first related video, like the remote's Next key.
- Not done: swipe for volume or brightness, pinch to zoom.

## Approaches

Android's `GestureDetector` was considered for taps; it cannot express the "keep tapping to add 10 s" streak, so the tap
logic is a small pure class in `native/core` (`TvTaps`: which side, single vs double, the streak), unit-tested like
`TvRemote`, and the activity only turns touches into calls to it.

## Left to the builder

Exact label styling and position; the time window for a double tap (Android's double-tap timeout, about 300 ms).
