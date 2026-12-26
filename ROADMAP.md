# Vela: what comes in which build

Order approved by Nikola on 24 Dec 2026 ("Okay, yeah, but now make it a detailed plan"). The details below are Claude's
proposal unless they say "approved". Before each build starts, its list is confirmed with Nikola once more, and anything
that changes how the app looks is drawn first. Everything works on mobile data as well as on Wi-Fi. English only.

| Build | What | Waits for |
|---|---|---|
| 0.47.0 | DJ in Crossfade, better moving covers, Player setting | Done, tested by Nikola 24 Dec |
| 0.48.0 | Look while mixing, moving cover on the lock screen, better lyrics | Tested 24 Dec (b109): lock screen and lyrics good; line changes and the mixing look are fixed in 0.49.0 |
| 0.49.0 | Import from Spotify, Apple Music and YouTube Music: playlists, liked songs, listening history. Also two fixes from 0.48.0: smooth line changes, mixing look on every DJ transition | Done (b117), tested by Nikola 24 Dec |
| 0.50.0 | Autoplay that learns | Done (b118), tested by Nikola 24 Dec |
| 0.51.0 | Your listening becomes full stats | Done (b120), tested by Nikola 24 Dec |
| 0.52.0 | Clean-up, no new features | Built (b123), tested 25 Dec |
| 0.53.0 | The app feels complete for a new person: first start, name and photo, empty pages | Built (b126), tested 25 Dec |
| 0.54.0 | Accounts, with email or Google | Built (b132), tested 25 Dec |
| 0.55.0 | The six things from 0.54.0 | Built (b137), tested 25 Dec |
| 0.56.0 | One app icon in white and grey, the grey letter instead of Google's picture | Built (b138), tested 26 Dec |
| 0.57.0 | Lyrics: line to line as on Linux, calm jumps, fetched early | Built (b139). Nikola, 25 Dec: a line "twitches" when it changes |
| 0.57.1 | The twitch at a line change | Built (b144), tested 26 Dec |
| 0.58.0 | Library syncing with other devices, the icon on pure black | Built (b146), tested 26 Dec |
| 0.59.0 | The shared queue, and switching which device plays | Built (b151), 26 Dec; waits for Nikola's test |
| 1.0.0 | The final version: 0.59.x once it is tested and works, no new features | Decided (Nikola, 26 Dec: "Yes, after testing") |
| beside these | A small Linux trial | Started 25 Dec in a chat of its own, at the same time as the iPhone builds (Nikola); its decisions stand in `LINUX.md` on its branch |
| later | Syncing, then the full Linux app | Order approved 24 Dec; each needs a plan of its own |

Import comes before autoplay and stats because both get better with years of listening. Vela's own log of every play only
starts on 21 Dec 2026.

## How the next builds are made (Nikola, 24 Dec)

As soon as a build is finished, the next one is started, up to and with 0.51.0. After each build Nikola is told what to test. **Then it
stops, before the clean-up:** Nikola gets one list for 0.49.0 to 0.51.0 and tests the whole app; the bugs and changes found go into 0.52.0.
**24 Dec, evening:** 0.49.0 and 0.50.0 are tested, no bugs. Nikola tests 0.51.0 when it is built. Without bugs the clean-up goes on after that;
bugs that are found go into it.
**24 Dec, later:** 0.51.0 is tested, too ("I tested everything and it works perfectly"). No bugs go into 0.52.0; its list is agreed next.

**Approved by Nikola on 24 Dec ("I approve of everything"):**
1. Stats: tapping a song in the top lists opens its stats page, which has a Play button. Recently played still plays at once.
2. A play counts from 30 seconds, also Vela's own ones. The numbers shown until now drop a little.
3. Imported history is used for stats and for autoplay, not for Home.
4. Clean-up: speed, texts, spacing and outdated code. Splitting `Player.swift` waits for the test results.
5. Clean-up: the old test recordings (about 4.4 GB on the laptop) and Claude's finished test branches are deleted. IPAs and drawings stay.
6. When GitHub has no free Mac, the same run is asked for again until it starts, instead of giving up after an hour.
7. Small parts that weren't drawn: what is closest to the drawings, listed for Nikola afterwards.
8. Bugs reported on the way go into the next build in line, no build of their own.

## 0.47.0 (done, b105; tested by Nikola 24 Dec: "everything works perfectly")

- **DJ** in Settings > Playback > Crossfade: mixes on the beat when two songs fit, otherwise fades.
- **Moving covers:** found by song, too; shown sooner; also on mobile data; the whole screen moves behind lyrics and queue.
- **Settings > Appearance > Player:** Colour, Glass (from the start), Full screen.
- **Noted for autoplay:** who picked a song, and whether Next ended it. Nothing looks different.

Details: "Ideas after 0.45.0" and "Moving covers after 0.46.0" in `HISTORY.md`.

## 0.48.0: DJ, lock screen, lyrics (built, b109; tested by Nikola 24 Dec, two things left, see `HISTORY.md`)

