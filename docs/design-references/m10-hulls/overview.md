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

**Built lengths.** These pages keep the length of the first review; later decisions changed it (`docs/assets-capital/chart-lengths.md`,
`shared.md` "M10 lengths (T01)"). For these ships, multiply every size on the page by the factor. The battlecrab also comes 1 500 and 2 000 m wide.

| Ship | On its page, m | Built, m | Factor |
|---|---|---|---|
| White Star | 475.6 | 268 | 0.563 |
| Victory | 2012 | 2990 | 1.486 |
| G'Quan | 1500 | 1200 | 0.800 |
| Nova | 1502.1 | 1455 | 0.969 |
| Primus | 1586 | 1670 | 1.053 |
| Vorchan | 360 | 304 | 0.844 |
| Avioki | 1024 | 1000 | 0.977 |
| Drakh carrier | 3316 | 7000 | 2.111 |
| Vorlon transport | 131 | 100 | 0.763 |
| Thunderbolt | 16.24 | 15.54 | 0.957 |
| Vree Xill (sizes only) | 350 | 500 | 1.429 |
| Shadow battlecrab (span) | 1500 | 1000 | 0.667 |
