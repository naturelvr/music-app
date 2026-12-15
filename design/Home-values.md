# Home screen + dock: values (iPhone 17, 402 x 874 pt)

Source of truth is `Home.dc.html` (interactive mockup, open it in a browser; the dock collapses when you scroll the list).
"My mockup values win" (PLAN.md). Numbers below come from the mockup and from the user's reference photos (measured at 3 px per pt).
Placeholder titles, artists and gradient covers in the mockup are NOT real data (see "Data").
Font: the system font (SF). The mockup preview may draw Inter, which is wider; sizes below are the SF values.
Icons: `icons/*.svg` as vector template images (same rule as Now Playing). Colour comes from code. Do not use SF Symbols for these.
Glass: `.glassEffect` for the glass shapes (same decision as Now Playing). Mockup glass = white 10% fill, 1 pt border white 18%, blur 24, saturation 1.6, only as a look reference.

## Screen background
- Base #121416. Two static blurred colour blobs (no animation on this screen): teal #1fa59a 380 pt circle at (-110, -120), opacity 55%, blur 80; violet #5b3cc4 340 pt circle at (right -150, top 260), opacity 45%, blur 80. Scrim rgba(10,12,14,.55) over both.
- Later (not now): blobs could take colours from the current cover. Not part of this step.
- Bottom fade: 300 pt tall gradient from rgba(18,20,22,0) to rgba(18,20,22,.97) (solid from 52% up), behind the dock, over the list. No touches.

## Scrolling content (padding top 62, bottom 210)
- Header row (height 44, side padding 20): "Home" 30 pt bold, letter spacing -0.3. Right: glass circle button 40 pt, letter "N" 16 pt semibold (first letter of the user name; tapping does nothing yet).
- Section titles: 20 pt semibold, side padding 20, margin top 26, margin bottom 12.
- Recently played: horizontal row, gap 14, side padding 20, no scroll bar. Card width 140: cover 140 x 140, radius 16, shadow 0 8 24 black 35%; title 15 semibold (1 line, ellipsis) 8 pt below the cover; artist 13 at 70% white, 1 pt below the title.
- Quick picks: 2-column grid, gap 8, side padding 20. Tile height 56, radius 12, fill white 7%, cover 56 x 56 on the left (square, clipped by the tile), title 14 semibold, up to 2 lines, line height 17, side padding 10.
- Your playlists: vertical list, gap 12, side padding 20. Row height 56: cover 56 x 56 radius 10, gap 14, title 16 semibold, subtitle 13 at 70% white ("Playlist · 128 songs") 2 pt below.

## Dock (the important part)
Two states. All positions are from the top-left of the screen, in pt. The dock keeps nearly the full phone width in both states.

### Expanded (list at top, or scrolling up)
- Mini player: x 8, y 730, 386 x 54, corner radius 23 (a rounded rectangle, NOT a capsule), glass.
  - Cover: circle 40 pt, 8 pt from the left edge, vertically centred.
  - Text starts 57 pt from the bar's left edge (cover + 9 gap). Title: 13 pt medium white, baseline 23 pt below the bar's top. Artist: 13 pt regular, white 70%, baseline 40 pt below the bar's top (line pitch 17.2). One line each, ellipsis.
  - Right: play/pause only (`dock-play.svg` 28 box, `dock-pause.svg` 24 box, white), 44 x 44 touch area, 6 pt from the right edge. NO output-device button, NO add button, NO next button.
  - Progress line along the bottom edge inside the bar: 2 pt high, track white 18%, filled part white (the fill shows the song progress; mockup shows 17%). Fades out when collapsing.
  - Tapping the bar (not the play button) opens Now Playing.
- Tab bar: x 10, y 794, 382 x 64, radius 32 (capsule), glass. 3 equal tabs, side padding 8, gap 4. Each tab: 52 pt high capsule, icon on top, label 11 pt medium below (gap 2).
  - Selected tab: fill rgba(8,9,10,.62), icon + label blue #7fa8e0. Others: white (#f4f6f7).
  - Tabs: Home (`home.svg`, 26 box), Search (`search.svg`, 26 box), "Your Library" (`library.svg`, 19.7 x 20 box = real size from the user's reference; label text is "Your Library").
- Gap between mini player (bottom 784) and tab bar (top 794) = 10.

### Collapsed (scrolling down)
- Tab bar disappears (fade + scale to 70%). Three glass shapes in one row at y 810, all 48 pt high, touching the bottom of the old tab bar (bottom edge 858):
  - Left circle 48 pt at x 8: Home icon (blue when Home is selected, otherwise white). Tap = go to Home.
  - Middle pill: x 64, 270 x 48, radius 24. Cover circle 40 pt, 4 pt from the left. Title only (NO artist): 15 pt, weight about 550 (between medium and semibold), white, vertically centred, starts 54.5 pt from the pill's left edge. The right 18 pt of the text fades out before the play/pause button. If the title is longer than the space (155 pt) it slides left and right slowly (5 s ease-in-out, pause 20% at each end); if it fits it stays still. Play/pause button on the right (44 x 44, 6 pt from the edge). No progress line.
  - Right circle 48 pt at x 346: Library icon (white). Tap = go to Library.
- (Search is not shown while collapsed; the user can scroll up to get it back.)

### Collapse rules
- Scrolling down by more than 3 pt since the last event: collapse. Scrolling up by more than 3 pt: expand. Back at the top (offset < 8): always expanded.
- Animation: about 0.4 s, ease out (cubic-bezier .2, .8, .2, 1). The mini player slides down and narrows, the tab bar fades into the two circles, the artist line fades out, the output-less right side just keeps the play button.
- How to build it (native first): try native iOS 26 `TabView` with `.tabBarMinimizeBehavior(.onScrollDown)` and `.tabViewBottomAccessory`. Compare the result to the values above. If the shapes (rounded rectangle 386 x 54, radius 23; 48 pt circles; wide collapsed pill) or the sizes do not match, build the dock as a custom glass overlay instead and say why. Show the user a screenshot of both before choosing.
- If there is no song loaded: no mini player; the tab bar stays as it is and the dock does not collapse.

## Behaviour
- Home is the selected tab now. Search and Library screens do not exist yet: show an empty placeholder screen with the same background and the dock. The dock works on every tab.
- Mini player always reflects the real player state (title, artist, cover, play/pause, progress).
- Reuse the real cover art (circle) in the mini player; before it loads use a plain #121416 circle.

## Data (real app)
- Recently played: from the app's own play history (newest first). If none yet, hide the section.
- Quick picks: for now the 6 most played songs from history. If fewer than 6, show what exists. Hide if empty.
- Your playlists: only when playlists exist in the app (Library phase). Until then hide the section.
- If all three are empty, show one centred line "Play something and it will show up here" 15 pt, white 70%. (Macedonian text only appears inside the app UI; the user decides the wording later. Use English strings in code for now, in one strings file so they can be translated.)
