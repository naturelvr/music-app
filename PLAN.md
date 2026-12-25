# Vela: how it is made

What is true now. What was built and why, build by build: `HISTORY.md`. What comes next: `ROADMAP.md`. Decisions about the look: `design/`.
A new chat reads this file and `ROADMAP.md` first.

Name: **Vela** (Nikola, 22 Dec 2026; display name only). Repo `music-app`, product `MusicApp` and bundle ID `com.naturelvr.musicapp` stay, so
updates install in place. GitHub: `naturelvr`.

## Now (25 Dec 2026)

- **0.52.0 (b123), the clean-up, is on the phone and tested** by Nikola: "I tested 52 and everything works perfectly." No known bugs.
- **0.53.0 (b126) and 0.54.0 (b132)** (first start; accounts with email or Google) are on the phone and tested by Nikola: "it has a few bugs".
- **0.55.0 (b137) is on the phone and tested** by Nikola on 25 Dec: "everything works perfectly". No known bugs.
- **0.56.0 (b138)**, one app icon in white and grey and the grey letter instead of Google's picture, is built and waits for Nikola's test.
- **0.57.0**, the lyrics (line to line as on Linux, calm jumps, fetched early), is built (b139). Nikola found a twitch at line changes; **0.57.1** with the fix is built (b144) and waits for Nikola's test: `ROADMAP.md`.
- **0.58.0 (b146)**, library syncing and the icon on pure black, is built and waits for Nikola's test. Nikola signs out in 0.57.1 first and tries it with the test account: `ROADMAP.md`.
- The Linux app is built in a chat of its own (`LINUX.md` on `claude/linux-trial-8bd062`). After 0.58.0: the shared queue (0.59.0).
- **Version 1.0.0 is the final part** (Nikola, 26 Dec: "I think that the final part should be named version 1.", "Yes, after testing"). The shared queue is 0.59.0, fixes after it 0.59.x; 1.0.0 is the same app without new features, once Nikola has tested it and it works. "Beta" leaves Import if it was tried with real export files by then.
- Skipped for good, don't ask again: the 30-minute pause test and the battery test (Nikola, 23 Dec).

## Where things are

| Folder | What |
|---|---|
| `Sources/*Logic` | Rules without iOS, tested on Ubuntu (`Package.swift`, `Tests/`). Part of the one app target, so every type name must be unique in the app |
| `Sources/Extraction`, `Sources/StreamLogic` | Links to the songs: direct ones first, then YouTubeKit |
| `Sources/Search`, `Sources/BrowseLogic` | YouTube Music's search, artist, album and playlist pages |
| `Sources/Playback` | The player, the queue, autoplay, crossfade and DJ, saved songs, moving covers, and everything kept on the phone |
| `Sources/Import`, `Sources/StatsLogic` | Import music; Your listening |
| `Sources/Account`, `Sources/AccountLogic` | Signing in (email, Google), the keys (Keychain), saving the library to the account, deleting (0.54.0) |
| `Server` | What runs at Supabase (`vela.sql`) and how it was set up (`SETUP.md`) |
| `Sources/UI` | The pages. Numbers from the drawings stand in the `...Values.swift` files |
| `Sources/Debug` | The hidden Debug page and its report (hold the profile button in Library) |
| `design/player-0.35/SPEC.md`, `ICONS.md`, `CROSSFADE.md` | The player: every position and movement; all icons; crossfade |
| `design/AUDIT-2.md` | What was looked at and decided on 23 Dec |

Kept on the phone in Application Support, each file twice (`SafeFile`): liked songs, playlists, Library, history, imported history, recent
searches, the own name and photo (`profile.json`, from 0.53.0). The queue has a file of its own (`queue.json`). Songs, covers, Home and lyrics are in Caches.

## How a build is made

1. The list is agreed with Nikola. What changes the look is drawn first.
2. Work on a branch. Logic gets tests. What can go wrong on the way from song to song, or with real data, is tried in the simulator on a test
   branch; its files never go into `main`.
3. `MARKETING_VERSION` in `project.yml`, merge into `main`, then `gh workflow run build.yml -R naturelvr/music-app -f runner=xcode-27`. The build
   number is the number of the run. Pushes never start a build.
4. **One run at a time. While one is queued: no push and no other build.** If GitHub cancels it because no Mac is free, the same run is
   started again until it runs.
