### 15.18 The tender's welder

Part of [architecture.md](../../architecture.md); the ship is in [its own page](../../assets-civilian/ships/ea-construction-tender.md).

```
data/ships/welder.json                 every number: which hulls carry one and where, reach, pace, how far bars show, who waits
src/combat/weld_work.gd                WeldWork: the place nearest the tool, whether it can be mended, the points it gets back
src/combat/weld_arc.gd                 WeldArc: what is seen and heard of it: arc, glare, light, spatter, sound
src/game/tender_welder.gd              TenderWelder: runs it for the player's ship, finds the damaged ships; provider `welder`
src/game/tender_grapple.gd             TenderGrapple: the autopilot to a hull and the hold on it
src/combat/hull_way.gd                 HullWay: the way there, round the hull
src/world/station_mend.gd              StationMend: which parts of Babylon 5 it can mend, and mending them
src/game/patient_hold.gd               PatientHold: a damaged ship the computer flies lies still for it
src/hud/repair_marks.gd                RepairMarks: the hull bars under damaged ships
native/src/damage_store/mending.rs     mending a hull or a section from outside
```

- **Fire held welds** (`PlayerControls`, any binding of `fire`). The welder works on the hull nearest its tool within `reach_m` (5 m), measured to the hit
  shapes. With no hull there it burns a small flame.
  It never runs out.
- **Who.** Any ship that is not an enemy, near enough to be in play, and Babylon 5. An enemy, a wreck, a hulk and the tender itself get nothing. A big civilian is a hulk with her bridge lost, her
  reactor shut down at 10 %, or her hull under 10 %; with her reactor at 0 she explodes (Q733), in the tender's grip too: it lets go and takes the blast.
- **How fast.** A one-piece hull goes from nothing to whole in `small_s` (20 s) up to `small_radius_m`, a larger one in `large_s` (120 s): each at a steady share
  of its full hull a second. Once whole, its drive and turrets work again.
- **A capital** is mended by the section the tool is at, `section_s` (180 s) from nothing to whole. The living turrets, engines and bays on it are mended with
  it. A lost section and what stood on it stay lost, and hold back their share of the hull's points. The hull rises with the section as its hits lowered it;
  at a whole section the work goes to what the hull still misses.
- **Babylon 5** is mended by the part the tool is at, and only on its frame, the part that stands still: the sections `command`, `spine`, `cargo`,
  `vanes`, `hub` and `reactor` (`section_s`, as a warship's) and all 17 mounts of its grid (`mount_s`, 20 s, as a small craft: a mount is one
  machine, whatever its armor). Never the drum's five (`docking_sphere`, `cobra_bays`, `forward_drum`, `green_zone`, `aft_drum`): they turn under the tool.
  - A hurt mount within its own hit radius of the tool's point goes before the section round it. Some stand well out of the collision skin, so the
    distance to the mount itself counts too.
  - The skin is the convex hulls ships collide with (`surface::nearest_skin`), not the boxes round them, which stand up to 40 m off it.
  - The hull gains what the part's hits took: all of a section's points, half of the command's, the reactor's and a mount's. At a whole section the work goes to
    what the hull still misses. The bots' work brings the hull back the same way (`StationMend.put_back`).
  - A lost part stays lost until the station's own bots bring it back above zero; from then on it can be welded. A station without power gets nothing.
  - *The bots* go on as before, but a part has one worker: while the tender mends it and 3 s after (`BotRepairAreas.leave_to_tender`) no bot is
    sent there and one already there stands back.
  - It has the bar of a ship, and each hurt part on the frame one with its name: a section from 10 km, a mount from 1.5 km.
