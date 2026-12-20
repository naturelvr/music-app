# Music app: spec and build plan (phases 0 and 1)

Name is not decided. Working repo name: `music-app` (confirm with Nikola).
GitHub: `naturelvr`. Spec approved by Nikola on 2026-12-14.

## Status and handoff (2026-12-20, Phase 4 build 6 planned, 0.17.0)
A new chat should be able to continue from this file alone. Read this section, then the rules below.

**Where we are (20 Dec).** Build 5B (0.16.0 b43) is tested by Nikola (20 Dec): all 10 phone-checklist items passed, the find-bar jump is gone. **Cleanup 0.16.1 built as b45 (see "Cleanup 0.16.1" below), waiting for Nikola's phone test.** After that: **Build 6, 0.17.0 = finish Phase 4** (Nikola, 20 Dec): waiting for Nikola's boards under `design/build6/`; no code before they arrive and the scope is confirmed. Details: "Phase 4, build 6" below. The Phase 1 open items stay open and don't block it.

**Earlier (17 Dec).** Phase 3 (the queue: engine, Queue sheet, sleep timer, DragSheet; built as 0.13.0-0.14.3, called "Phase 2, queue Build A/B" below) is done and tested by Nikola on b38 (0.14.3). Phase 4 (real playlists, "build 5") is split in two (Nikola, 17 Dec):
- **Build 5A, 0.15.0: built, tested by Nikola on b41 (bugs fixed in 5B).** AppAccent (one accent source), PlaylistLogic + tests, playlist store, Library "+" -> Create sheet, playlist pages (empty and with songs), Recommended songs with Refresh and add (Flows 1-3), debug Playlists + accent sections. Details: "Phase 4, build 5A" below.
- **Build 5B, 0.16.0: built as b43 (`MusicApp-0.16.0-b43.ipa`), tested by Nikola 20 Dec (all 10 checklist items passed).** Find bar fix (overlay outside the scroll, pure collapse, pinned while focused/filtering), scroll-driven collage/header, Liked page without mood chips and Add songs, playlist page without chips, new playlist "..." menu (PlaylistMenuNew), Add sheet + Find, song row "..." card, playlist picker, Now Playing "..." popover. Details: "Phase 4, build 5B" below. Boards: `design/build5b/` (scroll demo, PlaylistMenuNew) and `design/phase4/`.
- The master prompt's EXACT VALUES are in `Sources/UI/MyPlaylistValues.swift` (5A and 5B: FindBar, AddSheet, SongMenu, Picker, NowPlayingMenu); scroll math in `Sources/PlaylistLogic/ScrollCollapse.swift`.

**Earlier status (16 Dec, after the 0.14.0 queue Build B)**

**Standing rules (summary; full list under "Rules for Claude Code")**
- Confirm before any change: describe it and wait for Nikola's approval before editing files, committing, pushing, building or changing the YouTubeKit fork. Report findings and the proposed fix first.
- English only. Be critical; flag risks.
- Don't start the next step until Nikola confirms the current one on the phone.
- Nothing goes upstream (issues, PRs) without asking. YouTubeKit is the only outside library.

**Done and tested on the iPhone**
- Phase 0: build chain. GitHub Actions builds an unsigned IPA; SideStore installs it. Runner since build 16: `xcode-27` with Xcode 27.2 (builds 1-15: `macos-26`, Xcode 26.6).
- Phase 1, steps 1-6:
  - search
  - playback, including background playback with the screen locked (three songs in a row, 5-9 ms gaps, correct lengths)
  - queue with the next song prepared in advance
  - lock screen controls
  - interruptions (calls, Siri, other apps' audio)
  - headphones removed
  - fresh links after a Wi-Fi to mobile-data switch
  - "Mark links as expired" debug test
  - Mullvad server switch during a pause: resume continued on the old link
- Failure handling:
  - bot-check back-off (5/15/60 min)
  - network errors wait and retry
  - skip limit of 3
- Speed step, the "wait" part (builds 0.8.1-0.8.3, tested 15 Dec on mobile data, no VPN):
  - visionOS chosen first: no preroll ad wait (was 5-6 s from tvSamsung).
  - 403 fallback: FxQXESWOgco's visionOS link failed at start with -12660 (1 of 25 extractions), fell back to tvSamsung, waited 4.6 s for its ad period, sound after 6749 ms, 2 attempts. No 5 s network back-off any more.
  - Full songs on visionOS links: NMRhx71bGo4 468/468 s with the phone locked, then scqhEOX9B6Y 268/268 s and vWS1oKY6X2k 199/199 s followed on their own; all "ended", gaps 6 ms; background extractions worked.
  - No song sounded quieter or different than before (Nikola, by ear; no "DRC audio" flag in the log).
- Toolchain move to Xcode 27 (0.8.4 build 16, toolchain only, no app code changed; tested 15 Dec ~5:49-5:51 PM on mobile data, no VPN):
  - CI: runner `xcode-27` (image xcode-27-arm64 20261123.0387.2, macOS 27.0.1), Xcode 27.2 (27B52) pinned at `/Applications/Xcode_27.2.app`, Swift 6.4.2, iOS 27.2 SDK. The workflow logs the installed Xcodes, `swift --version` and the iOS SDKs, and fails instead of falling back if Xcode 27.2 is missing. The image has 27.0, 27.1 (default) and 27.2; no 27.3 yet.
  - Deployment target stays iOS 26.0 (`MinimumOSVersion` 26.0); `SWIFT_VERSION` 6.0; fork unchanged. The fork compiles in Swift 5 mode (tools 5.9, its warnings suppressed); no compiler warnings in the app.
  - First CI attempt: no `xcode-27` runner picked the job up in 15 min ("not acquired by Runner of type hosted"), cancelled, nothing billed; the re-run built in under a minute. If it recurs, it's capacity on the new image.
  - IPA 820 KB, installed .app 3.3 MB (build 15: 3.4 MB). Launch 185 ms.
  - Three songs ended on their own after Nikola seeked near the end with the lock-screen scrubber: EV_eMMhS0Iw 194/194 s, E8jFRATenEA 170/170 s, nctfY1Qon_g 144/144 s; gaps 5, 5 and 4 ms; next song ready each time. Lock-screen seek (remote seek) works.
  - Background extractions worked (nctfY1Qon_g, FxQXESWOgco, bUUgmD5Dssk: 1.4-1.5 s). 0 of 9 extractions not available; visionOS chosen every time, 7 links, 0 failed, 0 fallbacks, link life 360 min.
  - Tap-to-sound, fresh: about 2.1-4.8 s (EV_eMMhS0Iw 2.1 s, YsgP88DSWK0 2.5 s, YtbwEE8-ZO4 4.5 s, L8gGHqPBuZM 4.8 s first after launch with fetch 3.6 s). The 0.75 s entry (eQL-E_TtB0o) was a replay from a cached link (Solves: "0 ms, cached URL"), not a fresh extraction; the entry shows the earlier fetch, as before. Same range as build 15; no speed change expected from the toolchain.
  - Lock-screen Next, Back and Pause work (Nikola, by hand). A phone call pauses playback. Siri opened with the button only lowers the volume and playback continues; taken as normal iOS ducking, not a bug (not compared with Spotify or Apple Music).
  - Screens look the same as on 0.8.3 (Nikola, by eye; no screenshots taken).

**Current build:** 0.16.1, build 45 = cleanup (find bar pull-to-reveal, Library lines) (`MusicApp-0.16.1-b45.ipa` in `build/ipa/`, CI run 50642318151, runner `macos-26-intel`, no Swift compiler warnings; 103 logic tests in 18 suites passed on Ubuntu). Not yet tested on the phone.
- Previous: 0.16.0, build 43 = Phase 4 build 5B (`MusicApp-0.16.0-b43.ipa` in `build/ipa/`; 98 logic tests on Ubuntu). Tested by Nikola 20 Dec, all good.
- Previous: 0.15.0, build 41 = Phase 4 build 5A (`MusicApp-0.15.0-b41.ipa` in `build/ipa/`, CI run 50071342126, runner `macos-26-intel`, about 3.5 min, IPA 2.0 MB, no Swift compiler warnings; logic tests on Ubuntu: 67 tests in 11 suites passed (33 queue + 34 playlist)). Run 39 failed to compile (a typealias inside a view builder in the collage view; tests called a mutating method inside `#expect`); run 40 built the app but a playlist test failed and caught a real bug (`RecommendationList.removeAll` could refill a row with a song that was being removed), fixed in 41. Not yet tested on the phone.
- Previous: 0.14.3, build 38 (`MusicApp-0.14.3-b38.ipa` in `build/ipa/`, CI run 49711364522, runner `macos-26-intel`, no Swift compiler warnings; queue logic tests 33 in 4 suites passed): Queue sheet fix pass 3 (see "Queue sheet fixes, 0.14.3"). Tested by Nikola (Phase 3 done, 17 Dec).
- Previous: 0.14.2, build 37 (`MusicApp-0.14.2-b37.ipa` in `build/ipa/`, CI run 49705579525, runner `macos-26-intel`, no Swift compiler warnings; queue logic tests passed): Queue sheet fix pass 2 (see "Queue sheet fixes, 0.14.2"). Not yet tested on the phone.
- Previous: 0.14.1, build 36 (`MusicApp-0.14.1-b36.ipa` in `build/ipa/`, CI run 49701892333, runner `macos-26-intel`, Xcode 26.6, no Swift compiler warnings; queue logic tests 24/24 passed): Queue sheet fix pass (see "Queue sheet fixes, 0.14.1"). Not yet tested on the phone.
- Previous: 0.14.0, build 35 (`MusicApp-0.14.0-b35.ipa` in `build/ipa/`, CI run 49697056296 (about 3.5 min, IPA 1.6 MB, no Swift compiler warnings), runner `macos-26-intel`, Xcode 26.6; queue logic tests on Ubuntu, Swift 6.2.1: 24 tests in 3 suites passed). Build B: Queue sheet, sleep timer, Liked songs "..." menu; see "Phase 2, queue Build B"). Not yet tested on the phone.
- Previous: 0.13.0, build 34 (`MusicApp-0.13.0-b34.ipa` in `build/ipa/`, CI run 49690829674 (about 4 min, IPA 1.49 MB, no Swift compiler warnings), runner `macos-26-intel`, Xcode 26.6; run 33 failed to compile: a multi-line optional chain in `YTMusicRadio.swift`, fixed): the queue engine, Build A (see "Phase 2, queue Build A"). Not yet tested on the phone.
- Previous: 0.12.0, build 32 (`MusicApp-0.12.0-b32.ipa` in `build/ipa/`, CI run 49679630268 (about 4.5 min, IPA 1.40 MB, no Swift compiler warnings; en and mk localisations compiled), runner `macos-26-intel`, Xcode 26.6). Liked songs page, Library navigation, Search X closes the keyboard (see "Phase 2, screen 5: Liked songs page"); not yet tested on the phone.
- Previous: 0.11.4, build 31 (`MusicApp-0.11.4-b31.ipa` in `build/ipa/`, CI run 49672479854 (about 3.5 min, IPA 1.29 MB, no Swift compiler warnings), runner `macos-26-intel`, Xcode 26.6). UIKit app lifecycle with our own root hosting controller that ignores the keyboard (see "Search fixes, 0.11.1" -> "0.11.4"). Nikola (16 Dec): the keyboard fix must stay (taken as working). Background playback and the lock screen after the lifecycle switch: not reported yet.
- Previous: 0.11.3, build 30 (`MusicApp-0.11.3-b30.ipa`, CI run 49670079017, `macos-26-intel`). Tested by Nikola: the whole Search page still moved up (log below).
- Previous: 0.11.2, build 29 (`MusicApp-0.11.2-b29.ipa`, CI run 49667666723, `macos-26-intel`). Tested by Nikola: the field still moved up with the keyboard open (log below).
- Previous: 0.11.1, build 28 (`MusicApp-0.11.1-b28.ipa` in `build/ipa/`, CI run 49663636303 (about 8 min including 1.5 min in the queue, IPA 1.27 MB, no Swift compiler warnings), runner `macos-26-intel`, Xcode 26.6). Search fixes after Nikola's b27 test. Tested by Nikola: recent searches and the focus rules work; the field still moved up with the keyboard open (fixed in b29).
- Previous: 0.11.0, build 27 (`MusicApp-0.11.0-b27.ipa` in `build/ipa/`, CI run 49659987562 (about 3.5 min, IPA 1.2 MB, no compiler warnings), runner `macos-26-intel`, Xcode 26.6; run 26 on `xcode-27` was never picked up by a runner and was cancelled). Search and Library screens, Liked songs, top fade, profile button moved to Library. Nikola tested Search on it (findings below).
- Previous: 0.10.0, build 25 (`MusicApp-0.10.0-b25.ipa`, commit `dffe125`, runner `macos-26-intel`, Xcode 26.6). Home screen and dock; not tested on the phone either. Builds 17-24 were the 0.9.0 Now Playing builds.
- Earlier: 0.8.4, build 16. IPA `MusicApp-0.8.4-b16.ipa` in `build/ipa/` (GitHub artifact expires 29 Dec). Commit `bf736c7`; Xcode 27.2 on `xcode-27`, iOS 27.2 SDK, deployment target iOS 26.0; fork unchanged (`0.4.12-musicapp.4`). Same app code as build 15. Tested on the phone 15 Dec (results under "Toolchain move").
- **Rollback to build 15:** `git revert bf736c7` (puts back `macos-26` / Xcode 26.6 and version 0.8.3), or reinstall `build/ipa/MusicApp-0.8.3-b15.ipa` with SideStore over 0.8.4 (same bundle ID). Build 15 is commit `bc59af9`. Keep `MusicApp-0.8.3-b15.ipa` in `build/ipa/`; its GitHub artifact expires about 29 Dec, so the local copy is the one that counts. The `macos-26` image is still a supported GA image.
- Previous: 0.8.3 build 15 (`MusicApp-0.8.3-b15.ipa`, commit `bc59af9`, Xcode 26.6 / iOS 26.5 SDK): a 403 falls back to the next client; tap-to-sound counts failed attempts; "Links per song" shows the real error and AVPlayer's observed speed; the background-session entry shows when the session was last seen playing.
- Previous: 0.8.2 build 14 (`MusicApp-0.8.2-b14.ipa`): visionOS first, other clients as fallbacks.
- Previous: 0.8.1 build 13 (`MusicApp-0.8.1-b13.ipa`), the measurement build; build 12 failed to compile and was not shipped. Before that 0.8.0 build 11 (commit `667712d`).

