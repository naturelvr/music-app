# Music app: spec and build plan (phases 0 and 1)

Name is not decided. Working repo name: `music-app` (confirm with Nikola).
GitHub: `naturelvr`. Spec approved by Nikola on 2026-12-14.

## Status and handoff (2026-12-15)
A new chat should be able to continue from this file alone. Read this section, then the rules below.

**Standing rules (summary; full list under "Rules for Claude Code")**
- Confirm before any change: describe it and wait for Nikola's approval before editing files, committing, pushing, building or changing the YouTubeKit fork. Report findings and the proposed fix first.
- English only. Be critical; flag risks.
- Don't start the next step until Nikola confirms the current one on the phone.
- Nothing goes upstream (issues, PRs) without asking. YouTubeKit is the only outside library.

**Done and tested on the iPhone**
- Phase 0: build chain. GitHub Actions (`macos-26`, Xcode 26.6) builds an unsigned IPA; SideStore installs it.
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

**Current build:** 0.8.3, build 15. IPA `MusicApp-0.8.3-b15.ipa`, both the GitHub artifact and `build/ipa/`. Commit `bc59af9`; fork unchanged (`0.4.12-musicapp.4`). Fixes from the 0.8.2 test: a 403 now falls back to the next client; tap-to-sound counts failed attempts; "Links per song" shows the real error and AVPlayer's observed speed; the background-session entry shows when the session was last seen playing. Not yet tested on the phone.
- Previous: 0.8.2 build 14 (`MusicApp-0.8.2-b14.ipa`): visionOS first, other clients as fallbacks.
- Previous: 0.8.1 build 13 (`MusicApp-0.8.1-b13.ipa`), the measurement build; build 12 failed to compile and was not shipped. Before that 0.8.0 build 11 (commit `667712d`).

**Open items**
- The 30-minute pause test was not tested. That acceptance item is still open.
- Battery test: not done. The debug screen has a start/stop battery test.
- SideStore 7-day refresh: not yet confirmed on the free account.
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

**Next step: speed.** Tap-to-sound on mobile data without a VPN is 7-8 s. The target is under 2 s.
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

Status: the 2 s tap-to-sound target is not met (build 11, mobile data, no VPN: 7-8 s). This is the next step; see "Status and handoff".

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
