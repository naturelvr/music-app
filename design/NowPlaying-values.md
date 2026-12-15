# Now Playing: exact values (FINAL, approved by Nikola)

Source of truth: `NowPlaying.dc.html` (interactive mockup, open in a browser or read the code) and `icons/*.svg`.
Canvas: 402 x 874 pt (iPhone 17). All numbers are points. The mockup values win over anything else.
Status bar and home indicator are NOT drawn in the mockup: leave the safe areas to iOS (top 62 pt, bottom reserved).

## Colours
| Use | Value |
|---|---|
| Screen base | #121416 |
| Text main | #f4f6f7 |
| Text secondary (artist, times) | rgba(244,246,247,0.70) |
| Bottom icons | #f4f6f7 at 85% (lyrics icon at 70%, on purpose: it has more white area and looked brighter) |
| Transport icons | #ffffff |
| Glass circle buttons | fill white 12%, 1 pt border white 22%, blur 24, saturation 1.6 |
| Progress track / fill | white 22% / white 95% |
| "Added" check colour | #ff7a93 |
| Explicit "E" badge | fill rgba(244,246,247,0.62), letter #14181b |
| Background scrim | rgba(10,12,14,0.5) |

## Background (animated)
- Three blurred circles (blur radius 70) in colours taken from the cover art (c1, c2, c3), plus the scrim above.
- Circle 1: 380 pt, position top 380, left -100, opacity 0.8. Circle 2: 340 pt, top 480, right -130, opacity 0.75. Circle 3: 360 pt, bottom -130, left 60, opacity 0.75.
- Each drifts (translate + scale) and alternates back and forth, ease-in-out, infinite. Durations: 28 s, 36 s (28 x 1.3), 48 s (28 x 1.7).
- Colours cross-fade over 1.2 s when the song changes.
- Animation runs ONLY while music is playing and the player screen is visible. Pause when paused, locked, backgrounded, or in Low Power Mode (battery rule). Reduced Motion: no animation.
- Native: animated MeshGradient (iOS 18+) or blurred circles; pick whichever is cheaper. Measure in the battery test.

## Cover (full bleed)
- Top of screen, 402 x 540, fills edge to edge, fades to transparent from 60% to 100% of its height (mask gradient), on top of the background.
- In the mockup it is a placeholder (colour field + glows + music note). Real app: song art, cropped to fill. NOT TESTED with real YouTube Music art (low resolution or black bars possible). Fallback if it looks bad: smaller cover over the blurred background.

## Layout (y = distance from top)
| Element | Position | Size |
|---|---|---|
| Close (chevron down) glass button | x 14, y 64 | 44 x 44, radius 22; icon 26, stroke 3 |
| Context title "Library" | centred, y 64 | height 44; 16 pt semibold |
| More (three dots) glass button | x 344, y 64 | 44 x 44, radius 22; icon 22 |
| Song title | x 25, y 576 | 28 pt semibold, line 34, one line, ellipsis, right limit 80 pt from edge |
| Artist row | under title, +2 pt | 16 pt, line 22; optional E badge 13 x 13, radius 2.5, 9 pt bold, gap 8 |
| Add / added button | x 341, y 584 | 44 x 44 hit area; icon 32 (circle r10, plus, stroke 2.4); added state stroke 1.8 |
| Progress bar | y 654, x 25 to 377 | height 7, radius 4 |
| Times | y 670, x 25 and right 25 | 13 pt; elapsed left, remaining (negative) right |
| Transport row | y 710 | each button 56 x 56 (play/pause 74 x 70 at y 703) |
| Shuffle | x 8 | icon 23.29 x 20.66, line 2.625 |
| Previous | x 85 | icon 50 x 50 |
| Play / Pause | x 166 | pause icon 38, play icon 48 |
| Next | x 261 | icon 50 x 50 |
| Repeat | x 338 | icon 25.43, line 2.48 (= 2.625 pt in the 24 grid scale) |
| Lyrics | x 54, y 794 | 52 x 52 hit area; icon 30 |
| Output device | x 175, y 794 | 52 x 52 hit area; icon 28 x 23.3 |
| Queue | x 297, y 794 | 52 x 52 hit area; icon 30 |

Tap targets are at least 44 pt everywhere.

## Fonts
SF Pro (system font) everywhere. Title 28/600, artist 16/400, context title 16/600, times 13/400.

## Icons (important decision)
The icons were matched pixel for pixel to Nikola's reference, so SF Symbols will NOT look the same. Use the SVG files in `icons/` as vector assets (Assets.xcassets, "Preserve Vector Data", render as Template Image, tint with the colours above). Shapes are final; do not redraw.
Line weight: shuffle and repeat are 2.625 pt; lyrics, queue and the add icon use their own strokes as in the SVG.

## Behaviour
- Play/pause toggles the icon; background animation stops when paused.
- Previous / Next change the song; colours cross-fade; add button resets.
- Add button toggles plus and checked (pink) state.
- Everything else (shuffle, repeat, lyrics, output, queue, more, close) is visual only in the mockup. Behave like native iOS.
