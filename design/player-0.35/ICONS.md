# Every icon in Vela (22 Dec 2026)

68 icons, from the code. Picture: `build/mockups/icons-status.png` (laptop only).
Group 1 is built (0.35.0, 0.36.0). From group 3, the icons where Apple Music has the same sign are in 0.40.0 (23 Dec). **The rest was decided by Nikola one by one on 23 Dec: see the table at the end. It is built only after Nikola confirms the whole list.**
SF Symbol names are to be checked on the Mac runner before use.

## 1. Changed: decided by Nikola (23)
| Icon today | Where | Becomes | Build |
|---|---|---|---|
| Close arrow | player | removed, a small line at the top | 0.35.0 |
| Three dots | player | `ellipsis`, no circle | 0.35.0 |
| Like (plus), Liked (tick) | player | `star`, `star.fill` | 0.35.0 |
| Previous, Play, Pause, Next | player | `backward.fill`, `play.fill`, `pause.fill`, `forward.fill` | 0.35.0 |
| Play, Pause, Next | mini player | `play.fill`, `pause.fill`; Next already is `forward.fill` | 0.35.0 |
| Lyrics, Lyrics open | player | `quote.bubble`; open: in a lit circle | 0.35.0 |
| Device | player | `airplayaudio` | 0.35.0 |
| Queue | player | `list.bullet`; open: in a lit circle | 0.35.0 |
| Like / Liked on songs | Search and rows | `star`, `star.fill` (accent) | 0.35.0 |
| Heart | Liked Songs cover, artist page | `star.fill` | 0.35.0 |
| Heart, filled heart | song menu | `star`, `star.fill` | 0.35.0 |
| Shuffle, Repeat | leave the player; Queue page | `shuffle`, `repeat`, `repeat.1` | 0.36.0 |
| Sleep timer | Queue page | moves to the three dots menu, `timer` | 0.36.0 |

New: AutoPlay `infinity` (0.36.0), Crossfade, drawn (0.37.0).
The Play triangle on playlist, album and artist pages and on small covers follows the rule "Apple's Play everywhere" (0.35.0).

## 2. Would stay the same (14)
Already Apple's own: Try again, Share (page), and in menus Add to playlist, Add to Queue, Share, Go to artist, Go to album, Remove song, Sort, Add songs / Save, Follow, Unfollow, Delete.
Vela's own: Library in the bottom bar (its bars are distinctive). If Home and Search become Apple's, check that it still fits next to them.
Not counted: the app icons, the "E" badge and the video badge.

## 3. Would change to Apple's (31)
| Icon today | Where | Suggestion | Old option |
|---|---|---|---|
| Home | bottom bar | `house.fill` | 10 |
| Search | bottom bar | `magnifyingglass` | |
| New playlist | Library | `plus` | |
| Sort | Library | `arrow.up.arrow.down`, as in menus | 6 |
| Grid | Library | `square.grid.2x2` | 6 |
| List | Library | not `list.bullet`, that is the Queue now; `rectangle.grid.1x2` | 6 |
| Pinned | Library | `pin.fill` | |
| Remove recent | Search | `xmark` | |
| Clear text | text fields | `xmark.circle.fill` | |
| Find | playlists | `magnifyingglass` | |
| Back (two different ones) | pages | `chevron.left`, one size everywhere | 1 |
| Three dots on pages (two different ones) | pages | `ellipsis`, one size everywhere | 1 |
| Three dots on song rows | lists | `ellipsis` | |
| Follow | artist | `person.badge.plus`, as in menus | |
| Save album | album | `plus` | |
| Followed / saved | artist, album | `checkmark` | |
| Add song | playlists | `plus.circle` | |
| Remove | Edit playlist | `minus.circle` | |
| Drag handle (two different ones) | Edit playlist, Queue | `line.3.horizontal` | |
| Change cover | Name & details | `pencil` | |
| Close | sheets | `xmark` | |
| Open (small arrow) | Settings | `chevron.right` | |

Already Apple's, but another one fits better:
| Menu item | Today | Suggestion | Old option |
|---|---|---|---|
| Edit playlist | `line.3.horizontal` | `pencil` | 7 |
| Name & details | `pencil` | `info.circle` | 7 |
| Remove from Library | `checkmark.circle` | `minus.circle` | 8 |
| Settings: Autoplay, Appearance, Storage | drawn play, target, box | `infinity`, `circle.lefthalf.filled`, `internaldrive` | 9 |

The small tick for an added song or a chosen row (Add sheet, playlist picker, timer) follows `checkmark` / `checkmark.circle.fill`.

## The 10 earlier options
2, 3, 4 and 5 are settled by the new player. 1, 6, 7, 8, 9 and 10 are in group 3.

