# Vela on Linux

The small trial: one window on Nikola's laptop that searches YouTube Music and plays a song. It answers two questions: do songs play here,
and can it look like Vela? The full Linux app comes later, page by page, each drawn first (`ROADMAP.md`). No account and no syncing in the trial.

## Decisions

| Nr | Question | Nikola's answer | Date |
|---|---|---|---|
| 1 | How Vela reaches YouTube here | Over Mullvad: Nikola switches to a server where Vela plays. Vela stays inside the VPN and changes nothing in Mullvad | 25 Dec |
| 2 | Built with | Qt (Qt Quick) for the window, Vela's own Swift rules behind it, shared with the iPhone app. The piece that connects the two is written by us and is the main risk; the trial tests it. Not chosen: GTK with Swift, Qt without Swift, Electron | 25 Dec |
| 3 | Where the code lives | In this repo, in a new folder `Linux/`, using the rule files in `Sources/` directly. The iPhone build only reads `Sources` and `Resources`, so it doesn't notice the folder | 25 Dec |

## Found out (25 Dec 2026)

**The laptop.** Arch, GNOME 51 on Wayland, screen 1920 x 1080 at 100%, 7.6 GB memory (often nearly full), Intel and NVIDIA graphics, PipeWire
for sound. Already installed: GTK 4.24, libadwaita 1.10, Qt 6.12 (Quick, Multimedia), GStreamer 1.28, mpv 0.42 with libmpv, Electron 39,
WebKitGTK, Python 3, Rust, Node, C++, the Inter font. Not installed: Swift, yt-dlp.

**Playing, one try with the iPhone app's own requests:**
- Search works: HTTP 200, 31 rows, 785 ms.
- The song link does not: "Sign in to confirm you're not a bot" on the first request. Stopped there, nothing repeated.
- The laptop goes out through Mullvad VPN, with its Lockdown Mode on. `PLAN.md` already names VPN servers as a cause of bot checks. That the
  VPN is the cause here too is likely, not proven: it needs one try without it.
- Mullvad can [leave one app out of the VPN](https://mullvad.net/en/help/split-tunneling-with-the-mullvad-app) (`mullvad-exclude`, installed).
  That app then uses the home connection and shows its address. Not checked: whether that works with Lockdown Mode on.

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
