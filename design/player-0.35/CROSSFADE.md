# Crossfade: plan

Status: go-ahead from Nikola on 22 Dec 2026 for the test build (0.37.0). 0.37.1 needs a mockup and its own go-ahead.

Goal: near the end of a song it fades out while the next one fades in. With Crossfade off, playback stays exactly as in 0.36.0.

## What you would notice
| Moment | Behaviour |
|---|---|
| Song ends by itself | Fades over 6 s. Title, cover, progress and lock screen change when the fade starts, so the progress bar never reaches the end of the old song |
| Next, Previous, tapping a song | Instant, as now. During a fade, the old song stops at once |
| Seeking during a fade | Moves the new song; the old one stops |
| Pause, phone call, headphones out during a fade | Everything stops. Play goes on with the new song alone |
| Next song not ready in time (slow network) | No fade: the song plays to its end and the next one follows, as now |

**No fade at all:**
- Repeat one, or Repeat all with one song; last song of the queue
- Sleep timer "End of track"
- Songs under 30 s, or without a known length
- Sound going to AirPlay (see Risks)

## How it works
Today one `AVQueuePlayer` holds the current song and the prepared next one. That stays. A second player exists only around a fade.

1. **Up to 10 s before the fade:** the second player gets its own copy of the next song, made from the link we already have. No new link is requested. The normal copy stays queued in the first player as the safety net.
2. **At length minus 6 s:** if the second player is ready, it becomes `player` and starts. The first one becomes the "tail": it loses its queued copy, and only fades out and empties itself. If the second player isn't ready, it is thrown away and nothing else changes.
3. **After the switch:** all existing code (lock screen, history, lyrics, retries, saving songs, links ahead) keeps talking to one `player`. It never needs to know about the tail.

Details for the build:
- **Volume in small steps, no `AVAudioMix`.** Apple's documentation says audio mixes don't support HTTP Live Streaming, and direct links play through an HLS playlist (`PieceAssets`). The sleep timer's fade already works in steps.
- **Curve:** equal power (cosine / sine), so the middle doesn't sound quieter.
- **One place sets the volume:** fade curve times sleep timer fade. Today the sleep timer writes `player.volume` itself and would fight with the crossfade.
- **Switch before `play()`:** `observePlayer()` delivers the play status before the current item. Switching to a player that already runs would leave the state stuck on "buffering".
- **The tail's item is unregistered** at the switch, after its end is logged, so its end or failure can't move the queue.
- **The second player's item is registered only at the switch.** If it fails earlier it is dropped quietly; the queued copy has the normal recovery.
- **Drop the second player** when the queue order, repeat, shuffle, sleep timer, setting or audio output changes before the fade, and on pause and on a reset of iOS's audio system.
- `tidySavedSongs` must count the tail's song as in use.
- Pure rules (when to fade, when to prepare, the curve) go to `Sources/QueueLogic/CrossfadeRules.swift`, with tests on Ubuntu.

