# Architecture: vortex detail, ships in the funnel and who opens a jump point

Part of [World and long-term architecture](../world.md): §19.14 to §19.16. The jumpgate and the vortex itself (§19.10) are in [jumpgate-and-vortex.md](jumpgate-and-vortex.md).

### §19.14 Vortex detail by distance and mass arrivals (M6-T20)

- **Detail by distance** (`VortexLod`, `src/props/vortex_lod.gd`, pure). Six layers drop out as the mouth's projected radius in
  pixels falls, finest first, each fading over a band whose top is 1.5 times its bottom (no pop): finest hairs 240 to 160 px, fine
  hairs 120 to 80, broad hairs 54 to 36, patches and rim wisps 24 to 16, fine cloud octave 12 to 8, coarse cloud 6 to 4. That gives
  seven levels (0 everything, 6 the soft disc of the base colour with its band, rim fade and dark throat). A fading layer blends
  toward its mean so the tone does not shift, and a layer at weight 0 is not computed. Under 10 px the funnel uses a 24 x 10 mesh
  instead of 96 x 40 (back above 14 px). The centre flashes are not layers and keep their timing at every level.
- **Per instance.** Vortexes of one set of colours share one funnel material per direction and one flash material; growth, the
  base's view, swirl time and layer weights are instance uniforms (`vortex_state`, `vortex_lod_a`, `vortex_lod_b`). A closed vortex
  does not process. A pool lights its 3 nearest open points (`VortexLod.lit`) and starts at most 4 arrival sounds a second.
- **`JumpPointPool`.** Up to 100 points (`MAX_POINTS`), driven by one `_process`; opening fills the point's fit and timing in place
  (`VortexTiming.reset`); a free point comes from a cursor, else the oldest is taken back. Opening and drawing 100 points makes no
  node or object but a few sound playbacks. `open_for(..., share = false)` lets a caller that grouped its ships open one point per
  group. An open point never changes its size.
