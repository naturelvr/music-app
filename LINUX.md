# Vela on Linux

The small trial: one window on Nikola's laptop that searches YouTube Music and plays a song. It answers two questions: do songs play here,
and can it look like Vela? The full Linux app comes later, page by page, each drawn first (`ROADMAP.md`). No account and no syncing in the trial.

## Decisions

| Nr | Question | Nikola's answer | Date |
|---|---|---|---|
| 1 | How Vela reaches YouTube here | Over Mullvad: Nikola switches to a server where Vela plays. Vela stays inside the VPN and changes nothing in Mullvad | 25 Dec |
| 2 | Built with | Qt (Qt Quick) for the window, Vela's own Swift rules behind it, shared with the iPhone app. The piece that connects the two is written by us and is the main risk; the trial tests it. Not chosen: GTK with Swift, Qt without Swift, Electron | 25 Dec |
| 3 | Where the code lives | In this repo, in a new folder `Linux/`, using the rule files in `Sources/` directly. The iPhone build only reads `Sources` and `Resources`, so it doesn't notice the folder | 25 Dec |
| 4 | How songs are found | Direct requests only, the iPhone app's first way with the same rules. When YouTube refuses, the window says so and offers Try again. Not chosen: yt-dlp, as a backup or alone | 25 Dec |
| 5 | What plays the sound | mpv's engine (libmpv), without its window. Not chosen: Qt's own player (no playing without a gap), GStreamer (most code) | 25 Dec |
| 6 | What the window shows | Search and results on the left, Vela's player always visible on the right, with the big fading cover and the moving colours. Not chosen: a bar below the list, a phone-shaped window | 25 Dec |
| 7 | What plays next | Similar songs, YouTube Music's own list for the clicked song, as on the iPhone. It doesn't know Nikola's taste yet; that comes with syncing | 25 Dec |
| 8 | What search shows | Songs only, because the trial has no artist, album or playlist pages. The mixed list comes with the full app | 25 Dec |
| 9 | Font and icons | Apple's font and Apple's icons, so it looks the most like the phone. Nikola chose this knowing that Apple's licence, as Claude reads it, only covers apps for Apple's systems. The files stay on this laptop and never go into this public repo; without them the app falls back to Inter | 25 Dec |

## Found out (25 Dec 2026)

**The laptop.** Arch, GNOME 51 on Wayland, screen 1920 x 1080 at 100%, 7.6 GB memory (often nearly full), Intel and NVIDIA graphics, PipeWire
for sound. Already installed: GTK 4.24, libadwaita 1.10, Qt 6.12 (Quick, Multimedia), GStreamer 1.28, mpv 0.42 with libmpv, Electron 39,
WebKitGTK, Python 3, Rust, Node, C++, the Inter font. Not installed: Swift, yt-dlp.

**Playing, one try with the iPhone app's own requests:**
- Search works: HTTP 200, 31 rows, 785 ms.
- The song link does not: "Sign in to confirm you're not a bot" on the first request. Stopped there, nothing repeated.
- That was over Mullvad's Zurich server. Nikola then switched to Tel Aviv, and the same requests worked: YouTube gave the 128 kbps AAC link and
  the first 200 KB came in 587 ms. So it depends on the VPN server, as `PLAN.md` says. One song each; whether it lasts is what the trial shows.
- The visitor ID of that try was a limited one (the end of the file was refused, 403). About one in four is (`VisitorCheck`); the iPhone app
  then asks for another ID, and the Linux app must do the same.

**YouTubeKit has no way in on Linux:** it needs Apple's `os.log` and JavaScriptCore
([its source](https://github.com/alexeichhorn/YouTubeKit/blob/main/Sources/YouTubeKit/Cipher.swift)). The iPhone's second way to a song is therefore missing here.

**How heavy an empty window is here** (20 lines of text, 1100 x 720, measured on a hidden screen, memory counted as PSS):

| Built with | Memory |
|---|---|
| Qt Quick 6.12 | 95 MB |
| GTK 4.24, from Python | 168 MB |
| Electron 39 | 246 MB, 10 processes |

A real app needs more than an empty window with all three.

**What could be reused:** about 9,200 lines of Vela's Swift rules use nothing from Apple (`Sources/*Logic`). The 19,000 lines of SwiftUI pages
can't be used: SwiftUI doesn't exist on Linux. Qt's own [bridge from Swift to its pages](https://github.com/qt/qtbridge-swift) supports Linux, but
is an early preview and [on pause since the summer](https://forums.swift.org/t/qt-bridge-for-swift-looking-for-early-feedback/84415).

**For later, the DJ:** the iPhone app reads a song's beats and key with Apple's MusicUnderstanding (`SongMusicReader`), which isn't on Linux. The
mixing rules (`DJRules`) can be shared, but the beats need another source. Crossfade alone doesn't need them.
