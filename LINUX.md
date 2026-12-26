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
| 10 | The drawing | Approved as drawn, with Glass (the iPhone app's standard player look) | 25 Dec |

## The trial window, as approved

The reference for look and motion is `build/linux/mockups/linux-1-trial-window.html` (on the laptop only: it holds Apple's font). If it is
missing, these numbers are complete. Points = pixels at 100%.

- Window 1120 x 800, no title bar. List on the left (718, black), player on the right (402, base #121416), a hard edge between them.
- Field: 16 from the left, right and top, 32 high, round; white 10%, 1 px border white 18%, text 17. The cross only with text in it.
- Rows: first cover at y 80, step 64, cover 48 with radius 4 at x 16; title 16 and artist 14 (70%) at x 76; length 14 (60%), 24 from the right
  edge. The playing song's title is #0091FF. Under the mouse: white 7%, radius 8, 8 from the sides. The list melts into a blur under the field.
- Player: the iPhone's numbers (`NowPlayingValues`): cover 402 x 540, fading from 74%; the blurred cover behind everything (`CoverSoftener`);
  name at y 576, artist 612, bar 654, times 670, buttons 738. Name and artist are 352 wide, because star and dots are missing. A long name
  runs past (`NameScroll`). Colours from the cover (`CoverPalette`, `HighlightColour`).
- Minimise and close: circles 28, black 30%, 12 from the top; close 12 and minimise 48 from the right edge.
- Motion as on the iPhone: cover blends 0.6 s; name out 0.18, in 0.32; the bar glides 0.45 to the new song; Play and Pause swap with a spring;
  a soft circle flashes behind a pressed button; the bar thickens to 12 while it is dragged.
- Just opened: only "Search" on the left; bar and buttons at 30% on the right. Searching: grey pulsing rows. Loading: a light runs along the bar.
- YouTube refuses: "YouTube refused this song. Try another VPN server." in place of the times, and Try again in place of Play.
- Space plays and pauses while the field isn't in use.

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

## The trial, built and tried (25 Dec 2026)

Start it: `~/music-app/build/linux/app/vela`. Build it: `Linux/build.sh`.

**Do songs play?** Yes, over Mullvad's Tel Aviv server: 3 searches and 12 different songs, all started, no bot check, no refusal. In the longest
try 9 songs played one after the other in 9 minutes; most were moved to near their end, so not all were heard whole. From the click to the sound:
2.9 s the first time, when a visitor ID is needed, then 1.6 and 1.3 s. The next song's link takes 0.25 s and is fetched ahead.
That is one evening and one server. Zurich was refused the same night, so it stands or falls with the VPN server.

**Can it look like Vela?** Yes. The window was laid over the drawing with the drawing's own songs: only the edges of letters and icons differ, by less
than a pixel. Only the drawn size exists.

**The connection between Qt and Swift** (the main risk, decision 2) holds: 9 plain C functions in `Linux/Bridge/VelaCore.h`. 39 files from
`Sources` are used unchanged, search and similar songs included. Swift 6.4.4 lies in `build/linux/swift` (3.6 GB) and is only needed to build.

**Tested by Nikola, 25 Dec:** "everything was perfect. Every test passed". That was a first round of a few minutes; long use, waking up from sleep and
other VPN servers show themselves in daily use. With this the trial is finished.

**How heavy:** 165 MB with an empty window, about 300 MB (PSS) after 9 songs; about 5% of one processor core while playing, nothing while idle.

**Refusals** were tried against a small imitation of YouTube on the laptop, cut off from the internet, not by provoking YouTube: bot check, song not
available, blocked audio, refused search, no connection, limited visitor IDs. After a bot check nothing is asked again until a click.

**Added while building, not in the drawing:** the iPhone app's own sentences for a song that isn't available, is age-restricted, doesn't load or has no
connection; "YouTube refused the search. Try another VPN server." with Try again in the list; Esc or Enter ends typing; dragging the cover moves the
window; music videos among the similar songs are left out; louder songs are turned down (Even volume, on as on the iPhone).

**On the disk** the app keeps only the visitor ID, in `~/.local/state/vela`. The graphics driver and Qt keep their usual shader caches, and Swift
makes an empty folder in `~/.cache`.

**Two copies to watch:** motion numbers (`NameScroll`, `ProgressGlide`, `ProgressSlide`) and the cover's colour rules (`CoverColourExtractor`,
`CoverSoftener`) stand a second time in `Linux/`, because the first are drawn in QML and the second sit in files that need UIKit.

**For later, the DJ:** the iPhone app reads a song's beats and key with Apple's MusicUnderstanding (`SongMusicReader`), which isn't on Linux. The
mixing rules (`DJRules`) can be shared, but the beats need another source. Crossfade alone doesn't need them.

## Syncing: the plan (from 25 Dec 2026)

Planned here with Nikola, one decision at a time; built only after 0.54.0 (accounts) is tested, because it stands on the account's server.

**Decided**
1. **Everything syncs** (Nikola: it "should [sync] everything"): what the account saves since 0.54.0 (playlists with covers, Liked Songs, saved artists and
   albums, listening history, settings, name and photo), and also the queue with the current song and position, and recent searches. No music files:
   each device fetches those itself. (Not chosen: only what the account saves; only playlists and likes.)
2. **One queue, one device plays, and you pick which** (like Spotify). While the iPhone plays, Vela on the laptop shows the same song running and says that it
   plays on the iPhone. An icon like the middle one in Now Playing picks iPhone or laptop; the music goes on there from the same second. Nikola: "it should be
   playing, but it should be playing on iPhone. And I will have like a button, an icon just like I have on the iPhone, where I can pick where it plays."
   (Not chosen: opening it paused on the laptop; both playing with a queue each.)
3. **The laptop's buttons control the iPhone while it plays there:** pause, next, the bar, picking another song. (Not chosen: only showing it.)
   Known limit: iOS puts Vela to sleep some time after it is paused in the background, and only Apple's push messages could wake it, which
   [a free Apple account doesn't have](https://developer.apple.com/help/account/reference/supported-capabilities-ios/). A sleeping iPhone can't be
   picked on the laptop until Vela is opened there; play then plays on the laptop.
4. **On the iPhone** the middle icon opens a small list of Vela's own only while Vela is open on another device: This iPhone, the laptop, and
   "AirPlay & Bluetooth", which opens Apple's list. Otherwise it opens Apple's list directly, as now. A laptop can't simply be put into Apple's list:
   that needs [a separate extension with a special permission](https://developer.apple.com/documentation/xcode/configuring-media-device-discovery).
   (Not chosen: always Vela's list; picking only on the laptop.) To be drawn.
5. **Changed on both devices: both changes count.** Added and removed songs, likes, saved artists and albums, plays and searches are put together one by
   one. Where there can be only one answer (a playlist's name, its order, a setting) the newest change wins. (Not chosen: the newest list wins; asking.)
6. **Deleted on one device, changed on the other: it stays deleted.** (Not chosen: it comes back.)
7. **Signing in on Linux: email with password, and Google**, as on the iPhone. Google opens in the normal browser and comes back to Vela through
   [an address on the laptop itself](https://developers.google.com/identity/protocols/oauth2/native-app), Google's way for desktop apps. Needs a "Desktop app"
   client in Vela's Google project and its ID in Supabase: one step for Nikola, written out when it is time. (Not chosen: email only; a code from the iPhone.)
8. **The key that keeps you signed in lies in GNOME's keyring** (the Secret Service). Without a keyring Vela asks at each start and writes no key in a plain
   file. (Not chosen: a private file; signing in every time.)
9. **Any number of devices per account** sync. The rule "one iPhone saves at a time" and "Use this iPhone instead" of 0.54.0 go away with the syncing
   build. Still only one device plays at a time. (Not chosen: one iPhone and one computer.)
10. **Putting changes together:** the library stays in 0.54.0's named parts, and each part gets a number that goes up with every save. A save on top of an older
    number is refused; the device fetches the part, compares it and its own with the last version both had, puts both changes together and saves again.
    Follows from it: each device keeps that last common version, play counts are added up and not the higher one taken (as a backup does), and the
    play log's parts get the device in their name, because two devices write it at once. (Not chosen: a row per song; a ready-made sync library.)
11. **The live line between devices is [Supabase Realtime](https://supabase.com/docs/guides/realtime/limits)** on a channel only the account's own signed-in
    devices can join. Free plan: 200 devices connected at once, 2 million messages a month. Changes to the library are announced on it too, so they show
    within seconds while Vela is open; a sleeping iPhone catches up when it is opened. (Not chosen: directly over the Wi-Fi; asking every few seconds.)
12. **Order:** first the library (playlists, likes, history, settings, name and photo, searches), tested alone; then the shared queue and picking the device.
    Each is an iPhone version and a Linux build together. (Not chosen: both at once; playing first.)
13. **The Linux window for the library step:** sign in; a Library list next to Search; Liked Songs and own playlists with their songs; a star to like, as on the iPhone since 0.35.0;
    making and deleting playlists, adding and removing songs. History, settings, artists, albums and the photo sync without a page yet. To be drawn.
    (Not chosen: only looking; the whole Library page.)
14. **Safety net:** tried with a made-up account first, never with Nikola's library. Every device keeps its own copies of the library: one before its first
    sync, then one a day for the last 7 days, to put lost songs and playlists back from. Supabase Free keeps no backups. (Not chosen: old versions on the
    server; only the test account.)
15. **Layout of the Linux window: a list at the side.** 220 points at the left with Search, Your Library (Liked Songs, playlists, +) and the account at the
    bottom; then the page, 498 wide; then the player as approved. (Not chosen: a bar at the bottom as on the iPhone.) Drawing: `linux-2-library`, kept on
    the laptop in `build/linux/mockups`.
16. **The screens of the library step are approved as drawn** (25 Dec): signing in (the iPhone's pages, plus "Go on in your browser" while Google's page is open),
    Liked Songs, a playlist, the song menu (dots when the pointer is on a song, or a right click), "Add to playlist" as a second menu with ticks, a new
    playlist's name typed right in the list, the question before deleting, the star and dots beside the song's name, and "Saved" under the name.
17. **Two chats build the library step** (Nikola, 25 Dec): the Linux chat writes the shared merging rules with their tests, the server's change and the laptop; the
    iPhone chat puts the same rules into an iPhone version, after 0.57.1. (Not chosen: all in one chat; the iPhone first.)
18. **Older versions are locked out** (Nikola, 25 Dec): the first time a syncing version opens an account, the server switches that account over. From then on it
    refuses what older versions save, also after their "Use this iPhone instead"; they still play and show the library. (Not chosen: only updating in the
    right order; the server translating old saves.)

19. **Picking the device is approved as drawn** (Nikola, 25 Dec; `linux-15-devices`, kept on the laptop in `build/linux/mockups`):
    - **Laptop:** the output menu gets a line and "iPhone" under the laptop's own outputs, only while the iPhone can be reached. While the iPhone plays, a phone icon
      and "iPhone" stand in the song's colour left of the queue button, and in the big player where the output's name is. Its buttons and the bar control the iPhone.
      Picking an output of the laptop brings the music back. The volume is greyed out meanwhile.
    - **iPhone:** the middle icon opens This iPhone, Laptop, and AirPlay & Bluetooth while Vela is open on the laptop, otherwise Apple's list. While the laptop
      plays, the icon is a lit laptop.
    - **Vela is closed on the device that plays:** the music stops, and the other device shows the song paused. It doesn't start by itself.
    - **To try first on the iPhone:** opening Apple's list from a line of our own menu. As far as we know there is no official way.

20. **The server keeps the queue, the song and the second** (Nikola, 25 Dec): opened on any device, it goes on where it stopped. (Not chosen: only while both
    are open.) Needs a small change on the server, asked for separately.
21. **New music started on the laptop while the iPhone plays, plays on the iPhone.** The laptop is a remote until another device is picked. (Not chosen: where
    it was pressed.)
22. **After 10 minutes on pause, the device where play is pressed becomes the one that plays.** Until then it stays the last one, while Vela is open there.
    (Not chosen: always the last one; always where it was pressed.)
23. **Both play, because one had no connection or both pressed play at once: the one started last wins**, the other one pauses and its queue is lost.
    (Not chosen: both go on.)
24. **Presses go straight over the live line** to the person's own devices; only the queue is saved on the server. A press without a connection is lost, and
    Vela shows after a moment that nothing changed. (Not chosen: through the server.)
25. **The laptop's part is built before the iPhone's library step is done** (Nikola, 25 Dec), tried with Vela Test 1 and 2.
26. **Opening the output menu prepares the other open devices** (Nikola, 25 Dec): they load the current song silently, and the device that plays goes on until the
    new one has sound, so moving the music leaves no silence. Two devices can't meet exactly: about a tenth of a second may overlap. The iPhone does the same.
    (Not chosen: only going on until the new one has sound; keeping every song loaded everywhere.)

**Built on the laptop (25 Dec 2026), the app tried only with a made-up account and an imitated server:**
- **Shared rules:** `Sources/SyncLogic` (new files, for both apps) puts two devices' changes together. Its tests run 300 random stories with three devices.
- **The server's change:** `Server/sync.sql`. Applied to the real server on 25 Dec 2026 with Nikola's yes (migration `sync`). The library there didn't change
  and still isn't switched. A made-up account, undone afterwards, saved the old way and the new way, and was refused where it should be. Not seen yet: the
  live line, because Supabase makes the daily table for announcements only when the first app connects
  ([docs](https://supabase.com/docs/guides/realtime/broadcast)).
- **The laptop:** stars, Follow, + for albums and playlists, making, editing and deleting playlists, name, description and photo, listening in Recently
  played and On repeat, settings and searches. A change is saved after about 4 seconds, when Vela closes, or as soon as there is a connection again.
- **Copies** (decision 14): `library/copies/`, one named `first` and the last 7 days Vela was open. There is no screen to put one back yet.
- **The laptop never switches an account that an older iPhone saves to.** It only shows such a library, without the buttons, until the iPhone switches it.
  A new account made on the laptop syncs from the start, so an iPhone on 0.57.1 or older can't save to it.
- **Signing out** saves first, and warns if something couldn't be saved, as on the iPhone. A playlist deleted on another device closes its page.
- **Picking a photo** uses the desktop's own window (the portal). GTK's window inside Vela crashed the whole app in the test.

**Vela Test 1 and 2** (Nikola's yes, 25 Dec): two copies beside the normal Vela, to try syncing between two devices with a test account on the real server.
`VELA_COPY=vela-test-1` gives a copy its own files, key in the keyring and name. Built into `build/linux/test-app`; the launchers are only on the laptop.
**Tested by Nikola on 25 Dec with two copies and a test account on the real server: everything works.** Next: the iPhone version, then the playing step.

**The playing step, built on the laptop (25 Dec 2026), tried only with an imitated server and iPhone:**
- **The server's change:** `Server/queue.sql`, applied to the real server on 25 Dec 2026 with Nikola's yes (migration `queue`). One table for the queue, and
  permission for the person's own devices to see each other and talk on the live line. Made-up accounts, undone afterwards, got every answer as planned and were
  refused where they should be; the library's parts didn't change. **Tested by Nikola on 25 Dec with Vela Test 1 and 2 on the real server: everything works.** Moving the music left a split second of silence, hence decision 26.
- **Shared rules:** `Sources/SyncLogic/SharedQueue.swift`: the queue, the messages (`DeviceTalk`) and who plays (`PlayingDevice`), with tests.
- **How it runs:** presence says who is there (`kind`, `name`). The device that plays sends `state` and, when it is another one, `queue` in pieces; it alone saves,
  with `save_queue`. The others send `press`; `take` moves the music; `ask` makes the one that plays say everything; `bye` when Vela closes. Each message is
  packed like the library's parts and travels as `{"data": …}`.
- **Moving without silence** (26): `prepare` goes out when the output menu opens; whoever doesn't play loads the song, paused, and keeps it for a minute. After `take` the
  music goes on where it is until the new device's `state` says that it has sound. `stay` calls the move off: chosen back, or the song didn't load there; after 10 seconds
  it is off anyway. The window names the new device from the click on. The old device used to stop as soon as the new one began to load. Measured with the
  imitated server and 0.1 s per message: no silence, both sound for 0.13 s, less than 0.1 s apart in the song.
  **Tested by Nikola on 25 Dec with Vela Test 1 and 2 on the real server: instant.**
- **Times:** a press without an answer is taken back after 4 seconds. A device that can't be reached counts as gone after 10 seconds.
- **A song that moves counts once:** its line in the play log keeps its ID and the seconds heard.
- **Found out:** Foundation on Linux gives a long message of the live line in slices of 16 KB, each as if it were whole, so a queue of about 100 songs or more never
  arrived. `LiveLine.swift` puts them together. Also, waiting for a message doesn't end when its task is cancelled: the line is closed by hand on signing out.
- **Tried:** two real copies of Vela on one imitated server; moving there and back, playing and paused; every button; 3000 songs; both playing at once; broken line;
  the other one closed, vanished or silent; ten minutes' pause; signing out; restart; an account that doesn't sync; a server without the change.
- **Known limits:** changes to the queue while the line is broken are saved once there is a connection, and it is kept on the laptop too since 26 Dec
  (`Core/Resume.swift`). An account that doesn't sync yet shares no queue.

**Changes what `ROADMAP.md` says for 0.54.0**, once syncing is built: the queue and recent searches are saved too (point 7 there), "one iPhone saves at a time"
goes away (point 9), and texts with "another iPhone" become "another device".

**Order of work**
1. Nikola tests 0.54.0. Done on 25 Dec; what was found goes into 0.55.0 on the iPhone.
2. The library step: the numbers and the merging in shared Swift with tests, tried with a made-up account; the server's new functions; the iPhone version; the
   Linux window as drawn. One step by Nikola in Google's page (decision 7).
3. Nikola tests the library step.
4. The playing step: draw the icon and "playing on iPhone" on Linux and the small list on the iPhone, get them approved, build, test.

**Open, to be shown by the first build:** whether iOS keeps the live line open the whole time while music plays in the background, also on mobile data; how
long a paused iPhone can still be reached; whether signing in over the VPN works without trouble.

## The whole desktop app (from 25 Dec 2026)

Goes on beside the iPhone's builds, without waiting for syncing.

**Decided**
1. **The whole desktop app is drawn first**, every page for the big window, on top of the approved window; Nikola approves the pages, then they are built one
   after the other. (Not chosen: only building the approved window; changes that stay on the laptop until syncing.)
2. **Until syncing, the laptop only shows the account's library and changes nothing.** The server lets one device save (`save_parts` in `Server/vela.sql`),
   and that stays the iPhone; reading is allowed to every signed-in device. So neither the server nor the iPhone app changes for this. The star, new
   playlists and other changes come with syncing. Follows from it: the laptop never calls `use_here` or `save_parts`, and signs out only itself.
3. **Lyrics and queue open in the player on the right**, in the cover's place, as on the iPhone; the page in the middle stays. (Not chosen: as a page in the
   middle; over the whole window.)
4. **The Library is the side list:** Liked Songs first, then playlists, artists and albums together, newest first or by title, as on the iPhone. No Library page.
   (Not chosen: groups under headings; a page of its own.)
5. **Left out until syncing, but drawn now:** Import music and a new account's start (name, bring your music, pick artists). Backup files and the app icon
   stay on the iPhone. (Not chosen: leaving them out for good; drawing everything.)
6. **A bigger window makes the middle wider;** the side list and the player keep their width, the player's background fills the height. (Not chosen: the player
   grows too; a fixed size.)
7. **The player's middle icon** lists the laptop's outputs (speakers, headphones, Bluetooth) until syncing; then the iPhone comes on top of the same list.
   (Not chosen: leaving the icon out until then.)

8. **A new layout, chosen from two drawings shown side by side** (`linux-4-layout.html`, a first version that is still to be polished). It replaces 3, 6 and
   the place of 7. A black frame with the page as one rounded panel in it; the player is a bar along the bottom; the queue opens beside the page; the big
   player fills the window, cover on the left and lyrics or queue on the right; albums, playlists, mixes and Liked Songs have their cover on the left; the
   side list keeps its names and can shrink to icons. The laptop's outputs open from the bar and from the big player. In a bigger window the page grows.
   Vela's own font, icons, colours, star and Home stay. The layout follows Liner's look only, none of its code. (Not chosen: keeping the player always on the
   right.)

9. **The side has only four icons:** Home, Search, Library and Settings, always narrow, with the account as a square with rounded corners at the bottom. No
   playlists, artists or albums there. It replaces 4: Your Library is a page again. (Not chosen: the list with names, shrinkable to icons.)
10. **The bar at the bottom has Liner's layout and sizes,** also the length and thickness of the time line. No button to open the big player: a click on the
    cover or the song's name does that.
11. **The queue's buttons are as in Liner:** small shuffle, repeat and a bin at the top, in place of the four pills and the word Clear.
12. **The bar and the big player move as in Liner** (Nikola's ask of 25 Dec, drawn in `linux-8-layout.html`; **approved** on 25 Dec: "it looks perfect"; 6 and 7 showed false colours in LibreWolf). Measured by looking at Liner; no code of it is used.
    The time line: 4 points thick, 6 while the pointer is on it or drags it, with a lighter track; a click jumps to that place and a drag follows the pointer.
    Play: a 34 point circle that grows by 6 % under the pointer, rounded shapes inside, and the triangle turns into the two bars (0.17 s).
    The big player, measured a second time because the first drawing was off: the background is the cover's own colours, strongly blurred and at 55 % of their brightness, in large patches that fold slowly, also while paused, and blend to the next song's in 0.7 s.
    The border: 6 points of the same colours with 35 % black over them, 12 point corners, and a tab 36 points high around the arrow (40 wide) and around the window's buttons (68 wide).
    The lyrics are sharp and only blur and fade at the top and bottom edge. (On the iPhone every line but the current one is blurred; that stays.) Time line and times are white there.
    It opens through dark (0.6 s in all) and closes by sliding down (0.24 s).
    No shuffle, repeat or volume in the big player (Nikola, 25 Dec).

13. **A tab in the middle of the big player's top border** (Nikola, 25 Dec), as Liner's middle tab: centred, 36 points high, 14 point corners, a thin line
    between. In it: the output with its name, and the queue. The row under Play is gone. (Not chosen: only icons.) Drawn in `linux-9-tab.html`.
14. **No lyrics button anywhere** (Nikola, 25 Dec), also not in the bar. The big player always opens with the lyrics; the queue takes their place and gives it
    back. The view with only the cover is gone.
15. **The lyrics scroll freely; the words move as on the iPhone, the page as in Liner** (Nikola, 25 Dec, after a comparison of both on the screen with the
    same song; measured by looking, no code of Liner's is used). First the page moved as on the iPhone too; Liner's way reads calmer on a big screen.
    - The words: letters rise, grow and glow while they are sung, the dots breathe (`LyricsTiming`, `LyricsValues`). Liner's only fill with white.
    - Line to line: the page sets off 0.4 s before the next line is sung, soft at both ends (0.73 s, bezier .64 .09 .12 1, fitted to Liner's within about 2 points),
      each row further down 0.028 s later. The old line stays lit until the next begins, then fades.
    - A notch of the wheel is 120 points. The page moves back about 6 seconds after the last scroll (the iPhone: 3).
    - The other lines stay sharp; only the upper and lower edges blur, as in Liner. The space between lines stays as drawn (Liner's is wider).
    - The moving colours go a quarter slower than first built.
16. **The window opens at 1200 x 780 points, Liner's size** (Nikola, 25 Dec), instead of 1120 x 800. Not smaller than 1120 x 700, as before.

17. **Lyrics: there at once, clear of the tabs, clean jumps** (Nikola, 25 Dec: "build all three").
    - The lyrics of the next two songs are fetched early, one song at a time (`LyricsDesk.prepare`): a second `LyricsService` puts them in the cache on disk.
      Before, they were asked for when the song began and came 0.5 to 2 s late; now within 0.05 s, after a skip and at a song's end. The old song's lyrics
      go the moment the song changes. A song picked in Search can't be prepared.
    - At the top they blur more and more and are gone 42 points down; the tabs are 36 high. Across the whole width.
    - A jump on the progress bar (or a click on a line): further than half the window's height, the lyrics fade out and in again at the new place (0.22 s);
      nearer, the page glides with all rows together. Lines jumped over don't light up. It also brings the page back from scrolling.
    - The iPhone app gets the first, the jumps and Linux's line change too (Nikola); that is built in the iPhone app's own session.

18. **The big player's background moves as in Liner, like a lava lamp** (Nikola, 25 Dec: "build it directly"). Measured on the screen (3 minutes, 8 songs);
    no code of Liner's is used, the noise is our own. It replaces the slower colours of 15: they came from 12 pictures, and were wrong.
    - The whole cover, blurred, upside down as in Liner, at 60 % of its light, in its own colours (before: a part of it, colours 35 % stronger, 55 %).
    - Every part is pushed about on its own, about a fifth of the cover far, and flows back; before, the whole picture drifted, turned and folded.
    - Change a second against the contrast: Liner 0.42, Vela before 0.25; now 1.7 times as much as before, by the same calculation. After 12 s the
      picture is still like the one before (0.64; Liner 0.5 to 0.89; before 0.37).
    - From song to song 0.8 s, evenly. It goes on while paused.
    - Part 1 with 17 was tried by Nikola on 25 Dec: "everything is perfect".

19. **The left and right arrow keys jump 5 seconds back or on** (Nikola, 25 Dec: 5 or 3, left to the recommendation; YouTube uses 5 too). Everywhere in the
    window, playing or paused; while typing in Search they move the cursor. One press is one jump, holding a key does nothing more. Back stops at the song's
    start, on past its end goes to the next song. Before that Nikola tried 18: "it's perfect".

20. **The pages of parts 2 and 3** (Nikola, 25 Dec, "Your mix" in `linux-13-yours.html`, chosen from three versions side by side; Liner's pages were looked at
    and measured, no code of it is used). The base is Liner's layout, 1:1, with these changes:
    - **Search:** two boxes over the dimmed page (field 660 x 54, list 660 x 500), no filters, no users. The line under a name says Artist, Album or Playlist.
      Before typing: what was opened last from Search (artists, albums, songs, playlists), never typed words. Each has an x; Clear takes all away.
    - **Artist:** photo with name, listeners, Play, shuffle and copy link; Popular Songs (5, Show all opens the rest in place), Albums, Singles, and the text
      about the artist in **About** at the bottom instead of on the photo. No blue check, no playlists, no similar artists.
    - **Album, playlist, mix:** Liner's head, buttons, search, sort (Default, title, duration) and song box, on the cover's own colour that fades down
      (Liner's is a fixed grey). Album rows are 44 high with numbers, playlist rows 64 with covers.
    - **A song's three dots:** Add to queue, Copy link, Go to album, Go to artist. No station, Play next or "Don't recommend".
    - **Settings:** Liner's panel over the blurred window, with only what Vela has: Playback (Autoplay, Even volume, Sound output), Shortcuts, Appearance
      (accent colour), Cache & Storage, About. The Play buttons take the accent colour.
    - **With the account (part 3; changing anything comes with syncing, as in 2):** a white star on liked songs, on others only under the pointer; Liked Songs
      built like a playlist; Follow and "You liked" on the artist page; + on albums and playlists for Your Library; Add to playlist as a second menu with
      ticks; Edit, Name & details and Delete in an own playlist's dots. Your Library stays as approved.

21. **Every page and list scrolls like the lyrics** (Nikola, 25 Dec): a notch of the wheel is 120 points and ends softly, a swipe on the touchpad glides on
    after the fingers lift, also sideways on a row of albums. One part for all, `Scroll.qml`. Measured: a new picture every 16 ms, no gaps, in a
    playlist of 250 songs too.
22. **A long album, playlist or artist name shrinks until it fits on one line** (48 down to 36 points); a very long one takes two lines (Nikola, 25 Dec, from
    `linux-14-long-names.png`). (Not chosen: always full size on two lines.)

23. **The laptop looks for changes in the account's library when Vela opens and when its window is used again,** at most once a minute, and fetches only the
    parts that changed (Nikola, 25 Dec). (Not chosen: also every 5 minutes; only when it opens.)
24. **The laptop keeps its own copy of the library until signing out** (Nikola, 25 Dec), in Vela's private folder, so Home and Your Library are there at once and
    without internet. Signing out deletes it. (Not chosen: fetching it at each start.)
25. **Signing in offers everything the iPhone does** (Nikola, 25 Dec): Google, email with password, a new password, and a new account. A new account stays empty
    on the laptop until syncing, because the laptop saves nothing (2); its start (name, music, artists) stays left out (5). (Not chosen: signing in only;
    signing in and a new password.)
26. **What signing in needs lies in `build/linux/server.conf`** on the laptop, never in the repository: Supabase's publishable key and the ID and secret of the
    Desktop client in Vela's Google project. `Linux/server.sh` asks for them. [Google](https://developers.google.com/identity/protocols/oauth2/native-app)
    calls the secret optional and doesn't treat it as confidential in desktop apps; it is asked for in case the sign-in wants it. The Desktop client's ID also goes into
    Supabase's Google page, behind the iPhone's, with a comma.
27. **The laptop needs an account, like the iPhone** (Nikola, 25 Dec): signed out, the welcome page fills the window. (Not chosen: searching and playing
    without one.)

**Built in four parts**, each tried by Nikola before the next starts ("Build it", 25 Dec):
1. The window and the player (built, see below). 2. Pages without the account: Search, artists, albums, mixes. 3. The account: signing in, Home, Library,
playlists, Settings, only shown. 4. Syncing.

**Part 1, built on 25 Dec 2026; tried by Nikola the same day:** "almost perfect", everything works
- As in `linux-8-layout.html`: the frame, the four icons, the bar, the queue beside the page, the big player with lyrics, queue or only the cover. Songs still
  come from the trial's search. It replaces the trial's window. The iPhone's own rules for the queue, lyrics and highlight colour are used, unchanged.
- Laid next to the drawing at 1120 x 800 and 1920 x 1048. What differed was corrected (the queue's place and buttons in the big player, icons half a point off).
- Smooth: 60 pictures a second with the big player open, at both sizes, on the laptop's own Intel graphics (498 of 500 pictures in 16 ms, 2 in 17 ms). It takes
  about 15 % of one processor core there and 6 % with the normal window.
- Tried in a hidden screen with a real mouse and keys, against an imitation of YouTube: play, next, previous, shuffle, repeat, repeat one, songs following each
  other, dragging, playing and removing in the queue, the bin, time line, volume, mute, the outputs' list, lyrics by word, by line, without times and none,
  pages, resizing, a bot check, a song that is gone.
- Two real songs, silent: links, lyrics, colours and similar songs came; no bot check.
- Not tried: choosing another output (only the list was opened), real sound in this window, hours of use.

- After 13 to 16: 60 pictures a second while a line is sung at full screen (8 of 700 took over 20 ms, the slowest 38), about 27 % of one processor core.
  Qt has no glide after a swipe on Linux, so `LyricsView` adds it, and the wheel's steps too. While paused, mpv says up to 0.2 s less than where a click on
  a line jumped to (its buffer). Tried: wheel, swipe, clicking a line, also while paused, choosing an output, all kinds of lyrics, one real song.

**Part 2, built on 25 Dec 2026; tried by Nikola the same day:** "it is good", but the scrolling and long names were not (21 and 22)
- As in "Your mix" without the account: Search, artist, album and playlist pages, Settings. Laid next to the drawing at 1200 x 780. The iPhone's own reading of
  YouTube's answers is used, unchanged. Home and Library still say "Comes with your account."; mixes and playlists are reached through Search.
- Chosen while building, for Nikola to judge:
  - A song's menu leaves out Go to album on an album's page and Go to artist on an artist's page.
  - Playing starts in the order shown: sorted by title, the queue is too. What the page's search hides still plays.
  - Opening something from Recent puts it first again. At most 20 are kept. Search always opens empty.
  - A playlist's line shows its owner instead of a year, YouTube gives none. Over an hour it says "8 hr 2 min".
  - Grey rows while a page loads; "Couldn't load this page. Try again" when it fails, and by itself once the internet is back.
  - Pages gone back to are as they were left, with their place, up to five steps away.
  - Covers are kept on the laptop too, at most 200 MB, so "Covers and lyrics" says something true. The version is 0.2.
- Autoplay off takes similar songs that wait out of the queue. Even volume works on the song that plays, too.
- The queue's list changes in one go when it is long: playlists can have 2,000 songs (before, every song was compared with every other).
- Corrected: the warning about a picture that is gone ("soft-...") when the song changes with the big player open.
- Tried in the hidden screen, imitation of YouTube: all pages and menus, sorting, searching in an album, a playlist of 250 songs that comes in parts, back and
  forward, dragging a row of albums, copy link, slow and failing pages, every page of Settings, full screen, seven songs one after another in the big player.
  The queue's rule: 20,000 random changes. Real YouTube, silent: one artist, one album played; no bot check.
- Not tried: a real playlist, Even volume by ear, coming back online by itself, hours of use.

**Part 3, built on 25 Dec 2026; tried by Nikola the same day:** "everything looks good"
- As in "Your mix" with the account: signing in, Home, Your Library, Liked Songs, own playlists, "You liked" on artists, stars, the account in Settings and
  signing out. Laid next to the drawing at 1200 x 780. Only shown: the laptop never calls `use_here` or `save_parts`.
- The key to the account is in GNOME's keyring. The copy of the library and who is signed in are in Vela's folder, readable only by this user of the laptop.
- Google opens in the laptop's own browser and comes back to 127.0.0.1, where Vela listens for 15 minutes or until Back.
- Signing out stops the music and empties the queue, and deletes the key, the copy, the mixes and the recent searches. Only this laptop is signed out.
- When the server knows the laptop no more (a new password, the account deleted), the music goes on; Welcome comes at the next start, as on the iPhone.
- Without `server.conf` nothing of this shows, and Vela works as in part 2.
- Chosen while building, for Nikola to judge:
  - Mixes aren't in the account, so the laptop makes its own from the same listening, once a day. Their songs differ from the iPhone's.
  - A mix's page says "with ..." or "Artist mix" where the drawing had a year.
  - Following, + and the star as a button are left out until syncing: they would do nothing.
  - Songs played on the laptop don't come into Recently played until syncing.
  - Your Library remembers grid or list and the order. The right button on a cover opens its menu. Own lists have no Copy link.
- Tried in the hidden screen with a made-up account, an imitation of Supabase and Google, and a keyring of its own: Google, also refused; email that is taken,
  wrong password, new password, wrong code; a library that breaks off and is tried again; an empty account; 600 liked songs; a change made elsewhere; a server
  that fails; a session that ended; signing out, after which the key and the copy were gone.
- Corrected: Qt gives "%20" in an address to the browser as a plain space, so Google's page is asked for with "+".
- Signing in with the real Google and server worked at the first try. Not tried: a new account from start to end, a locked keyring, mixes from real listening.

**Added while building, not in the drawing, for Nikola to judge**
- The star, the big player's three dots and the artist's small picture are left out until there is an account. The account shows a person instead of a letter.
- Home, Library and the account say "Comes with your account."
- A song's menu in the queue has only Play and Remove from Queue. The outputs start with "Automatic".
- The window resizes from its edges, not smaller than 1120 x 700; a double click on the top strip fills the screen.
- Space plays and pauses. Escape closes the menu or the big player. The wheel over the volume changes it, and the volume is remembered.
- A click on a line of lyrics jumps there. The source is named under the last line.
- After the bin, the current song plays on and Next asks once for similar songs; when there are none, it stops at the song's beginning.

Closing the window: decided in "The install package", 7.

## The install package (from 25 Dec 2026)

1. **One package for nearly any Linux laptop, as a Flatpak** (Nikola, 25 Dec), with the icon, a place in the app menu and updates. (Not chosen: an Arch package for this
   laptop only; an AppImage.) For Intel and AMD; ARM would need a second build. Apple's font and icons can't be in it. The tools to build it, up to about 3 GB,
   may be downloaded.

2. **Two packages** (Nikola, 25 Dec). **Nikola's own** stays just as it is now, with Apple's font and icons; it's made on this laptop and never goes online.
   **The one for other people** has the free font Inter and Vela's own icons. (Not chosen: one look for everyone.) Both are the same app from the same code: with the
   folder of Apple's files Vela takes them, `pages/` included, without it Inter and `App/icons`.
3. **Vela's own icons** (Nikola, 25 Dec, picked one by one in `linux-20-icons-like.html`): drawn from plain shapes, not from Apple's files. Apple's licence (Xcode agreement,
   2.10) allows its icons only in apps for Apple's products, and Apple doesn't allow the AirPlay sign in custom buttons.
   - Close to today's: Home, Shuffle, Repeat, Repeat one, Try again, both stars, Previous, Next, Pause, Volume, Sound off, Speaker, Plus, Check, the note, the bin, Remove,
     View and sort, Appearance, the eye, the camera, Back, Forward, Down, the cross.
   - Solid: Search, Library, Settings, Play, Headphones. Lines: Queue, Automatic output (a screen with a speaker), This laptop, iPhone (a plain phone), More.
   - Unchanged: the person, Minus, Minimise and the pages' other icons.
   - The big play button keeps its shape that turns into the pause bars: a plain triangle.
   - Each is as large as the icon it replaces. The Google logo in Settings has Google's colours in both packages; Google doesn't allow it in one colour.
4. **Vela's icon** (Nikola, 25 Dec, `linux-23-icon-black.html`, D): the ribbon exactly as in 0.56.0, same shape, size and colours, on pure black instead of dark grey; round
   corners, no edge. In both packages: `App/vela.svg` for the app menu, and the ribbon alone on the sign-in page. Passed on to the iPhone's chat.
   (Not chosen: dark grey, an edge, only the ribbon, and a ribbon with smooth shading, which was B and chosen for a moment.)

5. **Other people get Vela from a page on GitHub** (Nikola, 25 Dec): installed from there once, updates then come through their app store or Flatpak itself. Anyone who finds
   the page can install it. Nikola's own package and its updates stay on this laptop. Nothing goes online before Nikola says so. (Not chosen: a file sent by hand, Flathub.)

6. **Other people can sign in too** (Nikola, 25 Dec), with accounts on the same server. So the package holds what `server.conf` holds: Supabase's publishable key and the ID and
   secret of Google's desktop client, which Google and Supabase both allow in a desktop app. They go in while the package is made, never into this repository; the
   server's secret key never does. Look at it again if many strangers use it. (Not chosen: no signing in for others.)

7. **Closing the window stops the music and quits Vela** (Nikola, 25 Dec), as it does now; minimising keeps it playing. The keyboard's media keys and the desktop's own music
   controls don't work with Vela yet; they are proposed as the first update after the packages, and "keep playing" can be looked at again then. (Not chosen: playing on.)

Built and photographed in the test build: Nikola's version is the same as before to the pixel on the playlist and settings pages.

**Built and tried on 25 Dec** (`Linux/package/`: the recipe, the menu entry, the description for app stores, and `make.sh mine | others`, which builds what is committed):

- Name for Flatpak: `io.github.naturelvr.Vela`. The two packages have the same name and differ in their branch, `mine` and `others`; each has its own folder of updates in
  `build/linux/flatpak/<which>/updates`. Nikola's holds Apple's font and icons and never leaves the laptop.
- KDE's runtime 6.11. Version 6.12 came from Flathub without Qt on 24 Dec; look again later. Inside: mpv 0.42 with only its LGPL parts, libplacebo, libass, Inter.
- Allowed: internet, sound, window, graphics card, the desktop's keyring. No access to files; a photo comes through the desktop's own window for it.
- Vela asks the keyring itself (`Laptop.c`): in a Flatpak libsecret's short calls use a locked file instead, which is lost once the keyring is reset.
- Tried with the made-up account and the imitation, on the hidden screen, both packages: signing in, Home, search, playlist, queue, a song that plays, lyrics, settings. The public
  one also: staying signed in after a new start, real sound output (AAC and Opus, silent), and an update from one build to the next. Not tried: picking a photo, the real server and
  YouTube from inside the package, another laptop or desktop.

**Nikola installed their own package on 25 Dec and tried it with the real account: everything works.**

Still to do: the page on GitHub, with signed updates, only when Nikola says so. Then the first update: media keys.

## Everything the iPhone has (Nikola, 25 Dec)

Asked for: "clean up the desktop app", the logo top left, buttons that aren't needed out, and "all of the features and buttons and options, settings, everything that the iPhone version has".
The page on GitHub for other people waits until then. Compared on 25 Dec with the iPhone's 0.57.1 (`main`), read in the code. Missing on Linux:

- **Player:** three dots with the song's menu, the sleep timer, crossfade with its length, DJ mixing, moving covers with their looks.
- **Menus:** a whole album, playlist or mix into a playlist; "Go to artist" for albums and artist mixes; "Add to this playlist" with songs to pick from.
- **Settings:** an own accent colour, backup (save, open, every week), Your listening with its pages.
- **Account:** name and photo, change email and password, connect and disconnect Google, delete the account, when the library was last saved.
- **Bringing music:** import from Spotify, Apple Music and YouTube Music, the first start (name, music, artists), "Pick artists" on an empty Home.
- **Found later (26 Dec):** played songs kept on the computer and playable without internet (5 GB at most, 60 days), a YouTube link pasted into Search, videos that
  only repeat a song left out, autoplay that follows the person's taste. Not found in `Linux/Core` by name.
- **Only on Linux, still missing:** the keyboard's media keys and the desktop's music controls, instead of the iPhone's lock screen.

Not for Linux: AirPlay, vibration, "Use this iPhone instead", moving covers on the lock screen.

Decided and built on 25 Dec:

- **Clean-up:** the ribbon alone stands over the side list, without the name, where `linux-26-logo.html` has it in B. As wide as the places below it (44 px), its edges mixed as light (`App/shaders/logo.frag`): at 35 px it looked pixelated. Shuffle and Repeat leave the queue on the right and stay in the big player's. "Add to queue" leaves the row of buttons, "Sound output" leaves Settings.
- **Three dots** next to the star, in the bar and in the big player, with the iPhone's menu for the song that plays and the **sleep timer** by the iPhone's rules (`Core/Sleep.swift`).
- **A hand** as the pointer over everything that can be clicked.
- **The desktop's music controls** (MPRIS, `App/Desktop.h`): under GNOME's clock, on its lock screen, and the keyboard's music keys.
- **Settings** opens on Account. All of the account belongs there: name and photo, email, password, Google, deleting it. Not built yet.
- **The button with the letter** at the bottom left will open Your listening. Until that is built it opens the account.

Stars and playlists can only be changed once the account syncs, so on Nikola's account they come with the iPhone's 0.58.0.

## A complete app without an iPhone (Nikola, 26 Dec)

"Someone will have only a computer account and no phone app. So everything needs to be available on desktop as well. … it needs to be like a complete app, not a
plus for the iOS app." So nothing may need an iPhone, and what was left out as "comes from the iPhone" (5) is built here: the first start, import, account, backup,
Your listening. **All of it is wanted** (Nikola, 26 Dec: "every feature, every saving, like absolutely everything. It should be in the PC app. … it's
non-negotiable. And okay, let's start with everything"). An account is the same with a computer alone, an iPhone alone or both. Every screen is drawn first.

- **An account made on the laptop** can already change everything: tried on 26 Dec with the imitated server (search, play, like, listening history, saved and synced).
- **Only an account that an iPhone up to 0.57.1 saves to** is shown read-only, until 0.58.0 switches it. That is a one-time change, not how Vela is meant to be.
- **Vela opens where it was closed** (`Core/Resume.swift`): queue, song and second, paused as on the iPhone, for every account, also after a crash and without a
  connection. The place is written about every 5 seconds and on closing. A newer queue from another device wins. It goes when the person signs out.
- **The drawing** of every missing screen: `build/linux/mockups/linux-27-complete.html`, clickable, **approved whole by Nikola on 26 Dec**. Built in this order:
  1. **First start:** name and photo, bring your music, pick artists, empty Home and Library.
  2. **Import:** Spotify, Apple Music, YouTube Music.
  3. **Account and backup:** name, photo, email, password, Google, deleting the account; backup by hand and every week.
  4. **Your listening:** behind the letter button; top songs, artists, albums, a song's and an artist's page, the year and its picture.
  5. **Playlists and look:** songs and whole albums into a playlist, recommended songs, "Go to artist", an own accent colour, moving covers (a moving demo first).
  6. **Playback:** crossfade, DJ, played songs without internet.
  Along the way: a pasted YouTube link in Search, videos that repeat a song left out, autoplay by taste.

**Part 1, built and tried on 26 Dec** with made-up accounts on the imitated server; Nikola hasn't looked yet (`Core/FirstStart.swift`, `FirstStart.qml`, `EmptyBlock.qml`):

- Shown for an account with nothing saved, until "Done" or "Start with an empty library"; closed on the way it comes again from its first page, as on the iPhone. Google gives
  the name, then "Bring your music" is the first page. An account with a library never sees it.
- Tried: name, photo, skipping, picking, searching, letting go again, slow and missing answers, the big window, a crash on the way, picking from an empty Home, mixes at once.
- **Open a backup** isn't on "Bring your music" yet: it comes with part 3, so no button leads nowhere.
  The name and photo can be changed in Settings from part 3 on.
- Similar artists come in right behind the picked one, as drawn; on the iPhone they get a row of their own.

**Part 2, built and tried on 26 Dec** with made-up accounts, files and pages on the imitated server, never with a real playlist, file or YouTube; Nikola hasn't looked yet
(`Core/Import.swift`, `ImportFiles.swift`, `ImportTexts.swift`, `Listen.swift`, `ImportPages.qml`, `WhichPanel.qml`):

- Settings > Library > Import music, also from "Bring your music" and the empty Library. Reading and matching are the iPhone's own code (`ImportLogic`, `ImportRequests`);
  the pace is the iPhone's too: four searches at once, 0.2 s apart, one a second after YouTube refused, with growing pauses.
- An import that isn't finished is saved (`imports.json`, `import-plays.json`, only for this person to read), goes on the next time, and goes when the person signs out.
- **Plays from other services** now come to the laptop too and change here. A copy made before this fetches them once.
- "Listen" pauses the song that plays; it goes on when the window closes.
- **Dropped files:** an installed Vela gets only a key from the desktop and asks for the files behind it (`FileTransfer`). A blue line around the page while a file is held
  over it wasn't drawn.
- Settings now lie above the first start, so that Import music can open there.
- The list makes the addresses of covers only for the rows it shows: 3,000 songs open in 0.2 s instead of 2.5 s.
- Tried: link, pasted nonsense, private, more than 100 songs, a YouTube list of 3,000, zip file, wrong file, some playlists only, closing halfway, refusals, picking,
  listening, cancelling, the same file twice (adds nothing), removing the history, signing out, the first start. Apple's and YouTube's files only through the shared tests.
- In QML no function may be called `import`: the next number in the file is then read as a version.
