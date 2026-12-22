# Player, queue and icons: locked design (approved by Nikola, 22 Dec 2026)

Nothing here is built yet. This file is enough to build from in a new chat. Read `PLAN.md` first (rules, build steps), then this.
All positions are points on a 402 x 874 screen, from the top left. "Centre" means the icon's centre.
The app is English only. Background, big cover and progress bar stay as they are unless a line below says otherwise.

**The demo is the reference for look and motion:** `build/mockups/lyrics-queue-motion-demo.html` (on the laptop only, git-ignored; it holds tracings of Apple's icons, so it is not in this public repo). Open it in a browser; "Slow motion" is 5x slower. If it is missing, the numbers here are complete.
Other pictures in the same folder: `player-clean-top.png` (A), `player-star-dots.png`, `queue-apple-copy.png`, `accent-colours.png`, `icons-status.png`.

## Builds, in this order
Nikola tests each one on the phone before the next starts.
1. **0.35.0:** new player, Apple's icons, the star, blue accent, new Lyrics movement. The Queue page keeps today's sheet.
2. **0.36.0:** queue inside the player, same movement; Shuffle, Repeat, AutoPlay; sleep timer in the three dots menu.
3. **0.37.0:** Crossfade and its button. Not before: a button that does nothing must not ship.

## 0.35.0

### Player layout
| Item | Place | Notes |
|---|---|---|
| Line at the top | 61 x 4.5, centre (201, 62), white 45% | tap closes the player; swipe down stays |
| Song title | x 25, top 576, 28 semibold, line 34 | as today, but only 250 wide so it ends before the star |
| Artist | x 25, top 612, 16, line 22 | highlight colour, 80% |
| Star | centre (302.8, 606), 23.2 wide | no circle |
| Three dots | centre (352.6, 606), 19.2 wide | no glass circle; same menu as today |
| Progress bar, times | unchanged (y 654, 670) | fill and times in the highlight colour |
| Previous / Next | centre x 91.5 / 310.5, y 738, 40.5 wide | |
| Pause / Play | centre (201, 738) 30.5 x 41 / (203, 738) 35 wide | |
| Lyrics / Device / Queue | centre x 83.7 / 201 / 318, y 820, widths 23 / 20.9 / 20.7 | 85% opacity |

- **Removed from the player:** close button, context title ("Recent searches"), Shuffle, Repeat. Shuffle and Repeat stay on the Queue page and the pages' Shuffle buttons.
- Touch areas at least 44 x 44.
- **Closing with lyrics open:** today swipe down is off there and the close button is the way out. That button goes, so the line (tap) and a swipe on the header (above y 170) must close the player. Test this.
- Keep: zoom opening from the mini player, the dimmed Lyrics button when a song has no lyrics, "Try again" on errors, the loading signs, the Device button's picker overlay.

### Icons (SF Symbols, by name)
| Use | Symbol |
|---|---|
| Previous, Play, Pause, Next (everywhere in the app, mini player too) | `backward.fill`, `play.fill`, `pause.fill`, `forward.fill` |
| Lyrics | `quote.bubble` |
| Device | `airplayaudio` (newer systems may call it `airplay.audio`: check) |
| Queue | `list.bullet` |
| Star | `star`, liked `star.fill` |
| Three dots | `ellipsis` |

- Size them by drawn width, not by font size: the widths above are the drawn glyphs.
- SF Symbols can't be drawn on the Linux laptop. **Before the build, add a check on the Mac runner that every symbol name exists** (a wrong name shows nothing, without an error).
- Tracings as a fallback: `build/mockups/traced/` (laptop only).

### The star
- Replaces the plus / tick for liking (player, Search, song rows) and the heart (menus, Liked Songs cover, the artist page's liked row).
- In the player: white, filled when liked. Elsewhere: filled in the accent colour.
- Plus and tick stay for adding to playlists and for saving albums and playlists.

### Colours
- **App accent default: iOS's own blue** (`.systemBlue`, dark). It was #7FA8E0. Apple Music itself is blue since iOS 27.2.
- The colour picker in Settings stays. Someone who picked a colour keeps it; without a choice the new default applies. The first swatch becomes the blue; #7FA8E0 stays available. `AccentHex.defaultHex` says "never change" and a test checks it: this decision replaces both.
- **In the player there is no accent.** Icons and star are white. Highlights (artist name, progress fill, times, lit buttons) use one bright colour from the cover: the hue of the cover's main colour, light and clear enough to read on the dark background. Examples: indigo cover #C3BCFF, red cover #FF93C4, green cover #A4E6C4. Icons on a lit button use a very dark shade of the same hue (#1D1A45, #4A0F2C, #0C332C). Grey covers: near white. Source: `CoverPalette`. Changes with the song, 0.35 s.

### Lyrics movement (measured from Nikola's recording, 2 openings and 2 closings)
The name, artist, star and three dots are **one piece** that slides. Never fade one title out and another in.

| | Closed | Open |
|---|---|---|
| Title | (25, 576), size 28 | (111, 103), scaled to 17 (x 0.607 from its top left) |
| Artist | 36 below the title's top | 21 below the title's top |
| Star, dots | centre y 606 | centre y 123 (same x) |

- **Slide, both ways:** `.spring(response: 0.32, dampingFraction: 0.95)`. Fit error under 1.5% of the way.
- **Small cover:** (25, 86.5), 73 x 73, radius 8. Fades in and out **in place**, 0.3 s ease in-out. No growing, no flying.
- **Big cover:** blurs and darkens in 0.12 s when opening, clears in 0.3 s ease in-out when closing. Blur is stronger than today's 18 (the demo uses 60 px and brightness 0.6) so a bright spot doesn't glow behind text.
- **Lyrics:** opening: wait 0.13 s, then fade in over 0.2 s. Closing: fade out first, 0.13 s.
- **Progress bar and buttons don't move.** The Lyrics button gets a filled circle (39, highlight colour, dark icon), 0.2 s.
- Replaces the `0.45 s ease` and the second title in `lyricsHeader`. The lyrics themselves (`LyricsPanel`: word timing, full screen, dots) stay; check that the first lines clear the new header, which is 33 higher.
- The reopen case (player opened while lyrics were left open) uses the same movement.
- Long titles: cut with "…". Keep one fixed width (250) in both places, so the text isn't cut differently while it moves. Reduce Motion: fades only.

### Play and Pause (measured from Apple Music)
- The old icon shrinks to 0.35 and fades in 0.13 s; the new one starts at 0.35 and springs up: `.spring(response: 0.46, dampingFraction: 0.6)`.
- A soft white circle (68, 15%) flashes behind it for 0.4 s. The same circle behind Previous and Next, which dip to 0.8 and back.
- The star pops with the same spring.
- **Not used:** Apple's shrinking cover on pause. Vela keeps its big cover.

### To test on the phone
Every button, closing by line and swipe (with and without lyrics), lyrics open / close quickly several times, long titles, white covers, errors and loading, star in every list, accent on a phone with and without a chosen colour.

## 0.36.0: queue inside the player
Opens in place like Lyrics, with the same header and the same movement. No sheet any more.

| Item | Place |
|---|---|
| Buttons | y 175, 38.8 high, x 25 to 377, gap 13.7, fully rounded; Shuffle, Repeat, AutoPlay share the width until Crossfade exists |
| Off / on | white 10% with white icon / highlight colour with dark icon; 0.35 s, pressed 0.94 |
| Icon widths | Shuffle 19.9, Repeat 19, AutoPlay 22.1, Crossfade 19.6 |
| "Queue" and "Clear" | 17 semibold / 17 regular in the highlight colour; line centre y 247 |
| Rows | first cover top 276, step 57.6, cover 49 with radius 4, title 17, artist 14 in the highlight colour at 60% |
| Drag handle | 22 x 13, right edge 31 from the screen's edge, 40% |

- Symbols: `shuffle`, `repeat` (`repeat.1` for one song), `infinity`. Repeat keeps its three settings.
- The list fades out over the last 40 above the progress bar. No "Playing ..." line.
- **One list, no labels** (Nikola, 22 Dec): no "Add Songs to Queue" row, no "AutoPlay / Similar music will keep playing" line. AutoPlay fills the list; Add to Queue puts songs above, after those added earlier.
- **AutoPlay** is the same switch as Settings > Autoplay. Off: its songs leave the list. It also goes on after playlists and albums: similar songs come in once fewer than 5 of the list's own songs are left. Not with Repeat all.
- **Clear** removes every song still to come, AutoPlay's too; the playing song goes on. With AutoPlay on, other similar songs fill the list again. No question, no undo; 25% when there is nothing to clear.
- **Scrolling down** slides the progress bar and all player buttons 85 down and out in 0.18 s, and the list grows to the bottom. **Scrolling up**, or reaching the top, brings them back in 0.3 s (ease out).
- **Dragging:** the row lifts across the full width (white 9%, soft shadow), the others move aside with a spring of about 0.35 s. Swipe to remove stays.
- **Lyrics to Queue and back:** the header stays still, only the part below changes.
- **Sleep timer** moves to the player's three dots menu.

## 0.37.0: Crossfade
- Apple's icon: a light line falling and a strong line rising, crossed. No SF Symbol known, so a drawn shape: `build/mockups/traced/btn-crossfade.svg`.
- Vela plays through one `AVQueuePlayer`; a crossfade needs two songs at once. It touches the start and link code, so it is a build of its own with its own plan.

## Sources
- Apple's iPhone guide (player controls, queue): positions and icons.
- Recordings of Apple Music: play / pause and scrolling the queue. From before iOS 27.2, small details may differ.
- Nikola's screen recording of 22 Dec: the Lyrics movement. Not in the repo.
- Claude's own guesses: the star's pop, Previous / Next, switching between Lyrics and Queue.
