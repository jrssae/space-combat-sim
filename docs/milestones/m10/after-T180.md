# M10: what is left after T180

Milestone index: [m10-factions-and-capital-ships.md](../m10-factions-and-capital-ships.md), whose task table holds the current Status.

A review of the task pages and the git log on 2026-12-23. **Lane A** is the machine oscar: the maintainer gave it lines 1, 4, 5 and 6, after
T182, T181, T179 and T180 (line 3 is being fixed on the machine thesius). **Lane B** is the second instance: the lines from 7 on, in order (proposed). A lane takes its next line whose needs
are met; lane A goes on from the end of lane B's list when its own is done.

## Older rows still "in progress" (34)

- **Built, waiting for the maintainer's look or play check (18):** T11, T17, T77, T78, T89, T112, T115, T117, T125, T128, T149, T153, T155,
  T160, T162, T163, T165, T166.
- **Built, nothing to look at (3):** T127, T158, T161.
- **Overtaken (4):** T23 and T67 (the Nova) by T167; T102 and T103 (reviews) have handed their fixes to each hull's own task.
- **Work left (9):** T22, T38, T50, T51, T53, T68, T93, T97, T114 (below).

## In order

| # | Task | Lane | Needs first |
|---|---|---|---|
| 1 | T22 the Hyperion rebuilt without the V5c model, which may no longer be used (its measures are still in the generator); takes in T84, its guns and tower | A | - |
| 2 | T04 the Shadow, Vorlon and Minbari mechanics agreed | maintainer | a talk; T43 waits for it |
| 3 | T154 capitals steer around rocks (a rock kills any hull) | thesius | fix in progress there; not lane A's or B's |
| 4 | T133, then T136, T134: far meshes right before more hulls use them | A | - |
| 5 | T129 the Starfury, T130 the raider: rebuilt to the recipe (58 % and 43 % today) | A | - |
| 6 | T50 the Thunderbolt (46 %; M11 needs it), T38 the Frazi and Sentri: hulls and cockpits | A | - |
| 7 | T25 G'Quan, T28 Sharlin, T33 White Star, T24 Warlock | B | - |
| 8 | T111 sheen on small craft, then T114 the Nial and T93 the Sky Serpent's cockpit | B | T114: its new model file |
| 9 | T29 Sunhawk, T30 Stormfalcon, T32 Xill, T34 Victory, T59 Firehawk | B | T34 after T33; T59: its model file |
| 10 | T97 the shuttles' and transports' cockpits, T51 the Panama's bridge, T53 the Asimov's review, bridge and a bay the player can dock in | B | - |
| 11 | T35 battlecrab, T36 Vorlon destroyer, T37 Drakh carrier, T60 Vorlon heavy cruiser | B | T60 after T36; T36's petals and T60's model file |
| 12 | T40 Falkosi and Drakh fighters, T41 Shadow fighter and scout, T42 Vorlon fighter | B | T41 after T35; T41 and T42 after T111 |
| 13 | T52 Explorer, T56 mining transport | B | T56 after T53 |
| 14 | T68 the Omega's round parts, T81 red bay lamps, T88 with T74 the skin on the older hulls | B | - |
| 15 | T105 drums in the native core, T164 closed break-up chunks | B | T164: held for a talk |
| 16 | T107 livery choice, T137 detail setting, T144 Babylon 5's far meshes, T151 the old station's leftovers | B | T137 after T136, on the M1 Mac |
| 17 | T43 the mechanics in the game | B | T04, T28, T35, T36 |
| 18 | T156 and T44 sounds, the Vorchan's, Nova's and Primus's too | B | the maintainer's ear |
| 19 | T45 bench on real hulls, T46 fleet sandbox, T47 performance | B | the hulls |
| 20 | T157, then T90 balance | B | everything above |
| 21 | T48 the full suite, docs, acceptance | both | all |

Later rounds without a row of their own: the Primus with its mass driver, the Avioki's bridge and the Vorchan's cockpits.

## Pace (maintainer, 2026-12-23)

- **The aim:** every hull in the game and looking right in about two weeks. Sounds, balance and the final acceptance come after.
- **Questions in batches:** a lane prepares the gun sheets and setup questions of its next three or four ships together, so that the maintainer
  answers them in one sitting while other ships are built.
- **Extras later:** a new hull's sounds, bridge and balance wait until all the hulls are in; a fighter's cockpit stays part of its rebuild.
- **Least certain ships last:** if time runs short, T59 (Firehawk) slips first. T52 (Explorer) and T56 (mining transport) no longer may:
  the missions M38 and M24 need them (2026-12-23).
- **The Mac:** gobook, a 2020 M1 MacBook Pro on lane A's Claude account, is for macOS checks and measurements (T137's frame times), not hull builds.

## Working side by side

- **Starting lane B:** pull `m10` first. The reference models and stills are not in the repo: `references/` must be copied to that machine.
- A lane claims a task by setting its row to `in progress` in a commit of its own, pushed before the work starts.
- Lane A's work on the Hyperion and the far meshes, and thesius's on the rocks, touch `src/capital/`, the native core and the capital generators' shared parts, as
  lane B's hulls do: keep commits small, fetch before each, and tell the other lane before changing a shared part.
- With separate checkouts, bring the other lane's commits in by a merge, never a rebase. Push when the tests pass, not while the other lane's CI runs.
- Q numbers and new task ids: take the next one from the newest `origin/m10` just before the commit.
