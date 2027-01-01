# The Drakh raider

`assets/generated/drakh_raider`. Class `cruiser`. Generator `tools/procgen/assets/drakh_raider.py`, its parts `parts/drakh_raider_{source,hull,paint}.py`,
colors `styles/drakh_raider.py`, measured table `parts/drakh_raider_data/shells.json` (`tools/refview/drakh_raider_measure.py`).

## Reference

- Badhaircut55's model, thing:4322578, CC BY-NC-SA, in `assets/source/drakh_raider/` (Git LFS). The hull is the model's own faces, rounded, so the built
  asset keeps that license. The look is read off the show's frames (Q282, Q343).
- Length 200 m (`chart-lengths.md`), crew unknown (Q188). Axes `--right=-x --up=+z --aft=+y`. Ship's frame: x starboard, y up, z aft from the nose, m; its own axis at y -5.

## Parts

| Feature | Size and place |
|---|---|
| Nose dome, ribbed | z 0 to 27.6, radius 6.2, a rib every 0.72 |
| Hood | z 0 to 47, black hollows between its corners |
| Five knobs, five scoops with four slats | z 43; z 38 to 92, a lit slot behind each scoop's slats |
| Waist, body, five ridges with ticks | z 88 to 97; z 92 to 179 |
| Five blades | forward points z 78, aft points z 200; one drawn five times (they agree to 0.016 m); a light tube down each root |
| Stern | rings and a spike, z 168 to 189 |
| `nose_beam` | the dome's tip (0, -5.96, -0.05), locked dead ahead, on the seat `nose_seat` |
| `carrier_grip` | the top blade's crest (0, 40.9, 155), facing up: its carrier holds it there |

Sections: nose 0.16, neck 0.18 (bridge), core 0.24 (reactor), stern 0.07, five blades 0.07 each. No engine, bay, port, jump point or bridge view.

## Fidelity and budgets

Silhouettes 0.988, 0.991, 0.980 (top, side, front); the lowest section 0.968. 56.5 k triangles (class 60 k), one 4096 atlas; far mesh 1.8 k from 1.6 km.

## Paint

- Pale tan and olive skin under nearly black wavering lines, as wide as the skin between them, with a dark brown shade beside each; some end half way.
  An orange-brown hood, orange trailing edges, a dark mouth with a pale lip on each blade's point. Half organic (Q47): no plating.
- **Lights.** The dome, the tubes and the slots are the drive's light: materials of their own (`drakh_raider_drive_dome`, `drakh_raider_drive`), painted as
  at **full thrust**. The game dims them by the thrust; coasting they keep a fifth (`engine_idle_glow` 0.2). The knobs and the light thrown on the hull are always lit, and dim.

## In the game

| | Drakh raider |
|---|---|
| Hull points | 12 000, healing by itself at half the organic rate (`capitals.json`, `healing`) |
| Weapon | one teal beam ahead: 128 a second for 3 s in every 6 s (64 a second over the cycle), to 5 km |
| Handling (`handling.json`) | nine tenths of the White Star's: 27 m/s2 ahead, 13.5 back and sideways, 54 deg/s (roll 81) |
| Mass | 1.18e7 kg; its inertia is the build's estimate |
| Drive | gravitic, no plume |
| Jump | none of its own; it fits a jumpgate |

- **The beam** (Q341, Q342, Q343) does its damage steadily. Its bright pulses are looks alone, data on the weapon (`beam_pulse_m` 180, `beam_pulse_spacing_m`
  1 300, `beam_pulse_mps` 2 600): two to four are under way at once, closer together on a short line. A blue-white flash burns on the nose tip while it
  fires, and where it strikes a white one with sparks and chips of hull flares as each pulse arrives (`beam_strike_m`). See
  [weapons](../../architecture/capital-ships/weapons.md), "Drawing".
- **Flown:** a press switches the beam on, the next off; a full charge lasts 5 s (Q323, Q344).
- **`fights_bow_on`** is set: its brain keeps the bow on the target while the beam works.
- **Its carrier** hangs forty of them in her belly, a wing a row ([carriers launch and recover](../../architecture/capital-ships/carrier-launch.md) "Warships on racks").
- **Tests:** `tools/procgen/tests/test_drakh_raider.py`, `tests/integration/test_drakh_raider.gd`, `tests/unit/test_beam_pulses.gd`.
- **Sheets:** `references/screenshots/M10-T40 drakh_raider/`.