## Clean-up to do with it
- Unused: `MyPlaylistShapes.ChipAdd / ChipVideo / ChipVideoPlay / ChipEdit / ChipSort / ChipDetails`. After group 1: the old player image files.
- VoiceOver says "Removed from your Library" on a saved album before it is tapped (`ArtistStrings.removedFromLibrary`).

## Checked against Apple Music (22 Dec 2026), for when we go one by one
Sources: Apple's App Store screenshots and iPhone guide for iOS 27. Picture: `build/mockups/icons-vs-apple-music.png` (laptop only). Suggestions here replace the ones in group 3 where they differ.
- **Same sign in Apple Music (15):** back (2), three dots (3), Search, Find, Close, New playlist, Add song, drag handle (2), Settings arrow, Save album as `plus`, Autoplay as `infinity`.
- **Different (7):**
  - Change cover: a camera (`camera.fill` in a circle), not a pencil.
  - Remove while editing: a filled red circle with a minus (`minus.circle.fill`).
  - Home: a solid house, a bit rounder than Vela's (no chimney; `house.fill` in the older icon set has one). Suggestion: keep Vela's.
  - Pinned: no pin, big covers at the top. Suggestion: keep a pin.
  - Sort, List, Grid: no separate buttons seen; Grid is in the three dots menu (iOS 26 video).
- **Not found in Apple's material (9):** Follow, Followed / saved, Remove recent, Clear text, Edit playlist, Name & details, Remove from Library, Settings: Appearance, Storage.
- **Library in the bottom bar:** Apple uses a stack with a note. Suggestion: keep Vela's.
- **List in Library:** Nikola picked the three shrinking lines (`line.3.horizontal.decrease`). In Apple's Photos that is "Sort and Filter", so Claude suggests it as one button for Grid, List and the order. Decided 23 Dec: yes, see number 4 at the end.

## 0.40.0: the same sign as Apple Music (Nikola, 23 Dec: "Build them")
Pictures: `build/mockups/14-icons-before-after.png`, `14-icons-on-the-pages.png` (laptop only). Sizes in points, drawn part only (`SymbolIcon`).

| Icon | Symbol | Size | Was |
|---|---|---|---|
| Back, all pages | `chevron.left` | 10.5 x 18, 1 left of the middle | 12 x 20; on my playlists about 9 x 15 |
| Three dots, pages | `ellipsis` | 19.2 wide | 15.8 and 15.7 wide |
| Three dots, songs | `ellipsis` | 16.3 wide, 60% | same width, smaller dots |
| Search, bottom bar | `magnifyingglass` | the system's own | 20 |
| Find, and the field in Add songs | `magnifyingglass` | 16 wide | 13 |
| New playlist | `plus` | 18.2 | same |
| Save album | `plus` | 18.2 | a plus in a second circle |
| Add song | `plus.circle` | 21.6 | same |
| Close | `xmark` | 17; 14.2 in the small circle of Edit playlist | 16; 14.2 |
| Drag lines, Edit playlist | the Queue's own drawing | 22 x 13, line 1.4 | 20 x 14, line 1.8 |
| Settings arrow | `chevron.right` | 6.7 wide | 7 |

- Back, dots, Search, Find, Close and the Settings arrow were measured in Apple's own pictures; the plus signs keep Vela's size.
- The Queue's drag lines stay as they are: they already copy Apple's.
- "Autoplay as `infinity`" no longer applies: since 0.38.0 that row is called Playback. It goes to the one-by-one group.
- The rest was decided one by one on 23 Dec, see below.

## One by one: Nikola's decisions (since 23 Dec), all in 0.41.0
Every decision is written here and pushed as soon as it is made. **Nikola confirmed the whole list on 23 Dec: build it as 0.41.0, without a simulator run; tested together with 0.40.0. Built on 23 Dec as 0.41.0 b95 and tested by Nikola the same day.**

