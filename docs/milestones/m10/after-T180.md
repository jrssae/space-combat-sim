# M10: what is left after T180

Milestone index: [m10-factions-and-capital-ships.md](../m10-factions-and-capital-ships.md), whose task table holds the current Status.

A review of the task pages and the git log on 2026-12-23, and the split both overseers agreed that evening. **Lane A** is oscar and gobook,
which share one Claude account (Pro). **Lane B** is Thesisus (Max), which takes most of the new work. Both accounts are to be used fully until
2027-01-03. A lane takes its next line whose needs are met.

## Older rows still "in progress" (34)

- **Built, waiting for the maintainer's look or play check (18):** T11, T17, T77, T78, T89, T112, T115, T117, T125, T128, T149, T153, T155,
  T160, T162, T163, T165, T166.
- **Built, nothing to look at (3):** T127, T158, T161: closed by the maintainer on 2026-12-23 (Q239).
- **Overtaken:** T23 and T67 (the Nova) by T167: closed (Q253). T102 closes once the civilians without a score have one; T103 once its test is in
  and the Starfury's corner lamps are dimmed (T129).
- **Work left (9):** T22, T38, T50, T51, T53, T68, T93, T97, T114 (below).

## In order

### Lane A (oscar and gobook)

| # | Task | Needs first |
|---|---|---|
| 1 | T183 jump points sized to the ship, T180 the player's own jump point, T184 torpedoes that speed up | T180 after T183 |
| 1b | T187 an AI capital moves for a clear shot | T184 |
| 2 | T22 the Hyperion rebuilt, on gobook; takes in T84, its guns and tower | T184 for its guns |
| 3 | T129 the Starfury, T130 the raider: rebuilt to the recipe (58 % and 43 % today) | - |
| 4 | macOS checks and T137's measurements on gobook; windowed checks for lane B on oscar's second GPU | T137 after T136 |

### Lane B (Thesisus)

| # | Task | Needs first |
|---|---|---|
| 1 | T154 capitals steer around rocks, T144 Babylon 5's far level: being pushed | - |
| 2 | T111 sheen on small craft; T50 the Thunderbolt, then T190 its missiles | - |
| 3 | T133, then T136, T134: far meshes right before more hulls use them | T183: it edits the capital generators |
| 3b | T186 engine plumes on the big ships, before T33 and T24 are flown; then T188 a dead engine goes dark | - |
| 3c | T167 the Nova: full suites, balance fights, the maintainer's OK | - |
| 4 | T28 Sharlin, T35 battlecrab (M23, M36 and M38 need them), T25 G'Quan, T33 White Star, T24 Warlock | the maintainer's setup answers |
| 5 | T38 the Frazi and Sentri, T114 the Nial, T93 the Sky Serpent's cockpit | T114 after T111 |
| 6 | T36 Vorlon transport, T60 Vorlon heavy cruiser, T34 Victory, T41 Shadow fighter and scout, T42 Vorlon fighter | T60 after T36; T34 after T33; T41 after T35; T41 and T42 after T111 |
| 7 | T56 mining transport (M24), T52 Explorer (M38), T53 the Asimov's review and a bay to dock in, T97 the small civilians' cockpits, T51 the Panama's last checks | T56 after T53 |
| 8 | T29 Sunhawk, T30 Stormfalcon, T32 Xill, T37 Drakh carrier, T40 Falkosi and Drakh fighters, T59 Warbird | - |
| 9 | T68 the Omega's round parts, T81 red bay lamps, T88 with T74 the skin on the older hulls | - |
| 10 | T107 livery choice, T105 drums in the native core, T164 closed break-up chunks, T151 the old station's leftovers | T164: held for a talk |

### After the hulls

| # | Task | Needs first |
|---|---|---|
| 1 | T04 the Shadow, Vorlon and Minbari mechanics agreed, then T43 the mechanics in the game | a talk with the maintainer; T43: T28, T35, T36 |
| 2 | T156 and T44 sounds, the Vorchan's, Nova's and Primus's too | the maintainer's ear |
| 3 | T45 bench on real hulls, T46 fleet sandbox, T47 performance | the hulls |
| 4 | T185 the battlecrab's shot that collapses a jump point or a gate's vortex | T35, T183 |
| 5 | T157, then T90 balance | everything above |
| 6 | T48 the full suite, docs, acceptance | all |

The model files of T114, T59, T36 and T60 are on Thesisus.

Later rounds without a row of their own: the Primus with its mass driver, and the Hyperion's flat look in shade (Q245).

## Pace (maintainer, 2026-12-23)

- **The aim:** every hull in the game and looking right in about two weeks. Sounds, balance and the final acceptance come after.
- **Questions in batches:** a lane prepares the gun sheets and setup questions of its next three or four ships together, so that the maintainer
  answers them in one sitting while other ships are built.
- **Extras later:** a new hull's sounds and balance wait until all the hulls are in; a fighter's cockpit stays part of its rebuild.
- **Least certain ships last:** if time runs short, T59 (the Drazi Warbird) slips first. T52 (Explorer) and T56 (mining transport) no longer may:
  the missions M38 and M24 need them (2026-12-23).
- **The Mac:** gobook, a 2020 M1 MacBook Pro on lane A's Claude account, is for macOS checks, measurements (T137's frame times) and a third
  windowed test beside oscar's two GPUs.
- **Agents (maintainer, 2026-12-23):** three at once on Thesisus until 2027-01-03, two that write code and one that prepares or reviews.

## Working side by side

- A lane claims a task by setting its row to `in progress` in a commit of its own, pushed before the work starts.
- Until T183 is pushed, lane B leaves `tools/procgen/core/capital.py`, the capital generators and `scripts/gut_shards.py` alone. Keep commits
  small, fetch before each, and tell the other lane before changing a shared part.
- T154 and T183 both touch the capital brains, the withdrawal and the mission arrivals: whoever pushes second merges and reruns both tasks' tests.
- With separate checkouts, bring the other lane's commits in by a merge, never a rebase. Push when the tests pass, not while the other lane's CI runs.
- Q numbers and new task ids: take the next one from the newest `origin/m10` just before the commit.