**Open items (phase 1)**
- The 30-minute pause test: skipped, not tested. That acceptance item is still open.
- Battery test: not done. The debug screen has a start/stop battery test.
- SideStore 7-day refresh: not yet confirmed on the free account.

**Not tested on 0.8.4 (16)**
- Before/after screenshot comparison: not done. Nikola looked and says the screens are the same; no screenshots taken.
- Songs playing through to the end without seeking: not on 0.8.4 (all three were seeked near the end). Tested on build 15.
- The three phase 1 open items above.

**Not proven yet (speed step)**
- The tvSamsung fallback link (FxQXESWOgco) played only 1 s before the next tap; a fallback link has not been played to the end.
- The 403 rate on visionOS: 3 of 16 links in 0.8.2, 1 of 22 in 0.8.3. Too few samples to say how often it happens.
- The 2 s tap-to-sound target is met only when the song was already prepared; fresh taps are 2.2-4.2 s on build 15 and about 2.1-4.8 s on build 16 (see "Speed step" and "Toolchain move").
- Logging gap (logging only, playback is fine): when the next song is already prepared, the Next button calls `advanceToNextItem` directly. That path writes no "Links per song" line for the skipped song and no tap-to-sound entry for the new one (seen in 0.8.3: YsgP88DSWK0 and EV_eMMhS0Iw).
- Memory: a background extraction raised memory from 64 to 161 MB (vWS1oKY6X2k, 0.8.3); peak since launch 214 MB (first extraction, player script). No problem seen, but iOS limits background memory; watch it.
- Watch: peak memory on the first extraction after launch was 278.7 MB on build 16 (L8gGHqPBuZM, 40 -> 279 MB), against 213.6 MB on build 15 and 250.9 MB on build 14. One sample per build, so not proven to be a regression (from the new toolchain or otherwise). Later extractions on build 16 stayed at 77-92 MB; memory after the test 72.1 MB.
- 'Previous session stopped while playing in background': the time shown up to 0.8.2 is when the app went to the background while playing, not when it stopped. The 2:35 PM entry (15 Dec) is the b14 install (leave the app for SideStore, install kills it). The 5:59 AM entry is explained by the b11 install (~10:10) only if music played in the background without a pause from 5:59 until then; otherwise iOS killed the app. From 0.8.3 the entry also shows "last seen playing".

**Known problems and lessons**
- **"Not available" piling up? Check DNS first.** Once, a NextDNS blocklist rewrote www.youtube.com and googlevideo.com to non-Google servers, and many songs failed. Both names must resolve to Google addresses.
- **VPN:**
  - YouTube flags some VPN servers (bot checks, refusals).
  - A server in a country where a song isn't licensed gives a real "Not available".
  - Over a VPN, tap-to-sound was 16-20 s, against about 7 s without.
- **Range requests:** any download of stream data must use HTTP Range requests. Without them YouTube throttles to about 34 KB/s.
- **IPA names:** every IPA name is unique and includes the version and build: `MusicApp-<version>-b<build>.ipa`.
- **YouTubeKit fork pin:** `naturelvr/YouTubeKit` at commit `367dbeb` (tag `0.4.12-musicapp.4`, branch `perf/preprocessed-cache`). It's 0.4.12 plus bishoe01's d55ac022 (preprocessed player cache) plus per-client playability reports plus, per client, response time, preroll ad count and wait, and itags, and `Stream.source` (`.3`) plus `allStreams`: every client's streams, not de-duplicated by itag (`.4`). `streams` itself is unchanged. Previous pins: `5ec98a9` (`.3`), `997268a` (`.2`). Rollback options:
  - to `.3` (`5ec98a9`): the app's resolver must use `streams` again (tvSamsung first, 5-6 s ad wait, no fallbacks).
  - to `alexeichhorn/YouTubeKit` exactly 0.4.12: the app must also stop using `playabilityReports`, the per-client timing fields and `Stream.source` (`YouTubeKitResolver.swift`).
  - Each fork change gets its own tag, made only after a green CI build.

**Next step: phase 2, Design. Status: waiting for mockups.** Phase 2 starts only when Nikola says so and the `design/` folder is in the repo. Don't build anything before that. Per the rules: true-size mockups first, motion as a video or interactive demo, navigation like native iOS, Nikola's mockups built 1:1 (his values win over any plugin's or skill's advice; see "Plugins and skills during UI work"). Phase 2 plan (agreed 15 Dec):
1. Inputs: the mockups are made in Nikola's planning chat and arrive as files in `design/` in the repo, with a table of exact values (colours, spacing, sizes, corner radii, fonts) for each screen. The mockups are drawn at the real iPhone 17 size (402x874 pt) but do not draw the status bar or home indicator; every y value is measured from the top of the screen, so elements are placed from the screen top (not from the safe area) and the screenshot overlay still lines up. Never read values out of images and never guess; if a value is missing from the table, ask Nikola.
2. Values file: convert Nikola's values table into one Swift values file with the same names and no rounding. Nikola approves it before any view code.
3. One screen at a time, built 1:1; CI build, IPA `MusicApp-<version>-b<build>.ipa`.
4. True-size check: Nikola's phone screenshot (3x pixels, divide by 3 for points) overlaid on the mockup at 402x874 pt; report every difference in points.
5. Motion: an interactive demo first; build it only after Nikola approves the demo.
6. swiftui-pro reviews the code (API and performance only, never values); phone test; results into PLAN.md, commit.
- Risk: iOS 27-only APIs need `if #available(iOS 27, *)`.

