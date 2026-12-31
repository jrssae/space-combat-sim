# Narn transport: the rebuild (M10-T97)

### Narn transport: the rebuild (M10-T97)

T14's build modelled the Narn transport from the design references and the STL's measured stations in lofts, prisms and sweeps:
silhouettes 0.991 / 0.985 / 0.974, 56 of the 94 section planes below at 0.90, 15 of the reference's 18 pieces filled (the canopy
hood 0.64, the plates beside the bar 0.21), 5 692 triangles. T97 rebuilds it from `references/Narn_Transport.stl` on the **fighter
recipe** (`docs/howto-faction-fighter.md`): at 70 m it is a small craft (Q38: 30 000 triangles, one 2 048 px atlas), like the
Skylark and the Brezebel at 60 m, not a cruiser like the 80 m Bokmai; it has no decks or capital damage for the capital recipe.

**Measured, then built.** `tools/refview/narn_transport_measure.py` reads the STL (mapping `+y, +z, +x`, 70 m) into
`tools/procgen/parts/narn_transport_data.json` with the crew shuttle's readers: numbers only, no triangle copied. The table keeps
the STL's licence (CC BY-NC-SA 4.0, Q118; `docs/third-party.md`, the link pending). The reference is 18 flat-sided shells, 12 measured
(94 slabs, 1 266 corners): six centre shells (crescent, cockpit, canopy hood, dorsal block, bar, cargo box) from their starboard
halves, and the starboard one of each pair (fin, plate, tower, three vanes).
- **The reference is not mirrored to the centimetre**: the canopy hood and the bar sit 0.11 to 0.14 m to starboard, the box 0.08 m
  to port, the two plates 0.21 m off each other's mirror image, and the crescent's two halves differ (the notch's corners by up to
  2.3 m in where the vertices sit, the same outline). Each centre shell is moved onto the centre plane and each pair to its mean
  (`symmetrised`), and the build is scored against the reference so moved (the Brezebel's precedent). Needs the maintainer's waiver.

**The mesh** (`tools/procgen/parts/narn_transport.py`) builds every stack, thins it (T94: 1 cm; the fin 4 mm, where 1 cm cost a point
on its thin profile; the bent vanes 6 cm, their cuts 0.96 or better) and redraws each flat side, and again region by painted
region after the paint's edges are cut in. The crescent is cut at x 13.2 and z 15 into its centre (the
cockpit chunk) and two halves with their prongs (the wing chunks). Faces shut inside another shell (the hood inside the cockpit's
hump, the bar inside the dorsal block, the vanes' feet in the tower) stay in the part mesh for the cuts and are left out of the
drawn mesh. The bells' fan points shade flat (`core/bleed.split_hard_corners`). Mass (944 t, T14's) is kept, shared by piece.

**Paint kept, cut into the geometry.** T14's scheme is unchanged: the red band (z 18.5 to 22.5, x 14.4 to 20.0) on each half's top,
the grey box with its green panel (z 41 to 61, y -6.5 to 2.5) and the 1.2 m yellow-black checkers (z 35.2 to 40 and 61.4 to 66.2,
y -8.3 to -7.1), the dark vanes and grille slots, the glass on the hood. Each painted edge is now a cut in the faces rather than
T14's painted facets, so the face-based paint tests see it; the hood's visible faces are all glass, so the cockpit's sunk floor
round it (y -0.16) carries the `canopy_frame`.

**Detail checklist** (pinned in `test_narn_transport_recipe.py`): the crescent with its notch, prongs and rim bevel; the cockpit
block in the notch with the hood on its sunk top; the dorsal block, the bar aft of it and the two plates beside its end; on each flank
the fin, the tower with its slotted crown and three bent vanes, the bell on its aft face; the box with its wedge front, the rear
chamfer, the aft cut and the two grilles (five slots each) on its top. Every port sits on the skin and fires clear (T108's audit):
the retros in small nozzles (`BRAKE`, radius 0.8) out of the front of each tower, over the middle vane (mouths at ±15.0, 5.0, 34.75), the mains in the bells' mouths (exit z 44.72), the 14 RCS
ports on the prong tips, fin tips and box's aft corners. The cockpit eye is at (0, 0.7, 12.0), on the bridge ("The bridge", below).

**Kept:** the paint (above), the seam layout (`layouts.narn`), the ShipSpec (mass, inertia), the four chunks, the hardpoints'
contract, the turret seats on the crowns, the catalogue entry (70.0 x 46.0 m; the height reads 18.1 for 18.0: the measured crowns and box floor sit 3 cm further out).

**The bridge** (`tools/procgen/parts/narn_transport_cockpit.py`, `cockpit_interior.obj`): the Frazi's cockpit at the size of a bridge, in its own
materials (`fz_cockpit_*`) with its light baked the same way.
- **Windows:** the canopy hood's own. The beams stand along the hood's creases (`HOOD_FOOT`, `HOOD_HEAD`, its corners), the green lattice
  on the two beside the front pane; a brow with key rows and lamp banks closes the top.
- **Room:** the Frazi's dash with the uniform three screens and lamp row, a desk of lamps and keys along the windows' foot, red ribbed
  strips on the walls and ceiling, triangular lamp panels, the green sign on the bulkhead, seats, a lower deck either side of the pilot's.
- **View:** the cockpit block's paints carry `canopy` in their names (`cabin_kit.cleared`), so the game leaves the block out while the pilot
  looks through it. Outside, the hull and its textures are the same.
- The ceiling and the brow's corners reach up to 0.46 m past the hood's skin. The room is drawn only in the cockpit view, so this never shows.

**Scores** (`tools/procgen/tests/test_narn_transport_recipe.py`; "before" is T14's build on the same planes):

| Check | Before | After |
|---|---|---|
| Silhouettes top / side / front (raw STL) | 0.991 / 0.985 / 0.974 | 0.997 / 0.997 / 0.991 |
| L / W / H against the reference | 1.000 / 1.000 / 0.997 | 1.000 / 1.000 / 1.000 |
| Section planes at 0.90 (`SECTION_PLANES`, 94; extra cuts at the fins' and vanes' thin profiles, the crown, the grilles) | 56 of 94 | 94 of 94 (lowest 0.94, the grilles); each within 0.05 of the unthinned table (the vanes 0.041 lower) |
| Per-piece fill (18 shells of 0.3 m+) | 15 | 18 (lowest 0.97) |
| Triangles drawn | 5 692 | 3 546 (the bells 24 sides, 3 steps; 9 774 before the reduction pass) |
| Texel, atlas fill | 7.1 cm, 0.66 | 7.4 cm, 0.70 |
| Hit volumes | | 88 (every visible sample inside, mirror symmetric) |
| One hull / flicker / bleed (LOD0) | - | none / none / none |

**Proposed waivers** (for the maintainer):
- The symmetrised reference (above).
- The texel, 7.4 cm against the recipe's 5 cm: about 8 800 m² of drawn skin (the crescent 3 300, the box 3 400) on one 2 048 px atlas;
  the test's 8 cm ceiling stands.
- The triangles stay an eighth of the budget: the reference has no more detail to spend them on (flat-sided shells, no greebles),
  and the reduction pass (maintainer, 2026-12-04) took out what the thresholds did not need.

Sheets: `references/screenshots/M10-T97 civilian rebuild/narn_transport/`.

```
.venv/bin/python3 -I tools/refview/narn_transport_measure.py
```