- **Battle arrivals** (`BattleArrivals`, pure, and `BenchRunner`). In `bench battle` and `bench typical` every ship comes out of a
  jump point. Ships of one side and one fight within 600 m share the group's first point; a capital opens its own, sized by cross-section.
  Waves bring whole fights (the player's first), 100 points a wave, each later wave a point's life plus 1.5 s (10 s) after the last,
  the points spread over 1 s. `battle 1000`: 353 points in 4 waves (100, 100, 100, 53; the last at 31 s), never more than 100 open.
  The warm-up stretches until the last wave is in (32 s). A battle of one wave places every ship at the start as before
  (`test_weapon_rows_battle` unchanged). `arrive=placed` places every ship at the start. The report gains `arrivals`, `engine_ticks`
  and `render`.
- **Measured.** GPU (RX 6950 XT, 1920x1080, `battle 1000`, headless gamescope, 60 fps cap so GPU time is the measure): chase view
  0.98 ms median with 100 points forming against 0.86 placed, 1.11 against 0.82 with 100 open; overview 0.82 against 0.69 and 0.93
  against 0.72; about one draw call per point in view; renderer VRAM 461 to 462 MB in all runs. Tick (headless): arriving median
  5.10 and 6.31 ms at battle 500 and 1 000, p99 6.87 and 8.48 (placed 4.61 and 5.74; 6.17 and 7.72). While the waves come in the
  engine tick p99 is 14.8 ms against 10.2 placed, and one tick's arrivals cost up to 4.8 ms.
- **Console.** `vortex lod <auto|0-6>` forces one level on every vortex, `vortex view [mouth radii]` holds the camera on a point;
  provider `vortex` gains `lod`, `radius_px`, `forced_lod`, `lit`.

### §19.15 Ships fly the vortex funnel (M6-T22)

- **The passage** (`VortexTransits`, one per World; rules in the pure `VortexTransit`, scaling in `TransitScale`, the record in
  `VortexPassage`). It serves any ship through any open point or gate, whoever opened it: `begin_arrival(body, vortex, exit_position,
  exit_velocity)` and `begin_departure(body, vortex, on_through)`. An arriving ship waits on the funnel's base through the opening
  flash, comes out of the black ring in its own white flash, shrunk, and bursts out to its place in the mouth, growing to exactly 1.0
  there (**The way out** below). A hull that jumps in reverse (`jump_facing.reverse`) comes out stern first, and bow first into a fight (Q228,
  `ArrivalFacing`): an enemy that can fight within 20 km, or a fleet or a comeback that comes to a fight. A departing ship is carried down the funnel and in to its axis, shrinking, and flashes and vanishes when its
  nose touches the base, in the middle of the black ring. The vortex is held open for each passage; a gate closes after its last ship is through.
- **To the middle** (`VortexTransit.drawn_in`, `VortexTransits._close_up`). Wherever in the mouth a ship goes in, and however it drifts, it is on the axis from 0.9 of its way down on
  and never past the wall on the way. Ships side by side are settled together every tick, each pair giving way half and half, so they close up round the middle with 1.15 times the
  room their hulls need. A ship flown in at its own pace goes no faster than those ahead of it in the same funnel. `test_vortex_center`.
- **The way out** (`JumpPassageRules`, `data/jump/passage.json`; gates and own points alike). A ship comes out of the ring at 300 m/s (more only for a hull kilometers long, which would not be clear before the drive gives out: `exit_mps`) and keeps that until its stern is out of the
  mouth, then passes into normal space, which takes the speed from it: down to 60 m/s over 4.5 s and 540 m, the most of it at once and ever less after (the cube of the time left:
  half is gone within a second, `leaving_velocity`, `slow_m`). Its passage ends there and its pilot has it back. The speed is the passage's own motion, not damping, and no engine has a part in it:
  while the passage brings a ship out (`VortexTransits.brings_out`) its flight step gets an empty command, whatever its pilot, its helm or the player asks for, so no drive, retro or thruster works, shows or
  sounds, no reaction mass goes, and the mains' glow on a gate's way out (`main_glow_floor`) ends at the mouth. `test_vortex_slowing`. All ships of one opening keep
  300 m/s until the longest of them is clear (`JumpVortex.run_out_m`), so ships in rows fly the same way one after the other and keep their distance. A fleet's warships slow to the speed
  their places ask for instead (`planned`), and its mouths lie that much further back (`FleetShare.out_m`). The opener's hold range is longer by the way out. `test_vortex_way_out`.
- **Not there yet** (`VortexCover`). Until its vortex lets it out of the ring, an arriving ship is out of play for everybody: sheltered in the core as a ship inside a station is (no radar, aim,
  hit or ram), no target to select, and it fires nothing, raises no beam and launches no craft itself, a pilot's trigger held down included. So it is for every ship, near and in the low-attention
  tier, by a point or a gate, one of a fleet that waits its turn too. An arrival too small on screen to fly its passage stands at its place, covered the same way until it would have come out.
- **Scale law** (`VortexTransit.scale_at`). The ship keeps its share of the funnel's width as it narrows, at most `MARGIN` (0.8) of it
  and never above 1; every ship reaches the ring's share of the mouth (0.24) at the base, and one too big for that shrinks further.
  The size used is the radius across the line of flight. In a ship-made point the funnel keeps T19's depth and the passage takes
  `MIN_TRANSIT_S` (2.5 s) to `MAX_TRANSIT_S` (6 s) instead, the ship's own speed held between them.
- **A capital fits whole** (`VortexHull`, `VortexShape`). The law above looks only at where the ship's middle is, and a long hull's stern then stood through the wall or
  behind the base. So a capital is no larger than what fits, bow to stern, into the funnel as it is drawn at that moment: `VortexShape` is the funnel's picture and its measure
  both, unfolding, open or folding; `VortexHull` is the hull's outline from its solid parts, turning sections swept round, read once a type. Coming out, it grows out of the base
  while the funnel unfolds round it, and is whole once its stern fits, at or a little past the mouth. Going in, it is sized for where the tick takes it (`VortexPassage.drawn_at`) and gone once it would touch the base at the ring's size. The
  funnel stays open until the stern is out. A small craft keeps the law above. `test_hulls_inside_the_funnel` measures every capital's drawn hull,
  in and out, by its own point and by the gate.
- **Normal, scaled, in transit** (`TransitScale`). The body is never scaled; its children and Jolt shapes are, and so are the hit
  volumes (`Damageable.set_hull_scale`), so the ship stays targetable and collides at its scaled size. Mass, inertia and zero damping
  are kept. Ships in one funnel do not collide with each other. Rebuilds are throttled (6 a tick, exactly 1 at the end).
- **Pilots and flashes.** An AI pilot is held for the passage (`AiPilotDriver.in_passage`) and decides afresh afterward. Ring flashes
  are one pooled multimesh of up to 256 (`transit_flash.gdshader`), a rendering-server instance placed in global coordinates every
  tick so the rebase guard holds. **One flash per ship** going or coming (M10-T159): the player's ship holds its flash at the
  peak until it is at the mouth rather than flashing again, which read as a pulse; a departing one's starts 0.25 s before the ring. A group
  held in hyperspace (a wing behind the player, a carrier's fighters) comes out together in the tick its point is due, each
  with its own flash at its own place on the ring. An arrival under 2 px on screen comes out in place with the flash (`VortexTransit.worth_flying`),
  which keeps a far battle wave as cheap as T20's.
- **The player's jump** (`JumpgateHost`, `GateJump`) is always an outside shot, whatever view was active: it follows the ship down
  the funnel to the ring's flash, fades to black, and on arrival watches the ship come out and grow, then hands the controls back.
- **Every path:** missions, encounters, the battle's waves, the gate's departures and the player's jump. Console `transit`, provider
  `transit` (`info.md`). Costs: `battle 1000` window tick median 5.94 ms, p99 7.81 against T20's 6.31 and 8.48.

### §19.16 Who may open a jump point (M6-T23)

- **The rule** (`JumpCapability`, pure; the maintainer, 2026-11-13): only a jump-capable ship opens a point. `ShipSpec` has
  `can_open_jump_point` (false for every designed hull: the Starfuries, the raider, the nine civilian ships) and `jump_hold_range_m`
  (0: twice the ship's length); a capital's comes from its catalogue entry. Any other ship arrives or
  leaves through a gate or through an open point a capable ship holds, of any side. `JumpPointPool.open_for` / `open_with` take the
  `opener` and refuse one that cannot (`refused`); a point with no opener is a debug tool's (`vortex open`, a fighter's
  `transit arrive point`) or a test's, held by nothing.
- **Size** (`VortexFit.for_ship`, Q332). The mouth is four times (`POINT_WIDTH`) as wide as the larger of the opener's width and height (never under 120 m, no upper limit),
  arriving and leaving; its length does not count. The funnel is 1.6 mouth radii deep, or as deep as the ship is long if that is
  more. It keeps that size from opening to close, whoever else goes through: a ship of a group whose place lies past the rim comes out just inside it, and a fleet gives each
  ship a lane that fits, or a point of another opener ([docs/missions/fleets.md](../../missions/fleets.md)). A hull beside the axis closes on it as it shrinks
  (`VortexHull.largest_closing`), so ships abreast stay abreast down the narrowing funnel.
  Across: Sharlin 7 808 m, Avioki 5 231, Primus 3 740, Vorchan II 3 139, Omega 2 478, Hyperion 1 362, strike carrier 897, White Star 517; the hull reaches a quarter to a third of the way to the
  rim. The funnel lies wholly ahead of a ship that leaves, so nobody beside it is caught (`test_own_jump_points`). In the funnel a capital's turning sections shrink with it (`CapitalRotor.shrink`) and their
  bodies are out of play: the hull's stands for the whole ship.
- **Time** (`VortexTiming`, `data/jump/vortex_look.json` `point`). Fully open, a ship's own point stays `hold_s` (20 s), or until
  the whole ship is through and `after_s` (8 s) more, whichever is longer; arriving, until its stern is out and 8 s more. The
  battle's arrival points keep their own 4 s (`BenchShips`), which its waves are paced by; so does a point with no opener.
- **The drive's limit** (`JumpRun`, `jump_hold_s`): the point a ship opens to leave by closes 20 to 30 s after it is open at the latest, by hull, or
  `after_s` behind its opener; the opener is thrown through in that time ([§22.29](../capital-ships/retreat.md)). A point a fleet shares has the same limit coming and going
  (`JumpVortex.limit_s`): `extend` never holds it longer. It waits for the fleet's ships (`passing` coming in, `fleet_until_s` leaving) and closes early behind the last.
- **Holding** (`JumpPointPool._physics_process`, its held points only, a hundred at most): a point holds while its opener is within
  `hold_range_m` of the mouth (the opener's position, or its tier row's; one that came out of it may be further off by its way on at 60 m/s, `JumpVortex.flown_on_m`). Out of range, destroyed, disabled (a hulk) or gone, it
  collapses at once (`JumpVortex.collapse`, `VortexTiming.collapse_now`: no fold, the closing flash at its peak) and every ship in
  its funnel, arriving or departing, is destroyed (`VortexTransits.kill_in`, `HitInfo.CAUSE_VORTEX_COLLAPSE`, no shooter, no kill
  credit). An opener gone through its own point holds it for the rest of its time (`JumpVortex.behind_opener_s`), then it collapses on
  whatever is still inside; while ships that followed it (a carrier's craft) are in its funnel it holds for them
  (`JumpVortex.craft_until_s`, `CarrierJumps`). An opener on its way down its own funnel is in range however deep the funnel. A craft whose time is up
  before the mouth is let off (`JumpVortex.let_off`): it keeps clear, and the close spares it. Gates are exempt: their vortex closes by its timing and waits for its ships (T22).
- **Shot down from outside** (Q224, Q347; `JumpCollapser`, `src/capital/jump_collapser.gd`, a child of `World` in every flight scene): the big Shadow
  hulls (`jump_collapser` in `capitals.json`: who, 9 km, 2 s, 30 s, 60 s, and the ball's speed, growth and size) fire a slow ball of energy into an
  enemy's way out. Four times a second each AI-flown hull that is fit and not told to hold its fire looks for a departure point an enemy holds,
  or a gate's vortex with an enemy `CLEARED`, none that a friend uses; one ball is spent on an opening, whoever fires it, and only if it can be
  there in time. `CollapseShot` runs its stages: it grows at the `collapse_ball` mark while the veins light up, waits until the funnel will be
  open as it arrives, flies in round the opener (`BallPath`), sinks down the throat, and the opening collapses.
  - **Recharge** (Q406, `recharge_s`, 60 s of the sim's time, a `JumpDrive` for each ship): from the moment the ball leaves it, hit or miss, a ship fires no
    other; one broken off as it grew costs nothing. `_look` passes over a ship that recharges, so another in range takes the shot, and no captain ever turns
    toward an opening for it. `fire_at` refuses with the seconds left; the ship flown has the HUD row COLLAPSER meanwhile (`CapitalStatus.collapser_row`), and a
    respawn makes it ready. The player fires it as a weapon mode ([§22.18](../capital-ships/flown-capital.md), `CollapserAim`). Console: `collapser info`, `collapser.recharges`.
  - The hit dooms the opening (`VortexTiming.doom`), and `JumpVortex.left_s` and `JumpRun.left_s` count down to it, so no fleet ship, friend or
    craft is sent in anymore. A computer ship on its way in whose drift, brakes and side thrust take it out of reach by then
    (`CollapseZone.can_get_clear`) is let go as one that comes too late is (`on_stay`), a capital held on its way out until it is over; any other goes on in.
  - From the hit to the collapse the funnel is seen to go, a picture only that no rule asks (`VortexRuin`, one per `JumpVortex`, `src/props/vortex_ruin.gd`;
    `VortexTiming.ruin`: 0 to 1 over the fuse, then on to 2 through the burst, `ruin.burst_s` in `vortex_look.json`). The walls buckle, char and tear, from the hit
    outward, into a fine net of golden threads (`vortex_wound_walls.gdshaderinc`: tight at the throat, wide at the mouth) along which small flashes run; the
    funnel keeps its size, and strains outward toward the end. At the collapse it bursts, in place of the closing flash: a flash deep in the throat
    blows the net out and forward to two or three times the mouth's radius, with a shock ring from the rim and burning shreds (`vortex_blast.gdshader`, one mesh placed in
    its vertex shader), and nothing comes back. A gate's burst goes out between its struts. Both shaders work in shares of the mouth's half axes
    (`vortex_wound.gdshaderinc`), so a gate's oval works as any round point does, from two values a frame; an opening nothing hit skips all of it, and one
    that closes or loses its opener keeps its own look. The torn funnel draws its far side, then its near one, and writes no depth
    (`VortexParts.torn_material`). The ball gets smaller on its way down a small point. The blast's node is there from the hit to the end of the burst only, hidden under a mouth 4 px in radius; the
    point's light flickers gold, then peaks pink. A sound for the burst belongs where `VortexRuin` sets `_flew`.
  - The collapse destroys whoever's ship is in the funnel, has a part of its hull in it, or has its middle within a mouth radius (`CollapseZone.catches`),
    by `Damageable.kill`, and sets its speed outward from the mouth just before, which its pieces take over. One already through lives.
  - A gate's vortex goes the same way; the gate stays, shut from the hit until 30 s after the collapse (`Jumpgate.is_shut`, `out_until_s`): it opens
    for nobody, its line waits (`GateTraffic`), and only a ship that could not stop short goes on in (`goes_on`). The player on the run-in gets the
    controls back (`GatePlayerLine.why_off`); one who is through already comes back out all the same.
  - The HUD: `JUMP POINT COLLAPSING, BREAK OFF` within three mouth radii of it or on the way in (`VortexHazard.warning`); `GATE: CLOSED, OPEN IN n S` with that
    gate targeted. Console: `collapser`.
- **Raids and missions, by data.** A mission spawn says `arrival: "jump"` with `via: "carrier"` or `via: "gate"` (`arrival: "gate"`
  is the same as `via: "gate"`; a `jump` with no `via` is only for a capable ship, else an error), and optionally
  `carrier: {"class", "then"}`. An encounter pools file has `via: {"raid": "carrier" | "gate"}` and `carrier`; its `gate` share still
  sends raids through the gate while the player is within 25 km of it. `CarrierJumps` (one per World, the carriers pooled at load,
  D22: 3 for a mission, 3 for the encounters) brings a carrier (the raiders' strike carrier) out of its own point where the raid
  comes in; fighters of one side arriving within 2 km in that second come out of the same point, each midway between its hull and
  the rim. Once they are out the carrier waits 2 s, leaves its arrival point to its time, opens a departure point where its hull says (a
  stand-in: 3 s of its 20 m/s ahead of its bow) and leaves through it by the jump run (or stays, `then: "stay"`), back to the pool at the ring. Its guns are silent; it can be shot. A
  departing AI ship with no gate (`MissionStage.depart`, `MissionArrivals.depart`) routes to the nearest departure point a capable ship holds
  (`CarrierJumps.send_through_point`).
- **The battle** (`BattleArrivals`, `BenchRunner`): units and waves as T20 (the same 353 units in 4 waves at `battle 1000`); each
  fighter group then rides the nearest capital point of its side in its wave within 6 km (its own fight's capitals) that has room
  (one group per capital) and comes in with that capital, at its point's mouth; any other group comes through the battle's own
  jumpgate (`BENCH GATE`, 14 km below the first fight, beyond the tier's reach from the player, facing up, made for the run and
  freed after), on a spiral across its mouth at its 200 m/s, 4 a tick (`Jumpgate.arrivals_per_tick`; 0, all asked at once, elsewhere).
  Only capitals open points: `battle 1000` 150 points (46 open at most), 138 groups (713 fighters) through capital points, 65
  groups (137 fighters) through the gate. A later wave's capitals open two to a tick, evenly over its second
  (`CAPITALS_PER_SLOT`), and once the battle runs their riders come out 8 a tick in the ticks between (`RIDERS_PER_TICK`), inside
  their point's opening flash. The warm-up waits `ARRIVAL_SETTLE_S` (14.5 s, the gate's lead-in included) past the last wave.
  Measured (after T23's follow-up): window tick median 4.55 and 5.76 ms at 500 and 1 000, p99 7.20 and 7.80; engine tick while
  the waves come in p99 14.4 to 15.1 ms (T22 14.9).
- **The drive's charge** (M8-T08, D83; `JumpDrive`, pure; shares in `data/jump/passage.json`). Opening a point takes 60 % of its opener's charge at once; holding it drains the
  rest evenly until the drive can hold it no longer (`JumpRun.hold_most_s`). It recharges only once the point has closed (`JumpVortex.drive`), from what is left, so a point closed
  early costs less time. It opens no other until it is full: `JumpPointPool.open_for` / `open_with` refuse it until then
  (`refused_charging`). The recharge per class, from empty to full, is data (`data/capitals/capitals.json`, `CapitalData.jump_recharge_s`: cruiser
  60 s, destroyer 90 s, carrier and dreadnought 120 s, the raiders' strike carrier 240 s, the longest). A jumpgate is no pool's point and needs
  no drive: a ship leaves through it whatever its drive's state. A pooled carrier comes into a raid charged (the jump in is
  the one that drains it); one with no cradles holds its course once its fighters are out, its
  arrival point let go to close by its timing, and opens its point out when the drive is ready.
- **Console.** `vortex collapse` (destroys the newest held point's opener), `transit carrier [-] [-] [none|follow]`; provider `vortex`
  gains `opener`, `hold_range_m`, `opener_distance_m`, `held`, `collapses`, `collapse_kills`, `last_collapse`; provider `carriers`.
