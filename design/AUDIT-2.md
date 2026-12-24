# Audit 2 (23 Dec 2026, after 0.41.0): what is worth improving

Found by reading the code of all the main screens and the player. Nothing was measured on the phone.
**Claude's pick** is only a recommendation. **Nikola's decision** is what counts; "open" means nothing is
planned or built. After the last decision: group them into builds and confirm the scope with Nikola first.

Already decided for the next build: the last three signs and two small additions, `design/player-0.35/ICONS.md`.

| # | Item | Claude's pick | Nikola's decision |
|---|---|---|---|
| 1 | Liked songs and play history can be lost if their file is damaged | B | **B** (23 Dec) |
| 2 | Long lists do too much work while scrolling | A | **A** (23 Dec) |
| 3 | E badge missing on songs started from Home or Your listening | A | **No E badge at all** (23 Dec): "i honestly dont want or need the e badge" |
| 4 | Your listening counts wrong | A | **B** (23 Dec), mockup first |
| 5 | Songs play at different loudness | A | **B** (23 Dec), mockup first |
| 6 | Offline is half done | A | **A** (23 Dec), dimming confirmed from the mockup |
| 7 | Search hides videos, also songs that exist only as a video | B | **B** (23 Dec), changed the same day from the mockup: a video that is YouTube's best match stays first, the others go to the end, repeats hidden |
| 8 | Recent searches remember only songs | A | **A** (23 Dec), from the mockup: only the cross on artists, albums and playlists |
| 9 | Covers get only 50 MB on the phone | A | **A** (23 Dec) |
| 10 | Long album and playlist names are cut off | A | **A**, two lines (23 Dec, from the mockup). Names in Search stay as they are |
| 11 | Backup only by hand | A | **A** (23 Dec), mockup first |
| 12 | New releases on Home ignores followed artists | A | **New releases leaves Home** (23 Dec), replaced by mixes. Planned separately, see below |
| 13 | One letter in Search shows an empty screen | A | **C**, leave it (23 Dec; first B, changed the same day) |
| 14 | Pages that failed without internet wait for Retry | A | **A** (23 Dec) |
| 15 | A pasted YouTube link finds nothing in Search | A | **A** (23 Dec) |
| 16 | Library has no Find | B | **B**, no Find in Library (23 Dec) |
| 17 | Old test tools in the debug screen | A | **A** (23 Dec) |

## After the decisions (23 Dec)

**Nikola: confirm before changing anything.** 0.42.0 to 0.44.0 were confirmed; Home mixes (0.45.0) too (23 Dec).

- **3, E badge.** Confirmed: it goes everywhere it shows today (Search, player, queue, albums,
  playlists, liked songs). The app keeps the information in its files, so backups don't change.
- **4.** The play log began with 0.23.0 (21 Dec), so minutes can only count from there. Older plays have a count, no minutes.
- **10.** This is the big title on album and playlist pages, not Search. The first line goes up over the cover, nothing else moves.
- **Mockups for 6, 7, 8 and 10** shown 23 Dec, Nikola: "Yeah i like your picks". Kept on the laptop only (`build/mockups/43-*.png`).
  Dimmed songs: cover and text at 35%, the dots stay normal, a tap does nothing, bright again when the internet is back.