**Phase 2, screens 3 and 4: Search + Library (started 15 Dec, Nikola's go). Status: built (0.11.0 b27); Search tested by Nikola, fixes in 0.11.1 b28 (see "Search fixes, 0.11.1"); Library still waiting for the phone test.** Source: `design/Search.dc.html`, `design/Library.dc.html`, `design/LibraryGrid.dc.html`, `design/Library-list.png`, `design/Library-grid.png` (committed unchanged). Values: `Sources/UI/SearchValues.swift`, `Sources/UI/LibraryValues.swift`; strings `SearchStrings.swift`, `LibraryStrings.swift` + `Localizable.xcstrings`.
- Also in this build: 62 pt top fade (`TopFade`, #121416 95% to 0%, no touches) on Home, Search and Library. The "N" button (`ProfileButton`, one shared view) left Home and sits on the left of "Your Library"; tap does nothing (future Settings), long press opens the debug screen. Profile values moved from `HomeValues.Header` to `LibraryValues.Profile`.
- Decisions by Nikola (15 Dec): Search = results only (no idle page, recents, categories, suggestion rows, Cancel); field focused with the keyboard on opening the tab; X only with text, keeps the keyboard; tapping a row plays only that song and closes the keyboard; no search icon in the field (mockup has none); field scrolls with the list. Real Liked songs store (`LikedSongs`, `liked-songs.json` in Application Support, newest first), shared by the Search plus circle and the Now Playing add button. Library shows a pinned "Liked songs" (gradient + heart, subtitle "Playlist") when at least one song is liked, otherwise one quiet line "Nothing in your library yet." Pills hidden (no albums/artists/playlists yet). Library search, plus, Search dots and tapping Liked songs are inert (no playlist screen yet; Nikola designs it next). List/grid choice in AppStorage `library.layout`.
- Explicit badge: `Song.isExplicit` from `badges[].musicInlineBadgeRenderer.icon.iconType == "MUSIC_EXPLICIT_BADGE"`, checked 15 Dec against a real WEB_REMIX search ("les childish gambino": "Les" and "Les z'hommes" carried it, the others not).
- Claude's choices (report if wrong): Search row follows the HTML (48 pt row + 16 gap = 64 pitch); 44 pt touch areas around the like circle, the X and the grid/list toggle without moving the drawn icons; placeholder "Search" at 60% (the HTML field's colour; the mockup shows typed text only); failed search = one quiet line with Retry under the field, "No songs found" when empty; with the keyboard up the list's bottom padding grows to the keyboard height so the last rows can scroll clear; glass = `.glassEffect` (same as the dock), not the CSS values; no owner name in subtitles (the app has no user name); Now Playing's add button keeps its own look (pink check) and is disabled for the test-song placeholder.
- Not checked (no Mac, no simulator): any of the layout; the phone screenshots decide (overlay on the PNGs / HTML at 402 x 874).
- Next: Nikola installs b31 (UIKit root, keyboard fix) and tests, including background playback and the lock screen after the lifecycle switch; screenshots of Search (opening with recents, typed, explicit row, liked row), Library list and grid, Home top while scrolled; then overlay report and swiftui-pro review.

**Search fixes, 0.11.1 (b28), Nikola's brief after testing b27 (15 Dec, plan approved).** Source: `design/Search.dc.html` (updated: field pinned), `design/Search2.dc.html` + `design/Search-opening.png` (recent searches; the PNG is the opening screen). Values in `SearchValues` (`Field.y`, `Content.paddingTop` 118, `Recent`).
- Field pinned at x 16-386, y 70, height 32, outside the scroll view; list padding 118 top / 210 bottom; `.scrollBounceBehavior(.basedOnSize)` so short content does not move. Top fade over everything.
- Focus (replaces the b27 "focused on opening" decision): opening the tab does not focus; tapping the Search tab while selected focuses (dock `onReselect`; on the native comparison TabView a proxy binding tries the same, not guaranteed); tapping the field focuses. Leaving the tab closes the keyboard, clears the text (Nikola's choice) and scrolls to the top.
- Recent searches: shown while the field is empty; nothing when the list is empty. Title "Recent searches" 20 bold, left 16, margin-top 4; list 12 below; rows = result rows without dots, like circle centre x 329.7, X 12x12 stroke 1.7 at x 377.6 (drawn as a Shape), 44 pt touch areas, text right margin 84 (width 242); the player's current song (playing or paused) has its title in #7fa8e0. The b27 decision "Search = results only, no recents" is replaced.
- Store `RecentSearches` (`recent-searches.json` in Application Support): songs played from Search only (result rows and recent rows), added at the tap (even if playback then fails), newest first, no duplicates, max 20. X removes from this store only (not the history, not Liked songs).
- History: Search taps write to `PlayHistory` at the tap (Nikola chose option A), and the Player marks the queue entry so first sound does not count it again. Home and Now Playing plays keep the first-sound rule. The debug screen's queue lines show "History: recorded <id> at the tap (Search)", "History: recorded <id> at first sound" or "History: not recorded <id>: <reason>".
- The b27 bug "search plays never reached Home's Recently played": cause not found by reading. The first-sound path should already have recorded search plays, and Home already reads the history live in its body (no onAppear or cached copy), so Nikola's "Home loads only once" idea does not match the code. Not proven which part failed; the new log lines will show whether the write happens.
- Not checked (no Mac, no simulator): any of the layout; phone screenshots decide (overlay on Search-opening.png at 402 x 874).
- **0.11.2 (b29), keyboard fix (Nikola's go, 15 Dec).** Bug on b28 (and b27): with the keyboard open the Search field and page moved up. Cause (from reading the code, about 75% sure, not confirmed on a device): the tab container in `RootView` respected the keyboard safe area, so it shrank by the keyboard height, and the fixed 402 x 874 pages were centred in the smaller space, which moved them up by about half the keyboard height. `.ignoresSafeArea()` on the Search page itself did not help because the shrink happened in its parent. Fix: `.ignoresSafeArea(.keyboard)` on the outer tab container (custom and native dock). The Search list's bottom padding still grows to the keyboard height (unchanged). Home and Library have no text field, so nothing there opens the keyboard; the same container fix covers them. Side effect: the dock no longer rides up with the keyboard; it stays behind it (normal iOS tab bar behaviour).
- Debug: queue line "Search field y = <y>, keyboard = open/closed" (y = field top from the screen top, expected 70.0) whenever the field's frame changes and whenever the keyboard opens or closes. If y is not 70.0 with the keyboard open, the cause above was wrong.
- **b29 result (Nikola, 16 Dec ~0:00):** not fixed. Log: y 70.0 closed; then -49.5 (frame changed before the keyboard flag flipped), -46.3, -49.5 with the keyboard open; back to 70.0 twice while the keyboard was still open (12:00:13, 12:01:12). So the field rose 119.5 pt, not about half the keyboard, and not constantly. The b29 diagnosis was wrong or incomplete.
- **0.11.3 (b30), second fix (Nikola's go, 16 Dec).** Reading the code again: the field is a ZStack sibling of the list (not in the scroll content), so the list's scroll offset or bottom padding cannot move it; the whole Search page must have moved. Nothing scrolls on focus (no scrollTo on focus, no scrollDismissesKeyboard; the scroll-to-top runs only on leaving the tab). The app has no UIKit hosting controller of its own (pure SwiftUI `WindowGroup`). Likely cause (about 60% sure): some level still shrinks for the keyboard and a fixed 874 pt box is centred in it (119.5 x 2 = 239 = keyboard minus the 34 pt bottom inset, if the keyboard is about 273 pt; not confirmed). Not explained: the snaps back to 70.0 while the keyboard was open. Fix: the keyboard is ignored at every level (App root, outer tab group, custom-dock ZStack, Search page, the field layer); the tab group, the custom-dock ZStack, the dock and the Search page sit in full-screen frames aligned top-left, so a shrink can only cut the bottom. List unchanged.
- b30 debug line (one per field frame change and per keyboard open/close, written one main-loop turn later so the values belong to the same layout pass): `Search field y = <y>, keyboard = open/closed | page y <y> h <h> | list offset <o> h <h> | safe bottom <b> | keyboard h <k> | events: <events since the previous line, in order: focus on/off, keyboard will-show/will-hide, scroll offset change>`. Expected: field y 70.0 and page y 0.0 in both states. If it still fails: page y not 0 = the whole page moved; page y 0 but field y not 70 = only the field moved. Next step then would be a UIKit host with keyboard avoidance off, only after asking Nikola (his instruction).
- **b30 result (Nikola, 16 Dec ~0:12):** not fixed. With the keyboard open: page y -119.5 h 874.0, field y -49.5, safe bottom 119.5, list h 993.3, keyboard h 301.0; closed: page y 0.0, field 70.0, safe bottom 0.0. It sometimes snapped back to page y 0.0 with the keyboard still open (a later layout pass). So the whole page moved, not the field or the list. Check: 62 (top safe area) + (573 (keyboard top = 874 - 301) - 62 - 874) / 2 = -119.5 exactly, i.e. the 874 pt screen was centred between the top safe area and the keyboard. That placement happens in the root hosting controller of the SwiftUI `WindowGroup`, above every view of ours, so no SwiftUI `.ignoresSafeArea`/anchoring could reach it.
- **0.11.4 (b31), UIKit root (Nikola approved the UIKit-level fix, 16 Dec).** Approach: UIKit app lifecycle, `@main AppDelegate` + `SceneDelegate` (via `configurationForConnecting`; the generated scene manifest has no configurations). The window's root is `RootHostingController: UIHostingController<AppRoot>` with `safeAreaRegions = .container` (iOS 16.4+, keyboard removed from its safe area) and its view forced to the window bounds. Why this one: SwiftUI's own root hosting controller cannot be reached (its generic type is private, and `safeAreaRegions` is not settable by KVC); a child hosting controller inside the `WindowGroup` would still be placed by the broken root. `AppModel` holds the long-lived objects (were `@State` in the App); the scene delegate sets the SwiftUI `scenePhase` environment (Now Playing pauses its drift with it) and calls `Player.appBecameActive/appMovedToBackground` as the `onChange(of: scenePhase)` did. Window `overrideUserInterfaceStyle = .dark` plus the existing `.preferredColorScheme(.dark)`. Home, Library, the dock and the Search page sit in full-screen top-left frames; their contents keep the 402 x 874 mockup coordinates (= the iPhone 17 screen). Now Playing (separate full-screen cover) unchanged. Safety-net offset: not used.
- b31 debug line adds `host y <y> h <h> | window h <h>` (root hosting view frame, window height). Expected in both states: field y 70.0, page y 0.0 h 874.0, host y 0.0 h 874.0, window h 874.0, list offset 0.0 h 874.0, safe bottom 0.0.
- Risks of the lifecycle switch (not seen, not tested): launch, background audio, lock screen, scene-phase hooks and sheets now run under UIKit lifecycle. Rollback: `git revert` the 0.11.4 commit (back to the SwiftUI App).

**Phase 2, screen 5: Liked songs page (0.12.0 b32, Nikola's brief and go, 16 Dec).** Source: `design/Playlist.dc.html` (top), `design/LikedFind.dc.html` (Find shown), `design/LikedScrolled.dc.html` (scrolled) + PNGs (committed unchanged). Values `Sources/UI/PlaylistValues.swift`, strings `Sources/UI/PlaylistStrings.swift` + `Localizable.xcstrings` (new strings in English and Macedonian; existing strings English only). View `Sources/UI/Playlist/LikedSongsScreen.swift`.
- Search (part A): the field's X clears the text and unfocuses (keyboard closes, recent searches show). Replaces "X keeps the keyboard open".
- Library (part B): native `NavigationStack` in the Library tab, system bar hidden (`.toolbar(.hidden)`), route `LibraryRoute.liked`. Tapping the Liked songs row (list or grid) opens the page. Re-tapping "Your Library" (tab bar or the collapsed circle) while on Library pops to root; switching to Library from another tab keeps the page (iOS behaviour). Dock change is behaviour only (taps go through one `select`), no layout change.
- Page (part C): Home background (teal/violet blobs + scrim, same as the board), top fade, bottom fade. Pinned glass back button 44 at (16, 62), chevron 12 x 20 stroke 2.4 (brief wins over the board's smaller chevron; Nikola's screenshot shows about 11 x 18). Title "Liked Songs" 24 bold at 114.5, real count 14 pt 60% at 143.5 (plural forms). Shuffle circle (app icon 23.29 x 20.66) at x 65, Play pill 148 x 48 at x 127 (app play icon 22, gap 12, 17 semibold, #121416 on #f4f6f7), download circle at x 292.8 with a drawn arrow (stroke 1.8). Mood chips at 246.5 (32 high, 16 pt, gap 8, padding 15, side scroll). "Add songs" at 294.4 (48 square 10% white, plus stroke 1.8 at 75%). Rows from 358.4: 48 + 16 gap, cover 48 r4, title 16 (top 6.7, lh 17), subtitle = artist only with the E badge (14, top 27.3, 70%), text width 270, dots at right 16.85 top 22, hairline x 76-386 8 pt below each row, current song title #7fa8e0. Rows in Liked songs store order (newest liked first).
- Find (Claude's defaults, approved): hidden on open; a pull of 35 pt past the top shows it (glass, x 16, y 122, 370 x 35, radius 18, the app's search icon 22, "Find in Liked Songs" 16 semibold); content below moves down 72. Filters live by title and artist (case and accent insensitive); the count keeps the total. Hides when the field loses focus while empty, or when the empty bar is scrolled out of view (offset >= 157; the scroll position is corrected by 72 so the rows stay in place). Scrolling dismisses the keyboard. With the keyboard up the bottom padding grows to the keyboard height.
- Scrolled header (Claude's default, approved): fades in (0.2 s) once the big title's bottom passes the band's bottom, i.e. after 23.5 pt of scroll (+72 with Find). Band 120 tall, `.ultraThinMaterial` + #121416 at 62%, mask opaque to 72% then fading; small title 17 bold at top 73, line height 21 (centre 83.5, the board's value; back button centre 84). Dock collapses with the shared rule.
- Play = the liked songs in order, Shuffle = random order; both queue only the first 21 songs (the player's queue limit) until Phase 3. Row tap plays only that song.
- Glass = `.glassEffect` as on the other screens (Nikola approved), not the CSS values. Blur radius of the header band is the system material's, not 22.
- Debug: queue line "Liked: N songs, find shown: yes/no" on open and when Find shows or hides.
- **Deliberately inert:** download button, mood chips, "Add songs", row dots, Library search and plus (unchanged), Library sort row (unchanged). No "..." in the Liked songs header (by design).
- Not checked (no Mac, no simulator): any of the layout; swipe-back with the hidden system bar (SwiftUI sometimes disables it; the back button works regardless). Phone screenshots decide (overlay on the PNGs at 402 x 874).
- Next: Nikola installs b32 and runs the six test steps from the report; checks the Macedonian strings. (0.13.0 replaces the b32 rule "row tap plays only that song" and the 21-song cap.)

**Phase 2, queue Build A: queue engine + autoplay (0.13.0, Nikola's brief and go, 16 Dec).** Handoff-Queue.zip (boards Queue, QueueShuffleRepeat, QueueEdit, QueueEditSelected, SleepTimer, SleepTimerActive) is not in the repo yet; only needed for Build B. No layout changed; UIKit root from b31 untouched.
- Research: the YouTubeKit fork (`367dbeb`) has no `next` endpoint (only player, search, verify_age, get_transcript), so the radio request is our own: `Sources/Search/YTMusicRadio.swift` (protocol `SongRadio`), POST `music.youtube.com/youtubei/v1/next`, WEB_REMIX client as `YTMusicSearch`, body videoId, playlistId `RDAMVM<id>`, params `wAEB`, isAudioOnly, enablePersistentPlaylistPanel, tunerSettingValue AUTOMIX_SETTING_NORMAL. Rows: `playlistPanelVideoRenderer` (id, title, artist = byline runs before the first " • ", album = run linking to an album page, cover, length, E badge, video = musicVideoType OMV/UGC). Token: `nextRadioContinuationData.continuation`; next page: same body + `ctoken`/`continuation`/`type=next` in the URL (as ytmusicapi), rows under `continuationContents.playlistPanelContinuation`. Found anywhere in the response (like search parsing). Not personalised. Risks: unofficial format, client version bumps, never seen a real response from the phone yet: every response's shape is logged ("Queue and autoplay" on the debug screen, "Radio responses" in Copy all).
- Queue model (`Player.swift` + `QueueStore.swift`): `QueueEntry` has a source tag (list, userAdded, autoplay; kept when an entry moves). `queue` = play order, `originalOrder` = order without shuffle, `currentIndex`, `playedHistory` (entries that were current, for Previous in shuffle), `context` (kind list/single + stable English name: "Liked Songs", "Recent searches", "Recently played", "Quick picks", "Debug"), `shuffle`, `repeatMode` (off/all/one). No size limit (old 21-song limit removed). Stream URLs are never saved.
- Starting: Liked songs row tap = whole list (also with Find filtering) from the tapped song, kind list, shuffle keeps its setting (on: tapped song first, rest shuffled; Claude's choice). Play = in order from the first, shuffle off. Shuffle = shuffle on, random start. Search = single, context "Recent searches"; Home = single, context = section name. Shuffle and repeat are global (kept across new queues), except Play/Shuffle set shuffle.
- Shuffle on: everything except the current song shuffled once (Swift `shuffle()`, Fisher-Yates), current first, userAdded right after it in order; the order is saved. Off: original order, continue from the current song's place. Autoplay refills are appended shuffled.
- Next: next in play order (also with repeat one). Previous: > 3 s played = restart; else shuffle = back through the played history, otherwise the song before in the order. Natural end: off = next, end of queue = pause on the last song at 0 (still loaded); all = wrap to the start (no re-shuffle); in autoplay queues repeat all loops the songs loaded so far and stops refills (first radio page is still fetched); one = replay, the next song is never loaded into the player. Technique: `actionAtItemEnd = .pause` whenever no next item is queued or repeat is one, so the ended item stays loaded.
- Failures: a song that fails to resolve or play is skipped to the next one (also the tapped song, unless it is the last; max 3 in a row, then stop, as before). Bot check and network rules unchanged.
- Next song: lists prepare the next song at first sound as before (earlier than the brief's "at 50%"; kept because it was tested and gives the gapless start; Claude's call, report if wrong). Autoplay queues: the next song is loaded into the player and 2 more get links ahead (3 in all; with repeat one, 3 links and none loaded). One extraction at a time (an async gate in `resolve`; the song to play now goes first). Cached links older than 30 min, or close to expiry, or from another network, are resolved again.
- Autoplay: single queues only. First page right away; up to 24 upcoming autoplay songs, the rest of a page buffered; dedup against the queue and the seed. Refill below 12 (buffer first, then the next page). New Search/Home song = new autoplay list. Failure: queue stays the single song, one retry when the seed is half played, debug lines.
- Saving: `queue.json` (Application Support) on every queue change (0.5 s debounce) and when the app goes to background; the position every ~5 s while playing goes to the small `queue-position.json` (Claude's change to the brief: the whole queue can be every liked song, ~0.5 MB, too big to rewrite every 5 s). Launch: last song shown paused (mini bar, Now Playing, lock screen), nothing plays; play resolves the link and seeks to the saved position (logged as "restored after launch"). Missing/broken file = empty queue.
- Now Playing: shuffle (blue #7fa8e0 when on), repeat (blue for all and one, plus a drawn "1" for one, `RepeatOneMark` in the icon's 24 grid, stroke 2.48), previous and next are live. Lock screen next/previous were already enabled; the lock-screen info is refreshed on every queue change.
- Debug: "Queue: N items, index i, shuffle on/off, repeat off/all/one, context X (kind), history n" and "Autoplay: N ready, M urls prepared (fetching / buffered / more pages / failed)", plus the last radio responses. "Timer" is not in the Autoplay line yet (Build B).
- Values `Sources/UI/QueueValues.swift` (accent, repeat-one mark, engine numbers), strings `Sources/UI/QueueStrings.swift` + `Localizable.xcstrings` (button accessibility labels, en + mk).
- **Inert / unchanged in Build A:** the old plain queue list (queue button in Now Playing) stays as a debug view of the play order; no Add to Queue entry point yet (userAdded exists in the model only); no sleep timer.
- Not checked (no Mac, no simulator, no compiler on the laptop): everything; CI compiles, the phone decides.

**Phase 2, queue Build B (0.14.0, Nikola's brief and go, 16 Dec).** Source: Handoff-Queue.zip, committed unchanged into `design/` (Queue, QueueShuffleRepeat, QueueEdit, QueueEditSelected, SleepTimer, SleepTimerActive: .dc.html + .png). Values `Sources/UI/QueueValues.swift`, strings `Sources/UI/QueueStrings.swift` + `Localizable.xcstrings` (en + mk). Views `Sources/UI/Queue/` (QueueSheetView, QueueListView, SleepTimerSheet, QueueShapes). Order logic `Sources/QueueLogic/QueueOrdering.swift` (pure, Foundation only) with Swift Testing tests in `Tests/QueueLogicTests` (root `Package.swift` is for the tests only; the app compiles the file as part of its target).
- List rule (Nikola, must not regress): tapping a song of a list makes the whole list the queue, next = the list's next song. Add to Queue (userAdded) plays right after the playing song, in the order added, then the list continues where it was. The sheet shows: playing song, added songs ("Next in queue"), then the rest from the next song on; shuffle = the stored shuffled order with added songs first. Works for any list kind (logic is in QueueOrdering, not Liked-specific). Repeat all: the songs from the start of the list follow after the last one (Nikola approved).
- Engine changes (Player): `addToQueue` (after the playing song and earlier added songs; also into the original order when shuffled), `moveUpcoming` (drag), `moveUp`, `remove`, `playFromQueue` (tap a row; added songs that would be skipped move to right after the tapped song). Shuffle on: playing song, added songs still to play, rest shuffled (Build A's version also put already-played added songs next; fixed). Shuffle off: list order from the playing song, added songs still to play right after it. Drag with shuffle off changes the list order too; with shuffle on only the shuffled order (lost when shuffle goes off; Nikola approved). Every change: next song re-synced, links ahead, autoplay refill below 12, lock screen, queue.json. Saved file format unchanged.
- Queue sheet: custom panel in Now Playing (8, 340.6, 386 x 525.4, radius 40), Liquid Glass (`.glassEffect`) + white 10% + 1 pt border white 7% over Now Playing's moving background; no fixed colour (Nikola: the board's olive gradient is a stand-in for the song's colour). Opens from the queue button; closes by tapping above it or dragging its top down. Now Playing's swipe-down is off while it is open. Playing row (accent title, white play/pause circle). List = UICollectionView with SwiftUI rows, 30 rows at first, +30 near the end. Labels "Next in queue" (added songs at the top) and "Next up: Recommended tracks" (autoplay queues, shuffle off); lists no label; both labels = 44.8 pt divider-to-row block. Bottom: Shuffle / Repeat (Repeat One) / Timer, glass, blue when on.
- Drag: own pan gesture on the 44 pt around the handle (x 341-385) drives UICollectionView's interactive movement API (Nikola: no own displacement or auto-scroll); scroll pan waits only for it to fail. Lifted row: scale 1.03 + shadow. Not checked on a device.
- Edit mode: Edit pill only while repeat is all/one. "Edit Queue (N)", X closes, selection circles, Move up / Remove (dimmed until a selection), round X clears the selection. Playing song not selectable.
- Sleep timer: panel #1f1f1f radius 38 over a 72% dim (board values kept). 5/10/15/30/45 min, 1 hour, End of track; running: "Sleep timer - N min left" (rounded up, live), blue check, "Turn off timer". Timed: absolute end date, a Task that wakes at most every 30 s; at the end a 3 s fade-out, pause, volume back to 1. Ran out while suspended (paused): cleared at resume or when the app becomes active, no pause. End of track: the song ends, playback pauses (also with repeat one/all, no replay); the next song becomes current, paused at 0 (repeat one / end of queue: the same song at 0). Not saved across launches. Timer button blue while running (Now Playing has no timer button).
- Liked songs "...": glass circle 44 at (342, 62), pinned like the back button. Popover at the board's (76, 62), width 250, radius 32, glass, rows 46 (Exclude 64). Add to Queue = all liked songs as userAdded in list order (empty queue: starts them like Play).
- Debug: "Sleep timer: off / N s left / end of track" (live); queue edits, timer events and "Liked songs menu: <item>: not built yet" in the queue log.
- CI: new job "Queue logic tests" on ubuntu-24.04 (swift-actions/setup-swift v2.4.0, Swift 6.2.1, `swift test`), in parallel with the Mac build, never blocks the IPA.
- **Inert:** Liked songs menu Share, Add to other playlist, Exclude playlist from your taste profile (visible, log only). Phase 4 playlist page (collage header) still in the backlog.
- Edge cases not covered: a song added twice shows twice (separate entries); skipped songs still show in the sheet; the window grows by 30 rows but never shrinks while open; dragging past the visible rows depends on the collection view's own auto-scroll during interactive movement (not written by us, not checked).
- Not checked (no Mac, no simulator): all layout and gestures; the phone decides.

**Cleanup 0.16.1: find bar pull-to-reveal, Library without lines (Nikola, 20 Dec; demo approved).** Source: Nikola's 3 screenshots (playlist at rest, playlist pulled down, Library) and the interactive demo `design/cleanup/FindBarPullDemo.html`. **Replaces the 5B rule "the find bar stays between the action row and the songs".**
- Playlist with songs and Liked songs: the find bar is hidden at rest. Pull down from the top: the content moves down and (playlist) the collage stretches; the bar grows in at y 115 (same bar, 370 x 35), smoothstep between 15% and 70% of the pull. Release past half the zone = stays revealed (playlist: content 134 pt lower, from Nikola's screenshot; Liked: 56, Claude's choice: no collage, 134 would leave a gap); less = springs back. Scrolling down hides it. A fling up from the list stops at the top and never reveals. Focused or with text: always visible (pin rules unchanged). The bar is drawn above the header band. Empty playlist: no bar, no zone.
- Rows take the bar's old top: playlist 495.4 (was 554), Liked 262 (was 318).
- How (no jump by construction): the zone is real scroll content (`.padding(.top, zone)`), the page opens scrolled past it (`ScrollPosition(point:)`), `RevealSnap` (a `ScrollTargetBehavior`) settles a released gesture with `ScrollCollapse.settleTarget`; the gesture start comes from `onScrollPhaseChange`. Page offset = raw - zone everywhere (collage, header fade, dock rule). Nothing is inserted or removed and nothing scrolls on focus. Only scroll-to: when a playlist goes empty <-> not empty (the zone appears/goes), the page offset is kept.
- Library list: hairlines between rows removed (`LibraryValues.List.separator*` gone); rows unchanged.
- Tests: the 5B find bar collapse suite is replaced by "Find bar pull to reveal" and "Find bar settle".
- Unsure, check on the phone: that the page opens with the bar hidden (no one-frame flash of the revealed state); that `updateTarget` snaps also a slow release (no velocity).

**Phase 4, build 6: finish Phase 4 playlists (0.17.0, Nikola's choice, 20 Dec). Status: waiting for Nikola's boards under `design/build6/`.** Boards are copied 1:1; no code before they arrive and Nikola confirms the scope. Proposed scope (from the TODO under build 5A; Nikola confirms or trims it):
1. Picker "New playlist": create a playlist from the picker and add the song to it (`PlaylistPickerSheet.swift`; reuse the Create sheet and `PlaylistNaming`).
2. Playlist menu "Add to other playlist": opens the picker for the whole playlist (same pattern as the Liked menu).
3. Rename / delete a playlist (Name & details; delete needs a confirm).
4. Edit (reorder / remove songs) and Sort.
- Stays inert: Video, Albums tab, Find chips except Songs, Share / Exclude / Go to radio, Liked "Add songs".
- Build order: pure logic first in `Sources/PlaylistLogic/` with Swift Testing (extend `PlaylistEditing`: move, remove many, sort orders, rename, delete); store in `Sources/Playback/Playlists.swift` (same playlists.json format, or a migration); then UI per board, values in `MyPlaylistValues.swift`, menus on `PopoverMenu`.
- Don't touch: the Build 31 root hosting controller, the find bar placement, ScrollCollapse.
- Verification: all 98 existing tests plus new ones on Ubuntu; one CI build at the end (no pushes while one is queued); phone checklist per feature, including persistence after a relaunch.

**Phase 4, build 5B: scroll, find bar, Add sheet and menus (0.16.0, Nikola's brief + answers, 17 Dec).** Source: Handoff-Build5B-Scroll.zip, unchanged in `design/build5b/`. One commit per part (A-E).
- **Find bar root cause (b41):** the Liked bar lived inside the scroll content and slid under the pinned buttons; focus loss on any scroll (`.scrollDismissesKeyboard(.immediately)`) ran `hideFind`, which removed a 72 pt shift, and `scrollTo(y - 72)` moved the list programmatically: content was inserted / removed / shifted on focus changes. Now the bar is an overlay outside the ScrollView, its y and collapse a pure function of the offset (`ScrollCollapse.bar`: y = max(118, resting - offset), p = smoothstep over 48 pt, scaleY / opacity 1 - p, no taps past p 0.5); resting tops 262 (Liked) and 495.4 (playlist), none on an empty playlist. Pinned (focused or query not empty): never collapses, stops at 118, and the content keeps a minimum height of offset-at-pin + screen height so it cannot jump. Unpinning past the collapse point fades over 0.2 s by animating the blend input only. The page ignores the keyboard safe area; the list dismisses the keyboard interactively. Debug: "Find bar" log (focus, keyboard show/hide: page y, bar y, offset, keyboard h) in DebugView and Copy all.
- **Pages:** Liked: mood chips and "Add songs" removed; bar 262, rows from 318 (pitch 64); header band fades in over 50 pt from 120. Playlist: chips removed, rows from 554; collage zoom / move / fade from the offset with the 35% shade inside the mask (5A's hard edge came from a 400 pt shade outside it); fixed demo tint (rgba 64/40/18 stops, 0 / 35 / 70% of 874), header from 250 (empty page: 200).
- **Menus:** shared `PopoverMenu` (entries as a simple array, inert items logged; scrolls inside only if the screen is too short). Playlist "..." = PlaylistMenuNew (Add opens the Add sheet; Add to Queue works; the rest inert). Liked menu on the same component; its "Add to other playlist" opens the picker for the whole liked list.
- **Add sheet (AddToPlaylist / AddFind / AddFindResults):** tabs Songs (this playlist's recommendations), From your Liked Songs, Recently played, Albums (built, empty). Find searches YouTube Music songs; the chips are an enum, only Songs works. "+" adds at once (accent check, page updates, the Songs row refills from the reserve). The field is outside the list: 729 at rest, 714 in Find, 15 above the keyboard (pure function of the keyboard height).
- **Song row "..." card (SongMenu):** on Liked, Search result and my playlist rows (not the queue). Add to playlist (picker), Remove from this playlist (my playlists only, saved), Add to Queue, Go to Queue (opens Now Playing with the Queue); Share, Exclude, Go to radio inert. Without Remove the card keeps its bottom (867.6).
- **Picker (PickPlaylist, no Find / Sort):** saved-in playlists first, then Liked Songs, then the rest; order fixed while open. Tap adds at once without duplicates and shows the check; the Liked row likes / unlikes (disabled and checked for several songs). Cancel and Done only close.
- **Now Playing "..." popover:** (187, 64.5) 200 x 86, two items from an array: Add to playlist (picker for the current song), Add to Queue (existing queue logic).
- **Tests:** `Tests/PlaylistLogicTests/ScrollCollapseTests.swift` (bar for both resting tops, reverse, pinned, blend, empty page, collage 0 / 40 / 200 / 330 / 387 / pull-down, header 250 / 200 / 120, smoothstep, Add sheet field and tabs, song menu, picker, add / remove / addingAll, reserve refill). 98 tests total on Ubuntu.
- **Not checked (no Mac, no simulator, no Swift on the laptop):** all layout, keyboard, gestures and animations are for the phone.

**Phase 4, build 5A: playlists (0.15.0, Nikola's master prompt and plan approval, 17 Dec).** Source: Handoff-Phase4-Playlists.zip, committed unchanged into `design/` (10 boards .dc.html + PNG previews at 2.945 px/pt, `design/phase4/`); non-empty pages from the existing `design/PlaylistChill`, `PlaylistScrolled`, `PlaylistMenu` boards. Values `Sources/UI/MyPlaylistValues.swift`, strings `Sources/UI/MyPlaylistStrings.swift` + `Localizable.xcstrings` (en + mk). Views `Sources/UI/Playlist/` (MyPlaylistScreen, CreatePlaylistSheet, MyPlaylistShapes). Store `Sources/Playback/Playlists.swift`, recommendations `Sources/Playback/PlaylistRecommendations.swift`, pure logic `Sources/PlaylistLogic/` with tests in `Tests/PlaylistLogicTests` (34 tests, same Ubuntu CI job, `Package.swift` has a second target pair).
- **Accent (AppAccent, `Sources/UI/AppAccent.swift`):** one observable source, UserDefaults `accentColorHex`, default exactly `7FA8E0`; an invalid hex is ignored. The four old constants (`HomeValues.Colours.tabSelected`, `SearchValues.Recent.playingTitle`, `PlaylistValues.Colours.accent`, `QueueValues.accent`) are gone; every use reads `AppAccent.color`. The Search "liked" circle was an SVG asset with the blue baked in (`row-added`); it is now drawn (`AccentCheckCircle`) and the asset is deleted. `.tint(AppAccent.color)` at the root (system controls, carets). The system keyboard's return key stays native. Not changed: Now Playing's add button keeps its own pink check (earlier decision). Debug "Accent colour": hex field, Apply, Reset. TODO: colour picker UI in Settings (behind the N).
- **Data:** `Playlist` (id, name, createdAt, songs) and `PlaylistSong` (the app's `Song` + addedAt; videoId/title/artist/durationText/thumbnailURL/isExplicit read through it, no second song model). `playlists.json` in Application Support (Nikola: same folder as the other stores, not Documents), loaded at launch, every change written whole and atomically on a serial queue. An unreadable file is moved aside (`playlists-unreadable-<time>.json`), never overwritten. Liked songs stay in their own store.
- **Names:** "My playlist #N", lowest free N (compared trimmed, case-insensitive). Typed names trimmed; empty or whitespace-only = the suggestion. Duplicate typed names allowed (Claude's choice).
- **Collage:** first four distinct covers in playlist order = 2 x 2; fewer than four distinct covers = the first song's cover alone (or the first cover there is); no cover = placeholder (Library: the existing glass square; page header: #121416).
- **Order:** songs newest added first (an added song appears at the top). Library: pinned Liked songs, then my playlists newest created first. Library subtitle follows the Library board, "Playlist • nikola" (the brief also said "N songs"; the board has no count, so the board won; tell Claude if the count is wanted).
- **Owner label:** "nikola" is one constant (`MyPlaylistStrings.ownerName`) until the app has a user name.
- **Create sheet (Flow 1):** a `DragSheet` (unchanged component) at y 62, scrim 100% black above (the board's black), pull down / tap the black / X close without creating. UIKit text field (`CaretField`) so the caret is 3 x 40 in the accent and sits at the placeholder's left edge when empty; autocapitalised first letter, Done (check) return key, `enablesReturnKeyAutomatically` (grey while empty, as on the board). Create or Return creates, closes the sheet and pushes the new page in Library (switches to the Library tab if needed).
- **Playlist page:** empty layout = PlaylistEmpty values; with songs = PlaylistChill values (collage header, actions, chips, rows = Liked songs rows). The neutral tint of the non-empty page is the PlaylistScrolled board's (Chill's olive is a stand-in for the cover colour). Scrolled: 120 pt band (system material + #121416 62%, mask 72%) fades in once the big title's bottom passes the band (empty 82.5 pt, with songs 239 pt of scroll); empty shows the name in a glass pill, with songs the small title, and the chips pin at y 122. Back and "..." pinned. Bottom fade 300 pt (dock expanded) / 90 pt (collapsed). Glass = `.glassEffect` as everywhere (not the CSS values).
- **Recommendations (Flows 2-3):** `YTMusicRadio` for up to 3 seeds. Empty playlist: last 20 plays (weight 2 x (20 - rank)) + newest 20 liked (weight 20 - rank), sampled without replacement. With songs: the playlist's songs, newest added weighted higher (n - rank). Each seed: first page, plus the second page when the first has fewer than 8 new songs (YouTube Music often sends only the seed first). Radios interleaved round-robin, without playlist songs, seeds and duplicates; pool 24, 6 shown. Shimmer rows while loading; failure = no rows, Refresh still works. Refresh = new seeds, rows cross-fade. "+" adds at the top of the playlist (light haptic), the row slides out, the next pool song fills the bottom; after 2 playlist changes new seeds refill the pool in the background (shown rows stay). Tapping a row plays the 6 shown rows as a list from that row (context "Recommended songs"). State kept per playlist while the app runs.
- **Fallback seeds (new install):** Queen "Bohemian Rhapsody" `fJ9rUzIMcZQ`, then Rick Astley "Never Gonna Give You Up" `dQw4w9WgXcQ`, tried in order until a radio returns songs; the one used (or "none worked") is on the debug screen. Checked from the laptop on 17 Dec: every radio (also "Les") answered with only the seed and an empty second page from there, so it is not known yet whether the phone gets more; the debug lines will show it.
- **Menus and chips:** the page "..." opens the PlaylistMenu popover (10 text items); only Add to Queue works (all songs after the playing song). Chips Add / Video / Edit / Sort / Name & details visible; all inert in 5A (Add opens the Add sheet in 5B). "+ Add to this playlist", download, row dots: inert in 5A (log "not built yet").
- **Debug "Playlists":** count, file state at launch, last seeds, last fetch time and result count, fallback used, the per-seed note, "Clear all playlists" (confirm; Liked songs untouched). Copy all has an Accent and a Playlists line.
- **Decisions for 5B (already agreed, not built):** Picker changes apply at once and Cancel does not undo them. Song row "..." also on Liked songs rows and Search result rows; "Remove from this playlist" only on my playlist pages.
- **TODO (Phase 4 and later):** Liked songs "Add songs" was removed in 0.16.0 (bring it back only as a deliberate feature); picker "New playlist" is inert (create from the picker); playlist menu "Add to other playlist" inert; Albums tab of the Add sheet has no content; Find chips Playlists / Albums / Artists / Podcasts must work once those features exist (everything must work together later); Now Playing "..." menu to be filled deliberately (items as a simple array); accent colour picker UI in Settings; Share / Exclude / Go to radio inert; rename / delete playlist; Edit, Sort, Video, Name & details; recommendation limits without login (not personalised, radio-only, quality depends on seeds; no "for you" feed).
- **Not checked (no Mac, no simulator, no Swift on the laptop):** everything compiles only in CI; all layout, the caret, the keyboard, haptics and animations are for the phone to judge.

**Queue sheet fixes, 0.14.3 (Nikola's brief, 16 Dec).**
- Flutter cause: the old pull-to-close was a SwiftUI DragGesture on an area inside the panel, measured in that area's own (local) space, while the panel moved by `.offset(dragOffset)`. Each move shifted the space the finger was measured in, so the next translation was off by the last move: a feedback loop (sheet jumps back and forth every frame). Also every frame re-laid out the whole panel.
- `DragSheet` (UIKit, shared by the Queue sheet and the sleep timer): full-screen view with the scrim and the panel; SwiftUI content in a hosting controller, moved only by the panel's transform; one UIPanGestureRecognizer measured in the full-screen view. Rules in `Sources/QueueLogic/SheetDrag.swift` (tested on Ubuntu): 1:1 down; up rubber-bands to at most 6 pt (slope 0.2); scrim = configured x (1 - offset/height); close past 25% of the height or > 800 pt/s down, else spring back; critically damped springs, 0.3 s (open 0.35 s) from the current position and velocity. Pull starts anywhere outside a scroll view; on the list only when it rests at its top and the finger moves down (the list's pan waits for ours to fail); never on the reorder handles (x 341-385 below 122.75). Scrim tap and X animate out the same way; Now Playing's swipe-down is off while a panel is shown and back once it has closed. The sleep timer now also closes by pulling down.
- Debug: "Sheet drag log", last 60 events (clock at began, ms since began, state, translation y, velocity y, decision), in Copy all.
- Header pill: shows the queue's context name (same string as the Queue's "Playing <context>" line); "Library" only with an empty queue.
- Button labels: cap top stays at 39.5; no code enforced the 8 pt gap.

**Queue sheet fixes, 0.14.2 (Nikola's brief, 16 Dec, b36 vs Spotify screenshots; all in `QueueValues.swift`).**
- Scrim: plain black over all of Now Playing while the Queue sheet is open, under the sheet, default 65%, fades 0.25 s; tapping it closes the sheet. Status bar is drawn by iOS above it. Debug "Queue glass" 4th control: scrim 0-90% step 5.
- Glass defaults: regular (was clear), white fill 4% (was 8%), dim 0%, scrim 65%. Debug keys renamed `queueGlass.v2.*` so b36's stored values don't hide the new defaults.
- Edge blur bands removed; alpha fade only, 11.5 -> 12 pt, both edges.
- Text: title 19.92 -> 18.92 (x0.95; "(N)" 16.6 -> 15.77), "Playing" 12.75 -> 12.11 (x0.95), labels 12.45 -> 12.08 (x0.97), button labels 10.92 -> 10.16 (x0.93).
- Bottom button content: b36 bug, the button's ZStack lost its full-size child (fill moved to `.background`), so it was only as tall as the tallest icon and the 56.4 frame centred it: content ~15 pt low, label following the icon height. Now fixed positions: icon centred in a 24 pt box at top 8, label cap top at 39.5 (one baseline for all three).
- Header pill still shows the fixed placeholder "Library" (`NowPlayingValues.ContextTitle.text`); not changed (report only).

**Queue sheet fixes, 0.14.1 (Nikola's brief, 16 Dec, numbers measured from his Spotify vs b35 screenshots; all in `QueueValues.swift`).** Sheet geometry, cover/pitch/positions, pause circle and handles unchanged.
- Text (fixed `.system(size:)`, no text styles anywhere in the sheet, so Dynamic Type can't change it): title 24 -> 19.92 (x0.83, "(N)" 20 -> 16.6), "Playing" 15 -> 12.75 (x0.85), labels 15 -> 12.45 (x0.83), row title 16 -> 15.2 (x0.95), subtitle 14 -> 12.88 (x0.92), E badge 13 -> 11.2 (letter 9.5 -> 8.18, corner 3 -> 2.58), video icon 14 -> 12.06, button labels 14 -> 10.92 (x0.78). Frames and tops unchanged; `QueueText.capShift` moves each text so its cap top stays where it was. Edit pill, Move up / Remove and sleep timer text unchanged (not in the brief).
- Pinned header: playing row, divider (142.4) and label (154) never scroll; the label follows the section of the topmost visible row (0.2 s cross-fade; for the list part after added songs, which has no label, the text fades out and the divider stays). No labels inside the list any more (replaces the 44.8 pt second-label block). Scroll area 175 (label) / 130 (no label) to 428.4 (8 above the buttons at 436.4); first cover 12 below the top (187.0 / 142.0), bottom inset 12. Edges: 11.5 pt alpha fade (mask on a non-scrolling host view) plus progressive blur (UIVisualEffectView, systemThinMaterialDark, masked by the same gradient) at top and bottom. Edit mode keeps its board geometry, no fade.
- Bottom buttons: radius 14 -> 7, fill plain white 8% -> 10%, no glass, no border.
- Glass: `.glassEffect(.clear)` (was `.regular`), white fill 10% -> 8%, black dim 0%; no GlassEffectContainer (the app's other glass uses none). Debug screen section "Queue glass" (temporary): style clear/regular, white fill 0-25% step 2, black dim 0-40% step 5, live (UserDefaults), current values shown and in Copy all.

**Queue Build B scope (brief, kept for reference; built as 0.14.0 above):**
- Queue sheet: custom panel in Now Playing (not a system sheet), values from the boards. "Playing <context>". Now-playing row, song rows with drag handles. "Next in queue" label for userAdded songs (Nikola's addition, not in the screenshots), then divider + "Next up: Recommended tracks" for autoplay (shuffle off); shuffle on = no labels. Bottom bar Shuffle / Repeat / Timer.
- Drag handles always active, also in autoplay: long press the handle, the row lifts with a shadow, the others make room, drop changes the real play order; the source tag is kept.
- Edit pill ONLY while repeat is on (all or one), as in the Spotify screenshots. Edit mode: "Edit Queue (N)", X exits, playing song locked, selection circles, covers shift right, bottom bar "Move up" / "Remove" (dimmed until a selection), round X clears the selection. Move up = play next; Remove = out of the queue.
- Sleep timer: 5, 10, 15, 30, 45 minutes, 1 hour, End of track. Reopened: "Sleep timer - N min left" (rounded up) or "- end of track", blue check on the chosen option, "Turn off timer" row. Timer button blue while running. Deadline-based, pauses with the screen locked; End of track pauses when the song ends (also with repeat one, no replay). Not saved across launches. Debug Autoplay line adds "timer: off/<minutes>".
- Liked songs "..." glass button (44, right 16, top 62) with the PlaylistMenu-style popover: Share, Add to Queue, Add to other playlist, Exclude playlist from your taste profile; only Add to Queue works (all liked songs as userAdded, in order).

**Design backlog: playlist page with collage header (part D of the 16 Dec brief, skipped by Nikola's decision).** Boards `design/PlaylistChill.dc.html`, `design/PlaylistScrolled.dc.html`, `design/PlaylistMenu.dc.html` (+ PNGs) stay in `design/` and are built together with Phase 4 (real playlists): 2x2 collage 402 x 387 with mask fade, back + "..." glass buttons, title/owner/duration, action row at 417, pill row (Add, Video, Edit, Sort, Name & details) at 495.4 pinned under the header at y 122 when scrolled, rows from 547, "..." glass popover (x 76, y 62, width 250, radius 32, blur 40, 10 text-only items, no icons, 2-line item 64 high, others 46). `design/playlist-v3.png` is an older board (menu with icons) and is replaced by `PlaylistMenu`.

**Phase 2, screen 1: Now Playing (started 15 Dec, Nikola's go).** Source: `design/NowPlaying-values.md`, `design/NowPlaying.dc.html`, `design/icons/` (committed unchanged, `ae3122d`). Decisions by Nikola (15 Dec), on top of the values table:
- Drift keyframes come from the HTML code (`dcA`/`dcB`/`dcC`), CSS ease-in-out per segment, alternate. Capped at 30 fps.
- Cover colours c1/c2/c3 (Nikola's rule, not from the mockup; report how it looks): the three most dominant, distinct colours of the art, c1 = largest area; washed-out colours boosted to HSB saturation at least 0.5, brightness kept in 0.45...0.85 (numbers given 16 Dec). Distinct = hues at least 30° apart, or brightness at least 0.15 apart for near-grey colours (Claude's proposal, approved with the values file). In colourful art, near-grey colours borrow the hue of the art's most saturated colour. Grey or very low-colour art (Nikola, 16 Dec): its own dominant colours, kept desaturated, brightness range applied, no saturation boost; "very low-colour" = pixels with saturation 0.15 or more cover less than 10% of the opaque pixels (Claude's proposal; Nikola 16 Dec: fine as the starting limit). Near-black (brightness < 0.15) and near-white (> 0.95) pixels never count as colourful (Nikola). The debug log shows the measured colour share per cover, to tune the limit on real covers. Only if extraction fails completely: neutral blue-grey fallback #8A97A6, #5F6F85, #4D5D70 (exempt from the saturation minimum on purpose; replaced the Night drive colours).
- Glass buttons: iOS 26 Liquid Glass (`.glassEffect`). If it looks clearly different on the phone, switch to `.ultraThinMaterial` + 12% white fill + 22% border.
- Times text line height 16 pt.
- Progress bar (Nikola's proposal, not in the mockup): draggable, thickens from 7 to 12 pt with a spring while dragging, fully round (radius 6) while dragging, no knob, seek on release.
- `lyrics.svg`: the asset copy drops only its `opacity` style; the 70% is applied as tint in code.
- Open by tapping the mini bar (full screen); close with the chevron or a swipe down.
- Icons are SVG template assets. If an icon renders wrong on the phone, convert that icon's path into a SwiftUI Shape instead of retrying the asset.
- Content: the real Player's current song; if none, the hard-coded test song (L8gGHqPBuZM, used in the playback tests).
- Report honestly how the full-bleed cover looks with real art (delivered pixel size, black bars). The debug-only original-size download (`CoverArtProbe`) is removed after the cover test.

**Phase 2, screen 2: Home + dock (started 15 Dec, Nikola's go). Status: built (0.10.0 b25), waiting for the phone test and the native/custom screenshots.** Source: `design/Home-values.md`, `design/Home.dc.html`, `design/icons/` (home, search, library, dock-play, dock-pause; committed unchanged). Values: `Sources/UI/HomeValues.swift` (approved by Nikola 15 Dec). Strings: `Sources/UI/HomeStrings.swift` + `Resources/Localizable.xcstrings` (English; Macedonian later).
- Decisions by Nikola (15 Dec): Search tab keeps the old unstyled phase 1 search list until the Search design arrives; Library is an empty placeholder (both replaced in 0.11.0). Debug screen = long press on "N" (from 0.11.0 the "N" is only on Library; Home's header is the title alone) (the old build-number bar is gone; the build number is on the debug screen). Tapping a Recently played card or Quick picks tile plays only that song (queue comes in the Player phase). Playback failed: tapping the mini player opens the error sheet with Retry. Recently played max 10. History: a song counts once per queue entry when it first makes sound; kept on the phone (`play-history.json` in Application Support), newest 500.
- Claude's choices (not in the mockup, report if wrong): the dock expands when the tab changes (otherwise a collapsed dock on the non-scrolling Library placeholder could not bring Search back); the collapse rule compares each scroll callback with the previous one, as the mockup compares scroll events, so a very slow drag (under 3 pt per frame) may not collapse; marquee pauses under Reduce Motion; "N" is a placeholder string (no user name in the app yet). Playlists section not built (no playlists yet).
- Dock: two versions in one build, switched on the debug screen ("Native TabView dock (comparison)", off = custom). Custom = `.glassEffect` overlay at the mockup's absolute positions. Native = `TabView` + `.tabBarMinimizeBehavior(.onScrollDown)` + `.tabViewBottomAccessory`; expected not to match (system shapes and sizes; minimised it shows only the selected tab and Search, not Home + Library circles; the accessory shows even without a song). Choose after the screenshots.
- Not checked (no Mac, no simulator): any of the layout. The 3x screenshots decide. Things to watch: text baselines in the mini player (placed by font ascender), the 550 weight (UIFont raw 0.265), the blob blur (same CSS-profile masks as Now Playing, sigma 80), whether `.ignoresSafeArea()` puts the list content at exactly 62 pt, glass fading with opacity during the collapse.
- Next: Nikola installs b25 and takes screenshots (both docks, expanded/collapsed, top/scrolled); Claude overlays them on the mockup and reports differences in pt; Nikola picks native or custom; then swiftui-pro review.

The `swiftui-pro` skill is installed at project scope (see "Installed skills"). Toolchain: Xcode 27.2, iOS 27.2 SDK, deployment target iOS 26.0; iOS 27-only APIs need `if #available(iOS 27, *)` unless Nikola raises the target. Phase 1 still has three open acceptance items (above); they can run alongside phase 2 whenever Nikola chooses.

Later candidates (not scheduled):
- Fresh taps are still about 2.1-4.8 s: fetch 1.2-1.8 s (3.2-3.6 s for the first after launch, which loads the player script) plus buffer 0.6-2.9 s. In the slow cases the time goes before AVPlayer's first data (e.g. nctfY1Qon_g 2.8 s with 4.3 MB/s observed in 0.8.3), not into download speed.
- The Next-button logging gap.
- Both are covered by the measurement build below.

**Candidate for a later step: measurement build (planned 15 Dec as 0.8.4 (16); that number went to the toolchain build, so it gets the next free version). Not built; Nikola deferred it.** Goal: find where the time before AVPlayer's first byte goes on fresh taps, and close the logging gap. Measure only; any fix is proposed afterwards.
1. Next-button logging gap (`Player.swift`, `next()`): when Next advances to a prepared song via `advanceToNextItem`, write the "Links per song" line for the skipped song and start a tap-to-sound entry for the new one, marked "prepared".
2. Pre-first-byte split per fresh tap, on the debug screen:
   - AVPlayer side: item created, `readyToPlay`, first access-log entry, first loaded range.
   - Network side: optional 2-byte Range probe (`bytes=0-1`) to the same googlevideo URL at the same moment, with `URLSessionTaskMetrics` (DNS, connect, TLS, first byte). Debug toggle, off by default.
   - Reading: slow probe means cellular or connection setup (fix idea: warm the connection early); fast probe means AVPlayer start-up (fix on the player side).
3. Next free version (0.8.5 or later), CI build, IPA `MusicApp-<version>-b<build>.ipa` in the artifact and `build/ipa/`.
4. Phone test (mobile data, no VPN): about 10 fresh taps with the probe on and 5 with it off, a few fast Nexts; run the 30-minute pause test and start the battery test on the same build.
5. Results into PLAN.md, commit, push.
- No fork change. Risk: the probe's own connection may warm the host for AVPlayer and flatter the numbers, hence the on/off comparison.

**Speed step, the "wait" part: done (15 Dec 2026).** History and measurements below. At the start, tap-to-sound on mobile data without a VPN was 7-8 s. The target is under 2 s.
- Breakdown:
  - fetch: 1.3-2.9 s
  - "wait": 3.5-5.9 s
  - buffer: about 1 s
- Investigate "wait" first; it is unexplained. Starting point, from reading the fork's code (not yet measured):
  - "Wait" is `Stream.waitUntilAvailable()`. It sleeps until `availableAt`, which is set to the response time plus the total `waitDuration` of the preroll ads in the player response (`InnerTube+PrerollAds.swift`).
  - The code says asking for the stream earlier can make it fail permanently (YouTubeKit issue #94).
  - So the questions are:
    - which client's response carries the ads
    - whether another client returns none
    - whether the wait is needed for audio-only streams
- Measure before changing anything, and propose any fork change before making it.
- Findings so far (reading the code, 2026-12-15):
  - The fork asks tvSamsung, visionOS and web at once and keeps one stream per itag, first client wins, so the m4a audio almost always comes from tvSamsung and its ads set the wait.
  - The ad timer starts when that response arrives, so the real ad wait is the measured "wait" plus part of "fetch".
  - yt-dlp uses the same formula (sum of preroll ads, skippable ads up to the skip point, no cap, all clients). "Early request fails permanently" is not proven anywhere.
- Step 1, measurement build 0.8.1 (13), results (2026-12-15, mobile data, no VPN, 20 extractions: 19 succeeded, 1 age-restricted refused by every client):
  - visionOS: OK, no ads and itag 140 in all 19; fastest, 97-186 ms. It returns 139 but not 18.
  - tvSamsung: 1 ad in all 19, wait 5.0 s (17) or 6.0 s (2); 200-280 ms. Every chosen stream came from it.
  - web: 1 ad in 18, wait 5.0 s (10) or 6.0 s (8); 195-304 ms; once UNPLAYABLE "The page needs to be reloaded."
  - Tap-to-sound 7.1-10.6 s: fetch 1.2-1.7 s (outliers 2.4-3.2 s; the first fetch after launch 3.2 s), wait 3.5-6.0 s, buffer 0.75-3.2 s (median about 1.6 s).
  - tvSamsung links: life 359 min; AVPlayer's observed throughput 8.7-64 Mbit/s, no throttling.
  - The 1352 ms tap-to-sound entry (SR0UoyWASuc) was a replay from a cached link: the entry shows that link's original fetch/wait, but the real time was about 1.3 s.
  - Expected after removing the wait: about fetch + buffer, roughly 2.5-3 s. The 2 s target needs fetch or buffer work too.
- Step 2 (0.8.2): choose the stream with the earliest `availableAt` (visionOS wins), keep the other clients' links as fallbacks if a link fails to start, stalls past the buffer timeout before sound, or fails while downloading. Each fallback is used once per song, before the existing retries; network errors keep the old retry path. The debug screen's "Links per song" logs client, expiry, played time, download speed (AVPlayer's own log), last HTTP error and fallback; plus a per-client summary.
- Cancelled: the early-request test (step 2's other branch). Left out on purpose: demoting a client after repeated failures in a session.
- Step 3 results, 0.8.3 (15), 2026-12-15 3:30-3:49 PM, mobile data, no VPN, 25 extractions, 0 not available, no bot checks:
  - visionOS chosen every time; 22 visionOS links and 1 tvSamsung link logged; link life 360 min.
  - Tap-to-sound, fresh extraction (12 songs): 2.2-4.2 s, median about 2.9 s. L8gGHqPBuZM, the first after launch, 3.9 s (fetch 3.2 s). The 403 song FxQXESWOgco 6.7 s.
  - Tap-to-sound, song already prepared (7 songs): 0.45-1.85 s. The extraction was done before the tap; the rest is buffer.
  - Fetch 1.2-1.8 s (3.1-3.2 s for the first two after launch).
  - Buffer 0.4-2.9 s. Slowest: nctfY1Qon_g 2.9 s, RvD_jGa8H_Q 2.5 s, _JLdan0Wc20 2.4 s, hYIbkRJIIhE 2.2 s. In these, most of the time passes before AVPlayer's first data arrives (first data at +2.0 to +2.8 s), and at 1.8-4.3 MB/s the first seconds of audio (about 160 KB) take well under 0.1 s. So the delay is latency before the first byte (cellular, connection setup to a new googlevideo host, or AVPlayer's own start-up), not download speed. Not proven which.
  - Download speed per link (AVPlayer observed): 1.6-8.7 MB/s, visionOS median 3.0 MB/s; tvSamsung 4.6 MB/s (one link). No throttling.
  - 403 at start: 1 of 22 visionOS links (FxQXESWOgco), fallback worked as designed (see "Done and tested").
  - Long songs played to the end with the phone locked, next songs followed on their own, gaps 6 ms, background extractions 1.4-1.9 s.
  - EarPods connected at 3:33:29; playback continued.
- Step 2 results, 0.8.2 (14), 2026-12-15 2:37-2:38 PM, mobile data, no VPN, 18 extractions, 0 not available:
  - visionOS chosen every time; no ad wait. tvSamsung and web still had 1 ad (5-6 s).
  - Tap-to-sound (as logged): fresh extraction 2.2-3.4 s (first after launch 4.7 s, cold fetch 3.5 s); next song already prepared 0.4-1.9 s. Buffer 0.3-2.0 s. Fetch 1.3-1.8 s (3.0-3.5 s for the first two after launch).
  - Links: 16 visionOS links logged, link life 360 min. No song played to the end (all stopped by the next tap after 0-11 s), so long-song behaviour is still untested.
  - 403 at start on 3 of 16 visionOS links: E8jFRATenEA once, 9DnD1vndkps twice in a row. Error `NSURLErrorDomain -1 < CoreMediaErrorDomain -12660` (HTTP 403), 0 KB loaded. AVPlayer wraps the 403 in NSURLErrorDomain, so the app treated it as a network error: 5 s back-off, new extraction, no fallback. The retry counter resets after each successful extraction, so a song that always gets 403 would have retried forever. Real waits: E8jFRATenEA about 8 s from the failure (11 s from the tap); 9DnD1vndkps about 13.5 s from the first failure (15 s from the tap). The logged tap-to-sound (2177 ms, 1587 ms) only counted the last attempt. Fixed in 0.8.3.
  - First extraction: tvSamsung answered with a bot check ("Sign in to confirm you're not a bot") while visionOS was fine; extraction succeeded, no back-off. Because tvSamsung returned no progressive stream, the fork made one extra request (mediaConnectFrontend). Watch whether tvSamsung bot checks recur.
  - "Links per song" showed "no transfer time": AVPlayer's `transferDuration` is only filled for HLS. 0.8.3 uses its observed bitrate.
  - LNuVMifQsUg "buffered at start: 0.0 s", loaded ranges 0.0-0.0, no startup time: a measurement quirk (AVPlayer reported "buffer full" with the whole file, 3968 KB, downloaded, before updating its loaded ranges); it played normally.
  - Tap-to-sound entries for songs that were already prepared show the prepare's fetch/wait lines, which is misleading; the total is right.

## Rules for Claude Code
- Before changing any file, creating the repo, committing or pushing: describe the change and wait for Nikola's go-ahead.
- Talk to him in English. Be critical; flag risks briefly.
- Check current docs before relying on an API, library version or runner label. Do not guess.
- Never ask for or store Apple ID credentials. None go in the repo or CI secrets.
- UI work from phase 2 on: show a true-size mockup first; show motion as a video or interactive demo. Navigation behaves like native iOS.
- Every IPA has a unique file name with version and build number, e.g. `MusicApp-0.4.1-b7.ipa`, both in the GitHub artifact and in the local build folder.
- Nikola's mockup values (padding, spacing, sizes, colors) win over any skill's advice such as SwiftUI Pro's "avoid hard-coded padding". Mockups are built 1:1.
- **Plugins and skills during UI work (phase 2 on).** Nikola's mockups come first and are built 1:1; his values win over any plugin or skill. Account plugins are off unless Nikola asks for one by name for a specific task:
  - **frontend-design:** not used. It is web-oriented and chooses its own look.
  - **design:\*** (critique, design-system, ux-copy, accessibility-review, handoff): only on request, as a report. Its findings are listed for Nikola and never applied on their own.
  - **superpowers:** its process skills (brainstorming, writing-plans, TDD, subagents, worktrees, finishing-a-branch) are not invoked automatically. Its start-up instruction to "always invoke skills first" does not apply here; PLAN.md's rules and Nikola's instructions come first. Used only when Nikola names one.
  - **swiftui-pro** (project skill) stays allowed for code review, with the existing rule that mockup values win.
  - If any plugin or skill advice conflicts with a mockup value, keep the mockup value and mention the conflict briefly. Don't change it.

## Installed skills
Project scope, in `.claude/skills/`, committed with the repo. Pinned copies: no `npx`, no marketplace, no auto-update.
- **swiftui-pro** (installed 2026-12-15). Source: `twostraws/swiftui-agent-skill`, folder `swiftui-pro/`, commit `f2920b63995263f57b3e198674e89a602efba6d2`, skill version 2.0.0, MIT (LICENSE copied in). Text only, no scripts or network. Why: reviews Swift/SwiftUI for outdated APIs, data flow, accessibility and performance; reports problems and suggests unrelated modernization separately instead of applying it. Update: replace the folder from a newer commit and record it here. Remove: `git rm -r .claude/skills/swiftui-pro` and commit.
- Considered and skipped (2026-12-15):
  - **ui-ux-pro-max** (`nextlevelbuilder/ui-ux-pro-max-skill`, commit `2fb3173`): web-oriented (GSAP, CSS tokens, Google Fonts); its "Music Streaming" profile prescribes a dark vibrant style with social features, against the product and the mockups; its SwiftUI data targets iOS 16-17; largest context cost. If wanted in phase 2: manual invocation only (`disable-model-invocation: true`), no `--design-system`/`--persist`/`--preview`, review checklist only.
  - **mobile-ios-design** (`wshobson/agents`, plugin ui-design 1.0.5): generic and dated (iOS 16-18 examples), mostly repeats swiftui-pro, its sample styling (blue accents, shadowed cards) pushes against the mockups.

## Product
Lightweight, minimalist, personal music app using YouTube Music as the source, inspired by Liner. Eventually: search, discovery, playlists, liked songs, library, synced lyrics, queue. No podcasts, social, ads or gamification.

Do not copy code from tryliner/desktop: its license forbids running builds against non-Liner servers. Design inspiration only.

## Setup
- Device: iPhone 17, iOS 27.2 beta
- Computer: Arch Linux laptop, no Mac
- Sideloading: SideStore (already opens and refreshes). He also has LiveContainer; install this app directly in SideStore, not inside it. Free account: 3 active apps, 7-day expiry.

## Decisions
- SwiftUI, iPhone first. No web version. Linux later, after daily use on iPhone.
- On-device audio extraction with YouTubeKit, local method only. Uses the fork naturelvr/YouTubeKit: 0.4.12 plus bishoe01's d55ac022 (caches the preprocessed player script) plus per-client playability reports plus per-client timing/ads/itags reporting plus allStreams, pinned to commit 367dbeb (tag 0.4.12-musicapp.4). Rollback: alexeichhorn/YouTubeKit exactly 0.4.12 (see "Status and handoff" for what the app must drop).
- Search through YouTube Music's unofficial internal API.
- AVFoundation and MediaPlayer for playback and lock screen.
- Later: LRCLIB for lyrics, Supabase for sync.
- Private repo. GitHub Actions builds an unsigned IPA; SideStore signs it.
- Rejected: Flutter (less native), wrapped web app (heavier). Home server is the fallback only if on-device extraction fails.

## Performance and reliability
Priority from the start: light, fast, clean.

Targets on iPhone 17 (rough; revise with me after phase 1):
- Cold launch until usable: under 1 s
- Tap song to sound on Wi-Fi: under 2 s
- Next song in queue: no noticeable wait
- Scrolling: no visible stutter
- Installed app size: under 30 MB

Status (build 15, mobile data, no VPN): tap-to-sound is 0.45-1.85 s when the song was already prepared, 2.2-4.2 s for a fresh tap (was 7-8 s in build 11). Build 16 (same code, Xcode 27.2): fresh taps about 2.1-4.8 s, launch 185 ms, installed .app 3.3 MB. The 2 s target is not met for fresh taps; see "Status and handoff".

Rules:
- All Swift for now. No Rust, Tauri or web UI. Decide Linux technology later.
- YouTubeKit is the only outside library unless I approve another.
- Keep search and extraction separate from the rest of the app.
- Failed playback shows the error and recovers; the app never gets stuck.
- Search cancels outdated requests and caches results.
- Prepare the next song in advance. Load cover art at display size and cache it.
- Save the library on the phone. Long lists load lazily.
- No analytics, polling or background work beyond playback.
- Any downloading of stream data must use HTTP Range requests. YouTube throttles requests without Range (build 6 probe: 34 KB/s without, 2.4 MB/s with).
- From phase 1, record launch time and tap-to-sound time on a hidden debug screen. Also check memory and battery use, and tell me how you measured them.

## Phase 0: build chain (target Dec 14-20)
1. Private repo, XcodeGen `project.yml`, one-screen SwiftUI app. Set the deployment target to iOS 26.
2. Workflow on a macOS runner: generate the project, `xcodebuild` for `iphoneos` with `CODE_SIGNING_ALLOWED=NO`, zip `Payload/<App>.app` into an `.ipa`, upload as artifact. Manual trigger, to save the limited private-repo Mac minutes.
3. Nikola downloads the artifact, unzips it and installs the IPA with SideStore.

Done when: the app opens and SideStore refreshes it.

## Phase 1: playback proof (target Dec 21 - Jan 3)
Build in this order, testing on the phone after each:
1. Play one hard-coded video ID: resolve with YouTubeKit, pick an audio-only stream AVPlayer can play (m4a), show errors on screen.
2. Background audio: `UIBackgroundModes: audio`, `AVAudioSession` category `.playback`.
3. Search field and results list (songs only), tap to play.
4. Queue from results. Resolve the next stream URL before the current song ends; this is the likely failure while locked.
5. Lock screen: `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` (play, pause, next, previous).
6. Handle interruptions and expired stream URLs (resolve again after a long pause).

Keep extraction and search behind small interfaces so either can be replaced.

No design, library, playlists, lyrics, sync or downloads.

## Acceptance (on the real iPhone)
- [ ] Installs and refreshes through SideStore (installs: yes; 7-day refresh not confirmed)
- [x] Search returns songs; tapping one plays it
- [x] Three songs in a row with the screen locked
- [x] Lock screen play, pause and next work
- [ ] After a 30-minute pause, resume works and the next song still starts (not tested; the resume logic is in build 11)
- [x] Works on Wi-Fi and mobile data

If extraction fails: record the exact error, check for a newer YouTubeKit, then discuss the home-server fallback before building it.

## Findings and cancelled work (2026-12-15)
- Cause of the "Not available" failures (builds 9-10, e.g. "Les" L8gGHqPBuZM, "Comforter" mARrSlRAgd8): a NextDNS blocklist rewrote YouTube's addresses (www.youtube.com and googlevideo.com) to non-Google servers in Albania. With it removed, every song plays. If many songs show "Not available" again, check DNS first: www.youtube.com and googlevideo.com must resolve to Google addresses.
- Mullvad VPN: YouTube flags some VPN servers (bot checks, refusals), and a server in a country without the song gives a real "Not available". Over VPN, tap-to-sound was 16-20 s. Prefer no VPN.
- Cancelled: option A (play another upload of a refused song) and all PO-token work (WEB_REMIX with a PO token, token server, laptop test). Sign-in and a home server stay off the table.

## Later phases (estimates, ~5 hours a week)
Design Jan 4-17, player Jan 18 - Feb 7, library Feb 8-28, discovery and lyrics Mar 1-21, polish Mar 22 - Apr 4. Sync and Linux after that. Each needs its own approval.
