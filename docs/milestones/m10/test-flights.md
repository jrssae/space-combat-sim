# M10 test flights

Milestone index: [m10-factions-and-capital-ships.md](../m10-factions-and-capital-ships.md). Task: [T48](T48.md).

**All ten are flown and passed** (the maintainer, 2027-01-02: "they all look good enough"; ideas for tweaks do not hold M10 up).

Ten flights of about 20 minutes each settle every M10 task that waits for your OK (Q695). The most valuable come first. Each stands alone, so stop after any of them.

- **How to answer:** the flight and the number of what looks or feels wrong, such as "3.7 the raid never came". What you do not mention counts as right.
- **The ids in parentheses** at the end of a check are the tasks your OK closes.
- **The console** opens with the ` key. Commands are written `like this`.

| Flight | About | Minutes | Flown |
|---|---|---|---|
| [1](test-flights/flights-1-to-4.md#flight-1-menus-settings-and-the-hud-20-minutes) | Menus, settings, and the HUD | 20 | yes, its notes are in [T358](T358.md) |
| [2](test-flights/flights-1-to-4.md#flight-2-the-tutorial-and-the-escort-20-minutes) | The tutorial and the escort | 20 | yes, its notes are in [T358](T358.md) |
| [3](test-flights/flights-1-to-4.md#flight-3-free-flight-in-a-thunderbolt-20-minutes) | Free flight in a Thunderbolt | 20 | yes, its notes are in [T358](T358.md) |
| [4](test-flights/flights-1-to-4.md#flight-4-docking-the-jumpgate-and-babylon-5-20-minutes) | Docking, the jumpgate, and Babylon 5 | 20 | yes, its notes are in [T358](T358.md) |
| [5](test-flights/flights-5-to-7.md#flight-5-an-omega-and-her-wings-20-minutes) | An Omega and her wings | 20 | yes |
| [6](test-flights/flights-5-to-7.md#flight-6-other-big-ships-and-raids-on-them-20-minutes) | Other big ships, and raids on them | 20 | yes |
| [7](test-flights/flights-5-to-7.md#flight-7-fleet-battles-20-minutes) | Fleet battles | 20 | yes |
| [8](test-flights/flights-8-to-10.md#flight-8-minbari-shadows-drakh-and-exiles-20-minutes) | Minbari, Shadows, Drakh, and Exiles | 20 | yes |
| [9](test-flights/flights-8-to-10.md#flight-9-work-ships-and-the-ship-line-up-20-minutes) | Work ships and the ship line-up | 20 | yes |
| [10](test-flights/flights-8-to-10.md#flight-10-encounters-asteroids-and-sounds-20-minutes) | Encounters, asteroids, and sounds | 20 | yes |

## Keys

| What | Keyboard and mouse | Pad |
|---|---|---|
| Fire | Mouse 1 | A |
| Weapon mode | V or Mouse 5 | D-pad Down |
| Target menu | hold T or Mouse 2 | hold B |
| Nearest enemy | tap T or Mouse 2 | tap B |
| Auto-track; use a gate, a bay, or a hull | tap Tab or Mouse 4; hold it | tap X; hold it |
| Next part of a target | 9 | long X |
| Comms menu | F | D-pad Right |
| Camera | G; the mouse wheel for near and far | Y |
| Free look | middle mouse button | press the left stick |
| Brake | X | press the right stick |
| Flight assist | R | D-pad Up |
| Lights | 5 | D-pad Left |
| Pause | Esc | Start |

Your own changes on the mapping pages come first; the HUD's prompts show the button you have set.

## Already approved, only the final tests and push are missing

Nothing to do here.

| Task | What you approved | Where |
|---|---|---|
| T185 | The collapsing jump point's look and reach | Q426 |
| T259 | Wreck colors, the Explorer's name lamp, the lighter Sunhawk and Warbird | Q527 |
| T260 | The battlecrabs' 6, 12, and 18 fighters, their launches, and how they fade | Q514, Q517, Q519 |
| T263 | The cockpits and the Starfury's fins | Q512 |
| T264 | The HUD in a fight: the hull bar, unknown capitals, one press one beam | Q516 |
| T266 | The Sharlin's one forward bay | Q527 |
| T269 | Brakes and turn rates, the Warlock's yellow beams, the G'Quan without turrets | Q493, Q526, Q529 |
| T272 | Who turns on you when you shoot at them, and the radio lines for it | Q520, Q522 |
| T274 | The docking places' wireframes, "for now" | Q527 |
| T289 | The Narn Jadul station | Q566 |
| T290 | The Narn Jastat station | Q579 |
| T291 | The Centauri station | Q603 |
| T292 | The asteroid base, both forms | Q577 |
| T293 | The Exile warship's look, handling, and strength | Q583, Q642 |
| T294 | Earthforce One and her destruction | Q578 |
| T295 | The survey shuttle | Q576, Q598 |
| T298 | The transfer station at Io | Q598 |
| T299 | The sprays in explosions | Q575, Q601 |
| T300 | The sprays where a bolt hits | Q575 |
| T302 | The Aegis platform, look and strength | Q614 |
| T303 | The Narn platform, look and strength | Q615 |
| T304 | The Centauri platform and its 5 km of range | Q582 |
| T306 | The Drakh carrier's belly | Q598 |
| T309 | How the Omega and the Nova break up, from the pictures | Q634 |
| T310 | The size of explosions | Q617 |
| T312 | The Sharlin's wireframe | Q598 |
| T313 | The rest of the wing in the launch bay | Q619 |
| T314 | The Thunderbolt's wing colors | Q619 |
| T316 | The light in Babylon 5's docking bay, the darker setting | Q624 |
| T343 | The Starfury's and the Thunderbolt's small nozzles | Q680 |
| T351 | Plumes in the shape of their nozzles | Q684, Q693 |

## Nothing to see: tests prove these

| Task | What it is | Test |
|---|---|---|
| T189 | A forming gate vortex spares docking fighters | `test_carrier_leave` |
| T191 | GitHub builds the assets in parts, in 16 minutes | `test_ci_shards`, `test_asset_parts` |
| T193 | The gate shots' camera check; a drifting Nova finds the mouth | `test_jumpgate_in_play`, `test_gate_facing` |
| T201 | Big ships steer round stations | `test_capital_stations` |
| T246 | Fighters do not fly into big hulls or turning drums | `test_fleet_sandbox_fight` |
| T247 | Small ships at the gate do not bump | `test_gate_small_ships` |
| T251 | No launch into a hull that lies in the bay's way | `test_blocked_lanes` |
| T253 | Fighting warships keep clear of civilians | `test_capital_bystanders` |
| T261 | A slow ship brakes in time | `test_hold_stops_in_time`, `test_gate_heavy_freighters` |
| T270 | Guns and fleets mind civilians | `test_guns_spare_friends`, `test_shadows_hunt` |
| T275 | Pilots know the gate's arms | `test_gate_arms` |
| T276 | No hits where a Saturn's box is gone | `test_cargo_volumes` |
| T279 | Who shoots at whom; Babylon 5's strength comes back | `test_warships_spare_civilians`, `test_bots_on_station` |
| T282 | Craft waiting at a carrier keep their distance | Rust `dock_kernels/tests/recall.rs`, `homing.rs` |
| T286 | Carriers share one pool of fighters | `test_carriers_share_fighters` |
| T287 | Small repairs from the code review | `test_player_standing`, `test_stopped_ships`, and others |
| T288 | Fighters and Babylon 5's guns spare unarmed enemies | `test_pilots_spare_civilians`, `test_station_grid` |
| T297 | Healthy warships stay out of jump points | `test_vortex_walls` |
| T305 | Pilots fly round big hulls | `test_pilots_round_hulls` |
| T333 | An old native library is refused | `test_native_required`; starts on Windows, on macOS, and of an exported game are not noted on its page |
| T354 | Every raider of a raid attacks | `test_raid_keeps_its_prey` |

## Not finished, or something still open

These need work, not a flight.

| Task | What is open |
|---|---|
| T48 | The final sign-off itself: see its [checklist](T48.md#what-the-final-sign-off-still-needs) |
| T329 | The Windows installer has to be installed once by hand on a Windows machine ([steps](../../playtest.md)); that is its own test, not a flight |

Tasks with a check in a flight that are not whole yet:

- **T325:** its page asks for a sheet of each ship's break-up. No sheet was found, and flight 7 shows four of the ships.
- **T43:** a raider carrier parked far away from you launches nobody.
- **T44, T156, T296:** the G'Quan's energy mine leaving, the mass driver's shot and reload, and a big ship's break-up are silent. Q574 asked for sounds for the shot and the reload.