5. On GitHub the IPA is locked, because the project is public (from 0.54.0). `scripts/open-ipa.sh` opens it with the key in
   `~/.config/vela/ipa.key`, which is only on the laptop. If the key is lost: make a new pair (`scripts/ipa-lock.pem`) and build again.
   It goes to `build/ipa/MusicApp-<version>-b<number>.ipa` (on the laptop only) and to Nikola, with a list of what to test.
6. Results go into `HISTORY.md`, `ROADMAP.md` and "Now" above.

Good to know:
- The logic tests also run on the laptop in a minute, with the Swift from the Linux trial (6.4.4): `build/linux/swift/usr/bin/swift test
  --scratch-path build/swift-tests` (whole paths). The run on Ubuntu still decides.
- The build needs three GitHub secrets, `VELA_SERVER_URL`, `VELA_SERVER_KEY` (the publishable key) and `VELA_GOOGLE_ID`, and stops at once
  without them. The simulator test uses a stand-in server (`Tools/Test/server.py`, on the test branch), never the real one.
- Xcode 27.2, iOS 27.2 SDK, target iOS 26.0, Swift 6. The tests on Ubuntu use Swift 6.2.1. Changing calls inside `#expect` don't compile.
- Code that waits (`copyNextSampleBuffer`) never runs on the threads async work shares: it stopped all loading once (0.49.0).
- Never touch `RootHostingController` (build 31): it keeps the keyboard from moving the pages.
- In UI tests on GitHub's Mac, looking for an element stops the app for seconds; the app sends a Darwin notification instead.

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
Lightweight, minimalist, personal music app using YouTube Music as the source, inspired by Liner. No podcasts, social, ads or gamification.

Do not copy code from tryliner/desktop: its license forbids running builds against non-Liner servers. Design inspiration only.

## Setup
- Device: iPhone 17, iOS 27.2 beta
- Computer: Arch Linux laptop, no Mac. No Swift on it: logic tests run on Ubuntu, the app is built and tried on GitHub's Macs.
- Sideloading: SideStore (already opens and refreshes). He also has LiveContainer; install this app directly in SideStore, not inside it. Free account: 3 active apps, 7-day expiry.

## Decisions
- SwiftUI, iPhone first. No web version. Linux later, after daily use on iPhone.
- On-device audio extraction with YouTubeKit, local method only. Uses the fork naturelvr/YouTubeKit: 0.4.12 plus bishoe01's d55ac022 (caches the preprocessed player script) plus per-client playability reports plus per-client timing/ads/itags reporting plus allStreams, pinned to commit 367dbeb (tag 0.4.12-musicapp.4). Rollback: alexeichhorn/YouTubeKit exactly 0.4.12 (what the app must drop then: `HISTORY.md`, "YouTubeKit fork pin").
- Search through YouTube Music's unofficial internal API.
- AVFoundation and MediaPlayer for playback and lock screen.
- Lyrics: Better Lyrics, LRCLIB and Lastwave, each answer checked first (`ROADMAP.md`, 0.48.0).
- Syncing: the library in 0.58.0, then the shared queue. Decisions in `LINUX.md` (Linux branch).
- GitHub Actions builds an unsigned IPA; SideStore signs it. The repo is public: no personal data, recordings, pictures of other apps, lyrics or export files in it, not in the tests either.
- Rejected: Flutter (less native), wrapped web app (heavier). Home server is the fallback only if on-device extraction fails.

## Performance and reliability
Priority from the start: light, fast, clean.

Targets on iPhone 17 (rough; revise with me after phase 1):
- Cold launch until usable: under 1 s
- Tap song to sound on Wi-Fi: under 2 s
- Next song in queue: no noticeable wait
- Scrolling: no visible stutter
- Installed app size: under 30 MB

How long things really take, build by build: `HISTORY.md`.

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

## Findings and cancelled work (2026-12-15)
- Cause of the "Not available" failures (builds 9-10, e.g. "Les" L8gGHqPBuZM, "Comforter" mARrSlRAgd8): a NextDNS blocklist rewrote YouTube's addresses (www.youtube.com and googlevideo.com) to non-Google servers in Albania. With it removed, every song plays. If many songs show "Not available" again, check DNS first: www.youtube.com and googlevideo.com must resolve to Google addresses.
- Mullvad VPN: YouTube flags some VPN servers (bot checks, refusals), and a server in a country without the song gives a real "Not available". Over VPN, tap-to-sound was 16-20 s. Prefer no VPN.
- Cancelled: option A (play another upload of a refused song) and all PO-token work (WEB_REMIX with a PO token, token server, laptop test). Sign-in and a home server stay off the table.