| Nr | Icon | Decision | Date |
|---|---|---|---|
| 1 | Remove, Edit playlist | Apple's shape (`minus.circle.fill`) in grey, not red: circle 22, #F4F6F7 at 28%, white line. Was a thin ring. Picture: `build/mockups/icon-1-remove.png`, right | 23 Dec |
| 2 | Change cover, Name & details | Apple's camera (`camera.fill`), white, 17 wide, in the same dark circle (30, black 45%). Was a pencil. A tap opens the photos as before. Picture: `build/mockups/icon-2-change-cover.png`, right | 23 Dec |
| 3 | Pin under Liked songs, Library | Removed: only the word Playlist. Liked songs is the only pinned thing, always first, and nothing can be pinned or unpinned. The pin can come back with a pin feature. Picture: `build/mockups/icon-3-pinned.png`, right | 23 Dec |
| 4 | Sort, List and Grid, Library | One button with three shrinking lines (`line.3.horizontal.decrease`, 20 wide) left of the plus. It opens an iOS menu: List / Grid, a line, Recently added / Title, with ticks. The row under the title goes, the content starts 40 higher. Picture: `build/mockups/icon-4-library-order.png`, 2 | 23 Dec |
| 5 | Follow, artist page; Followed / saved | Follow is a plus (`plus`, 18.2 wide), the same as Save on an album. After a tap: Apple's thinner tick (`checkmark`, dark, 18 wide) in the accent circle, also on saved albums and playlists. Was a person with a plus and a thick drawn tick. The Follow line in the menus was not part of this. Picture: `build/mockups/icon-5-follow.png`, 2 | 23 Dec |
| 6 | The two crosses in Search | Apple's: Remove a recent search `xmark`, 12.6 wide, 85%, same place; Clear text `xmark.circle.fill`, 17 wide, 55%, same place. Almost the same as before (12 and 16). Picture: `build/mockups/icon-6-search-crosses.png`, right | 23 Dec |
| 7 | Three signs in the menus (`PageMenu.symbol`) | Edit playlist `pencil` (was `line.3.horizontal`), Name & details `info.circle` (was `pencil`), Remove from Your Library `minus.circle` (was `checkmark.circle`). The other lines stay. Picture: `build/mockups/icon-7-menus.png`, right | 23 Dec |
| 8 | The three signs in Settings | Apple's, filled, white on the same grey squares (30, radius 8): Playback `play.fill` 13.5 wide, Appearance `paintbrush.fill` 17, Storage `internaldrive.fill` 19. Were thin drawn lines. Not `circle.lefthalf.filled`: it stands for light and dark. Picture (brush from an older set, disk redrawn): `build/mockups/icon-8-settings.png`, right | 23 Dec |
| 9 | Home and Library, bottom bar | Keep Vela's own: the house and the three bars. Picture: `build/mockups/icon-9-home-library.png`, left | 23 Dec |

- Confirmed with the list: the back arrow a little thinner, the Settings arrow a little thicker, as in Apple Music (see 0.40.0 in `HISTORY.md`).
- Confirmed with the list, left over from 0.35.0: a liked song shows the star instead of a tick on the album, YouTube playlist and artist pages (`BrowseSongRow`, `CollectionPage`). Saving an album or playlist in Search: Apple's plus in a circle and tick, 18 instead of 16.5 (`SearchScreen.saveButton`). Picture: `build/mockups/icon-10-leftovers.png`, right.
- Clean-up in the same build: drawings nobody uses any more (`PersonPlus`, the pin, sort, clear-x and add assets, `MyPlaylistShapes.Chip*`), and VoiceOver's "Removed from your Library" on something that is still saved.

## Last three signs (23 Dec)
Decided by Nikola on 23 Dec. Built in 0.42.0 b96, tested by Nikola 23 Dec. Picture: `build/mockups/icon-11-last-three.png`.

| Nr | Sign | Decision |
|---|---|---|
| 1 | Clear cross in Find, inside Add to Playlist (`AddToPlaylistSheet.ClearCross`) | Keep it as it is: the plain cross, not the grey circle from Search |
| 2 | Tick on added and selected songs | Apple's `checkmark.circle.fill` in the accent colour, dark behind the tick, as in Search: 21.6 wide in Add to Playlist (`AddableSongRow`, same as the plus) and 22 in Edit playlist (`EditRow.mark`). Also in the playlist picker (`PlaylistPickerSheet.mark`, 21.6). `AccentCheckCircle` and `PickerCheck` then go |
| 3 | Follow in the menus (`PageMenu.symbol`) | Plain `plus` (was `person.badge.plus`), as on the artist page |

Two small additions, confirmed by Nikola on 23 Dec ("i like the 2 small fixes"):
- Unfollow in the menus becomes a plain `minus` (is `person.badge.minus`), to match 3.
- The small drawn plus in the white "Add to this playlist" button becomes Apple's `plus`, same size (`MyPlaylistShapes.SmallPlus`).

## The shared queue (26 Dec, 0.59.0)
| Where | Sign |
|---|---|
| Device menu, This iPhone | Apple's `iphone` |
| Device menu, Laptop; the player's middle icon, lit, while the laptop plays | Apple's `laptopcomputer` |
| Small player, before the artist, while the laptop plays | Apple's `laptopcomputer`, 17 wide, accent colour (Nikola, 26 Dec) |
| Device menu, AirPlay & Bluetooth; the middle icon at other times | As before |
