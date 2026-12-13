# M10 hull references: overview

One section per M10 hull, fighter and small craft, written from the maintainer's STLs (rendered with `tools/refview`
into `reports/refs/<id>/`) and the verified show images in `references/show/m10/<folder>/` (Q35). Lengths, sources and
the gate check are in `docs/assets-capital.md`, "M10 lengths (T01)" (approved, Q49). Frame as everywhere: x to
starboard, y up, z aft from the bow, metres; stations are percent of the length from the bow. Weapons and launches are
what the sources list (the Babylon Project wiki, TBP; Mongoose's Ships of the Galaxy, SotG; the Official Guide, OG);
T03 sets the game's loadouts. Positions of the reactor, bridge, hangars and engines are read off the model and the show,
for T08's sections and subsystems. Nothing here is a trace: the generators build their own geometry from these words.

Every `refview` call below is `.venv/bin/python3 -I tools/refview/refview.py references/<file> --name <id> --length <L>
<mapping>`.
