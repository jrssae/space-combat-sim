# The reference STL as the model (M10-T148)

Milestone task: [T148](../milestones/m10/T148.md). Question: for a hull whose reference model has a known license, is it better to
draw the model's own mesh, edited for the game, than to rebuild it procedurally from tables measured off it?

## The experiment

The Raider strike carrier at 293.2 m, built twice on the capital framework (`core/capital.py`) with the same sections, collision,
hardpoints (18 cradles, the docking bay, the engine, the lights), bridge gallery, landing deck and look A:

- **A:** the STL's own faces (`parts/raider_carrier_source.py`): each measured shell is drawn with its own shell of the model,
  cleaned (`core/stl_clean.py`), the game's edits made to the triangles (the bay widened and deepened, the mouth frame's missing
  faces added, the rail across the bay's back wall removed), the dense shells thinned to the cruiser budget.
- **B:** T122's first pass, every shell rebuilt from the measured slab table (`shells.json`) with fewer sides.

Measured on oscar (RX 6950 XT), 2026-12-16; sheets in `references/screenshots/M10-T148 STL carrier A-B/` (local).

| | A: STL mesh, edited | B: procedural rebuild |
|---|---|---|
| Hull triangles | 57 064 | 44 120 |
| Far mesh triangles (from 2 316 m) | 3 516 | 4 258 |
| Silhouette IoU top / side / front, against the raw STL | 0.999 / 0.989 / 0.990 | 0.997 / 0.988 / 0.988 |
| Length, span, height | 293.2, 224.2, 221.2 m (1.000) | the same |
| Per-region harness, 12 regions | 6 pass | 7 pass |
| Draw calls; video memory with the hull | 4; 581 MB | 4; 581 MB |
| Triangles in frame, close / from 300 m | 91 604 / 63 106 | 78 660 / 78 660 |
| Build time | 654 s | 613 s |
| Code for the hull's shape | 216 lines on B's layout | 1 331 lines and a 240 KB table |

- Both fail the per-region harness on the same three-quarter bow camera (bow, drum, ring_mid, cradles_drum, spine): A fails it
  with the model's own faces, so those failures are the game's edits (the widened bay, the gallery, the deck) seen against the
  unedited reference, not the geometry. A's one more failure, the engine, came from thinning the bell; the build now draws the
  bell at the model's own detail.
- Up to 1.5 km the two cannot be told apart. Close up, A's pipes, tanks, elbows and rings are smooth curves, B's are faceted.
- Godot's importer thins A at distance (63 k triangles from 300 m); B stays at full count.
- The work: B took the measure script, the slab rebuild of every shell kind and the per-region harness tuning; A reused B's layout
  (sections, collision, hardpoints) and added only the clean-up (132 lines) and the source reader.

**Verdict (maintainer, 2026-12-16):** A. The strike carrier is now built from its STL, committed under Git LFS.

## What the STL path keeps from the recipe

The measured table stays: the collision, the docking bays and the hardpoints are laid out on shells measured off the model,
because a print model's shells are not shaped for convex collision (a box hull's flank holds open slats; a drum is hollow). The
model gives the drawn faces only. The harness, the gates (one hull, no flicker, no bleed) and the far mesh run unchanged.

A won (the maintainer, 2026-12-16). It was built as `raider_strike_carrier_stl` beside the game's 112 m `raider_strike_carrier`;
M10-T122 swapped them once the carrier flew and docked at 293 m: it is `raider_strike_carrier` now
(`tools/procgen/assets/raider_strike_carrier.py`).

## How to build on the STL path

- **License:** the model's license allows redistribution (CC0, CC BY, BY-SA, BY-NC-SA); the maker, link and license are confirmed
  with the maintainer.
- **The file:** in `assets/source/<hull>/` under Git LFS, as downloaded (`.gitattributes` covers `assets/source/**/*.stl`), with its
  row in `docs/third-party.md`, "Reference-derived data", saying what the build changes. The generator's `missing()` leaves the
  asset out of `list` while the file is an unfetched pointer (`NEEDS_SOURCE` in `tools/procgen/assets/__init__.py`); CI's `lfs-source` action fetches it.