- **12, Home mixes.** Nikola's idea: mixes for followed artists and mixes based on listening, instead of New releases. Bigger
  than the rest, so it gets its own design. New releases stays until the mixes are ready (Claude's proposal).
  Design talk 23 Dec:
  - Checked live (three artists, signed out): YouTube's own artist mix has 50 songs, only 14 of them by the artist, 37 artists in all.
    About half of it changes with every call. Some songs fit loosely. YouTube sends no genres and nothing personal.
  - One row "Mixes", 6 at most: up to 3 from the listening of the last 30 days, named after
    their artists, and up to 3 for the followed artists played most lately. 30 songs each, a fixed list and not an endless
    radio (radio was dropped on 21 Dec). Listening mixes: half known songs, half new ones. Artist mixes: half by the artist,
    half similar. New once a day; without internet the last ones stay. A tap opens a page like a playlist's.
  - Mockups `build/mockups/45-1-where.png`, `45-2-covers.png`, `45-3-pages.png` (laptop only). **Nikola, 23 Dec: "Use your picks":**
    1. **Place: B.** "Mixes" is the second row, above On repeat. New releases goes.
    2. **Covers: A.** Four covers for a listening mix, the artist's photo for an artist mix.
    3. **Page:** the YouTube playlist page. "+" keeps today's songs as an own playlist, because the mix is a new one tomorrow.
    4. **Names:** "Arctic Monkeys / with The Cranberries" and "The Weeknd / Artist mix".
    5. **Fresh install:** New releases shows until there is enough listening for the first mixes, then never again.
- **13.** Tried on YouTube Music with t, k, đ, ж, 2: one letter gives about 30 results, mostly unrelated playlists and
  videos. Nikola then chose to leave it as it is.

| Build (proposal) | Items | Before building |
|---|---|---|
| 0.42.0 | 1B, 2A, 3, 9A, 14A, 17A, and the last signs with the two small additions (`design/player-0.35/ICONS.md`) | Built, b96, tested by Nikola 23 Dec |
| 0.43.0, Search and offline | 6A, 7B, 8A, 10A, 15A | Sent as b97; Nikola found two bugs on the album page (23 Dec), fixed in 0.44.0 |
| 0.44.0, Settings | 4B, 5B, 11A | b98, with the album page fixes; tested by Nikola 23 Dec |
| 0.45.0, Home mixes | 12 | b99, tested by Nikola 23 Dec |

### 0.42.0 in detail (built as b96; confirmed by Nikola 23 Dec, second copies for all five files included)

1. **1B:** Liked songs and play history are written one change at a time, in order; a damaged file is kept aside; a second good
   copy is loaded instead. A file that is there but can't be read is not treated as "no file yet". Also confirmed:
   the same second copy for playlists, Library and recent searches.
2. **2A:** `CollectionPage` builds only the rows near the screen; the scroll position no longer redoes the rows on
   `CollectionPage`, `LikedSongsScreen` and `MyPlaylistScreen`. Looks and moves the same.
3. **3:** no E badge in Search, player, queue, albums, playlists, Liked songs; the artist's name moves into its place.
   `isExplicit` stays in the files and backups.
4. **9A:** 500 MB for covers (was 50). Clear cache and the size in Settings > Storage include them, as now.
5. **14A:** Search, artist, album, playlist, Home's New releases and lyrics load again by themselves when the internet is back.
   Retry stays.
6. **17A:** `LinkTest`, `FamilyHTTP` and the "Old playback" switch go. The debug report and `ConnectionProbe` stay.
7. **Signs:** "Last three signs (23 Dec)" in `design/player-0.35/ICONS.md`.

Not in it: 10 (in 0.43.0), 13 and 16 (left as they are), everything in the later builds.

### 0.43.0 in detail (confirmed by Nikola 23 Dec)

1. **6A, dimmed songs:** without internet, songs that aren't saved on the phone show cover and text at 35%, everywhere a song
   can be tapped (Liked songs, playlists, albums, artist pages, queue, Home, Recent searches). Dots as now, a tap does nothing.
2. **6A, queue:** without internet the queue, Next, Play and Shuffle go to the next saved song. If none is left it waits, as now.
   Only after 5 seconds without internet (Nikola; Claude proposed 10), so a short tunnel doesn't skip songs.
3. **6A, saved albums and playlists:** the song list of everything saved in Library is kept on the phone and used only without
   internet. Those saved before the update are fetched once. Only the list: songs are saved by playing them, as now.
4. **7B, videos:** row "Video", then the channel. A video that is YouTube's best match stays first, the others go to the end.
   Hidden when the same song is already in the results.
5. **8A, recent searches:** artists, albums and playlists opened from Search join the list, with only the cross. Still 20 at
   most, fixed order, no "Clear all". Songs keep the star.
6. **15A, links:** a pasted link to a song, video, album or playlist shows just that as the result. Tried on 23 Dec: YouTube
   Music answers for all of them. Artist links too (confirmed). Tried with one
   artist: channel links open; `@name` links must be asked for as `music.youtube.com/@name` (`navigation/resolve_url`).
7. **10A, long names:** two lines on album, YouTube playlist and own playlist pages. The small title after scrolling stays one line.

Not in it: Settings (0.44.0), Home mixes, anything for downloading.

Settled while coding (Claude):
- A song tapped before the 5 seconds are over waits for the internet. Play, Shuffle, Next and the queue itself go on to a
  saved song. Previous goes back to a saved one too, or restarts the song.
- The song in the player stays bright. A saved album or playlist also opens from the phone when YouTube doesn't answer.
- "Without internet" is what iOS reports: Wi-Fi that is connected but has no internet counts as online.
- Opened without internet, the app dims at once, not after 5 seconds.

### 0.44.0 in detail (confirmed by Nikola 23 Dec: "I confirm everything as drawn")

Mockups on the laptop only: `build/mockups/44-*.png`.

1. **4B, Your listening:** a switch at the top, minutes / plays / songs, one row per song (copies joined, `SameSong`). The whole
   page follows the switch. Plays from before 21 Dec have a count but no minutes; one line under All time says so.
   The switch is "Last 30 days" / "All time" ("This month" would be empty on the 1st of every month).
2. **5B, "Even volume"** in Settings > Playback, on from the start. Only turns loud songs down, so music gets quieter overall;
   quiet songs can't be raised. A saved song without the value gets it for the next play, never in the middle of a song.
   No value from YouTube: the song plays as now.
   The check on more songs failed: YouTube answered the laptop with a bot check (23 Dec, 2 of 2 songs, stopped there). Known from
   one song only. So the debug report gets a line per song with its value, to check on the phone.
3. **11A, "Weekly backup"** in Settings > Storage, off until a folder is picked (Apple allows keeping access to a picked folder).
   Runs when the app is opened and the last one is a week old; there is no backup while the app stays closed. Keeps the newest
   four and deletes only files it made itself, never exported ones. Folder gone: red text there and "Weekly backup stopped"
   under Storage, no pop-up. After deleting and reinstalling the app the folder has to be picked again.
4. **Two bugs on the album page**, reported by Nikola with a recording on 23 Dec. Fixes confirmed by Nikola the same day:
   - **A two-line name runs into the artist's name** (since 0.43.0; albums, YouTube playlists, own playlists). In `pageTitle` the inner
     frame reports one line's height with the text in its middle, so the name sits 13 pt too low (measured: baseline at 377.7
     instead of 364.7). Fix: that frame keeps the text's own height, so the first line goes up as drawn and confirmed for 0.43.0.
   - **The cover shows through at its bottom and ends in a hard line while scrolling** (since 0.19.0; albums and YouTube playlists).
     `HeroMotion` fades cover and shade one by one, so the half-transparent shade no longer covers the cover. In 22 frames the line
     is where that predicts, and as strong. Fix: `.compositingGroup()` first, so both fade as one picture.
     Not on artist pages and own playlists: they are built differently.

