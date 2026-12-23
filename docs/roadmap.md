# Roadmap

The next target after M1 is the **tutorial mission vertical slice**: launch from Babylon 5, an instructor teaches
the controls and gives an exterior tour, then raiders come through the jumpgate and you defend the station with
allies. Milestones M2-M8 build toward it; everything else follows it. Each milestone gets its own
`docs/milestones/` file when it is planned, with a Status column in its task table. The Status column of the two tables
below says where each milestone stands and which one is current (`CLAUDE.md`, "Find your task"). Order and scope
will change. Long-term design: `docs/architecture.md` §14.

## Path to the tutorial slice

| Milestone | Status | Goal | Contents | Builds on (M1 hooks) |
|---|---|---|---|---|
| **M1 First Flight** | accepted | flyable Starfury (historical: its first hull renderer was replaced in M4) | see `m1-first-flight.md` | - |
| M1.5 Hull polish (historical, not needed) | not needed | hull quality | superseded: M3-T21 and T24 took the near-field work, and M4 made every hull a textured mesh | - |
| M2 Combat sandbox | accepted | something to shoot | see `m2-combat-sandbox.md`: generated `raider_fighter` (Delta-V) with break-up chunks; raiders are real `Ship`s flown by simple `PilotBrain`s (idle, patrol, attack runs); target-relative swept hit detection per tick; hull damage (`god` protects the player), generated explosions and debris; pools so nothing hitches; minimal HUD (velocity vector, lead reticle, target box with hull, own hull); `combat_sandbox` waves; control profiles (saved binding sets, console-driven); generated SFX if it fits (else M3) | `TargetingSystem` + `Targetable.faction`, `PulseCannonGate`, kinematic projectiles, `DebugFlags`, `tools/procgen` parts/styles (new `raider` style) |
| M3 AI pilots and wingmen | accepted | others who fly | see `m3-ai-pilots-and-wingmen.md`: `AiPilot extends PilotBrain`: utility selection over attack, evade, formation, follow path, guard; collision avoidance and ram damage; faction relations as data (M2 has a fixed rule); allies fight alongside you (Starfury break-up chunks); an instructor who flies a waypoint route; **level of detail and a visual pass** (maintainer, 2026-10-28, M3-T19..T25; its hull renderer, levels and budget were replaced in M4): a `LodSwitcher` by screen size; scene-lit hulls with a picker for the 8 lights; nozzle, muzzle-flash and explosion lights; `GPUParticles3D` sparks and debris; lens flare and motion blur after the maintainer signs off | M2's `PilotBrain`/`Perception`/`PilotSteering`/`AiPilotDriver`, `InterceptMath`, `Factions`, `Combatant`/`ShipAssembly`, pools; command split, `SimClock` |
| M4 Performance and scale | accepted 2026-11-08 | many ships at once | **accepted 2026-11-08, return checklist passed 2026-11-17**; see `m4-performance-and-scale.md` (maintainer, 2026-10-28): find the most ships that fly at once with good performance (a headless tick budget at 60 Hz), at least 100 and up to 500; test-driven cycles on the ship AI and location tracking (contact scans, perception, targeting, radar, `UniversePos`, the rebase): measure, rank three candidate improvements by confidence, build the first, measure again; four cycles, then a report to the maintainer (under 100: ask for guidance). **Start from what M3 measured:** at 100 ships `TargetingController` takes about 63 of 87 ms per frame (M3-T20: one per ship, each scanning every contact), and with the visual pass 100 ships still run at 9 fps with one physics tick per frame and at about 1 fps with Godot's default of up to 8, while the GPU takes under 10 ms even with all 100 in view (M3-T12, `scripts/measure_m3.sh hundred`). The limit is the CPU tick, not the renderer. Even AC19's 13 ships spend about as long in the tick as on the GPU | `ContactScan` (shared per tick), `AiPilotDriver.think_us`, `WorldFrame.last_rebase_us`, `test_ai_think_time` (AC13), `RebaseFight`, `ShipPool` / ally pool, the console's `--console-exec` |
| M4 (added 2026-11-04) Textured meshes | accepted (with M4) | textured meshes for every hull | every ship, station and capital as a procedurally textured polygon mesh (UVs and colour, normal, roughness and metal, emissive maps from `tools/procgen`); the M1 to M3 hull renderer and its addon removed (maintainer, M4 Q29); tasks T30 and T31 in `m4-performance-and-scale.md` | M4-T27's painted mesh path and `core/glb.py` exporter, M3's `LodSwitcher`, M4-T11's far dots |
| M5 Mission framework and front end | accepted 2026-11-17 | scripted play | **accepted 2026-11-17**; see `m5-mission-framework-and-front-end.md` (planned 2026-11-02, built beside M4 and on its native core after the merges of 2026-11-07 and 11-08; **built, the full suite and GPU check done 2026-11-12 (T20), play-test passed and accepted 2026-11-17**, `docs/playtest.md` "M5 acceptance checklist"): `Game` state machine, scenario + mission scripts (coroutine API), triggers, objectives (AI ships take a target through M3-T17's pilot objective, e.g. raiders sent at a buoy or the station from broadcast range), subtitles + comms panel (dialog lines as data: speaker, text, voice id), `CINEMATIC` camera mode, debrief, console commands to load a scenario and skip mission steps; front-end menu: free flight (random encounters on/off) or mission select; settings and controls menus (remapping on top of M2 control profiles); **sound pass** (maintainer, 2026-10-25): per-thruster engine bursts (each main pod and RCS jet sounds when it fires, placed on the ship), new Starfury and raider gun sounds and bolt impacts, all synthesised from the written reference in `docs/design-references.md` ("Combat sounds"); gun and impact sounds keep the two-octave-lower register M3-T15 set (2026-10-26); **civilian traffic** (maintainer, 2026-11-02): nine civilian hulls (the modular Saturn family: Saturn 3, Saturn 4 transport and tanker, Saturn 8 transport and tanker; the Skylark, the Narn transport, the Centauri Brezebel, and the Brakiri Bokmai with removable cargo pods) and free-flight encounters with raiders, allied patrols and civilians; one demo mission, Civilian escort (a random civilian from a nav beacon through a sparse belt of generated asteroids to a beacon 30 km away, three raider waves, one wingman; it replaced Buoy defense, 2026-11-08); **added during the build:** defensive turrets on the civilians in the native core, a radial target menu for large battles with a wireframe preview and a focus pull, the comms menu on the same ring, a camera behind the pause menu, a slim start screen with settings groups, civilian surfaces drawn per part with a texture detail setting; the performance block from M4's review (L1, L2, L3, L5, L8, L9, L12, L13, L14) and the sound pass's L6 and L7 | `ScenarioLoader` + `data/scenarios/` (waves since M2), `World.spawn` from universe coordinates, `UiCommand`, camera mode enum, `ControlProfile` |
| M6 Epsilon space at true scale | accepted 2026-11-17 | the real neighbourhood | see `m6-epsilon-space-at-true-scale.md`, design in `docs/architecture.md` §19 (**accepted 2026-11-17 by the maintainer (implementation T01 to T23; the full tier passed; every (H) check passed in the M7 play-test)**; `docs/playtest.md` "M6 acceptance checklist"). **Landed:** a moving, free-falling `WorldFrame` anchored on a rail or an orbit, and the velocity rebase (on at 2 000 m/s); Epsilon III on a Kepler rail in `data/star_systems.json` (the star and one planet with no moon, Babylon 5 on a 27 500 km circular orbit, the gate 50 km ahead on it) through one native ephemeris; gravity from the strongest body inside its zone on ships, tier rows, bolts and debris (nothing pulls outside a zone, nothing smaller than a moon pulls) in place of M4's `GravityStandin`; flying under gravity (speed, brake, assist and the 9 999 m/s ceiling against a reference; the brake settles into a circular orbit; HUD `REF` and `ALT`; planet impact); scenarios with an `anchor` and an `epoch`; the rebase cascade removed (L4) and rocks near ships live in Jolt only; scaled space with the planet, its atmosphere and the sun; far dots for big props; the `jumpgate` asset with a stand-alone vortex that also replaced M5's `JumpArrival`, the player's gate jump and arrivals through the gate; the gate broadcasts to 1 000 km; ships fly the vortex funnel scaled to fit it, and only jump-capable ships open jump points (T22, T23); the four test tiers. **Moved to later milestones:** the gate holds still in the frame while its true place turns round the station (M7 or a moving prop row); the station is M4's look-only stand-in with no collision or `Targetable` (M7); GDScript-only brains (`perceive()`) read frame velocities and the resolvers' rock grids are rebuilt on a rebase (neither assigned yet); no planet tilt, spin or detail layer (unassigned); other planets, moons and systems (M26, M27); hyperspace is a round trip through the gate only (M28) | `UniversePos`, `World.rebase`, `environment_accel`, brake `env_accel_b` feed-forward, the manifest's `mesh` section, procgen framework |
| M7 Babylon 5 station | accepted 2026-11-18 | the station | see `m7-babylon-5-station.md`, design in `docs/architecture.md` §20 (**accepted 2026-11-18 by the maintainer (implementation T01 to T76; the full suite passed; every (H) check passed in the play-tests of 2026-11-16 to 11-18)**; `docs/playtest.md` "M7 acceptance checklist"). **Landed:** the `babylon5_station` generator (8 km, a fixed frame and a turning drum cut into sections with near-only props, two texture sets, the STL's 90% rule per part) and the compound collision builder M10's capitals reuse; the station on its rail as two big hulls in Jolt and the native core (the turning drum's skin rams at its speed, section damage, never destroyed, broadcasting to 1 000 km); the defense grid on the native turret rows (light turrets, heavy cannons in the bow, interceptor batteries whose pulses meet incoming fire, the never-first latch, knocked-out mounts); Cobra-bay launches with a cinematic camera, `launch_from` and wing launches (Alpha joins the player's wing in a balanced V); the hangar behind the menu; raids at the station, AI and wingmen that avoid its surface and each other, the gate-station civilian run with docking through the inner doors, ships inside the station unavailable, Saturns whose cargo the cargo pods carry, maintenance bots that patrol and repair; exterior lights and floods; navigation targets with the hold-X interaction; the exterior tour; `goto` and console moves that carry the player, not the world; and the checklist fixes of M4 to M6 (T44 to T75: teardrop bolts, friendly fire and blur on by default, generated rocks in the bench, mines that can be shot, one sun, the REF line). **Moved to later milestones:** M7-1 came into M7 as T76; M7-2 to M7-5 (the interceptor muzzle, the cargo bay's flicker, sawtooth Cobra doors, the audio rework) go to M8 ("Carried from M7"); docking and landing in a bay (Q4: the bays' interactions are placeholders; unassigned); destroying or disabling the station (M10); low and high texture sets for the capitals and the other races' hulls (unassigned) | procgen parts/styles and hardpoints contract, camera modes, `World` frame (station fits the local space) |
| M8 Tutorial vertical slice | accepted 2026-11-21 | the first mission | see `m8-tutorial-vertical-slice.md`, design in `docs/architecture.md` §21 (**accepted 2026-11-21 by the maintainer** and merged into `main`: implementation T01 to T34; the standard suite run once in T17, CI green on every push since; the maintainer's play-test was `docs/playtest.md` "M8 acceptance checklist"; the fonts, the audio rework, the cargo-bay flicker fix and the strike carrier were approved on 2026-11-19). **Landed:** the tutorial (D79): a qualification flight from the menu to the debrief, a two-ship launch with the instructor, control checks that never fail and follow a rebind (D80), the buoy course and its career remark, unarmed drones, wing orders drilled on the instructor, the exterior tour, a gate jump, then the raid (six raiders through the gate, the strike carrier with eight more) with the whole wing launching in play, a checkpoint at the alarm, and the debrief's qualification saved in `Career`; the squadron-launch cinematic (D81) and sawtooth Cobra-bay doors; docking in the main docking bay for repair and relaunch for the player and the wingmen, with home docks and a roll match to the drum (D82); the raider strike carrier (M10-T19) merged in, with the jump drive's recharge and the retreat rules, carrying every wave of the civilian escort (D83), which moved to its own system, Gamma Leporis (D89); approach cues and a gate reach that grows with speed (D84); flights of three that cover each other and stay together, shots from the formation slot and two hold-fire orders (D85); VRAM on the debug overlay (D86); the game's two fonts on all UI text (D87); gamepad diagnostics (D88); radial menus with one slice per entry (D90) and Babylon 5's commands on the comms menu; shot pools for the launch, the gate and docking with short takes; hold X to abort an autopilot; free flight's three encounter switches; the carried M7-2 to M7-6 and L15; the Linux x86_64 release build and its smoke script. **Removed:** the Raider Battle Wagon (built in T09, removed in T27: not from the show). **Moved to later milestones:** M8-1 (a later mission promotes a pilot who missed the qualification) and M8-2 (the docking bay's tunnel lit deep red); missiles, so docking restores hull, gun charge and reaction mass only | all of the above; tutorial checks read the same `InputMap` actions as M1 The release export opens its window since M4-T44: M4-T25 found the game reading five `.glsl` files as text that the export did not ship (four of ours and the lens flare's); our four are now kept as files and our export plugin (`addons/scs_export`) adds the flare's. |

## After the tutorial

Milestones were renumbered on 2026-11-18 (the maintainer moved the capital ships ahead of time warp, jumpgates and hyperspace, added a Windows build after the tutorial, more player-driven ships and one milestone per mission, including four at the Centauri and Narn stations). Older docs and code use the old numbers: **old M9 is M26** (time warp), **M10 is M27** (jumpgates), **M11 is M28** (hyperspace), **M12 is M10** (factions and capital ships; its plan is `m10-factions-and-capital-ships.md`, its branch `m10`), **M13 is M11** (the Thunderbolt, now in player-driven ships), **M14 is M32** (mission types), **M15 is M33** (voiced dialog) and the stations milestone the M12 plan called M16 is **M31**.

Inserted later without renumbering: **M9.5** (added 2026-11-19 as M8.5), **M13.5** (added 2026-11-27) and **M9.6**
(added 2026-12-11). `T<nn>.md` task pages date from M9.5; M10's single file only shrinks until M10 closes.

**The tables are in the order of work, not of the numbers** (2026-12-23). Every mission is its own milestone, because each needs its own
testing; a season ends with a milestone that joins its missions and leads into the next. The campaign's plan, the maintainer's decisions
and the open questions are in [docs/campaign/](campaign/README.md). M34 to M55 are new.

| Milestone | Status | Goal | Contents | Builds on |
|---|---|---|---|---|
| M9 Windows build and Linux distributions | accepted 2026-12-08 | a second platform | see `m9-windows-build.md` (planned 2026-11-26 from a portability review and a parity study; the maintainer's answers are its Q1 to Q8; branch `m9` rebased onto `main` at `02aeec99` on 2026-11-27 without M10's work; on 2026-12-05 M9-T20 merged `main`, which had taken M10's work in progress (`d776625b`), into `m9`, so M9 proves the code `main` ships). Added by the maintainer (2026-11-18): **the game on Windows x86_64 as soon as the tutorial is complete**. The native kernels' maths on the pure-Rust `libm` crate, so native results are bit-identical on both platforms (the moved recordings re-recorded once on Linux; tests that pass through Jolt or engine trig stay bit-exact on Linux and get a Windows mode); `scs_native.dll` built with MSVC and a static C runtime on a GitHub Windows runner, which also exports a zip folder (`.exe`, console `.exe`, `.pck`, DLL; icon and version info; unsigned) from the generated assets built once on Linux; Godot 4.7.2's Windows editor pinned by SHA-256 and its templates from the same SHA-512-checked `.tpz`; Forward+ on Vulkan, the D3D12 fallback allowed but named in `state render` and the log. **Tests:** Windows CI per push (Python, Rust, import, the quick GUT files, the export and a smoke run) and the full GUT run on manual trigger or nightly; the maintainer play-tests the tutorial with the gamepad and the keyboard on an RTX 3060 PC (H). **Linux distributions** (maintainer, 2026-12-03): the Linux release is also checked on Arch, CachyOS and Linux Mint, in distroboxes created by a script on the maintainer's Linux machine (Bazzite, RX 6950 XT; images pinned by digest): the release smoke and windowed Wayland and X11 runs in each box, the release's glibc floor measured against Mint's, and the tutorial's opening with the gamepad in each (H). Linux stays the main platform: every later milestone keeps both builds green. **macOS for development and play** (maintainer, 2026-12-06, after a local spike on an M1 MacBook Pro): the plumbing, the scripts and the docs, Forward+ on Metal, no macOS CI or release; with two fixes for every platform, a shader warm-up behind the loading screen and adaptive resolution; and a macOS download for Apple Silicon (maintainer, 2026-12-06): a DMG signed with the maintainer's Developer ID, notarized and stapled on the M1, an unsigned build smoked on CI per push | M8's release build (M8-T15), the native core's build scripts, CI |
| M9.5 Opus maintainability | accepted 2026-12-11 | a mission in 25k tokens of reading | see `m9.5-opus-maintainability.md` (planned 2026-11-19 as M8.5, renamed M9.5 on 2026-12-08, re-planned 2026-12-09 from a council review and Q10 to Q14; merged to `main` at `8e889f32`). As built: a reading map (`docs/README.md`); the mission kit (schema and generated API references, the authoring guide, a lint and `scripts/mission_check.sh`, `MissionTestCase`, escort and defend-a-point templates, the `write-mission` skill); every architecture page at or under 10k tokens, the `*-old.md` copies deleted, stale docs in `docs/history/` with a link check; a size ratchet; `GameServices` in place of every `Main` reach-in in `src/`; every GDScript file under 600 lines, Rust under 1 000, Python under 800; a fresh Opus wrote a mission in about 25k tokens of reading. **Notes for M11 and M12:** the instructor out of `Main`, the escort's `{civilian}` draw out of `ScenarioLoader`, a capital-strike template, the trial repeated with M12's and M13's missions | M5's mission framework, M8's two missions, `info.md`'s sync test |
| M9.6 Godot 4.8 | accepted 2026-12-13 | the engine move and what it buys | see `m9.6-godot-4-8.md` (M10 waited for its merge). First `CLAUDE.md` by Hallie's rule (no milestone ids); then Godot 4.8-stable on every platform (M10.5-T19 and T21's move kit: native `api-custom`, the Jolt 5.6 parity recordings re-recorded after a drift report, the crew shuttle's LOD chain); texture streaming on every procgen map; a survey of other 4.8 gains; optimizations to M10.5 (M9.6-3) | M10.5's research on `origin/m10.5`, M9's platforms |
| M10 Factions and capital ships | in progress (resumed 2026-12-13) | the setting's fleets | see `m10-factions-and-capital-ships.md` (planned 2026-11-13 as M12 on the branch now called `m10`; M8-T07 merged it into `m8` and renamed it; its later work runs on branch `m10`). It runs after M8 and before M9.5, which was then M8.5 (maintainer, 2026-11-20; M9, planned to follow M10 then, was accepted on 2026-12-08). **Paused 2026-12-09 while M9.5 runs** (M9.5's Q10); M10's Q37 items (the native and GDScript splits, the `ai-profiles.md` and `factions.md` pages) moved into M9.5. Moved ahead of time warp, jumpgate travel and hyperspace by the maintainer (2026-11-18), so the missions below can use the fleets in the space that exists. **Moved out:** the raider strike carrier (M10-T19, merged into `m8` by M8-T07) is built in M8 (a second raider carrier planned as M10-T20 was dropped, M8-T27); the player at a capital's helm (M10-T49) goes to M11. The maintainer, 2026-11-13: **every capital warship in `references/` is in M10** (raider strike carrier; EA Omega, Hyperion, Nova and Warlock; ISA White Star and Victory; Narn G'Quan; Centauri Vorchan and Primus (2026-11-20, in place of the attack cruiser); Minbari Sharlin; Drazi Sunhawk and Stormfalcon; Brakiri Avioki; Vree Xill; Shadow battlecrab; Vorlon heavy cruiser; Drakh carrier), each faction's fighters with their carriers, lengths from published figures, **most capitals carry beams and some, mostly EA, interceptors**, the Shadows and Vorlons with the full show mechanics, renegades as their own faction on EA hulls, ships laying mines in battle, only the larger classes opening jump points; the raider control ship dropped (no references). **The maintainer, 2026-11-19: M10 builds every remaining ship model** (its Q32; M10-T50 to T60): the Thunderbolt's model (M11 only makes it flyable), the big civilians (Panama and Explorer classes, the Asimov liner, the construction tender; the Narn Khnar super freighter was dropped on 2026-11-20), the EA mining transport (M18's mining colony ship), the EA, atmospheric and Centauri shuttles, the Minbari Flyer, the Drazi Firehawk and the Vorlon dreadnought; after M10 only stations are left to model (M31, M18, M22, M24, M25). Original scope: raider carrier (and a second raider carrier, dropped by M8-T27; moved out of M2 because they need M6's LOD chains; earlier only if the M8 raiders launch from one), raider control ship, Earthforce renegades, Narn, Centauri, Minbari, Drazi and other non-aligned worlds, Shadow scouts and large Shadow ships, Vorlon ships of several sizes; turrets, subsystems; organic part library with SH sheen; capital-ship destruction as a staged break-up with secondary blasts, visible from tens of km through M4-T23's far explosion flashes; blast damage with distance falloff for every explosion and ship death scaled by size, and ships and stations disabled without exploding (see "Required: blast damage and disabled hulks"); it replaces M4's benchmark stand-ins: the box capitals (`CapitalStandin`), their gun and interceptor turrets, beam lasers, missiles, carrier launches, the four bench sides and the mine stand-ins' flat 200-point blast; mines belong here (the maintainer, 2026-11-08): defensive minefields laid by each faction around its stations, capital ships and chokepoints, placed by scenario and mission data instead of M4's belts between the sides, with M10's blast falloff replacing the flat 200-point stand-in blast (M32's missions may add minefield crossings on top). | `faction`, procgen `styles/` and `parts/`, `AiPilot` |
| M10.5 Performance and detail presets | planned (on hold) | low detail on oscar, high on thesius, room for Into the Fire | its file and research are on branch `m10.5` (added by the maintainer 2026-12-05; on hold since 2026-12-06): presets, LOD, threads, and the graphics experiments the campaign's quality bar needs ([campaign](campaign/README.md), "Graphics and speed"). Lands before season 3's big battles | M10 |
| M11 Player-driven ships | not started | more ships to fly | added by the maintainer (2026-11-18). The **Starfury Thunderbolt** (was M13): its model is built in M10 (M10-T50, the Thunderbolt model), so M11 only makes it flyable: a `ShipSpec`, its cockpit and its unlock; a **player-driven transport** (a civilian hull from M5's nine, flown by the player, with extra turrets crewed by AI gunners on the native turret rows: the bait ship of M12's pirate trap); **the player at a capital's helm** (M10-T49, planned as M12-T49, moved here: controls, camera and firing orders to the AI gunners from a radial menu), including **taking command of a White Star** and **docking with a capital ship to take its helm** (M8-T06's docking, generalised from the station's bay to a capital's). **Built early in M10:** free flight already flies the Thunderbolt and the finished capitals (M10-T98, T100, T168), so what is left is the crewed turrets, the helm by docking, the cockpits and the White Star. Ship unlocks moved to M34 and M44 (2026-12-23) | `ShipSpec` per class, M10's capitals and turrets, M8-T06's docking, the radial menu (§18.19) |
| M34 Campaign foundation | not started | the framework every season hangs on | see [campaign](campaign/README.md), "What the campaign needs built first": campaign save and Load game, recorded choices, the wing's roster, the calendar with relations and ownership by date, ranks, ship unlocks, scan and choice verbs, briefings and still-camera scenes, the news broadcast, music, difficulty and the other player options | M5's framework, M8's career |

### Season 1, missions 1 to 5

Each mission is a milestone of its own; its description is in [season 1](campaign/season-1.md).

| Milestone | Status | Contents | Builds on |
|---|---|---|---|
| M35 Mission: Qualification | not started | mission 1: the built tutorial, with the campaign's opening scene and the final-quality pass | M34, M8 |
| M36 Mission: Civilian escort | not started | mission 2: the built escort, reworked round one freighter captain | M34, M5, M8 |
| M37 Mission: First Patrol | not started | mission 3: scan the traffic, find the ship that is lying | M34 |
| M38 Mission: Thin Cover | not started | mission 4: two freighters, too few fighters, the first choice | M34 |
| M12 Mission: Pirate trap | not started | mission 5: the hunter as bait, in a transport with hidden turrets | M11, M34 |

### Jumpgates and hyperspace, before mission 6

| Milestone | Status | Goal | Contents | Builds on |
|---|---|---|---|---|
| M27 Jumpgate travel | not started | other star systems | the handmade home systems and notable places ([free-flight.md](campaign/free-flight.md), "Places"); system generator (star, planets, moons, belts, gates, per-system sky; a star's colour is one entry in `data/star_systems.json`, Q30, and the Narn system's star is red), gate network, transitions | `UniversePos.system_id`, sky as a generated asset, scenario data |
| M28 Hyperspace | not started | the other space | Comes before M39 (Low Orbit), the first mission that flies through it (the maintainer, 2026-12-23): a lane with its beacons, currents, and being lost. Creatures and the player's own exits: M44. **The look of the gate's hyperspace side** (maintainer's GIF, `references/jumpgate/`, noted in M7-T23): an amber-orange vortex and tunnel inside the gate; **M6's state is per `WorldFrame`** (anchor, sample, rest velocity), and the player's gate jump is a round trip through the same gate's blue vortex that M28 replaces; the single-frame statics T01 listed (`SimCore._current`, `StaticRows`, `ContactScan._shared`, the directors' `_current`, the `_live` lists, the console's `world` provider) are M28's to fix. Separate space with gravitational incline, currents, beacons and lock; full-control flight; later combat in hyperspace; the destination jumpgate broadcasts with unlimited range (M3-T17's `broadcast_range_m = INF`, for the player and the AI) | `environment_accel`, one `WorldFrame` per space |

### Season 1, missions 6 to 10

| Milestone | Status | Contents | Builds on |
|---|---|---|---|
| M39 Mission: Low Orbit | not started | mission 6: tow a crippled shuttle, bring it home through hyperspace, the unknown contact; builds towing and the Skydancer | M34, M10-T35, M27, M28 |
| M18 Mission: The mining colony | not started | mission 7: hold the colony against raider strike carriers; builds the colony | M34, M10-T56 |
| M40 Mission: Left Behind | not started | mission 8: defend the station while the liner is lost | M34 |
| M41 Mission: Falling Sky | not started | mission 9: defend the station, the Hyperion and the shuttles; builds the Varn exiles and the planet's fire | M34, M10-T22 |
| M42 Mission: Year's End | not started | mission 10: intercept the cargo ship, the evidence, the broadcast; builds Earthforce One | M34, M37's scan |
| M43 Season 1 complete | not started | the ten missions as one season, and the transition to season 2 ("Closing a season" on the [campaign](campaign/README.md) page) | all of season 1 |

### Between seasons 1 and 2

| Milestone | Status | Goal | Contents | Builds on |
|---|---|---|---|---|
| M13.5 Fit and finish | planned | polish after season 1 | see `m13.5-fit-and-finish.md` (added by the maintainer): promotion to squadron leader and the deep red docking bay tunnel (M8-1, M8-2), turbulent engine plumes, wing-level AI as a feel trial, fleet-level AI with per-faction doctrine, New game screen flybys after the season 2 titles and the season 3 cast introduction, menu language and keyboard controls cleanups | M7's station, M8's tutorial and career profile, M5's front end and settings pages, season 1's missions |
| M44 Exploration free flight | not started | a reason to play besides the missions | see [free flight](campaign/free-flight.md): the star map with its allegiances, maydays with several solutions, getting lost, creatures, own exits, career and sandbox, the fade | M27, M28, M34 |

### Season 2

Described in [season 2](campaign/season-2.md).

| Milestone | Status | Contents | Builds on |
|---|---|---|---|
| M13 Mission: Renegade Minbari cruiser | not started | mission 1: a Sharlin and its Nials | M43, M10's Sharlin, Nial and M10-T04 |
| M29 Mission: The ambassador's transport | not started | mission 2: through hyperspace to Narn, before the war | M27, M28 |
| M45 Mission: Dead Reckoning | not started | mission 3: a chain of fighters, the contact again, a lost ship escorted home | M28, M10-T35, M10-T52 |
| M46 Mission: First Courier | not started | mission 4: the first Ranger | M34 |
| M47 Mission: Overdue | not started | mission 5: a missing patrol; builds whoever took it | M34 |
| M16 Mission: Through the Lines (was Between Narn and Centauri) | not started | mission 6: bring a Ranger out through a battle | M10's Narn and Centauri fleets |
| M25 Mission: The blockade | not started | mission 7: hold your fire; builds one Narn station | M10's Centauri fleet |
| M22 Mission: The inspection | not started | mission 8: find the cargo; builds the Centauri station | M37's scan |
| M48 Mission: On the Record | not started | mission 9: the fight as the news shows it | M34's broadcast |
| M24 Mission: The outpost falls | not started | mission 10: evacuate in an unarmed shuttle; builds the other Narn station | M10's Shadow fleet |
| M23 Mission: The mass drivers (was The mass driver convoy) | not started | mission 11: bring back proof from Narn, chased | M27, M28, the Primus with a mass driver |
| M49 Mission: Bring Them In | not started | mission 12: the refugee decision | M34 |
| M50 Season 2 complete | not started | the twelve missions as one season, what the decision carries on, and the transition to season 3 | all of season 2 |

### Seasons 3, 4, 5 and after

To be worked out ([later seasons](campaign/later-seasons.md)). Listed are the missions already asked for; new ones get a milestone each when a season is planned.

| Milestone | Status | Contents | Builds on |
|---|---|---|---|
| M51 Mission: The Ranger rescue at Zagros VII | not started | season 3: the first White Star flight | M50, M11, M10-T33 |
| M14 Mission: The disabled destroyer | not started | season 3: bring her home | M11's helm by docking |
| M15 Mission: The Shadow scout | not started | season 3: the hunt, in a White Star | M51, M10-T41 |
| M20 Mission: The escape | not started | season 3: a White Star flees a battlecrab; builds the dense asteroid field | M51, M10-T35 |
| M21 Mission: Severed Dreams | not started | season 3: the station's stand | M10.5 |
| M19 Mission: Against the battlecrab | not started | season 3 or 4: a coalition; its allies clash with the calendar | M51, M10-T35 |
| M52 Season 3 complete | not started | TODO, as M50 | all of season 3 |
| M30 Mission: Into the Fire | not started | season 4: the war's last battle | M27, M10.5 |
| M53 Season 4 complete | not started | TODO, as M50 | all of season 4 |
| M54 Season 5 complete | not started | TODO: no mission of season 5 is known yet | all of season 5 |
| M17 Mission: The Drakh carrier | not started | after season 5: a rescue with the Alliance | M54, M10-T37 |
| M55 The campaign's end | not started | TODO: how it ends | everything above |

### Later, in no fixed order

| Milestone | Status | Goal | Contents | Builds on |
|---|---|---|---|---|
| M26 Time warp and the solar system | not started | go anywhere | **Later than first planned (2026-12-23):** free flight skips its dull parts with a fade instead, so warp is for planets and orbits. **M6 built the seams:** the ephemeris is seekable (`ScsEphemeris`, no carried state), `gravity::kick` and `drift` take any step, a World holds its epoch (`system_time()`; `SimClock` still starts at 0) and warp changes the anchor with a hand-over that converts or drops the places held against the old one; only the strongest body inside its zone pulls, so predictive drop-back reads the same rule. `SimClock` warp, KSP-style: physics warp 2-4× (thrust allowed), on-rails warp 10× up to ≈ 100 000× while coasting (no thrust, no hostiles near), altitude-banded limits near bodies, automatic predictive drop-back when anything happens (contact, comms, trigger, alarm, arrival); trajectory preview, nav computer, `warp` console command; fly to the sun or other planets (1 AU in ≈ 50 s at the cap); honest gravity assists and Oberth burns | `SimClock` rule (no wall clock), `UniversePos`, M6 gravity |
| M31 Stations | not started | the setting's other big structures | moved out of M10 (planned as M12) by the maintainer (2026-11-13, its Q3 and Q5); narrowed to **stations only** on 2026-11-19 (M10's Q32: every ship model, big civilians and shuttles included, is built in M10): the EA asteroid base, plus the stations the mission milestones build earlier (the mining colony in M18, the Centauri station in M22, the Narn Jadul and Jastat stations in M24 and M25); built on M10's capital asset framework, sections, blasts and disabled hulks, with faction minefields around the stations (M10's Q20) | M10's framework, M7's compound collision, M5's civilian traffic |
| M32 Mission types | not needed (split, 2026-12-23) | variety | towing goes to M39 (Low Orbit); comets, random encounters and the generated asteroid fields that replace M4's stand-in (`AsteroidField`) go to M44; the dense field to M20 | - |
| M33 Voiced dialog | not started | the instructor speaks | offline TTS generator (`tools/procgen` asset kind `voice`): renders every dialog line from mission data on the user's machine with one voice per speaker plus a radio filter; output cached and gitignored. Candidate engine: Piper (`OHF-Voice/piper1-gpl`, GPL-3.0); only voice models whose licence permits it. Being produced by code, voices satisfy the procedural-only rule. Can be pulled forward any time after M8 | dialog lines as data (speaker, text, voice id) from M5; subtitles stay as the fallback |

## Carried from M4's full review (2026-11-08)

M4-T43 read the whole code base after M4; its eleven "fix in M4" findings were fixed (M4-T44), and the fifteen below are assigned
here (the maintainer, 2026-11-08). Details, evidence and suggested fixes: `docs/history/research/m4-full-review.md`, sections L1 to L15.

| finding | what | milestone |
|---|---|---|
| L1 | the flight batch's per-ship GDScript gather (about 37 % of the tick at 1 000 ships): read the rows natively | M5 (performance block); done, M5-T31 |
| L2 | the hit resolver walks every bolt in GDScript and builds unfiltered pairs | M5 (performance block); done, M5-T32 |
| L3 | the ram resolver's GDScript passes and string keys | M5 (performance block); done, M5-T33 |
| L5 | the radar fills its dot buffers per contact in GDScript each frame | M5 (performance block); done, M5-T34 |
| L8 | a native allocation pass (per-tick `Vec` and packed-array churn in the kernels) | M5 (performance block); done, M5-T35 |
| L9 | `note_hull` / `note_selection` scan every member per event | M5 (performance block); done, M5-T35 |
| L12 | the smaller items (S each) | M5 (performance block); done, M5-T36 |
| L13 | native and GDScript constants mirrored by hand | M5 (performance block); done, M5-T36 |
| L6 | every AI shot anywhere gets a flash and a sound | M5 (sound pass); done, M5-T37 |
| L7 | two `AudioStreamPlayer3D` per pooled ship, walked every frame | M5 (sound pass); done, M5-T37 (T19 and T28 had done it) |
| L14 | test and script duplication; always-pending balance tests | M5 (with the balance retune, AC12); done, M5-T38 |
| L4 | the rebase cascade (statics shifted natively, the cached solid shifted in place, hidden ships skipped) | M6; done, M6-T06 and T21 (AC2 restated) |
| L15 | the bench reads and writes `res://reports`, which an exported build does not have | M8; done, M8-T14 (`BenchPaths`: `user://reports` there) |
| L10 | an explosion builds meshes and materials per death | M10 (the staged capital break-up rewrites it) |
| L11 | the stand-in counters walk every ship each tick | M10 (M10 replaces the stand-ins) |

## Carried from M7 (2026-11-15)

| item | what | milestone |
|---|---|---|
| M7-1 | Ship-to-ship avoidance in formation away from big hulls: wingmen rejoining fast can ram their leader or each other (M7-T38 found it; T38's separation wall and push-off act only while a big hull is in sight, so plain formation flying is unchanged). Give formation and rejoin flight the same stopping-path check against friendly ships everywhere, native, 1 and 6 threads identical, parity kept (maintainer, 2026-11-15) | moved to M7 as M7-T76 (maintainer, 2026-11-17) |
| M7-2 | Clean-up: an interceptor battery's pulse leaves about 1.3 m beside its drawn barrel tip when it fires at a projectile within about 30 m (the muzzle is placed from the trunnion lead's angles while the barrels are drawn along the pulse; M7-T40 council round 3). Place the muzzle from the shown angles, so the pulse and its muzzle flash start at the drawn barrel tip, and re-measure the grid balance (maintainer, 2026-11-15) | M8; done, M8-T10 |
| M7-3 | Clean-up: the walls to the left and right of the cargo bay flicker (z-fighting or a shimmer seen in play): find the coplanar or overlapping faces, or the shading cause, and fix it in the station generator with a test (maintainer, 2026-11-15) | M8; done, M8-T11 |
| M7-4 | Clean-up: the Cobra bays' launch doors become retracting sawtooth doors (toothed leaves that slide apart) instead of today's flat-edged doors that swing open (maintainer, 2026-11-15, the M7 checklist); the launch sequence's door ripple and its timing kept | M8; done, M8-T02 |
| M7-5 | Audio rework of every sound effect (maintainer, 2026-11-17): review each effect's level, mix and attenuation against the others (engines, guns, hits, explosions, mines, station, jump vortex, UI), set one loudness reference, and fix the Starfury engines' inconsistent volume while thrusting (the level jumps as thrusters start, stop and overlap: smooth each engine's gain, sum the thrusters to a steady level per throttle, keep the mix from clipping); a listening checklist for the maintainer | M8; done, M8-T12 |
| M7-6 | Wingmen close the gaps losses leave: when a Starfury in a formation is destroyed, the wingmen behind it move up into the empty slots (in `Wing.fill_order`'s order, the same rule newcomers follow, M7-T74) so the formation keeps its shape with no holes; the re-slotting flown with M7-T76's avoidance, no ally rams while moving up, native kept 1 and 6 threads identical, parity kept (maintainer, 2026-11-18) | M8; done, M8-T13 |

## Carried from M8 (2026-11-18)

| item | what | milestone |
|---|---|---|
| M8-1 | Promotion to squadron leader: a pilot who misses the tutorial's qualification (an exemplary buoy course, no more than one Starfury and no civilian lost) joins the squadron, and a later mission promotes them to leader; the rank is saved with the profile from M8 (D79) | M13.5 (fit and finish): M13.5-T01 and T02 |
| M8-2 | Babylon 5's main docking bay tunnel lit and coloured **deep red** as in the show (the station generator's lamps and materials; it renders white/grey today), with a look sheet for the maintainer first (maintainer, 2026-11-19; found by M8-T31's shot review) | M13.5 (fit and finish): M13.5-T01 and T02 |

## Carried from M9.6 (2026-12-12)

| item | what | milestone |
|---|---|---|
| M9.6-1 | Gate and docking traffic control (M9.6-T20, T21) | M10-T115 to T117 |
| M9.6-2 | M9.6-T19: `Trail3D` engine plumes, an experiment (maintainer, 2026-12-12: an optimization) | M10.5 |
| M9.6-3 | M9.6-T07, T09, T10, T11: render thread, plumes, idle cores, LTO (maintainer: M9.6 is 4.8 support only) | M10.5 |

## Required: gravity

Maintainer requirement (M2 play test): gravitational pull must be in the plan. It is, in three places: **M6** added gravity
from the strongest nearby body (not a full n-body sum, D66) with Kepler-rail bodies (the Epsilon star and Epsilon III, no moon) through `World.environment_accel`, which
`Ship` already applies as `mass * env_accel` and the brake already feeds forward; **M26** adds honest gravity assists and Oberth
burns for the time-warp work; **M28** gives hyperspace its own incline field through the same hook. What M6 must cover:

- Ships, bolts and debris all feel it (bolts and debris as test particles, so a bolt fired near a planet curves).
- The hard 9 999 m/s speed clamp in `Ship` is for thrust. **Built (M6-T08, Q4):** a cap is kept, but measured against the ship's
  reference, so a body falling fast in an orbit is not capped by its orbit.
- Low orbit around an Earth-sized body is about 7.8 km/s, inside the 5 000 / 9 999 m/s ceilings, so a ship can hold an orbit
  with assist on only below 5 000 m/s of thrust-added speed; orbital speed is not "thrust-added", so M6 decides how assist's safe
  speed is measured (relative to the dominant body) before orbits are flown. **Built (M6-T08, Q5):** the assist's safe speed, the
  brake and the thrust fade read the speed against the reference, so a ship in a steady orbit reads about 0.
- The HUD's reference point (now the launch point) becomes the dominant body, bay or jump gate of the mission. **Built (M6-T08,
  Q6):** the mission's reference, else the nearest place whose broadcast holds the ship, else the dominant body (`REF`, `ALT`).

Finite reaction mass can be switched on in any milestone after M26: `FlightOutput.mass_flow_kg_s` already exists.

## Required: blast damage and disabled hulks (M10)

Maintainer requirement (2026-11-05). Today no explosion hurts anything except M4's mine stand-ins, which deal a flat 200 hull
points to every hull within 100 m with no falloff (`mine_standin.gd`, a benchmark placeholder). M10 replaces that with one blast
model and adds disabling without explosion:

- **Damage falls off with distance.** Every blast (mines, missiles, torpedoes and ship deaths) has an energy and a radius;
  damage to a hull falls with the distance from the blast centre to the hull's nearest surface (a smooth falloff to zero at the
  radius, not a flat value inside it), so a ship at the edge of a blast is scratched and one beside it is wrecked. The same falloff
  feeds the push a blast gives to nearby bodies.
- **Every ship's death is a blast scaled by its size.** A fighter's death is a small blast that can hurt a wingman flying close; a
  capital ship's reactor going up is a large and very dangerous one that can destroy fighters and damage other capitals nearby.
  The blast's energy and radius come from the ship's class and what is aboard (reactor size, magazines), not from a fixed number.
  M4-T23's far explosion flashes already scale their brightness and reach with the blast's energy; this uses the same energy.
- **Large ships and stations can be destroyed without exploding.** Capital ships and stations are built of sections; only
  sections holding a reactor, fuel or weapons and magazines can blow up. Terminal damage to other sections (bridge, hangar decks,
  engines, habitat) incapacitates the ship or station instead: it loses power, control or thrust in stages, stops fighting, and the
  hulk keeps drifting on its last motion (Newtonian, no damping), a navigational hazard and a possible later mission object
  (boarding, salvage, rescue). A disabled hulk can still explode later if a reactor or magazine section is hit.
- **Seams to keep before M10:** M4's damage zones (`DamageZones`) and hardpoints are the start of the section model; the explosion
  level of detail (M4-T23) keeps each death's energy and radius as data; the low-attention tier (M4-T21) must carry a disabled
  hulk as a drifting row, not remove it.

## Required: alternate control profiles

Maintainer requirement from the M1 play test: "a future version must support alternate controls from a saved set".
The player picks a control profile (the default layout of architecture §6.1, alternates such as the pre-swap stick-yaw / D-pad-roll
layout, and their own edits), and the choice and any custom profile are saved and survive restarts. Planned as
M2-T11 (saved, console-driven profiles); the M5 controls menu adds remapping on top, and the M8 tutorial teaches
whichever profile is active. Seams already in M1: every
binding is an `InputMap` action, `InputAdapter` is the only place that knows action names, and per-action shaping
(ramps, tap-or-hold, deadzones) lives in `InputAdapter`/`Settings`, so a profile is a saved set of `InputMap`
events plus those settings, applied before the first frame. The tutorial checks read actions, never devices.

## Later, and not planned

- **Later** (nice to have): VR cockpit (Godot's Mobile and Forward+ renderers support multiview) and HOTAS (both not a priority,
  the maintainer, 2026-11-27), mod support, multiplayer. Keyboard + mouse flight was built in M5 (layout B); its cleanup is M13.5-T08.
- **Later, a feel feature** (M4-T32, Q51; planned as M13.5-T04, 2026-11-27): wing-level AI, where the wing picks targets and tactics a few times a second and its
  members steer, avoid and aim every tick (T32's option B, `docs/research/wing-level-ai.md`). It saves almost nothing in performance;
  it is built only if the maintainer judges that it makes the dogfights feel better (H), starting from "the wing picks targets" on
  `WingDirector`.
- **Later, a look feature** (maintainer, 2026-11-25; planned as M13.5-T03, 2026-11-27): engine plumes with a moving, cloud-like turbulence. A plume shader on
  today's cone and core (`ThrusterVisuals`, `assets/materials/thruster_plume.tres`): noise scrolling along the exhaust, brighter
  and denser at the nozzle, soft at the rim, fading at the tip, its speed and brightness from the throttle level, the noise
  phase from the per-entity hash so ships do not pulse together. Not a GLB: glTF holds meshes and keyframed animation, not
  shaders, so a baked cloud would loop and could not follow the throttle. The instanced plumes' one draw call per ship stays;
  fill rate measured on the GPU in a fleet fight (a cheaper far setting if needed); the look is the maintainer's (H).
- **Not planned** (deferred indefinitely): Xbox and other consoles, and Intel Macs. macOS (Apple Silicon) is in progress in M9 (2026-12-06): a development and play platform with a notarized DMG download (D9.9, Q13). Release builds are Linux x86_64,
  and Windows x86_64 from M9 (the maintainer, 2026-11-18; it was not planned before); from M9 the Linux release is also checked
  on Arch, CachyOS and Linux Mint (the maintainer, 2026-12-03).

## Rules that hold across milestones

- Gameplay never reads `Input`; ships consume `FlightCommand` + `CombatCommand`, written by the player or an AI.
- Pure logic stays in `RefCounted` classes with unit tests; nodes stay adapters.
- Every new subsystem registers its debug-console commands and state provider (architecture §6.4).
- Far positions are `UniversePos`; world objects live under `World` and survive rebases.
- Every asset (ships, stations, planets, asteroids, comets, interiors, skies) comes from `tools/procgen` code: no
  hand modelling, no AI 3D generators, no official or ripped franchise assets. Generated binaries stay out of git.
- Any new dependency is recorded in `docs/third-party.md` with a GPL-3.0-compatible license.

**Follow-up from M5-T40 (maintainer, 2026-11-12):** the texture detail setting (low = major seams only, high = show-like plating
with per-plate tone, hatches and ribs) applies to every ship, but only the nine civilian hulls have both texture sets. The Starfury,
the raider and every later hull (capitals, station, other races) need low and high sets built the same way, from show references,
when their surfaces are next worked on. **Done for the Starfury (with the allies' Starfuries, which share its asset) and the
raider in M7-T15 (2026-11-13);** the station's two sets came in M7-T24; the capitals and the other races' hulls are still open.

