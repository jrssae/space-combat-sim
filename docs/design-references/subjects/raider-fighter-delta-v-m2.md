# Raider fighter "Delta-V" (M2)

A flying wing. A triangular delta with a leading-edge sweep of about 60° and a span of about twice the length.
A raised central fuselage hump with a dark canopy at its front. Two side-by-side engine nacelles at the rear of
the hump, with large round exhausts. Angular panel detailing and vent grilles on the wing. Four short spike guns
pointing forward from the wing roots and nacelles. A thin wing, cut square at the tips. Grey, worn.

The maintainer's reference sheet (a three-view orthographic plus perspective renders, "Babylon 5 Raider Fighter", and
the raider-base mood shot; kept in the maintainer's untracked `references/`) fixes the proportions the generator
follows: span about 2.4-2.7 times the length, leading edge about 54-56° from the centre line, a low wide centre body
(hump and two drums) whose engine exits sit nearly flush with the wing's trailing edge, thin square-cut tips, four
spikes hanging from the nacelle sides and wing roots. `docs/assets-raider.md` lists the numbers used (7.2 m × 17 m,
56°) and where they differ from the earlier written defaults (9 m × 17 m, 60°). Open: scale (is 17 m across right?)
and colour (worn grey-brown is used, per the mood shot); the maintainer can overrule both in `RaiderSpec`.

**M7-T16: the model.** `Raider_Fighter_16m.stl` (binary, 8 381 triangles) now sets the shape, at 16 m across (0.12446 m per file
unit; 7.37 m long, 1.53 m high), mapped `--right=-x --up=+z --aft=+y`, the apex forward: a 47.8° leading edge in one line from the
nose to a pointed tip, notched at 2.7 to 3.4 m out for two short guns, a straight trailing edge, a body across the wing (a narrow
ridge and keel between two flat engine housings). The sections, the scores and what changed are in `docs/assets-raider.md`
("What it is", "Fidelity"); this supersedes the sheet's proportions above and answers the open scale question (16 m).
