# Music app: spec and build plan (phases 0 and 1)

Name is not decided. Working repo name: `music-app` (confirm with Nikola).
GitHub: `naturelvr`. Spec approved by Nikola on 2026-12-14.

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
- On-device audio extraction with YouTubeKit, local method only. Uses the fork naturelvr/YouTubeKit: 0.4.12 plus bishoe01's d55ac022 (caches the preprocessed player script) plus per-client playability reports, pinned to commit 997268a (tag 0.4.12-musicapp.2). Rollback: alexeichhorn/YouTubeKit exactly 0.4.12.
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

Status: the 2 s tap-to-sound target is not met yet (build 6: 2.8-4.2 s for later songs, 5.8 s for the first after launch). Revisit after phase 1.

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
- [ ] Installs and refreshes through SideStore
- [ ] Search returns songs; tapping one plays it
- [ ] Three songs in a row with the screen locked
- [ ] Lock screen play, pause and next work
- [ ] After a 30-minute pause, resume works and the next song still starts
- [ ] Works on Wi-Fi and mobile data

If extraction fails: record the exact error, check for a newer YouTubeKit, then discuss the home-server fallback before building it.

## Findings and cancelled work (2026-12-15)
- Cause of the "Not available" failures (builds 9-10, e.g. "Les" L8gGHqPBuZM, "Comforter" mARrSlRAgd8): a NextDNS blocklist rewrote YouTube's addresses (www.youtube.com and googlevideo.com) to non-Google servers in Albania. With it removed, every song plays. If many songs show "Not available" again, check DNS first: www.youtube.com and googlevideo.com must resolve to Google addresses.
- The app doesn't work through Mullvad VPN: YouTube flags VPN IP addresses (bot checks, refusals). Use it without a VPN.
- Cancelled: option A (play another upload of a refused song) and all PO-token work (WEB_REMIX with a PO token, token server, laptop test). Sign-in and a home server stay off the table.

## Later phases (estimates, ~5 hours a week)
Design Jan 4-17, player Jan 18 - Feb 7, library Feb 8-28, discovery and lyrics Mar 1-21, polish Mar 22 - Apr 4. Sync and Linux after that. Each needs its own approval.
