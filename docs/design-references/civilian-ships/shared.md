# Civilian ship references: shared notes

Eight civilian hulls for free-flight traffic (Q5, Q8, Q11, Q16, D59). The maintainer supplied fan-made 3D-print models
of seven of them (STL files in the untracked `references/`, never committed); the Saturn 4 tanker is built from the
Saturn parts (Q16). As with the Starfury, nothing of them is copied.
`tools/refview` (M5-T11) turns a model into the ship frame, scales it to the length the design asks for and writes
orthographic views from six sides and two obliques, silhouettes, 24 to 32 cross-sections along the length, cuts along
the centre planes and a table of the model's separate shells into the gitignored `reports/refs/<ship>/`. Print models
are built from closed parts, so each pod, drum or tank is its own shell with its own box, which is where most numbers
below come from. The generators (T12 to T15) build the hulls from these words; `docs/assets-civilian.md` turns them
into parts, budgets and hardpoints.

Colours come from screen captures on the fan wiki The Babylon Project (babylon5.fandom.com), read by eye. The captures
sit in `reports/refs/<ship>/web/` beside the renders and are never committed. The wiki's HTML pages refuse plain
clients; its API (`/api.php`) and the image host answer.

The Saturn, Skylark and Narn colours below were revised on 2026-11-04 after the maintainer compared approval shots with
the captures (`docs/assets-civilian.md`, "Colour round"); no ship carries a painted panel grid.

Frame in this section: x to starboard, y up, z aft from the nose tip (z = 0), metres. These are Godot's axes (-Z
forward, so +Z is aft) with the origin at the nose, the raider's authored frame. Rerun any ship with
`.venv/bin/python3 -I tools/refview/refview.py references/<file>.stl --name <ship> --length <m> --right=<axis>
--up=<axis> --aft=<axis>`; each section gives its file and axis mapping. The same mapping scores a built asset against its
model (Q18): `.venv/bin/python3 -I tools/refview/compare.py references/<file>.stl <asset_id> --length <m> --right=<axis>
--up=<axis> --aft=<axis>`; see "Fidelity" in `docs/assets-civilian.md`.
