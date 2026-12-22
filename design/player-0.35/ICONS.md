# Every icon in Vela (22 Dec 2026)

68 icons, from the code. Picture: `build/mockups/icons-status.png` (laptop only).
Group 1 is decided. **Groups 2 and 3 are Claude's sorting; Nikola decides later, when we get to it.** Nothing here is built yet.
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
