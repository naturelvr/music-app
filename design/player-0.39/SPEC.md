# 0.39.0

Comes after 0.38.0. Everything below is approved and built (b93, 23 Dec); what was checked is in `HISTORY.md`.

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

## One picture into the queue and lyrics (approved 23 Dec: "add it like that")

Today there are two pictures: `coverView` (big) and `smallCover`, which fades in place over 0.3 s. While the queue closes, the small square is still visible on top of the big picture. This replaces the fade that was copied from Apple's recording in 0.35.0.

- One picture moves between the big cover (0, 0, 402x540, square corners, faded bottom edge) and the header square (25, 86.5, 73x73, radius 8). The picture always fills its frame, cropped, never stretched.
- Spring, damping 0.95: response 0.25 when opening, 0.40 when closing. Name, artist, star and dots keep theirs (0.32), so they follow the picture up and lead it down.
- With p from 0 (big) to 1 (square): corner radius reaches 8 at p 0.625; the faded bottom edge is solid from p 0.45; the blurred background lies behind the picture and is fully there from p 0.35.
- A tap half-way turns it around from where it is, with its speed. Same for lyrics. Lyrics to queue and back: the square stays still.
- Reduce Motion: the fade as today.
- Check in the simulator before the build is sent: no dropped frames while it moves, and a song change during the movement.
- Demo (local): `build/mockups/queue-picture-demo.html`.

## Covers and names (approved 23 Dec)

- Sharp covers for videos (1280x720, else the next best size; check the HTTP status), black film bars cut off, also for saved songs.
- Long names scroll in the player, in the header above lyrics and queue, and in the mini player. Not in lists. The soft edge on the left is gone before the name comes back. Demo (local): `build/mockups/covers-and-names-demo.html`.
- Grey cover after a recent search. Not reproduced: in the simulator (run 51204419154, 23 Dec) 9 of 9 recent searches after a playlist song showed the cover in the mini player and the player, with no failed or cancelled load. Two weak points found:
  - The player starts without a picture every time it opens and shows the grey-blue fallback until the large one is there: 0.3 to 2.4 s in the simulator, longer on a slow connection.
  - If that load fails, the player stays grey until it is opened again or the song changes: `loadCover()` doesn't try again.
  - Fix: show the small picture that the list or the mini player already has at once, blend to the sharp one, and try again after a failed load. A cancelled load never clears a newer picture (`CoverArt`, `ArtworkView`, `WideArtwork`).

## Smooth progress bar (approved 23 Dec)

- Cause: `ProgressScrubber` redraws every 0.5 s, so the bar moves about 0.7 pt (2 pixels) at a time.
- The fill moves with every frame while music plays and the player is on screen. Paused, loading or in the background: it stands still and nothing redraws. Low Power Mode: as today, twice a second.
- Only the fill redraws that often; the times keep their own slow clock.
- Check in the simulator: processor use with the player open, before and after.

## No taps through the controls (approved 23 Dec, with a lower line)

- Cause: the lyrics reach the bottom of the screen; `LyricsPanel`'s mask only hides them and doesn't stop touches. Between the buttons a tap lands on a hidden word and the song jumps there.
- Where the line is (approved 23 Dec; 600 was too high): taps on lyrics work down to y 636, where the progress bar's touch area starts. The lyrics are visible down to 648 instead of 600 (`Mask.bottomShown`), like the queue, so no invisible line can be tapped. Demo (local): `build/mockups/lyrics-line-demo.html`.
- While the controls show, everything below that line belongs to them. A tap between the buttons does nothing, except that the controls stay for another 4 s.
- With the controls hidden (full-screen lyrics) everything works as today.
- The queue already does this (`QueueListContainer.point(inside:)`): nothing to change there.
- Swiping down to close the player still works from there.
- Demo of both (local): `build/mockups/smooth-bar-demo.html`.