Settled while coding (Claude):
- Even volume: the value is kept for songs that are saved on the phone. A saved song without one is asked for once, after 30
  seconds of listening. iOS has one volume for the whole player and no volume per song for this
  kind of stream (`audioMix` doesn't work with it, Apple's documentation). So without crossfade the volume goes down to a
  quieter level in the last half second before the change, and up only after it: a song never starts too loud (Nikola asked
  for this to be right, 23 Dec).
- Weekly backup: the first one is made as soon as a folder is picked, later ones about 5 seconds after the app is opened. The files
  are called "Vela weekly backup 2026-12-23.json"; only files with exactly such a name are ever deleted.
- A folder in Recently Deleted counts as deleted. If the folder is fine but the file couldn't be saved, the line under the
  switch says "The last backup wasn’t saved. Vela tries again when you open it." (not in the mockup).

### 0.45.0, Home mixes: scope (confirmed by Nikola 23 Dec: "Start building")

The look is confirmed ("Use your picks", item 12 above). Tried on 23 Dec with example listening and live songs, two "days":

1. **Which mixes.** Listening mixes: the three artists played most in the last 30 days, each with at least 4 different songs played.
   The other artists played join the mix they fit best (YouTube's "Fans might also like" and the similar songs), two at most.
   Artist mixes: three followed artists, the ones played last first. An artist leads one mix only, as long as there are others.
   Fewer artists: fewer mixes, never filled up with something random.
2. **Songs of a listening mix:** up to 15 the user knows, the most played ones most often, and new ones up to 30. New = never played,
   not liked. **Of an artist mix:** 15 of the artist's 100 top songs, the popular ones more often, and 15 similar ones.
3. **Which similar songs.** Sorted by: in the radio of more than one song, an artist YouTube calls similar or one the user plays.
   Two per artist at most. Out: videos, live, covers, karaoke, sped up, remixes and Christmas songs (a mix of 30
   Christmas songs came out of the first try; it would have stayed until the end of January).
4. **When.** Once a day, at the first opening after 4 in the morning, behind everything else. The old mixes stay until the new
   ones are ready, and without internet. A page that is open and a queue that plays don't change. About 11 to 16 songs of 30
   changed from one try to the next in the listening mixes, 16 to 22 in the artist mixes.
5. **"+"** makes an own playlist with today's songs and turns into the check. It can't be tapped off: the playlist is deleted in
   Library like any other. **"..."**: Add to queue, Add to playlist, and Go to artist for an artist mix. No Share: there is no link.
   Touch and hold on a cover opens the same menu.
6. **Home:** "Mixes" above On repeat. New releases only until the first mixes exist. Mixes are not in the backup.

Known limit: about 30 requests a day to YouTube. If it refuses some, yesterday's mix stays.

Settled while coding (Claude):
- The first time, "Mixes" shows grey covers in its place while the mixes are made; the listening mixes come first. New releases
  shows only when there is nothing to make a mix from, or when making the first ones failed.
- Fewer than 15 known songs from the last 30 days: older plays and liked songs by the same artists fill up. A mix with fewer than
  10 songs isn't shown.
- The second line names the artists that joined the mix; if none did, the one with the most songs in it.
- "+" names the playlist "Arctic Monkeys mix, 23 Dec", so two days can be told apart. When that playlist is deleted, the plus is back.
- If YouTube doesn't answer for some mixes, only those are tried again: the next time the app is opened, at most every 10 minutes,
  or when the internet is back.
- "Clear cache" also removes the saved mixes; those on screen stay until the app is closed.
- Each mix writes a line in the debug report (how many known and new songs, from how many radios).

## Options and what is known

**1. Liked songs and play history.** `LikedSongs` and `PlayHistory` start empty when their file can't be read, and the
next save overwrites it. Their saves also run unordered. `Playlists` and `SavedCollections` keep the damaged file aside
and save in order. The chance is small, the loss would be big.
- A: the same protection as playlists. B: A, plus a second good copy that comes back by itself. C: leave it.

**2. Long lists.** `CollectionPage` builds every row at once (`VStack`, up to 2,000 songs) with all covers, and redoes
them on every scroll step, because the page reads the scroll position. Liked songs and my playlists sort again on
every scroll step. Lag is likely on very long lists, not measured.
- A: fix all lists. B: only YouTube playlists. C: leave it. No visible change.

**3. E badge.** `PlayHistory.Entry` doesn't keep `isExplicit`; the Add sheet's Recently played tab passes the gap on.
- A: remember it from now on (older songs get it when they are next played from Search, an album or a playlist).
  B: leave it.

**4. Your listening.** Copies of a song count separately (Home already joins them, `SameSong`), and the history keeps
500 songs. `PlayLog` has every play since 0.23.0.
- A: join copies and count from the full log. B: A, plus minutes listened and This month / All time (mockup first).
  C: leave it.

**5. Loudness.** The answer the app already gets per song has YouTube's level (seen on one song: -13.0, target -14,
`loudnessDb` 0.99). The app ignores it. It can only turn loud songs down. Links from YouTubeKit don't carry the value,
and songs already saved on the phone need it asked once.
- A: always on, no switch. B: on, with a switch in Settings > Playback. C: leave it.