## Risks
| Risk | Answer |
|---|---|
| iOS doesn't start the second player with the screen locked | The main thing the test build checks. If it fails, we stop |
| AirPlay 2 | A developer reported sound stopping with two players on AirPlay 2 speakers (Apple's forum, 2018, no answer from Apple). Off there from the start |
| The new song stalls in the middle of a fade | The old song still fades out, then there is a short silence. The existing recovery takes over |
| More data | The start of each next song loads twice |
| Song change gets worse in general | Only with Crossfade on. Off never creates a second player |

## Builds
**0.37.0, test build.** The engine and its tests, with a switch on the debug screen only. No button yet. Every fade writes its times to the debug log.

Nikola tests:
1. Five songs in a row with the screen locked
2. The sound of the fade itself, with headphones and the speaker
3. Pause, Next, Previous and seeking during a fade
4. A call or alarm during a fade
5. The sleep timer running out near a song change
6. An album in order
7. Crossfade off: everything as before

**Stop rule:** if locked-screen fades aren't reliable after one fix, the engine comes out again and the queue keeps three buttons.

**0.37.1:** the queue bug, fades inside albums, the smooth song change. The switch stays on the debug screen.

**0.38.0, finished.** First a mockup of both parts, then the build:
- Fourth button in the queue. All four become 77.7 wide with the same gap of 13.7. Icon 19.6 wide, our own drawing: a light falling line and a strong rising one.
- Settings opens with three rows and no switches: Playback ("Autoplay, crossfade"), Appearance, Storage. The new Playback page holds Autoplay and Crossfade, each in its own box with a line of text below: "Similar songs when your music ends." and "Songs fade into each other. Not over AirPlay."
- Crossfade on: a Length row opens in the same box, slider 1 to 12 s as in Apple Music. The queue button is the same switch. Default: off, 6 s.
- Switches are in the accent colour instead of green, and so is the slider. Same for every switch added later.
- The grey accent becomes #A0A0A5 everywhere instead of #E0E0E0, which looked like white (Nikola, 23 Dec). A saved #E0E0E0, also from a backup, becomes the new grey by itself.
- The rainbow circle in Appearance (own colour) doesn't work (Nikola, 23 Dec); go-ahead "Add it":
  - Cause, proven in the simulator (CI run 51212900922): the real `ColorPicker` lies over the drawn wheel at opacity 0.02, and iOS gives it no touches; they go to the page behind it. At full opacity the same picker opens.
  - First try: a normal button that presents `UIColorPickerViewController` itself. That sheet was full height, so it hid the page.
  - New: Apple's `ColorPicker` stays fully opaque and takes the tap; our circle is drawn over it and lets taps through. It opens the same half-height sheet as other apps, and the accent changes while choosing.
  - Known limit, iOS's own: the sheet runs in a separate iOS process. If that needs more than about 3 s to start, the sheet doesn't show and the tap does nothing. On freshly started simulators (CI run 51235118996) this happened five times out of five: our own call, our own call that keeps the sheet, and Apple's control three times. A second tap wasn't tested there. With the process already running it takes 0.2 to 0.4 s. If it ever happens on the phone: start the process when Appearance opens.
  - The chosen colour shows in the middle of the wheel (18 wide, 2 dark ring around it). It is remembered: after a swatch, the sheet opens on the last own colour.
  - Very dark and very light own colours are nudged just enough to stay readable on black and next to white; the hue stays. All others stay exactly as picked. The rule goes into `AccentHex`, with tests.
  - Mockup: `build/mockups/custom-colour.png`.
- App icon picker: both icons stay, and so does iOS's pop-up "You have changed the icon" (Nikola, 23 Dec: "Keep both icons"). Since iOS 26.1 the private `_setAlternateIconName:completionHandler:` no longer hides it ([app-icon #69](https://github.com/capacitor-community/app-icon/issues/69), [expo-dynamic-app-icon #15](https://github.com/howincodes/expo-dynamic-app-icon/issues/15)). Remove `changeSilently` from `AppIcon.swift`; only the official call stays, and only when the icon really changes.
- Mockup: `build/mockups/crossfade-demo.html`. **Approved by Nikola on 23 Dec**; build it after the test of 0.37.1 b91.

## Not checked
- Whether Apple's Crossfade also skips the fade inside albums. Apple's Mac guide says so only for AutoMix.
- When Apple Music changes the title during a crossfade.

## Agreed
Two builds; title and cover change when the fade starts.

**After the test of 0.37.0 b90 (Nikola, 22 Dec): "everything works".** The fade also plays between songs of one album in order: "everywhere should be crossfade". For the finished version, Now Playing changes smoothly from one song to the next instead of at once: "Quick" in `build/mockups/song-change-demo.html` (cover blends in 0.6 s, name out 0.18 s and in 0.32 s, progress bar glides 0.45 s).

## Sources
- [Apple: turn AutoMix or Crossfade on or off](https://support.apple.com/en-gb/105067): where the setting is; 1 to 12 s comes from the description of its screenshot.
- [Apple: Music guide for Mac](https://support.apple.com/guide/music/muse5e9ec085/mac): albums play without transitions in AutoMix.
- [Apple: AVPlayerItem.audioMix](https://developer.apple.com/documentation/avfoundation/avplayeritem/audiomix): no HLS. Read through a search result; the page itself didn't load.
- [Apple developer forum 107836](https://developer.apple.com/forums/thread/107836): two players and AirPlay 2.

## Queue rows slide over each other at the bottom (found 23 Dec in b91; approved for 0.38.0 on 23 Dec)

- Measured in Nikola's recording, about 640 frames: a row is in its place until its lower edge reaches the home bar's area (y 840). From there it is drawn too high, up to 17 pt at the bottom of the screen: half of that area's 34 pt. It drops into place while it scrolls up, so it lies over the row above it first.
- Cause: 0.37.1 (`59d1302`) gave the cells a fixed height, which stopped the endless measuring. The SwiftUI content inside still gets the home bar's 34 pt added, is then taller than its cell, and iOS centres it, so it moves up by half. `fromCellTop()` was meant to prevent that and doesn't.
- Fix: the row's content no longer takes the home bar's area into account and stays at the cell's top. The fixed height stays (it fixed the lag and the crash).
- **Done, checked in the simulator (CI run 51212900922, 23 Dec).** Old: the rows leave their place from y 810 on, up to 17.3 pt too high, the same as in the recording. Four fixes were tried side by side and all four keep every row in place to the screen's edge (largest difference 0.4 pt, the same as higher up). Built: the simplest, `Color.clear` with the row as its overlay (`fromCellTop()`).
- Test in the simulator, before and after, with the same measurement: every row within 0.5 pt of its place down to the screen's edge, and the fast-scroll test from 0.37.1 still passes.