- **A stopped civilian** (Q724, [civilians-and-encounters.md](../world/civilians-and-encounters.md) "Stopped ships") drifts, so the autopilot has only her speed and her turning to match.
  - *Her turning.* Up to `FAST_SPIN` (14 degrees/s, as fast as a freighter turns) it goes to the nearest place and round with her. A small ship that spins faster it takes at the nearer end of the
    axis she spins on, round outside all she sweeps (`HullWay.along_spin`): held in 30 s at up to 47 degrees/s. From about 70 on it can fail, and says so.
  - *Her engines.* A small craft's drive comes back when the hull is whole. The engines shot off a civilian capital come back with the section they hang on, at its pace
    (`EngineMending`); a warship's stay lost.
  - *Her crew aboard.* She is welded, never towed: they thank the tender and fly on once she is whole, and the grapple lets go by itself ("HER CREW FLIES HER"). Pushed while
    it holds her, the HUD says `NO TOW: HER CREW IS ABOARD`. If they get the drive going first, she lies still for the tender all the same.
  - *Her crew lost* (raiders held her too long). She is whole, and nobody flies her: REPAIRED. The hold of X grapples her though nothing is left to weld, at the place under the tool.
  - *The tow* is only for a ship whose crew is lost and whose engines run again (`StoppedShips.can_be_towed`); before that the HUD says `NO TOW UNTIL HER ENGINES RUN`. Should she
    have a crew again, it ends. No tender can push a freighter of 10 000 t, so while it holds a mended ship its pilot flies her on her own engines, in his own directions (`TenderGrapple.lead`, applied by
    `PatientHold`): thrust ahead pushes along the tender's nose, the stick turns both, the brake stops both. How hard each way goes is her drive's, so she goes fastest with the tender at
    her stern, where its nose and hers point the same way.
  - *Home.* Within `home_m` (3 km) of Babylon 5's hull and under `home_mps` (15 m/s) she has arrived: Control says so and the flight's tally counts her. Let go, a hull that fits the docking bay is
    flown in by the station's people (`DockingWingmen`); a bigger one lies where she is.
- **Healing's limit** ([§22.26](../capital-ships/healing.md)) does not bind it: like any repair it lifts the lowest hull the ship remembers.
- **The bars.** Only the tender's pilot sees them: one under each damaged ship within `seen_m` (10 km), just below its outline, by the same `ShipLife` as every
  hull bar ([§15.17](fight-readouts.md)). Gray: the welder can do nothing for it. Within 1.5 km of a capital each hurt section has its own
  bar and name. The ship selected keeps the bar of its target box. A ship that keeps silent shows only within the sensors.
- **A damaged ship waits** for the tender within `wait_m` (400 m) of its hull if the computer flies it, and flies on past `wait_release_m`, once it is whole, or
  when a fight comes near (`fight_m`, or its own). From the start of
  the tender's autopilot until the grapple lets go it lies still in a fight too, its guns silent if it is a small craft. A ship that docks, jumps or is told where to go by someone else does not.
- **Coming close is safe.** The tender's `ram_safe_dv_mps` is 4: touching a hull at under 4 m/s costs neither anything, and the brake stops it within reach from
  3 m/s.

- **The autopilot and the grapple** (`TenderGrapple`). Within 100 m of a hull with work on it a hold of X (`AutopilotAbort`, 1 s) reads
  `AUTOPILOT TO THE HULL`; on the way it reads `ABORT`, and once the tender holds on, `RELEASE`. With a docking bay or port
  targeted the hold docks instead; with the whole ship, any other part of it, or nothing targeted it grapples.
  - *Where to.* The place under the tool if it wants work, else the shortest way to a damaged part (`HullWay`): straight there, or out of the hull's
    outline, round it and in again square to the skin. The tool stops 3 m off. Never to a section that turns (Babylon 5's drum, an Omega's), whose rim
    asks more than the tender's thrusters give, nor through the cylinder such a section sweeps.
  - *How fast*, against the hull it goes to, moving or not. 3 m/s next to it, below the touch that is safe, up to 15 m/s where it can still slow down to that in time.
  - *Holding on.* The tender is placed on the hull every tick and the two pass through each other, so the ship flies as if it were not there. The
    trigger welds all the while. To mend another section the pilot lets go and starts again.
  - *Heard.* A servo closes the claw with a dull knock (`claw_grip`), and the same runs backwards when it lets go (`claw_release`).
  - *It ends by itself* when the ship is lost, jumps, docks or is taken away, when the player changes ship or something else takes the controls,
    when nothing is left to weld on a ship with a crew, and on the way when it comes no nearer for 12 s. The HUD says why for 4 s.
- **The bar below the crosshair.** While the ship at hand is too near for its own bar and name to be on the window, they stand below the crosshair, in both
  views (`RepairMarks`, `HudFrame.at_hand`); its other bar is then off.

**Tests.** `test_tender_grapple` (there and back, a targeted docking port, a moving hull, round a capital, a turning section, the station), `test_tender_rescue` (stopped civilians of every size, spins, the tow, the tender's flight), `test_repair_marks_at_hand`. Rust `damage_store::tests::mending`; `test_weld_work`, `test_repair_marks`, `test_tender_welder` (in the world: pace, reach, an enemy, a
capital's section, a ship that waits, a nudge, the brake, who sees the bars); `test_sfx_picks.py` (the sounds). Babylon 5:
`test_tender_station` (every mount in reach, pace, lost parts, the drum), `test_station_damage`, `test_bot_crew`, Rust `surface::tests` (the skin).
