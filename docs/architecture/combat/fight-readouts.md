### 15.17 What the HUD tells you in a fight

Part of [architecture.md](../../architecture.md); the HUD itself is in [combat.md](../combat.md) §15.9.

```
src/combat/ship_life.gd            ShipLife: what is left on the shortest way to lose a ship
src/combat/beam_reach.gd           BeamReach: whether a beam reaches what its pilot aims at
src/weapons/pulse_cannon.gd        a fighter's guns; a pilot's lance fires once a press
native/src/radar_outline.rs        a station's hull on the radar, engine-free; radar_hull.rs is its shell (ScsRadarHull)
native/src/stealth.rs              who hears an enemy warship, and from how near it is known
```

- **One hull bar, honest.** Every hull bar shows `ShipLife.share`: the least of what is left of the hull's points and of each section
  whose loss ends the ship (`ShipLife.ways_of_ship`, `ways_of_station`): the bridge, each reactor, each magazine and fuel section. A
  hit on any other part, a gun, an engine or a bay, moves it only by what the hull loses. A hull without sections has its points alone.
  - While a part and not the hull sets the bar, its name stands beside it (`REACTOR`, `BRIDGE`, `MAGAZINE`, `FUEL`): right of the bar
    under a ship, under the bar on the cockpit's target screen, inside the pilot's own bar there, in the caption of the own bar in the
    chase view, and as the row's label in the target menu.
  - Each is counted down to where it ends the ship, so the bar is empty as the ship is lost and not before: a reactor shuts its ship
    down at a tenth of its points, and the hull makes a hulk of it below a tenth. The damage model says where
    (`CapitalDamage.lost_at`, `StationDamage.lost_at`). A ship its crew scuttled has nothing left either.
  - The pale part that heals by itself (`ShipLife.healable`) reaches as far as the part that sets the bar comes back.
  - `ShipLife.of(body)` is the one rule for every bar: the target's box, screen and menu, the pilot's own, a mission's protected ship
    and the low-hull warning, the bars a tender's pilot sees ([§15.18](tender-welder.md)). `SinkingClock` reads the same ways. The AI and the missions' facts still go by the hull's points.

- **A station is as far off as its nearest hull** (`Station.nearest_hull`), wherever the pilot reads its distance: the radar's mark, the
  reference line, the target's box and screen, the menu's ring, list, order and preview, an objective and a waypoint on it
  (`TargetInfo.near_point`, `Targetable.near_point_of`). The closing speed is toward that point. Its bays are places of their own, and
  docking, traffic, the reference's pick and the sensors' reach go by the points they always did.
- **A station on the radar is its hull.** Babylon 5 is 20 km long, so a mark on its middle says nothing of how far off its skin is.
  - Its contact stands on the point of the hull nearest to the ship (`ScsRadarHull.nearest`, `RadarContacts.BY_HULL`), no larger than a
    ship's mark. Its range is the range to the skin.
  - Round it lies the hull: every hit volume over 150 m put where the display puts its corners, cut into parts of 1 km or more past 5 km,
    where the display bends a straight line. So it turns with the station and the ship, and grows as they near.
  - The display is tilted and would draw what is high above or far below the ship too near its middle. `radar_outline::clear` therefore takes
    away what lies within the ring of things level with the ship at the hull's distance: the gap round the center is the way left to go.
  - It is dark inside with a bright edge, under the rings and the ships (`HudRadarPainter`). Past the sensors it is the hollow mark on the rim.
    A station without surfaces keeps the rectangle by its bounding radius.
  - The other stations longer than 500 m (`Mooring.HULL_SHOWN_M`: the Centauri station, the Jastat, the Jadul) are drawn and measured the same
    way, their turning sections too. A smaller one keeps its rectangle. Under 1.5 km its blocks count from a tenth of its length on;
    at most 300 of a piece are drawn, the longest.