**6. Offline.** The queue waits at the first song that isn't saved; lists don't show which songs play; saved albums and
YouTube playlists are kept only until the app restarts.
- A: the queue goes on to the next saved song, songs that can't play are dimmed, saved albums and playlists open
  (mockup for the dimming). B: A without the dimming. C: leave it.

**7. Videos in Search.** YouTube sends about 3 per search. Tested with 12 searches on 23 Dec: hiding the ones whose song
is already in the results removes 10 of 39; the rest are songs that aren't in the results, live sets and re-uploads.
- A: where YouTube puts them, marked "Video". B: at the end of the results, repeats hidden. C: leave it.

**8. Recent searches.**
- A: artists, albums and playlists opened from Search join the same list. The order stays fixed, no "Clear all".
  B: only artists. C: leave it.

**9. Covers.** `ArtworkLoader`'s disk cache is 50 MB, about 140 large covers (16 measured, median 377 KB). 5 GB of songs
is about 1,250 songs.
- A: 500 MB, enough covers for those songs. B: 200 MB. C: leave it.

**10. Long names** (album and YouTube playlist pages, my playlists). One line, then "…".
- A: two lines, the second one goes up over the cover, nothing else moves. B: slides like in the player.
  C: smaller letters. D: leave it. Mockup first.

**11. Backup.**
- A: once a week by itself into a folder picked once, the newest four are kept. B: only a sign in Settings when the last
  one is older than a month. C: leave it.

**12. New releases.** The row is YouTube's general list for the region. YouTube gives a release's year, not its date, so
the app has to remember what it has seen: only what comes out after the update counts as new. One request per followed
artist a day.
- A: followed artists first in the same row, then YouTube's list. B: a row of their own. C: leave it.

**13. One letter in Search.**
- A: Recent searches stay until the second letter. B: search from the first letter. C: leave it.

**14. Failed pages.** Songs already continue by themselves.
- A: pages and lyrics load by themselves when the internet is back. B: leave it.

**15. Pasted link.**
- A: a YouTube or YouTube Music link in the Search field shows that song, album or playlist. B: leave it.

**16. Find in Library.**
- A: pull down for Find, as on playlists. B: leave it (worth it only for a long Library).

**17. Clean-up.** `LinkTest`, `FamilyHTTP` and the "Old playback" switch, about 400 lines.
- A: remove them, keep the debug report. B: leave it.

Left out on purpose: widgets, Siri, equalizer, Spotify import (since 24 Dec planned for 0.49.0, `ROADMAP.md`), YouTube's mixes on Home, CarPlay (needs Apple's permission).
