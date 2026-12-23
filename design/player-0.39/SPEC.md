# 0.39.0

Comes after 0.38.0. More items may be added before it starts.

## Progress bar like the lock screen (approved 23 Dec: "It feels perfect")

Today `ProgressScrubber.scrub` sets the position from where the finger is, so the song jumps to the touch.

| Moment | What happens |
|---|---|
| Touch | Nothing moves. Bar 7 to 12 pt in 0.2 s, times from 65% to full opacity in 0.15 s |
| Slide | Position = position at the touch + finger movement (1:1 with the bar's width), from anywhere on the bar, kept between 0 and the end |
| Tap | No seek at all |
| Let go after a slide | Seeks there, as now. Bar thin again in 0.2 s; the times fade back 0.3 s later, in 0.15 s |

- Measured from Nikola's lock-screen recording, 60 frames a second: 7 to 11.7 pt. The finger isn't visible there, so 1:1 is our choice, confirmed in the demo.
- Not copied: after letting go, the lock screen shows the old position for about half a second. `pendingSeek` already prevents that.
- If the song changes while the finger is down, the slide ends without a seek.
- The position rule goes into its own small type with logic tests: tap, slide both ways, both ends, unknown length.
- Demo (local): `build/mockups/progress-bar-demo.html`.

## Proposed, not approved yet

- Sharp covers for videos (1280x720, else the next best size; check the HTTP status), black film bars cut off, also for saved songs.
- Long names scroll in the player, in the header above lyrics and queue, and in the mini player. Not in lists. The soft edge on the left is gone before the name comes back. Demo (local): `build/mockups/covers-and-names-demo.html`.
- Grey cover after a recent search: cause still being looked for.
