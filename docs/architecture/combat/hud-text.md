### 15.20 How large the HUD's text is

Part of [architecture.md](../../architecture.md); the HUD itself is in [combat.md](../combat.md) §15.9.

`menu_text_size` (18 to 36, 24 by default; Settings > Video, "Menu and HUD text size") sizes the menus' text and the HUD's. `HudText`
(`src/hud/hud_text.gd`) holds the HUD's share of it: `scale`, the setting over its default, worked out when the setting changes and only then.

- **At the default nothing differs.** Every size and every place that moves is its number times a ratio that is exactly 1.
  `test_hud_default_layout` holds every text of the HUD and of its panels to where it stood before the setting counted for them.
- **Larger text grows as far as its place allows**, and is never smaller than by default nor cut where it is whole by default: `HudBrush.fitted`
  and `size_in` shrink a long line toward its default size, `HudText.of(size, most)` holds a place to the growth it has room for. **Smaller
  text** stops at 13 px at 1080p (`HudText.LEAST`), and no text of the window goes under 11 px on the screen.
- **What holds text moves with it, what is no text stays.** Rows, gaps, the chase view's bars and plates, the contact list's columns and the
  target preview's panel follow the text; the reticles, boxes, radar, wireframes and drift sphere keep their size. The lines at the top of the window
  stack downward (`HudText.stacked`). The chase view's gauges grow upward from the corners (`HudGaugesLayout`), so the middle stays clear.
- **Rows.** The roster and a capital's rows grow together only as far as all of them fit over the gauges. Objectives wrap to the room beside the middle; no line
  is dropped. A capital's wide states are drawn smaller before they reach the place where the pilot aims.
- **The cockpit's screens** are 1:1 in the cabin and do not grow, so their text grows to 1.25 to 1.35 times at most (`HudScreensLayout`); the left
  screen's large speed keeps its size.
- **The radio line** gives way in steps (`CommsPanel.SHRINK_STEP`) when a long one would reach the middle of the view.
- **The radial menus** grow with larger text: ring, slices, hub and labels by the same factor (`RadialLayout.outer_radius`), so a label fits its
  slice as it does at the default. The window's height ends it, with room left for the heading over the ring and the two lines under it: about 1.5 times
  at 1080p. At 24 and below the ring keeps its size. The large ring covers part of a radio line: while a ring is
  open the game is paused, everything behind it is blurred, and the line's time stands still. Pointing is a direction alone, so the stick and the mouse need nothing for it.
- **Left out:** the debug overlay (`show_overlay` has its own font), the console, and the letters engraved in key and button symbols, which
  grow with the line they stand in.

**Tests.** `test_hud_text_overlap` and its siblings `_18`, `_30` and `_36` (one case, `hud_text_overlap_case.gd`, at each size) and
`test_hud_text_panels` (the fullest wheel, the contact list, the preview, the radio line, the control hint) at 16:9, 16:10, 21:9 and 960x540.