- **Enemy warships keep their transponders off** (`Stealth.Level.QUIET`, `stealth::reach_to`). Past the sensors one is not there. Nearer it is
  an unknown contact until 7.5 km (`TargetCategories.CAPITAL_IDENT_M`, half as far again as a fighter), then known, and known for as long as it
  stays selected. No lock is needed to fire at it.
  - **From a capital the player flies** everything silent is told from twice as far: a fighter from 10 km, a warship from 15 (again half as far
    again). `data/capitals/capitals.json`, `sensors`, has the distance by ship class, and by hull for one with sensors of its own
    (`CapitalData.ident_range_m`, `TargetingSystem.ident_range_m`; warships: `Stealth.set_sight`, the core's `sight_m`). The radar, the target's box,
    the target button, the menu and its preview, the parts to pick and the far marks all go by it. What is *seen* at all is the same for every ship,
    25 km (`SENSOR_RANGE_M`), and computer-flown ships keep their own sensors.
  - Its friends hear it 100 km out, a people that is neither its friend nor its enemy as far as the sensors see, 25 km
    (`stealth::STRANGER_M`), each by the faction it shows: a disguised renegade is heard until it gives itself away. Civilian hulls
    (25 km) and stations keep theirs on. A Minbari ship with stealth goes by its own rule ([§22.24](../capital-ships/stealth.md)).
  - The one answer (`Targetable.broadcast_to`, the core's `reach_to`) serves the radar, the target's box, name, bar and wireframe, the menu
    and its parts, the far marks, and what a computer's pilot may select. A pilot sent at a named ship still finds it: its order says where.
  - **A mission may keep one on:** `"transponder": true` on a `capitals` or `fleets` line, `Targetable.transponder_on` in code. A free flight
    event's `beacon_m` does so too. No mission needs it so far.
- **The mark that says "in range"** (a white circle with a dot, none for a friend). A gun's stands on the lead. A beam's and a guided round's stand on the
  target itself, or on the part picked: nothing is led. A mine, the collapser, and the mass driver have none. It shows only while a shot
  reaches the target (`HudFeed._feed_reach`): measured from the mount that reaches it best (`FlownWeapons.nearest_mount`; a big ship's bow guns lie
  far ahead of her others, and one shot off does not count), to the skin of a big ship, not its middle (`BeamReach.strikes`). A missile or torpedo
  is in range within its `turret_range_m`. With two kinds of guns on the trigger the first that reaches is led with (`FlownWeapons.lead_spec`).
  `test_every_ships_mark` goes through every flyable ship and weapon.
- **Room for every mark.** The target's brackets, the lead and a picked part's mark stand on what they mark, whatever gauge is there: the
  plates are drawn below them, and the window's edge cuts them. Their labels and the arrows make room, through `HudPlacing`: whole inside
  `HudFrame.view_area` (the window; in the cockpit view above the console, y 700 at 1080p) and off `keep_clear` (the gauges' plates, the
  lines, the radio line, what else stands there already), at the free place nearest to the mark.
  A box is 24 to 320 px wide at 1080p. A target whose middle is out of the picture has its box on what the picture shows of its hull
  (`HudInput.target_hull_near`), and an arrow only when that is nothing. In the cockpit view the arrow says its name and range while the
  head is turned away from the target screen. Text goes through `GameFonts.draw_shadowed`, which gives it its dark edge, and is never
  smaller than 11 px (`HudBrush.px_of`).
- **The chase view's gauges** (`HudGaugesLayout`) stand on dark plates in the bottom corners. They are on a canvas of their own,
  the only thing `settings.hud_chase_opacity` fades. At 25 % hull or less nothing fades and the bar blinks along its whole length twice a
  second.
- **What is damaged on the own ship** stands in lines right of the YOU wireframe, in both views (`OwnDamageList`, `OwnDamage`, `HudFrame.own_damage`): a
  capital's sections, engines, guns, beams, launchers and bays, a fighter's zones and parts. The worst comes first,
  in the wireframe's damage colors: `LOST`, how many of its kind still stand ("TURRETS 3/5"), or how whole it is ("ENGINES 62%"). What finds no room is counted in the last line ("+3 MORE").
  A craft without damage zones (shuttles, the tender) has no lines but for its parts.
- **A hit on the pilot's ship** shows for 0.6 s of sim time in both views: a red arc round the crosshair toward each attacker
  (`HudHitsLayout`: down for a shot from behind), over every label, and a flash of the own wireframe, the hull bar's outline and what is left
  in the bar, so the level reads through steady fire. `HitCue` hears it from the hull's own signals.
- **The radio line** (`CommsLayout`) is at the bottom of the chase view and at the top of the cockpit view, from y 216 at 1080p
  down, over every cabin's screens (`test_no_cabins_screen_is_under_the_plate`) and clear of the control hint and a tour's caption.
- **Prompts name one device**, the one the pilot used last, as it is bound now (`GameServices.control_mark`), and draw its
  symbol; so do the radial menus' hints. `GameFonts` measures, cuts and draws a line with such marks (`ControlSymbols`) like any other.
- **A fighter's beam is one shot a press** (`PulseCannon.fires_by_press`: the Nial, the Flyer, and the Vorlon fighter on a tap, which keeps its
  held shield). Held down it fires no more. A press up to 0.15 s before the gun is ready still counts, one without the charge is lost. The HUD
  shows no ON or OFF for them. A capital's beams go on and off as before ([§22.18](../capital-ships/flown-capital.md)).

**Tests.** `test_ship_life` (the rule, the words), `test_capital_subsystem_targeting` (an Omega's reactor), `test_hud_text_overlap`; Rust
`radar_outline::tests`, `radar_kernel::tests`, `test_station_radar` (the real station from 20 km to 0.5, every distance to it), `test_station_radar_moored` (the others); Rust `stealth::tests`,
`test_quiet_capitals`; `test_beam_reach`, `test_flown_weapons`, `test_hud_layout` (the diamond); `test_lance_fire`, `test_vorlon_trigger`.
