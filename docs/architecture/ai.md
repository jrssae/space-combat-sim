# Architecture: AI and wingmen

## 16. AI pilots and wingmen (M3)

What M3 adds to §1-§15 (tasks in `docs/milestones/m3-ai-pilots-and-wingmen.md`). Every earlier rule still holds; task ids
below are M3 tasks.

### §16.1 Decisions

| # | Decision | Rationale (short) |
|---|---|---|
| D30 | Factions come from `data/factions.json` (ids, names, symmetric relation pairs, a default). `Factions.relation` / `is_hostile` keep their signatures; the table is loaded lazily and can be swapped for tests and the console | M2's fixed rule was the seam (D25); callers do not change, and M10's factions are data |
| D30a | A faction profile may carry `transponder` (M10-T02): the faction its ships broadcast until each one's first hostile act (a shot at, or a hit on, the player or a ship of that faction or its friends). `Targetable.transponder` holds it per ship, and `SimCore.set_disguise` gives it to the native core, whose row flags carry the broadcast faction index above bit 8 (`rows::seen_ix`). Everything that perceives a ship (the brains' contacts and relations, the nearest-hostile pick (a far capital's guns, beams and missiles too), the radar, the player's target list and HUD, `ContactScan`) reads the broadcast faction, except the ship's own faction, which sees it as it is; hits, friendly fire, mines and grids use the true faction. `Targetable.reveal` (from `Transponder.note_shot` / `note_hit`, or the console's `transponder`) ends the disguise for that ship's life; a pool acquire starts it again | The renegades are scary because they cannot be told from Earth Alliance ships at range; the close-range tells stay (the red X's; a capital's engine bells turn red once it is found out) |
| D31 | Friendly fire is `settings.friendly_fire` (default off, maintainer Q2; on since M7-T47, the maintainer's wish). AI ships always check their fire lane for friends before firing | The forgiving default suits wingmen crossing the player's line; the check keeps AI behaviour right with the setting on |
| D32 | Ram damage from the ship's own velocity change: `hull_max × clamp((Δv - safe) / (lethal - safe))²` (Δv per ship; a 30 m/s head-on between equals is about 15 m/s each). Jolt contacts give Δv at ordinary speeds; at tunnelling speeds and for props without bodies, a swept test of each hit volume against each of the other's (exact for boxes and capsules) finds the hit, with the momentum split for both sides (fatal once that Δv reaches lethal) | Physical (the lighter ship suffers more), tunable per `ShipSpec`. At tunnelling speed (and always for props), hit volumes that overlap by 0.3 m or more always ram and a pass 0.3 m clear never does; below it, and for a shallower clip between two ships, Jolt's contacts decide |
| D33 | Collision avoidance is a filter in `AiPilotDriver` on every brain's desired velocity (closest-approach maths against `Perception.contacts`), not a behaviour | Every AI ship avoids collisions whatever it is doing. The native brains carry the filter; the driver runs it for a brain that thinks in GDScript (`IdleBrain`) |
| D34 | `AiPilot extends PilotBrain`: scored behaviours (attack, evade, formation, follow path, guard, retreat, idle) × `AiProfile` weights, with stickiness, a minimum dwell and an emergency margin. Orders and wings gate scores through `AiContext` | Utility selection (§14.7) without a behaviour tree; profiles give allies, raiders and the instructor different characters from one brain |
| D35 | `chunks[]` for `starfury_aurora` (the cabin and four arms). Allies fly the Starfury's numbers and hull with no cockpit (`starfury_ally`); M3 gave allies and debris a coarser point-cloud level, which M4-T31 retired with that renderer: every Starfury draws the one shared textured mesh | One shared mesh and material per asset instances every copy, so allies cost a draw each, not a coarser asset |
| D36 | Wings: the player leads `ALPHA` (finger-four). Orders (attack my target, form on me, engage at will, cover me) arrive as `UiCommand` edges from keys 1-4 (keyboard-only actions) or the console, and go to brains through `WingDirector`, never through `Input` | Maintainer Q1; the pad has no free button and the M5 comms panel will add a pad route on the same `WingDirector` API |
| D37 | The instructor is an `AiPilot` with the `instructor` profile, a `Route` (paced to the player) and demo `Manoeuvre`s, invulnerable via its scenario spawn | The M8 tour and control checks reuse it unchanged; manoeuvres are closed loops on measured state, so the tutorial can compare the player against the same goals |
| D38 | Keyboard layout B: every flight key is under the left hand (pods by position on Q/W/E and A/S/D), the mouse flies pitch and yaw, no keyboard pitch/yaw | Maintainer Q9: the right hand is on the mouse |
| D39 | Broadcasts (M3-T17, Q21): `Targetable.broadcast_range_m` lets a contact be heard beyond the sensors. Targeting and the radar use it directly; the AI hears the same broadcasts at the same ranges (any faction) as a list of its own (the rows with a reach beyond the near range). `ContactScan` (5 km) stays the near list for avoidance, the fire lane and threats. Behaviours do not chase far contacts on their own: a pilot **objective** (`AiContext.objective_name`, `ai <name> objective <target|none>`, a spawn's `objective`) makes the attack transit to it and attack it once inside 5 km, as a fallback while no hostile in sight may be attacked (M3-T10); the player broadcasts like an ally (100 km) and wave raiders take the player as their objective | Missions (M5) send raiders at a buoy or the station from beyond sensor range; one registry, no second sweep over every body, so AC13's budget holds |
| D40 | Hit reaction, guard, wings in scenarios (M3-T10, Q11): a fresh bolt hit hands control to evade at once for one full jink (`Brain::select`, `EvadeState::locked`). A guard post gates the attack through the native `may_attack` (hostiles inside the radius or after the guarded ship) and the guard behaviour keeps station. Scenarios declare `wings[]` and spawns name a `wing`; an AI-led wing hands the lead to its next member; its ships rally on an engaged wingmate (the rally behaviour). The standard run (`AttackBrainState`) caps the speed it seeks (`RaiderTactics.max_speed_mps`: the higher of it and the target's speed, plus the closure and, while it circles, `circle_mps`) | Ships under fire behave like pilots; raider groups and wings come from data; AI-versus-AI fights stay at fighting speed and together while a chaser still outruns any target |
| D42 | Slashing pass (M3-T18, Q19): each attack run is, by a seeded roll, `SlashState` (an offset firing pass, a turn and burn, a chase at 500 m) or `AttackBrainState`'s standard run ("The gun run", below), rolled again every four courses; rookies always slash, higher skill less often (`AiTemperament.slash_chance`), the most aggressive pass at 100 m instead of 200 m; evade weighs threats from ships other than the attack's target by skill (`awareness`); `AiProfile.slashing` opts out; the nose tracks the lead with its turn rate fed forward (`PilotSteering.face_tracking`) | Better pilots keep their guns on the target; since Q734 the standard run does so too (both about 55 s of 60 in the fire gate against a drone) |
| D43 | Retired by M4-T31. M3-T19 gave every ship a chain of point-cloud levels picked by projected size; the textured meshes take the importer's levels of detail instead, and `LodSwitcher` keeps only the far dot (§14.4, §17.10) | The renderer that needed hand-built levels is gone |
| D44 | Retired by M4-T31. M3-T20 sized the old renderer's sort buffers from a visible budget; meshes need no sort buffers (the VRAM they held, about 1.2 GB, is free again) | The renderer that needed the budget is gone |
| D45 | Retired by M4-T31. M3-T24 gave the player's Starfury a finer point-cloud level for close range; its textured mesh (a 4 096 px normal map, M4-T30b) is the close-range look now | The renderer that needed it is gone |
| D41 | Skill and aggressiveness (M3-T13, Q12): `AiTemperament` scales a copy of the pilot's `AiProfile` (weights, retreat threshold, aim error, miss gate, engage and circling ranges) and sets the reaction time, jink quality, passivity and the reckless ram; `regular` + `balanced` leave a profile as tuned. `BehaviourRam` commits a reckless, badly hurt, mostly alone ship to a collision course with avoidance off for its target only | Civilian, raider and military AI feel different from one brain and one set of behaviours; numbers stay data |

M10's design for the factions (D12.3), moved from the milestone file on 2026-12-14 (T127):

### D12.3 Factions as data

- **Raiders steal, they do not destroy** (Q464, Q465; `prey.rs`, the `capital_brain.raiders` numbers in `data/capitals/capitals.json`). A raider's attack asks three things, near and far alike:
  who shot at it within `shot_at_s` (5 s; a shot that passes close counts, `kernels/contact.rs::incoming_from`; the time does not run while it dodges) is its target first, a warship too, and when that is a civilian it aims at the gun that bears on it;
  else a civilian craft that can still move is its target, and it aims at the engines; a ship that cannot move is passed over until it shoots or gets under way.
  No limit on attackers per target exists: a whole raid goes for one ship. A raider knows where the ship is it was sent at (its `objective`), at any range and one that keeps silent (a Minbari hull) too (`Tick::far_named`).
  Once that ship is stopped nobody drifts off: while its guns shoot at any raider the whole raid may silence them (`Field::raid_foes`, marked by the job before each pass from the raiders' last thinks), a fighter near by coming first by distance as ever,
  and a raider with nothing to shoot at circles it, 800 m (`open_m`) off its skin, each on a ring of its own tilt (`idle.rs::circle`, state `circle`), and meets whoever comes within its reach. When free flight counts the ship as lost the raid lets go of it (`EncounterWatch`). How it flies on a civilian is
  [the capital brain's page](capital-ships/brain.md) "Raiders' runs", what stops a small craft and what a stopped ship counts as [the civilians' page](world/civilians-and-encounters.md) "Stopped ships".
- `data/factions.json` grows to `earth_alliance`, `renegades`, `raiders`, `narn`, `centauri`, `minbari`, `drazi`,
  `brakiri`, `vree`, `isa`, `shadows`, `vorlons`, `drakh` and `neutral`, with Q12's relations; scenarios override them.
- Renegades fly EA hulls with their own marking (a livery layer, as M4-T30b's wing liveries), chosen at spawn.
- A faction names its style, its fighters, its weapon kinds and its mine kind; hulls read them from data, not code.
- A faction that `hunts` (the Shadows, the Drakh) is hostile to every other it has no listed relation with, `neutral` too; navigation marks are nobody's enemy: theirs is `Factions.NAVIGATION`, which the file does not list.

### §16.2 Layout additions

```
data/factions.json                       faction ids, names, relation pairs, default (T02)
src/combat/faction_table.gd              RefCounted, pure: parsed factions.json; relation lookup (T02)
src/combat/ram_math.gd, ram_resolver.gd  severity maths and the rams to apply (`head_on`); Node: contacts + swept rams -> Damageable (T04)
src/ai/contact.gd, contact_scan.gd       per-tick contact list shared by every driver (T05)
src/ai/avoidance_math.gd                 pure: closest-approach dodge (T05); the friendly-in-lane check is native, its reference `tests/fixtures/fire_lane.gd`
src/ai/ai_pilot.gd, ai_context.gd, ai_behaviour.gd, ai_profile.gd        utility brain (T06); `ai_pilot.gd` extends `ai_pilot_slot.gd` (the native slot and boundary), encoders in `pilot_wire.gd`
src/ai/behaviour_{attack,evade,guard,follow_path}.gd   what the game reads or sets of a native behaviour (T06, T09, T10); the others are a bare `AiBehaviour` with their id
src/ai/wing.gd, formation.gd             wing state and slot offsets (T07)
src/ai/ai_temperament.gd, behaviour_ram.gd   skill and aggression; last-ditch ram (T13)
src/rendering/lod_switcher{,_math}.gd    level of detail by size on screen (T19; since M4-T31 only the far dot)
src/combat/fx_specs.gd, fx_pool.gd       pure effect numbers; fixed GPUParticles3D pools, one per effect (T23)
assets/fx/*.tres                         the effects' process materials and draw meshes (T23)
src/rendering/{light_rig,light_picker,light_emitter}.gd   the 8 lights and who fills them (T21; the rig renamed in M4-T31)
assets/ai/civilian.tres                  never attacks, flees within 3 km (T13), never jinks, brakes when idle (M7-T55)
src/ai/route.gd, manoeuvre.gd, manoeuvres.gd   instructor route and demo moves (T09)
src/game/wing_director.gd                Node (Combat, priority 290): wings, orders, acknowledgements, replenish (T07, T08); the console, briefing, flights, replenish and hull fit are in `wing_console.gd`, `wing_briefing.gd`, `wing_flights.gd`, `wing_replenish.gd` and `wing_fit.gd`
assets/ai/{ally_starfury,raider,instructor}.tres, starfury_tactics.tres, shadow_tactics.tres
assets/ships/starfury_ally.tres          the Starfury's numbers, no cockpit (T08)
data/scenarios/{instructor_route,dogfight}.json   (dogfight: wings ALPHA, RED, BLUE; T10)
data/star_systems.json, src/environment/star_catalog.gd, star_color.gd   a system's star and its colour, by `system_id` (T25, Q30)
src/ai/ai_console.gd, src/combat/faction_console.gd   the console sides of the AI drivers and the factions (T06, T02)
src/combat/kill_credit.gd                the player's kills and assists (T16)
native/src/ram_contacts.rs, ram_sweep.rs, src/combat/convex_sweep.gd   ram bookkeeping (ScsRamTracker); exact swept hull test at tunnelling speed (ScsRamSweep) and its volumes (T04)
src/combat/breakup_plan.gd, staged_wreck.gd  pure: which part leaves when; the wreck that holds the rest until then (T28)
src/rendering/post_effects.gd, lens_flare_*.gd, motion_blur_*.gd   the compositor effects (T25)
src/ship/running_lights.gd, nav_lights.gd    the markers, from generated `nav_lights` hardpoints (T27)
src/hud/hud_surface.gd, hud_painter.gd, cockpit_screens.gd   one drawing code for the 2D layer and the console screens (T29)
tools/procgen/parts/cockpit.py           the Starfury's interior and its `screens` hardpoints (T29)
scripts/capture_m3.sh, measure_m3.sh, measure_fight{,_node}.gd, measure_held_brain.gd   the capture set; AC19's fight and 100 ships measured on the GPU (T12)
tests/integration/test_m3_run.gd         the whole sandbox in one build; the dogfight's AI time and resolver budget (T12)
```

### §16.3 Tick order (changes to §15.3)

Superseded for M4 and later by §17.13 (see the note under §15.3).

1. `AiPilotDriver`s (-10): `ContactScan` (first driver of the tick builds it), `Perception`, brain, avoidance filter,
   `Combatant.apply_commands`.
2. Console, `Main` (0), the World's automatic rebase (0, M3-T14), ships, projectiles as before. `Main` passes order edges
   from `UiCommand` to the `WingDirector`.
3. `TargetingController`s (100), `HitResolver` (200), `RamResolver` (210): contacts reported by Jolt since its last run
   and swept rams; destruction in the same tick (§15.7).
4. `WingDirector` (290): orders, acknowledgements, leader changes; `WaveDirector` (300): waves; on `wave_started` it calls
   `WingDirector.replenish()` (allies for the player wing's empty slots, 1 500 m behind the player, T08).
5. Jolt steps the bodies (and reports the contacts the `RamResolver` reads next tick).

### §16.4 Console and settings (additions to §6.4 and §15.13)

| Provider | Owner (task) | Keys |
|---|---|---|
| `factions` | Factions (T02) | `ids`, `relations`, `friendly_fire` |
| `ram` | RamResolver (T04) | `events`, `last`, `resolve_us` |
| `ai` | AI drivers (T06) | `ships`, `by_behaviour`, `think_us` |
| `allies` | ShipPool (T08) | `pool_size`, `free`, `alive`, `list`, `selected_brain` |
| `wing` | WingDirector (T07) | `name`, `order`, `formation`, `members`, `last_ack` |
| `route` | instructor (T09) | `index`, `count`, `lag_m`, `state`, `demo` |

Commands: `relation <a> <b> [friendly|neutral|hostile]` / `relation reset`; `wing order <attack|form|engage|cover>`;
`wing formation <finger_four|wedge|line_abreast>`; `wing replenish`; `spawn ally [idle|ai] [distance_m] [yaw_deg] [pitch_deg]`; `kill allies`; `ai <name>`;
`ai <name> objective <target|none>` (M3-T17: an `AiPilot` flies to the named target from any broadcast range and attacks it);
`ai <name> skill <rookie|regular|veteran|ace|0-1>`, `ai <name> aggression <passive|cautious|balanced|aggressive|reckless|0-1>`,
`spawn raider|ally ai ... skill=<...> aggression=<...>` (M3-T13);
`scenario [free_flight|combat_sandbox|instructor_route|dogfight]`. Settings: `friendly_fire` (bool, false; true since M7-T47), `ram_damage`
(bool, true). Provider `render` gains `gpu_ms` (M3-T20).
M3-T27: command `running_lights [on|off]`, key
`ship.running_lights`, `spawn ... lights=on|off`, and settings `cabin_glow_level` (0-2, 0.3),
`cabin_glow_view_m` (1-2000, 150), `running_light_min_px` (0.5-12, 1; 3 before M4-T28). `raiders.list` and `allies.list` mark a ship flying dark.
M3-T21: provider `lights` (`picked`, `candidates`, `active`, `cost_us`). M3-T25: commands `flare [on|off]` and
`blur [on|off]`, provider `post`, settings `lens_flare` (bool, true), `motion_blur` (bool, false; true since M7-T47), `motion_blur_strength` (0.5). M3-T29: provider `screens` (`shown`, `powered`, `paints`, `lamps`),
`hud.window_items`. M4-T31 removed the M3 renderer's commands (`lod`, `fallback`, `relight`), its settings and the `lod` provider;
`render` is `RenderStatus`'s (§6.4). M3-T12: command `look <yaw> [pitch]` / `look off` holds the view off the nose from the console, for captures and for looking back at a formation.

### §16.5 Particles (M3-T23)

Hull hits, rams, explosions and debris throw sparks and glowing bits from `GPUParticles3D` (D8).
`FxPool` (`World/Fx`) holds a fixed set of one-shot emitters per effect (`FxSpecs`: `hit` 12, `ram` 6, `explosion_sparks` 4,
`explosion_fragments` 4, `explosion_gas` 4, `debris` 16, and the sprays below), built once in `_ready` and restarted for each burst, so
the particle node count never changes. `HitResolver`, `RamResolver`, `ExplosionPool` (through `DestructionDirector`) and `DebrisPool` hold a reference
(`fx`, set by `Main`) and call `FxPool.burst(effect, position, direction, velocity, duration)` in the physics tick.

- **Explosions** (`ExplosionPool.Look`, M10-T299). Beside its gas every one throws, by its look:
  - `BATTLE`, every blast in play (a ship's, a shuttle's, a buoy's, a mine's, a warhead's, a break-up's, a station's): short ragged streaks
    that stay close round the fireball, every way, and a soft pink glow (a third multimesh of the pool). No long sparks, no embers.
  - `CUTSCENE`: `explosion_sparks`, `explosion_fragments`, the dense spray, and the torn scraps, which leave a hull along the way out at the blast.
    Asked for by hull in `breakup.cutscene` (`data/capitals/capitals.json`), or for one capital by a mission: `capitals[].cutscene_death` or
    `m.set_cutscene_death`. `CapitalBreakup.look_of` answers for both.
  - `FIRE`, the small fires on a wreck: `explosion_sparks` and `explosion_fragments`.
  - The reduced explosion throws the gas only.
- **By size.** `burst_small`, `_medium`, and `_large` (16, 12, 12 emitters) and `spray_small`, `_medium`, and `_large` (8, 8, 12; `spray_scraps`
  16) take over at a blast radius of 25 and 60 m. `burst`'s `size` is that radius: speeds and bits are in blast radii. `share` is how many of the
  bits it throws, more for a larger blast.
- **Bolts on a hull** (M10-T300). Every bolt throws `strike_light` (32 emitters) or `strike_heavy` (16) along the skin's own way out
  (`ScsSimCore.surface_normal`, or `HitShape.normal_at` for a hull with no surface), in its color, cooling. Its reach follows the damage
  (`FxSpecs.hit_reach_m`), or is the weapon's own, `WeaponSpec.spray_reach_m` in m. `WeaponSpec.plasma` throws farther, hotter, and always the full
  burst. The bits go with the skin they left: the ship's flight and turn, and a rotating section's turn on top, near and in the low-attention
  tier (`HitResolver._skin_velocity`). One whose reach is under a pixel on the picture is not thrown, so a far battle leaves the emitters to
  the hits near by. A beam keeps the `hit` sparks. A warhead throws its blast's streaks only.
- **Newtonian.** The process materials (`assets/fx/fx_*.tres`) have zero gravity and zero damping (the damping guard test checks
  them). A burst inherits its source's velocity by flying its emitter at that velocity; the particles live in the emitter's frame
  (`local_coords`), so they go where it goes. The explosion's old 0.8-1.6 damping on its sparks is gone with that.
- **Rebase.** Every emitter is `top_level` and in `world_shiftable`, so `WorldFrame.rebase` shifts its transform (the emitters'
  transforms are shifted, there is no anchor node). A burst asked for in the tick is placed at once and only started in
  `_process`, so a rebase between the two shifts it as well.
- **Hot path.** `burst` allocates nothing and does no tree lookup: parallel packed arrays hold the state, the setting is cached from
  `Settings.changed`, and the return value is an int handle (slot plus generation) for `stop`. With every emitter of an effect busy
  the oldest is restarted (a fresh hit matters more than a fading one); effects never grow the pool.
- **Density.** `settings.particle_density` (0-1) sets `amount_ratio`; at 0 `burst` returns 0 before it claims anything and the pool's
  `_process` stays off (it is on only while an emitter is busy).
- **Aim.** A beam hit's sparks leave along the beam mirrored about the hull's surface (taken as radial from the hull's centre); a ram's
  along the contact normal in a wide cone; explosions in every direction, but a cutscene's at a hull.
- **Vents.** Each debris chunk vents for 2-4 s (`FxSpecs.debris_duration_s`, from the break-up's seed); `DebrisChunk` stops its vent
  when it parks, finishes or leaves the tree, so no emitter is left venting where a chunk was.
- Meshes are additive (the scraps premultiplied), unshaded, transparent, so the hull depth proxies hide them behind hulls like the plumes.

Console: provider `fx` (`emitters`, `busy`, `bursts`, `reused`, `density`); command `fxburst [hit|ram|explosion_sparks|
explosion_fragments|explosion_gas|debris|...]` throws one burst 40 m in front of the camera. Setting: `particle_density` (float 0-1, 1).

### §16.6 As built (M3 deviations from §16.1-§16.5)

Details per task are in the as-built notes of `docs/milestones/m3-ai-pilots-and-wingmen.md`. The ones that change the design above:

- **Renderer.** M3 forked its hull renderer (Q25, Q32) for a visible budget and per-instance lights; M4-T31 removed that renderer
  and the fork with it (§17.20).
- **Who slashes.** The plan had veterans and aces only. As built every pilot does, on a seeded share of attack runs, a rookie on all of them (D42, T18, the maintainer's call). The balance this leaves is AC12's, below.
- **AC12's balance.** The dogfight ends within 6 sim minutes in at least four of five seeds (Q651); `test_dogfight` asserts it. `test_m3_sandbox` still goes pending, not failed, when the wing loses a wave.
- **Break-up.** A Starfury does not burst into its five chunks in one tick: the part hit last leaves first and the rest follow over about a second (T28, Q28). Raiders and buoys burst as before.
- **Cockpit HUD.** In the cockpit camera the instruments are on three `SubViewport` screens built into the console (T29, Q29), for the player's ship only; the window keeps the aiming marks. The chase camera keeps the 2D HUD. Both draw through `HudPainter`.
- **Lights the player can't see.** A dark ship (Q27) is dark to the eye only: radar and AI contact lists never use lights.
- **Star.** A system's star is data; the flare and the key light take its colour, and the flare is a lens effect only, with no veil or god rays (Q30, Q31).
- **What runs on what.** The one number that limits scale is on the CPU: 100 ships miss 60 fps because of `TargetingController` (as T20 measured it, before the visual pass), not the renderer (M3-T20; `docs/roadmap.md`, M4).

### §21.2 Flights of three and the hold-fire orders (D85, T19)

```
data/wings/flights.json          a flight's size, the cohesion and rejoin distances, the spacing of a squadron's flight leads
src/ai/flight_rules.gd           FlightRules (pure): the file's numbers, `split` (which flight and place the nth fighter takes),
                                 `first_number` (1, 4, 7, 10)
src/ai/wing.gd                   + flight (0: not a flight; 1, 2, ...), first_number (the lead's callsign number), two order phrases
src/game/wing_director.gd        + command_flight, flights_of, flight_strength, next_flight_place, place_callsign, take_place,
                                 drop_empty_flights, squadron_lead; refresh briefs a flight's pilots; `wing.flights`
src/ai/ai_context.gd             + Order.FORM_HOLD_FIRE, HOLD_POSITION (`form_hold`, `hold`); cover, cohesion_m, rejoined_m, strayed
native/src/brain_behaviours.rs   the same in the brains: ORDER_FORM_HOLD_FIRE, ORDER_HOLD_POSITION, Context.cover / cohesion_m /
                                 rejoined_m / strayed, ATTACK_W_COVER, ATTACK_W_GROUP, FormationState::shot and its hold
native/src/brain.rs              + ScsBrains.set_flight
```

- **A squadron of flights is several wings of one name.** `Wing.flight` numbers them from 1 and `Wing.first_number` carries the
  callsigns on (the second flight of ALPHA is ALPHA 4, 5 and 6), so everything that works on a wing (slots, `close_gaps`, the lead
  handed to the lowest slot, away members, home docks, rosters, replenish) works on a flight unchanged, and a loss in one flight
  moves nobody in another. `WingDirector.next_flight_place` gives the next newcomer its place: the first flight without a living
  lead (slot 0), then its empty slots, then a new flight; `take_place` puts the ship there and `place_callsign` names it.
- **The player's flight.** A scenario's `wings[].flight: true` on the wing the player leads (`WingDirector.command_flight`) keeps
  that wing at a flight's two slots. The wing orders, the comms menu, DOCK, the roster and the replenish all work on
  `player_wing()`, so they reach those two only. Further members of the scenario's wing, and the ships `launch wing` sends for
  it (nine: twelve less the player's three), fly as flights from 2 on, engaging at will whatever the player orders. Without the
  key a wing the player leads is as before (Alpha grown to eleven slots, M7-T58).
- **A station's own wings** launch as four flights of three (`LaunchDirector.launch_wing`), where they were one wing of twelve.
  A scenario's AI wing declared `flight` is split the same way as its ships join (it names no leader: each flight's first ship
  leads it). A launch is capped at the places not flown (`flight_strength`).
- **Briefing (`WingDirector.refresh`).** The wingmen of an AI-led flight get `cover` and the data's `cohesion_m` and
  `rejoined_m`; its lead gets `cover` alone. The lead of a squadron's later flight also holds a slot on the squadron's lead (the
  lead of its first AI-led flight with a living lead): the wing's shape at `lead_spacing` times its spacing, so with nothing to
  fight a squadron forms up as vics of three behind the first; with a hostile in sight its order (engage at will) takes it
  into the fight. The player's own wingmen get neither: they follow the orders.
- **In the brains (native, mirrored in the GDScript reference; §17.13).** A think is still a pure function of the frozen rows
  and the pilot's own state, so one thread equals six and the threaded step its delayed reference.
  - **Cover.** With `cover`, the attack's target value adds `ATTACK_W_COVER` (1.0, as much as the raid's answer rule) for a
    hostile that has a flight-mate selected (`rows.target_ids` among `wing_ids`), so whoever attacks one of the flight outranks
    every other target; a wingman (a `cohesion_m` above 0) also adds `ATTACK_W_GROUP` (0.5) for its lead's target, so with
    nobody under attack the three fight one enemy.
  - **Cohesion.** A wingman farther than `cohesion_m` from its lead (its row, or the wing's link while it is out of sight) has
    `strayed` until it is back within `rejoined_m`: `may_attack` and `has_attackable` say no, so the attack scores nothing,
    the formation behaviour takes over and flies it back to its slot. An evasion is still allowed.
  - **Shooting from the slot.** In the formation behaviour, within 150 m of its slot (where the nose is the leader's and
    every thruster keeps the slot), a pilot that attacks at all turns its nose on the nearest hostile ship inside its guns'
    range and within 40 degrees of the leader's nose, leads it as an attack does, and holds the trigger on the attack's own
    gate (the lead inside the cone, no friend in the fire lane); its targeting computer shows that hostile. Before T19 no rule
    let a ship in formation fire: FORM ON ME gated every attack and the formation behaviour never pulled the trigger. A
    passive pilot does not shoot from its slot, a big hull is left to an attack run on its mounts, and avoidance still
    filters the wish.
  - **The gun run (Q734).** Every attack on a ship, a hull or a capital uses `AttackBrainState`: it closes firing and, once in gun
    range with less than `circle_far_m` to the skin, circles: each ship on its own side (a seeded first course; of four around a
    capital, the one its guns cover least), sliding at up to `circle_mps` between `circle_near_m` and `circle_far_m` off, its nose
    on the lead. After about `course_s` it turns to a new course and a new distance; skill sets how far it turns and how often
    (`Weave`). Around a capital, a station or an armed hauler it
    darts between short bursts ([brain.md](capital-ships/brain.md), "Fighters' runs"). It never flies off to come round again; only a jink, a retreat or a lost target ends it. Both ranges end
    within the weapon's reach (`PilotWire.CIRCLE_REACH`). Measured by `tests/integration/test_attack_keeps_up.gd`.
  - **Weapons free under FORM ON ME (M8-T13, maintainer 2026-11-21).** The arc rule alone left a formation silent at anything
    off the player's nose. Under FORM ON ME (`WingDirector` sets `AiContext.form_engage_m`, `form_leash_m`, `form_off_slot_s`
    from data/wings/flights.json: 1 500 m, 400 m, 6 s; 0 under any other order and while the wing follows the player through a
    gate, `Wing.jumping`) a ship in formation takes any hostile in its guns' range, from any bearing: the nearest within
    `form_engage_m` of its leader first, then the nearest other, then a big hull's nearest skin. It turns its guns on it, the
    lead's own turn rate fed forward as in a slashing pass, while its thrusters keep the slot. It never chases (Q727).
    On its way to its slot, from however far, it shoots as well while it coasts there: its nose is its own until the way asks for
    a burn. A burn waits while the slot has slipped no further than the leash, for at most the limit; past either the ship
    burns first and shoots again once it coasts (`FormationState::weapons_free`). Never during a long catch-up. HOLD FIRE never
    shoots: no gunner, and attack stands down under both form orders.
  - **The hold-fire orders.** `ORDER_FORM_HOLD_FIRE` is FORM ON ME without the shot from the slot. `ORDER_HOLD_POSITION` makes
    the formation behaviour score with or without a leader and command the brake, so the flight model stops the ship against
    the reference (§19.5) and keeps it there; rally stands down. Both gate attack and retreat as FORM ON ME does. Any other
    order replaces `Wing.order`, which is all it takes to lift them.
- **Input.** `wing_form_hold` (key 7) and `wing_hold` (key 8) are keyboard-only edge actions like keys 1-4 and 6; the comms
  menu's page lists FORM UP and HOLD POSITION after ATTACK and after FORM ON ME, and the ring lays the page out (nothing names
  an angle, so a ring sized to its entries moves them without a change here). `wing order form_hold|hold`. The acknowledgements
  are `Wing.ORDER_PHRASES`' `FORMING UP, HOLDING FIRE` and `HOLDING POSITION, HOLDING FIRE`; a held wingman's roster row reads HOLD.
- **Measured (`test_flight_fight`, two flights of three against six raiders, 120 s, seeded).** With the rules a wingman was never
  farther than 1.1 km from its lead and a pilot in an attack whose flight-mate was under attack was on one of the flight's
  attackers 98 % of the time; the same ships as plain wings of three strayed to 5.3 km and covered 79 % of the time. With a
  700 m cohesion distance (the default is 2.5 km) wingmen overran it five times, turned back within 350 m and were in an
  attack on under 1 % of their strayed ticks.
- **Tests.** Rust `brain_behaviours::tests` (the shot from the slot and its limits, the two holds, cover and the lead's target,
  straying and rejoining); `test_brain_think_parity` (the native brain against the recorded thinks, bit for bit, on every rule);
  `test_flight_rules`, `test_wing`, `test_comms_menu`, `test_input_map`; `test_flights` (the split in a scenario and from a Cobra
  arm, orders reaching two wingmen); `test_wing_orders` (keys 7 and 8, the console, shots from the slot, both holds lifted);
  `test_comms_menu_input` (the pad ring); `test_flight_fight` (cohesion, cover, a short leash, threads).