1. **DJ rules by ear:** nothing to change. Nikola tested 0.47.0 on 24 Dec and everything works.
2. **The look while mixing**, as in Apple Music: the old song's name stays until the end, the bar lights up, "Mixing" stands
   between the times, the covers blend. Demo in today's Glass player with moving covers: `48-1-mixing.html` (laptop only, 24 Dec).
   The movement of the light is still a guess, until there is a recording of Apple Music.
   - Decided 24 Dec: only for real mixes on the beat. A plain fade stays as it is now, name and cover change at its start.
     **Changed by Nikola on 24 Dec after testing: on every transition while the DJ is on, also when it only fades. Comes with 0.49.0.**
   - Decided 24 Dec: mini player and lock screen also keep the old song until the end. Next during a mix goes straight to the new song.
   - Claude's choice while coding, told Nikola 24 Dec: going back during a mix means the old song; Pause ends the mix; the incoming song
     is fixed at the top of the queue.
3. **Moving cover on the lock screen** (`MPMediaItemAnimatedArtwork`), for songs that have one. It follows the switch
   "Moving covers" and stays off in Low Power Mode. Apple takes what Vela already has: a 3:4 video from the phone,
   [under 30 seconds and without a jump at its end](https://developer.apple.com/documentation/mediaplayer/providing-animated-artwork-for-media-items).
   iOS asks for it only while somebody looks, and shows the still cover in Low Power Mode, with Reduce Motion and when the phone is hot.
   Not known until it runs on the phone: how it looks there and what it costs in battery.
4. **Word-for-word lyrics for more songs** (order changed on 24 Dec after measuring how exact the timings are).
   - Order: Better Lyrics word by word, LRCLIB word by word, Lastwave word by word, then line by line, then plain text.
     Nikola confirmed it on 24 Dec as a list: a source without word-by-word lyrics hands over to the next one, and only when none of
     them has any come the normal line-by-line lyrics.
   - **Every answer is checked first:** same artist, title and length (2 s), and its lines have to start where LRCLIB's many
     line-by-line entries of the song say (0.4 s). If not, it belongs to another version of the song and the next source is tried.
   - LRCLIB is searched better: today Vela takes its first answer, even when another entry of the same song has word timing.
   - A small "Lyrics from ..." with a link below the last line; Lastwave asks for that, Better Lyrics would like it.
   - Songs saved with line timing are asked for once more.
   - No new setting. If a source is gone, the next one is used.
5. **Smooth line changes.** With line timing only, the new line fades to white instead of jumping. The app may draw its own
   movements at 120 Hz (`CADisableMinimumFrameDurationOnPhone`). Demo: `48-2-line-change.html` (laptop only, 24 Dec).

Not in it: Unison (word timing for 11 of 30 songs, and strict rules about who may use it), translations, own lyrics.

Measured on 24 Dec, 30 well-known songs, word timing there: LRCLIB's direct answer 19, LRCLIB searched 22, Better Lyrics 26 (it
only answers for songs it already has), Lastwave 30. 20 harder songs: Better Lyrics 11, LRCLIB 11, Lastwave 14.
How exact: against Better Lyrics, half of the words of LRCLIB and Lastwave are more than 0.19 s off, one in ten more than 0.6 s. Line starts
against the entries of up to 18 people per song: Better Lyrics 0.14 s, LRCLIB 0.18 s, Lastwave 0.20 s. Six songs of Better Lyrics are 0.5
to 0.7 s off as a whole (another version), Lastwave's "Levitating" almost 10 s. Hence the check above. Nobody has listened yet.
Better Lyrics' files look like Apple Music's own; where it gets them it [doesn't say](https://docs.betterlyrics.org/docs/authentication). It is
free and without a key for songs it already has, and it can end at any time.
Sources: [Lastwave](https://github.com/Clash-Projects/LastWaveLyricsAPI) and its [rules](https://clashgram.org/docs),
[Better Lyrics](https://docs.betterlyrics.org/), [Unison](https://github.com/better-lyrics/unison).

## 0.49.0: Import

**Decided by Nikola, 24 Dec:** import from Spotify, Apple Music and YouTube Music, all three, and it has to work perfectly, also for the services
Nikola doesn't use. It replaces the decision in `design/AUDIT-2.md` to leave a Spotify import out.

**Also in this build (Nikola, 24 Dec): the two fixes from 0.48.0**, smooth line changes and the mixing look on every DJ transition. Details in `HISTORY.md`.

**Drawn and approved by Nikola on 24 Dec ("Build it"), four boards (`build/mockups/import-1-where.png` to `import-4-file.png`, on the laptop only):**
- Settings gets a fourth row, "Import music", under Storage. While songs are being found, its second line says how many.
- Import music: a link field with "Paste", "Choose a file", and a page of steps for each service, with a button that opens the service's
  page in Safari. A link that can't be opened is said in red under the field, no pop-up.
- One playlist: finding (progress, the found songs), then the list: found / to check / not found, "Add 81 songs", and after that "Open playlist".
  Songs to check are left out until one is picked; that also works after adding.
- "Which one is it?": tap a cover to listen, tap a song to pick it, or "None of these". Listening interrupts the music; when the
  sheet closes, the song from before goes on where it was.
- Spotify links with more than 100 songs: said on the list, with the way to the file.
- A file: what is in it (playlists one by one, liked songs, history), finding with the time left, the same list.
- Imported history is listed on Import music with "Remove", and it is in the backup. It is seen in Your listening only with 0.51.0.

One new row, "Import music", in Settings. Nothing about it anywhere else in the app. No login to any of them.

| | Spotify | Apple Music | YouTube Music |
|---|---|---|---|
| Public playlist by link | first 100 songs | first 300 songs | all songs |
| Longer and private playlists | file | file; or make it public for a moment, then by link | link (public or unlisted), or file |
| Liked songs, library | file | file (library) | file (library) |
| Listening history | file, with seconds heard | file, with seconds heard | file, without seconds heard |

1. **By link or by file, in one place.** Vela sees by itself which service it is, also when a file was renamed or is still zipped.
   A guide for each service says where to ask for the file and how long it takes.
2. **Finding the songs:** by title, artist and length, album version before music video. YouTube's playlist files name the exact
   song, so nothing has to be searched.
3. **A list before anything is added:** how many were found, which weren't, and which are doubtful (another length or title). Doubtful ones are
   never added silently; a tap picks the right one. A long import goes on where it stopped when the app was closed.
4. **Only adds**, as the backup does: importing twice changes nothing.
5. **Listening history** goes to its own place beside Vela's log, and into the backup. A play counts from 30 seconds; YouTube's
   file doesn't say how long, so its plays count without minutes, as Vela's own from before 21 Dec do. Vela keeps only song,
   artist, album, time, seconds heard and how it ended, nothing else from the file. It can be removed again as a whole. Songs from
   the history aren't looked up until they are needed.
6. **A file Vela can't read completely is said so**, with the number of lines left out. Never a half import without a word.

**What "perfectly" means here, and how it is tested before Nikola gets it:**
- By link: ten public playlists of each service, short and long, in several languages. The number of songs has to be the service's own.
- Finding: at least 98 of 100 songs right, no wrong one without a mark, on playlists with less known and non-English songs, too.
- Files: made-up ones in the exact format of each service, with everything known to go wrong in them (missing artists, zero seconds, other names,
  several files, a file twice). And one real file per service. **Without a real one, that service's file import says "beta".**
- Not in anybody's hands: songs YouTube Music doesn't have, and the services changing their pages or files. Then the import says so.

Not in it: signing in to a service; keeping playlists up to date; export to other services; Apple's favourites until a real file
shows what is in it.

**Found and settled while building (Claude, 24 Dec):**
- **"Paste" is Vela's own button, drawn as on the board.** iOS's own one would paste without asking, but it often stayed blank and dead in the
  test, and developers report the same from real iPhones ([pushed pages](https://developer.apple.com/forums/thread/745337),
  [iOS 26](https://developer.apple.com/forums/thread/808914)). So iOS asks "Allow Paste?" when the link comes from another app. That can be turned
  off in iOS's Settings > Apps > Vela > Paste from Other Apps, and holding the field and choosing Paste never asks.
- If iOS refuses the paste, or nothing was copied, a line under the field says so and what to do. **Only the phone can show the question
  "Allow Paste?"**: the iOS 27 simulator can't, and refuses at once ([seen by others](https://github.com/stellar/freighter-mobile/pull/1045)).
- **When YouTube refuses** (seen on GitHub's Mac: "Sorry...", HTTP 403), the import waits 5, 15, 45, then 60 s, says so, and goes on with one
  search a second. Nothing is lost. It also starts slower: at most five searches a second (it was about ten), because a refusal would
  hit playing and searching too. 1,000 songs take about four minutes.
- A song that two rows of a playlist lead to is added once; the list says so.
- **Also in 0.49.0, found in a test on 24 Dec: Vela stopped loading anything** after skipping quickly past several songs with moving covers
  (there since 0.46.0). Reading a cover's video blocked one of the few threads that all async work shares, one per core; with all of them
  blocked, covers, links and saving stood still while the song played on. Now the reading has its own threads, one video after the other,
  and stops when its song is skipped.
- **Apple by link stops at 300 songs**, and the page doesn't say how many there are in all. So Apple's playlists are read from the file
  after all. A private or deleted playlist looks the same as one that never existed: "not found".
- **Spotify by link:** the real number of songs is read too, so the list can say how many are left out.
- **Spotify's file has no song lengths.** Without a length, 9 of 689 songs were a version of another length without a mark. So Vela
  looks the length up on the song's own page (600 pages: 589 answered, in 126 s). If it stays unknown, a song is only taken when all
  fitting versions are about as long as each other (within 6 s); otherwise it is "to check".
- **YouTube:** the number in a playlist's header can be higher than what is there, because of removed videos. Vela says how many are gone.
- **Finding, tried on 1,515 songs of real playlists:** 1,419 sure, 81 to check, 15 not found; one wrong sure match (a tribute band), fixed.
  Well-known lists: 95 to 100 of 100 sure. **98 of 100 is not reached on little-known Macedonian lists**: those songs are on YouTube only as
  somebody's upload, or not at all. They are under "to check" or "not found", not guessed.
- **Library songs** of Apple Music and YouTube Music go to Liked songs, with a switch before finding starts.
- **Importing again** adds only what is missing. A playlist with the same name in Vela gets the missing songs, also when it was made
  in Vela and not by an import; there is no second playlist with the same name.
- Small parts that weren't drawn: "Not finished" at the top of Import music; a red row to cancel (asked once more only for a file);
  "Open library" after a file; a question before imported history is removed; "Beta" beside the three guides until a real file was read;
  "None of these" can be opened again.

Tried on 24 Dec: Apple's pages gave all songs of 8 playlists (99 to 120 songs), Spotify's never more than 100, for 3 playlists.
90 songs of two Spotify playlists, all of them hits: 90 found on YouTube Music with the same title, artist and length (within 3 s), in 20 s.
Not tried yet: less known songs, other languages, private Apple playlists made public, any real file.
Formats: [Google's own description](https://developers.google.com/data-portability/schema-reference/youtube), a
[reader of Apple's and Spotify's files](https://github.com/kevinbaba95/spotify-analyzer), [Spotify's list](https://support.spotify.com/us/article/understanding-my-data/).

## 0.50.0: Autoplay that learns

1. **Approved on 24 Dec:** YouTube still finds the songs, asked for several liked or fitting songs instead of one; Vela sorts
   them and leaves some out. Finished, repeated and liked count for a song and its artist, an early Next against it. One
   skip counts little, several push a song out, old ones fade. Two skips of an artist in a row take the artist's other songs out of the
   queue. About a third known favourites, the rest new. Only on the phone and in the backup. No new screen.
2. **It starts with the imported history**, so it knows the taste from the first day.
3. **Album version instead of the music video**, when autoplay brings a video and YouTube has the song: videos often have
   intros, talking or noises in them. This is what is left of "sound quality", see below.
   Cause found on 24 Dec: a radio that starts from a music video brings only music videos (3 of 3 tried, 50 of 50 songs); one that starts
   from a song brings 47 to 50 songs of 50 (5 of 5). YouTube's answer doesn't name the album version, so Vela looks it up before it asks.
4. The debug report says for each song why it was chosen, and how many autoplay songs were skipped early, week by week.
   That number has to go down, otherwise the rules change.

## 0.51.0: Full stats

**Drawn and approved by Nikola on 24 Dec:** `build/mock51/51-1-listening.png` and `51-2-pages.png` (on the laptop only).

In Settings > Your listening, which exists already. No new tab. Drawn first.

1. **Any period:** 4 weeks, 6 months, a year, all time, or own dates.
2. **Top songs, artists and albums**, by plays or by minutes, as long lists.
3. **A page for each song, artist and album:** plays, minutes, first and last time heard, plays over time, its top songs.
4. **Listening clock** (hours of the day), days of the week, and minutes per day or month as a chart.
5. **New artists found** in a period, and the songs skipped most.
6. **A look back at the year**, with a picture to share.
7. All of it is counted on the phone, from Vela's log and the imported history.

**Settled while building (Claude, 24 Dec; the boards don't show it):**
- **One song for all its copies:** the liked copy is shown, else the one played last; an imported song that Vela has played, too, is one row.
  Albums and artists go by name, so "21" and "21 (Remastered)" are one album. A single counts for no album.
- **Plays from before 21 Dec 2026** have a number but no date and no minutes. They count only under All time, and it says since when minutes
  are counted. YouTube's history has no minutes at all; that is said, too.
- **Charts:** days up to two months, weeks up to nine months, months up to four years, then years. The bars show minutes; a song's,
  artist's or album's page shows plays, for the last twelve months.
- **"No. 3 this year"** counts from 1 January, for songs, artists and albums.
- **Skipped most:** Next within 30 seconds, at least twice. **New artists** needs something known from before; without it, the row is missing.
- **Look back** is there from the first play of a year on, older years are rows below it. A year with no minutes shows its plays.
- **A song that is only a name** (from an import) is looked for when its row is seen, for the cover, and before it plays. If it isn't
  on YouTube Music, its Play button is grey.
- **An album that is only a name** is looked for by its name and artist, before it plays or opens. YouTube Music often has a hit on its
  single ("Blinding Lights", not "After Hours"), so a song's own album only counts when it has the same name. An album before a single, and
  another edition only when the right one isn't there. Not found: its Play button is grey. (Found in the last check: the album page of "After
  Hours" played the single.)
- "Show all" has up to 500 rows. The picture is made on the phone and goes through iOS's own share sheet; "Save Image" asks for access once.
- Home and its mixes still use Vela's own plays only.

Not in it: friends, leaderboards, soulmates and badges (they need a server and other users); streaks and other
games (`PLAN.md`: no gamification); genres and moods (YouTube doesn't name them, so another source would be needed: decided
later).

## 0.52.0: Clean-up

No new features. Nikola's test of 0.49.0 to 0.51.0 found no bugs (24 Dec). **The list below is approved by Nikola
(24 Dec: "Yes, I approve. Continue."), including deleting the leftovers after the test of 0.52.0.**

1. **Speed with a lot of music.** Measured first with a made-up big library (100 playlists, 20,000 songs, 100,000 imported plays), then only
   what is slow is changed. Seen in the code already: the weekly backup and the Import music page read the imported history on the main
   thread, so the app can stop for a moment; at launch all playlists and all own playlist covers are read before the first screen.
2. **One wording everywhere:** "Liked Songs" (now also "Liked songs"), "Try again" (now also "Retry"), "Autoplay" (now also "AutoPlay"),
   "Vela" (now also "this app"), one kind of dot between details, one kind of apostrophe. Storage's note names saved songs, too.
3. **Spacing and menus** of Import and the stats pages compared with the other pages. A visible difference is shown to Nikola before it is changed.
4. **Finished test tools leave the app:** battery test, stream probe, the readout over Now Playing, the find bar and sheet drag logs. The
   hidden Debug page and its report stay.
5. **Unused code goes:** about 15 values and functions that nothing uses.
6. **`Player.swift` (3,953 lines) becomes about ten files.** Code is only moved, not rewritten. Last step, so that it can be left out.
7. **Left as they are:** the calls in `MovingCoverMaker.swift` (Apple calls them outdated from iOS 27 on, they still work, and that code
   caused the loading bug fixed in 0.49.0); `NowPlayingScreen.swift` (803 lines).
8. **Leftovers, once 0.52.0 is tested:** done on 25 Dec: about 6 GB of test recordings and copies left `build/`, and the finished branches and
   the unused draft of 0.30.0 are gone (one backup file on the laptop holds them all). IPAs, drawings and the branch `test/clean-sim` with all
   test tools stay.
9. **`PLAN.md`** keeps what is true now; the finished builds move to a file of their own.

## Next, after 0.52.0: sign-up, and an app that feels complete

Nikola, 24 Dec: "right now, you cannot create an account and it's only for 1 user. I'd like that we add a sign up, and make the app feel
complete". It comes before the three steps below.

**Decided by Nikola, 24 Dec: anyone who has the IPA can sign up, no invite codes** ("anyone that has the IPA. So I will basically choose").
For that the IPA must not be free to take: the repo is public, so today anyone signed in to GitHub can download every build for 14 days.
Proposal: the IPA is encrypted before it is uploaded, and the server's address and key come from a GitHub secret, not from the code.

**0.53.0: approved by Nikola as drawn, 25 Dec** ("Approve as drawn"; three boards, kept on the laptop in `build/mock53`):

1. **First start**, only on an iPhone with nothing in Vela yet, once: welcome ("Your music, and nothing in the way."), name and photo
   (both can be skipped), "Bring your music" with Import music, Pick a few artists and Open a backup (each comes back to this page), or
   "Start with an empty library". Pick a few artists: popular ones where you are (YouTube Music's chart, works signed out), a search
   field, similar ones after a tap; the picked ones are saved in the Library. Home then has their mixes and "Start with these", five of
   their songs, until there is an On repeat.
2. **Own name and photo** instead of the fixed "N" and "nikola": in Settings (tap opens a card like a playlist's Name & details; "Edit
   profile" replaces "On this iPhone"), Library's circle, own playlists in Library and on their page. No photo: the first letter. No name:
   a person symbol, and playlists say only "Playlist". On Nikola's iPhone the name stays "nikola" until it is changed.
3. **Empty pages** with a title, a line and one button: Home (Pick artists), Library (Import music), Your listening (Import your history);
   Search has only the text.

**0.54.0: accounts.** All points decided by Nikola on 25 Dec, one by one, each with options, and the screens approved ("I approve of everything": boards `54-final-1`, `54-final-2`, `54-change-1`, and the messages of `54-3-problems`). After 0.53.0. The rule over all of
them: Vela stays premium, clean and minimal, without bloat.

Decided before that: Vela can't be used without an account; anyone with the IPA can sign up, no invite codes; Google **and** email. Sign in
with Apple isn't possible with a free Apple account
([Apple's table](https://developer.apple.com/help/account/reference/supported-capabilities-ios)). Google needs
[no check by Google](https://support.google.com/cloud/answer/15549945) as long as Vela asks only for name, email and photo.

Screens
1. Email: a password, and a 6-digit code for a new account or a forgotten password. (Not chosen: code only, no password.)
2. After signing up with Google the name page is skipped; name and photo come from Google and can be changed in Settings.
3. After signing in: photo, "Hi, name" and a thin bar while the library loads, no counts.
4. In Settings the email stands under the name instead of "Edit profile" and opens the Account page. No new row.
5. Account page: short rows: Name and photo, Email, Google, Change password (email accounts only), Saved; below them Sign out, Delete account.
6. An iPhone that already has music sees once on Welcome: "Vela now needs an account. Your library stays and is saved to it."

Added by Nikola after the final boards ("You need to be able to change your email", and Google sign-in for an account):
- **Changing the email:** the Email row opens "New email". One code to the new address, then it counts; the old address gets a message.
  (Not chosen: codes to both addresses.)
- **Google row:** connects any Google account, also one with a different address. Tapping it again disconnects it, with a question, if there
  is a password. An account made with Google can switch to another Google account. The same address on both is
  [connected by itself](https://supabase.com/docs/guides/auth/identities).

Added by Nikola after approving the screens ("Use google.com", demo `54-google-sign-in`):
- **The pop-up after "Continue with Google"** is iOS's own and says: "Vela" Wants to Use "google.com" to Sign In. So Vela opens Google's page
  itself and gives the answer to the server, with no new library. (Not chosen: through the server, which says "supabase.co"; no pop-up, where
  the Google email and password are typed every time.)
- Google's page should say "Vela": Google shows the name of an unchecked app [only while it is set to
  "Testing"](https://support.google.com/cloud/answer/15549049), and with only name, email and photo
  [anyone can still sign in](https://support.google.com/cloud/answer/15549945). To be checked in the first build.
  On the simulated iPhone (iOS 27, 25 Dec) iOS writes "accounts.google.com", the page's full address; Vela can't change that.

Saving
7. Saved: playlists with covers, Liked Songs, saved artists and albums, listening history, settings, name and photo. Not the queue, recent
   searches or the songs.
8. By itself shortly after a change, only the part that changed, played songs in small groups; on Wi-Fi and mobile data.
9. One iPhone saves at a time, the newest. The older one says "From another iPhone" with "Use this iPhone instead" on the Account page. Real
   syncing stays after the Linux trial.
10. Signing in on an iPhone with music puts both libraries together: only what's missing is added.
11. Signing out saves first, then the library leaves the iPhone. If something can't be saved, Vela says so before the confirmation.
12. Deleting the account asks once; then the account and the library are gone at once, also on the iPhone.
13. Signed in until signing out. Vela opens and plays without asking the server.

Server
14. Supabase Free. It [pauses after a quiet week and has no backups](https://supabase.com/pricing); Pro is possible later without changing the app.
15. A Gmail address just for Vela sends the codes ([Supabase's own mail](https://supabase.com/docs/guides/auth/auth-smtp) only reaches the
    project's team).
16. Users never see each other's library. Nikola, as the owner, technically could.
17. 40 MB per account; the Saved line says so if someone reaches it.
18. The IPA is locked before it goes to GitHub and only the laptop can open it. Sign-up can be closed at Supabase. The project stays public.
19. Claude makes the free project "vela" in Europe and puts in the tables and rules when 0.54.0 is built. Nikola does the Gmail address,
    Google's sign-in page and Supabase's email settings, with written steps.
    **Done by Nikola on 25 Dec**, every step of `Server/SETUP.md`: the Gmail address, Google sign-in, Supabase's settings and mails, and the
    three secrets. Don't ask for them again. Checked from outside: the secrets `VELA_SERVER_URL`, `VELA_SERVER_KEY` and `VELA_GOOGLE_ID`
    exist; Google and email sign-in are on, sign-up is open, new addresses must be confirmed. Not tried yet: a real code by mail and a real
    Google sign-in; the first build of 0.54.0 shows that.

Settled while building 0.54.0 (Claude; Nikola gets the list with the build and can change any of it)
- A small wheel in the button or row while something is on its way.
- iOS offers to keep a password only after signing in with it or changing it, never a wrong one or one that still waits for its code. Its
  "Use Strong Password?" sheet stays away: it covered the drawn keyboard.
- A new account made with email goes on to the name page; on an iPhone that already has music, straight to Home.
- "Sign in instead" keeps the email and empties the password.
- The Saved line also says "Saving…", "Waiting for a connection", "Not yet, tries again" and "Full, over 40 MB".
- Without a connection an account can't be deleted; a line under the button says so.
- An account made with Google that gets another email can also set a password with "Forgot password?".
- "Pick artists" from Home: the button stands over the tab bar (it was behind it in 0.53.0).

## 0.55.0: what Nikola found in 0.54.0 (tested 25 Dec, "it has a few bugs")

Approved by Nikola on 25 Dec ("yes") and built:
1. **Flicker after "I already have an account".** The keyboard slid away with the old page and opened again on the new one. Now it stays open
   from page to page, only the keys change, and the button doesn't move when iOS's row over the keys ("Passwords") comes and goes.
2. **The code page comes at once.** About 1 s of the wait was the server sending the mail, before it answers. If there is no code (the email has
   an account already, no connection), Vela goes back to the page before, which says why.
3. **The code's row on the keyboard flickers.** Not proven: simulated iPhones get no codes. Two likely causes are gone: the double opening
   of 1, and after the right code the page slid back to Welcome before the name page came. Nikola's iPhone has to show it.
4. **Disconnecting Google.** **Decided by Nikola, 25 Dec:** tapping Google offers Disconnect; without a password the "New password" page comes
   first, and once it is saved Google is disconnected. (Not chosen: a "Set a password" row of its own; disconnecting without a password.)
   Changes the Google row of 0.54.0: another Google account is connected after disconnecting the first. The server has a small addition for it
   (`opens_with_password` in `Server/vela.sql`).
5. **Pick a few artists showed unknown names.** It was YouTube Music's chart for the country of the connection: a VPN gives that country's, and
   for Macedonia the worldwide one comes, mostly Indian. **Decided by Nikola, 25 Dec:** the artists in the US and UK charts, those with the most
   YouTube subscribers first, the same for everyone. (Not chosen: those in most countries' charts; YouTube's worldwide chart.)
6. **Recent searches are saved to the account** like the rest (changes point 7 of 0.54.0). Signing out also empties the Search field.

Settled while building (Claude; Nikola gets the list with the build): the line on Pick a few artists says "Popular right now. Tap one to see
similar ones."; the question before disconnecting without a password says "You pick a password first. You then sign in with your email and that
password. Your library stays."; the page then says "You’ll sign in with it and your email." with the button "Save and disconnect".

## 0.56.0: the white and grey icon, and a plain profile picture (asked for by Nikola, 25 Dec)

- **Profile picture:** "minimalistic and not with colors, not with Google colors". The purple letter is the picture Google makes for people without
  a photo. Vela shows its own grey letter instead, as it does for accounts made with email.
- **App icon:** Nikola's picture, the Blue Ribbon's shape in white and grey on black, made from the sharp drawing in `design/icons/app`.
  **Decided by Nikola, 25 Dec:** it is the one icon for good; the choice in Settings > Appearance goes, with the Blue Ribbon and the Audio
  Ribbon ("Let's remove the choosing of the app icon"). It stays the same with a light Home Screen ("do not change it for light mode").
- **Decided by Nikola, 25 Dec ("I pick option 1"):** after signing in with Google there is always the grey letter; Google's picture isn't taken,
  not even a real photo. An own photo can be added in Settings, in colour.
- **Built:**
  - `design/icons/app/AppIcon.svg` (`#EEEEEE`, `#9F9F9F`, `#656565` on `#111111`, the same shape as Nikola's picture). `light.png` and `dark.png` are
    the same file on purpose: without a dark one iOS makes its own. The grey one for iOS's "Tinted" style stays. The older icons are in
    `design/icons/app/until-0.55`.
  - The choice in Appearance is gone, and "app icon" in the line under Appearance. The ribbon on Welcome has the same white and grey.
  - New Google accounts take only the name. Pictures that 0.54.0 and 0.55.0 took go once: Vela loads Google's picture again and compares it with
    the photo; only the same picture is removed, a photo chosen in Vela stays (`SamePicture`).

## 0.57.0: lyrics (asked for by Nikola, 25 Dec: "build it and give me the demo")

The three things came up while the Linux app was compared with other players.

1. **Line to line as on Linux:** the page sets off 0.4 s before the next line is sung and takes 0.73 s (0.5 s before), softly off and softly in; each
   row 0.028 s after the one above it. The sung line stays white until the next row begins (before the dots and at the end: until its own
   end). The words rise, grow and glow as before; so do the blur and the 3 s until the page comes back after a scroll. With Reduce Motion the page doesn't set off early.
2. **Jumps** (progress bar, a tap on a line): up to about five lines away the page moves in one piece, further away it fades to the new place in 0.22 s.
   Before, the rows ran through each other, because each one set off a little later. Lines that were jumped over don't light up. The page also
   follows a jump at once after a scroll by hand.
3. **Fetched early:** the lyrics of the next two songs, one after the other, again whenever the queue changes; also on mobile data. Before, only
   during a mix.

## 0.57.1: the twitch at a line change (found by Nikola in 0.57.0, 25 Dec; both fixes approved: "yes build it")

Only in songs timed word by word. Seen on a simulated iPhone, picture by picture (branch `test/lyrics`, run 51805387478).

1. **Cause: two drawings of the same line.** The line being sung is drawn letter by letter, every other line as plain text. When a line began, the one
   faded into the other for 0.35 s. Since 0.57.0 the page is already moving then, so both could be seen, one above the other, and the first
   word lit up late. Fix: no fade between the two.
2. **The letters stood in slightly different places** (plain text moves pairs like "AV" and "To" together, single letters don't): up to 9 pt at the end of a
   test line, 0.55 s after the line's end. Fix: the single letters stand where they stand in the plain text.

Movement, timing, blur and colours stay as in 0.57.0. Songs timed line by line never had it.

Checked by recording again (runs 51811997834 and 51816234672): no second copy, the first word lights up at once, the old line fades softly also when
the swap comes in the middle of its fade (a pause of 0.4 s), and the letters are within one screen pixel (0.33 pt) of the plain text.

## 0.58.0: the library syncs (Nikola, 25 Dec: "Build, test account first")

The iPhone's part of library syncing. The decisions were made in the Linux chat and stand in `LINUX.md` on the branch `claude/linux-trial-8bd062`
("Syncing", 1 to 18); the laptop's part is built and tested by Nikola there. The shared queue comes after this is tested.

- **What syncs, both ways:** playlists with photos, Liked Songs, saved artists and albums, history and every play, imported plays, settings, name and
  photo, recent searches. Within seconds while Vela is open, otherwise when it is opened. Wi-Fi and mobile data.
- **Changed on both:** both changes count; where there is only one answer the newest wins; deleted stays deleted (`Sources/SyncLogic`).
- **"Use this iPhone instead" goes away**, "another iPhone" becomes "another device". No new screens.
- **Copies on the iPhone:** one from before the first sync, then one a day for the last 7 days. No screen to put one back.
- **An account switches to syncing for good** the first time 0.58.0 opens it. Older versions still play and show the library, but can't save to it.
- **How Nikola's own account switches (chosen from three ways):** Nikola signs out in 0.57.1, updates, tries syncing with the test account, and
  signs in with the own account when happy with it. Only then does it switch. (Not chosen: switching at the first start after the update; a
  "Turn on syncing" button.)
- Tried on the simulated iPhone with a made-up account and a stand-in server first, never with Nikola's library.
- **App icon on pure black (Nikola, 25 Dec: "Yes, add icon D"):** the same flat ribbon, `#000000` behind it instead of `#111111`, the same in light and
  dark mode. The tinted version was on black already. (Not chosen, in the Linux chat: B, smooth shading and a smaller ribbon.)

How it is made (`Sources/Account`): `LibraryKeeper` runs one round at a time (look what changed in the lists, fetch what is new, put both
together, save) until both are the same. `LibraryNews` reads and writes the app's lists, `SyncFiles` keeps on the disk what both sides had last
(`library-sync` in Application Support, with the copies in `copies`), `LiveLine` hears within a moment that another device saved, while Vela is on
the screen.
- A part that can't be read stays in the account and is never taken for deleted. A list whose file is lost comes back from what was synced.
- After a session that the server ended (a new password), the same person goes on where they were; what others deleted in the meantime stays
  deleted. If someone else signs in then, the library of the one before leaves the iPhone first, as after signing out.

## 0.59.0: the shared queue (Nikola, 26 Dec: "Let's continue with the next step, the shared queue")

The iPhone's part. The laptop's part and the server's (`Server/queue.sql`, applied 25 Dec) are built and tested by Nikola; the rules they share are
`Sources/SyncLogic/SharedQueue.swift` on the branch `claude/linux-trial-8bd062`. Decided before, in `LINUX.md` there, syncing 19 to 26: the device menu as
drawn (This iPhone, Laptop, AirPlay & Bluetooth; a lit laptop as the middle icon), the server keeps queue, song and second, ten minutes' pause, the one
started last wins, moving without silence.

Decided on 26 Dec, each from three or two choices:
1. **The small player shows a small laptop icon in the accent colour before the artist** while the laptop plays. (Not chosen: "Laptop" instead of the
   artist; no sign.) Drawing: `59-small-player.html`, on the laptop only.
2. **New music tapped on the iPhone while the laptop plays, plays on the laptop,** the same rule as the other way round. (Not chosen: on the iPhone; on the
   iPhone only with headphones.)
3. **Play on the lock screen or on AirPods brings the music to the iPhone.** The song stays on the lock screen, paused, after it moved to the laptop; play goes
   on where the laptop is, and the laptop stops. Works while iOS keeps Vela in memory. (Not chosen: an empty lock screen.)

Limits of iOS: the lock screen, AirPods and the volume buttons can't control the laptop. A paused iPhone falls asleep and leaves the laptop's list until
Vela is opened again.

Proposed by Claude, small: the sleep timer is grey while the laptop plays. "AirPlay & Bluetooth" is Apple's own button under our row, so Apple's list opens
the official way (this answers the "to try first" of decision 19).

"Build it" (Nikola, 26 Dec). How it is built:
- `Sources/Playback/Devices/Devices.swift` decides which device plays and speaks with the others; `PlayerDevices.swift` is what the player does for it. The
  rules are `SyncLogic/SharedQueue.swift`, the same file as on the laptop: a change in one place needs the same change in the other.
- The live line is open while Vela is in front, and in the background while music plays; paused in the background it stays for 20 s more.
- Not said by the line's lists: a device that is gone without a word counts as gone after 10 s; the song then shows paused where it was.

Small things that weren't drawn, chosen as close to the drawings as possible:
- Reopening the player always closes the menu; a tap beside the menu closes it.
- While the laptop plays, the lyrics, the queue, its order and the like button work as always; they change the laptop's queue.
- The song's place on the lock screen stands still, paused, while the laptop plays. Next, back and the time bar there do nothing until the music is here.
- A song that moves counts once in the stats.
- The sleep timer is a plain grey row while the laptop plays: iOS never shows a menu inside a menu in grey.

## Later: a small Linux trial, syncing, then the full Linux app

**Order approved by Nikola on 24 Dec** ("The roadmap, I like the 3 orders, 3 steps"): (1) one window on Linux that searches and plays a song,
to see whether songs play there and whether it can look like Vela; (2) syncing, tested between the phone and the trial; (3) the full Linux
app, page by page, drawn first. The answers below are proposals.

A plan of its own, to be made after 0.52.0. To decide then: where the data is kept, how to sign in, what syncs (proposal:
playlists, liked songs, history and settings, no music files), what happens when two devices change the same thing, and
what the Linux app is built with.

## Looked at and left as it is: sound quality

Vela plays YouTube's 128 kbps AAC. 256 kbps needs a Premium login, which [other apps report as
unreliable](https://github.com/music-assistant/support/issues/6911) and which could put the Google account at risk. YouTube's other format
(Opus) comes in WebM, which [the iPhone's player can't open](https://developer.apple.com/forums/thread/775937), at about the same quality. At
128 kbps the difference is [hard to prove even in tests](https://lists.xiph.org/pipermail/opus/2017-September/003960.html). An equalizer stays
out (Audit 2).
