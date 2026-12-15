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

**Current build:** 0.8.1, build 13 (measurement build; build 12 failed to compile and was not shipped).
- IPA: `MusicApp-0.8.1-b13.ipa`, both the GitHub artifact and `build/ipa/`.
- Previous: 0.8.0 build 11 (`MusicApp-0.8.0-b11.ipa`, commit `667712d`).

**Open items**
- The 30-minute pause test was not tested. That acceptance item is still open.
- Battery test: not done. The debug screen has a start/stop battery test.
- SideStore 7-day refresh: not yet confirmed on the free account.
- Unexplained 'Previous session stopped while playing in background' entry (5:59 AM, 15 Dec); cause unknown, possibly the app was closed or a new build installed; watch if it recurs.

**Known problems and lessons**
- **"Not available" piling up? Check DNS first.** Once, a NextDNS blocklist rewrote www.youtube.com and googlevideo.com to non-Google servers, and many songs failed. Both names must resolve to Google addresses.
- **VPN:**
  - YouTube flags some VPN servers (bot checks, refusals).
  - A server in a country where a song isn't licensed gives a real "Not available".
  - Over a VPN, tap-to-sound was 16-20 s, against about 7 s without.
- **Range requests:** any download of stream data must use HTTP Range requests. Without them YouTube throttles to about 34 KB/s.
- **IPA names:** every IPA name is unique and includes the version and build: `MusicApp-<version>-b<build>.ipa`.
- **YouTubeKit fork pin:** `naturelvr/YouTubeKit` at commit `5ec98a9` (tag `0.4.12-musicapp.3`, branch `perf/preprocessed-cache`). It's 0.4.12 plus bishoe01's d55ac022 (preprocessed player cache) plus per-client playability reports plus, per client, response time, preroll ad count and wait, and itags, and `Stream.source` (measurement only; extraction unchanged). Previous pin: `997268a` (tag `0.4.12-musicapp.2`). Rollback: `alexeichhorn/YouTubeKit` exactly 0.4.12; the app must then stop using `playabilityReports`, the per-client timing fields and `Stream.source` (`YouTubeKitResolver.swift`). Each fork change gets its own tag.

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
- Step 1, measurement build 0.8.1 (no behaviour change): the debug screen's "Clients per extraction" list shows, per extraction, the chosen itag and its client, and per client the response time, preroll ads and wait, and itags. Nikola plays 10-12 songs on mobile data and pastes "Copy all".
- Step 2 depends on the data: prefer the stream with the earliest `availableAt` if another client has m4a without ads; otherwise a controlled early-request test (a few songs, small Range request, stop at the first bot check). Not built yet.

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
- On-device audio extraction with YouTubeKit, local method only. Uses the fork naturelvr/YouTubeKit: 0.4.12 plus bishoe01's d55ac022 (caches the preprocessed player script) plus per-client playability reports plus per-client timing/ads/itags reporting, pinned to commit 5ec98a9 (tag 0.4.12-musicapp.3). Rollback: alexeichhorn/YouTubeKit exactly 0.4.12 (see "Status and handoff" for what the app must drop).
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
