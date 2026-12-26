# The Vorlon transport

`assets/generated/vorlon_destroyer` (the id is older than the name: Q215). 100 m long, 64.6 m across with its petals open, 21 m with them closed.
Class `cruiser`. Generator `tools/procgen/assets/vorlon_destroyer.py`; `parts/vorlon_destroyer_source.py` reads the model,
`parts/vorlon_destroyer_hull.py` sorts it into sections, `styles/vorlon_destroyer.py` holds its paint. Game side:
`assets/ships/vorlon_destroyer.tres`, `assets/weapons/ancient_lance_small.tres`.

## Reference

- The hull **draws the fan model's own faces**: thing:4394171 by Badhaircut55, CC BY-NC-SA 4.0 (`docs/third-party.md`), three files in
  `assets/source/vorlon_destroyer/` (Git LFS): the body, one petal open and one closed. Without them the asset is left out of a build and its tests skip.
- The prongs are the bow, the petals and the ring the stern (Q228). Frame: x starboard, y up, z aft from the prongs' tips, m.
- Changed from the model: the petals' free ends widened to 18 m open (Q250), one petal turned into all four, open rims closed.

## Parts

| Part | Where | What it is |
|---|---|---|
| Prongs | z 0 to 26, top, bottom, and both sides | sections `prong_*`; a glowing stripe of rungs on each inner side; each tip has an emitter |
| Fore body | z 14 to 33 | four pointed lobes round a core whose cone looks ahead; section `fore` |
| Waist | z 30 to 74 | four long lobes, and four tubes on the diagonals, their mouths ahead with a small pale-blue light; section `waist` |
| Head and stern | z 43 to 88, 88 to 100 | sections `head` (reactor) and `stern` (drive); the ring of sixteen slots |
| Petals | hinged at z 97.5, 6.5 m off the axis | four pieces of their own, one section each |

## Petals

- Open they stand 64.6 m across, each 18 m wide at its free end. Closed they turn 35.5 degrees in 6 s to lie on the head and the waist.
- A petal is one stiff mesh. Four petals 18 m wide would cross when closed, so each is drawn narrower on its way, to 0.545 of its width: `closed_width` in
  its `swing` ([posed parts](../../architecture/capital-ships/posed-parts.md)). Its hit shapes change to the closed set as it starts to close.
- They are open in flight, and closed in a fight, with a craft at the dock, or while anyone holds them (`ship.poses.hold_closed`).

## Finish

- **Skin.** The Vorlons' living skin (`organic.VORLON`) at this hull's size: yellow-green with near-black blotches that swell slowly, glossy (roughness 0.27).
  Petals blue inside, glowing faintly between the blotches (`pattern_dims_glow`), as do the stripes in the prongs.
- **Red ships.** About one in five by its name (Q235), with its petals, far mesh, and wreck: `Ulkesh` is red, `Kosh` is not.
- **Stern.** Near black for its last 6 m, in both colors: the far mesh draws these faces with the drive's surface, which has no red.
- **Far mesh.** Matte (0.6), or its few flat faces flash white.
- **Drive.** Gravitic, no plume: the ring glows yellow, a fifth of its light at rest and all of it at full thrust (`engine_idle_glow`).

## Weapon and shield

- **The beam** (`ancient_lance_small`): 1 250 a pulse times the hull's 1.73, every 8 s, 10 km. It starts where the four green beams meet, midway between
  the prongs' tips (`meeting_point`), and swings any way its own hull leaves free, 45 degrees a second: the core looks for the hull along each line. The whole half of the sky ahead
  is free, and 95 % of all of it; only straight astern is the ship in the way.
- **The green beams** (`CapitalGather`, `ship.gather`): from the four tips to the meeting point, for as long as the ship means to fire and 5 s after, on the far model too. They
  are the warning and the shield. A prong shot off takes its beam along.
- **The shield** (`data/ships/bow_shields.json`): while they stand, four fifths of every bolt and beam from within 45 degrees of the nose is stopped, on the
  petals too, and the hull does not heal. Blasts and rams go through.
- **Flown:** a tap of the trigger switches the beam, a hold raises the shield (Q442).
- Console: `capital gather [on|off|free]`; `state capital.gather`.

## Jumps

It opens its own points and fits a gate, and goes through tail first (`jump_facing.reverse`), then turns round. **Not built:** coming out prongs first into a fight (T43).

## Scores

`.venv/bin/python3 -I tools/refview/vorlon_destroyer_score.py`: silhouettes top, side, front 0.994, 0.994, 0.993 open and 0.988, 0.988, 0.972 closed. Sections
through the body 0.96 or better, through the open petals 0.985 or better. Through the closed petals they are far lower (0.03 to 0.89): the leaves are thinner than
the way ours lie beside the model's, and ours are wider. Before the petals were widened the outlines scored 0.957, 0.957, and 0.906.

## Budget

56 084 triangles of 60 000, 26.7 MB of textures, an atlas for the hull and one for each petal. Builds in about 80 s.

## Tests

`tools/procgen/tests/test_vorlon_destroyer.py`; `tests/integration/test_vorlon_destroyer.gd`; the parts it shares: `test_capital_poses`, `test_beam_focus`,
`test_bow_shield`, Rust `rotors::tests`.