- **Clean-up:** `core/stl_clean.py` drops flat, repeated and back-to-back faces and thins the dense shells to the class budget;
  shells whose curve is the silhouette (the carrier's engine bell) keep the model's detail.
  A light model has the opposite need: `core/curved_refine.py` rounds its long facets and keeps every corner (the Avioki).
- **Layout:** keep the measure script and its table; the collision, the bays and the hardpoints are laid out on the measured
  shells, and each table entry is drawn with its own shell of the model (`parts/raider_carrier_hull.py`).
- **Edits:** made to the triangles (a widened bay, missing faces added, a rail removed), then the harness and every gate run as
  for a rebuild.

## Which hulls should move

A model can be drawn only when its license allows redistribution (CC0, CC BY, CC BY-SA, CC BY-NC-SA: yes, with credit; no stated
license: no). The license audit of all 62 STLs (T148's first part) waits; from the licenses `docs/third-party.md` already records:

| Hull | License | Model's triangles | Budget class | Recommendation |
|---|---|---|---|---|
| `raider_fighter` | CC BY-NC-SA 4.0 | 8 381 | fighter, 40 000 | move: fits whole |
| `narn_frazi` | CC BY-NC-SA 4.0 | 18 433 | fighter, 40 000 | moved (T38): drawn whole |
| `centauri_sentri` | CC BY-NC-SA 4.0 | 11 226 | fighter, 40 000 | moved (T38): drawn whole |
| `minbari_nial` | CC BY | 30 914 | fighter, 40 000 | move: fits whole |
| `brakiri_falkosi` | CC BY-NC-SA 4.0 | 6 128 | fighter, 40 000 | built on it (T40), rounded to 34 112 |
| `vorlon_fighter` | CC BY-NC-SA 4.0 | 43 834 | fighter, 40 000 | built on it (T42), thinned to 38 838 |
| `shadow_fighter` | CC BY-NC-SA | 3 628 | fighter, 40 000 | built on it (T41), rounded to 36 000 |
| `shadow_scout` | CC BY-NC-SA | 9 032 | cruiser, 60 000 | built on it (T41), rounded to 56 000 |
| `vorlon_destroyer` | CC BY-NC-SA 4.0 | 115 706 with four petals | cruiser, 60 000 | built on it (T36), 56 084 |
| `vorlon_heavy_cruiser` | CC BY-NC-SA 4.0 | 32 410 | capital, 100 000 | built on it (T60), rounded to 91 970 |
| `drakh_raider` | CC BY-NC-SA 4.0 | 31 020 | cruiser, 60 000 | built on it (T40), 56 470 |
| `drazi_sunhawk` | CC BY-NC-SA | 134 812 | cruiser, 60 000 | built on it (T29), thinned to 48 100 |
| `drazi_warbird` | CC BY | 92 725 | cruiser, 60 000 | built on it (T59), thinned to 51 156 |
| `drazi_stormfalcon` | CC BY-NC-SA | 358 283 | capital, 100 000 | built on it (T30), thinned to 98 811 |
| `cargo_pod_craft` | CC BY-NC-SA 4.0 | 5 881 | small craft | move |
| `saturn_4_tanker`, `saturn_8_tanker` | CC BY-NC-SA 4.0 | 14 328 | small craft | move |
| `saturn_3_freighter` | CC BY-NC-SA 4.0 | 42 402 | small craft, 30 000 | move, thinned |
| `ea_asimov` | CC BY-NC-SA 4.0 | 67 477 | capital, 100 000 | moved (T53): drawn whole but for the face and the sphere's skin, 73 213 |
| `ea_nova` (with guns) | CC BY-NC-SA 4.0 (the gun model CC BY-NC) | 74 887 | capital | move when next reworked; the blend of two models needs a plan |
| `starfury_aurora` | CC BY-SA | 97 814 | fighter, 40 000 | stay: the player's ship has a cockpit and its own detail; the model would need 60 % thinned |
| `ea_thunderbolt` | CC BY-NC-SA 4.0 | 186 330 | fighter | stay unless thinned hard (80 %) |
| `saturn_8_transport` | CC BY-NC-SA 4.0 | 135 517 | small craft | stay, or thin by 80 % |
| `jumpgate` | CC BY-SA | 132 840 | (prop) | try: one thinning of its arms' trusses decides |
| `ea_hyperion` | CC BY-NC-SA 4.0 | (an ASCII file, not counted) | capital | rebuilt from its measured table (M10-T22): a print miniature, so the show's pictures overrule it in places |

By size: the larger the hull, the more A gains (the rebuild's cost grows with the parts, the model's does not), and the more it
needs thinning. Hulls already accepted stay as they are until a task reworks them; every new hull whose license is known starts on
the STL path. Models without a known license stay on the rebuild path.

## Recipe changes

`docs/howto-capital-ship.md` and `docs/howto-faction-fighter.md` each gained a short "STL path" section: the license check, the
model under Git LFS in `assets/source/<hull>/`, its row in `docs/third-party.md`, the clean-up, measured tables for collision and
hardpoints only, and edits made to the triangles.
