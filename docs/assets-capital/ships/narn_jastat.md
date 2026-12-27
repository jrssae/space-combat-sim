# The Narn Jastat station

`assets/generated/narn_jastat`, and `narn_jastat_turret`, its gun mount. Class `capital`, a station: it never moves and has no engines.
Generator `tools/procgen/assets/narn_jastat.py`, its parts `parts/narn_jastat_*.py`.

## Reference

- Badhaircut55's Narn Jastat, CC BY-NC-SA (https://www.thingiverse.com/thing:4376111), in `assets/source/narn_jastat/` (Git LFS): 169 shells.
  What is built from it keeps its license.
- Size 2 000 m, the circle round the blades' tips (Q540); 2.195 m a unit. The file's five blades are alike to within half a meter.
- Station's frame here: x starboard, y up from the blades' middle plane, z aft; the first blade points ahead, the others follow round to port.
- The show's still leads where it differs from the model: the paint, the lamps, the red light in the machinery. The model's own center ring stays.

## Parts

Distances are out from the hub's axis, m. The blade ahead is drawn once and placed five times.

| Part | Where | How built |
|---|---|---|
| Blade | 285 to 1 000 | the model's shell as it stands, closed where it was open; plates, windows, vents and lamps on it are ours |
| Machinery | 549 to 780, over and under each blade | the model's blocks; pipes, tanks, ribs, conduits and the red lamps on their posts are ours |
| Tubes, two a blade | 690 to 997 | turned anew on the model's outline (its own have eight sides) |
| Links and cages | 409, between the blades | turned on the model's outline; bars in place of the plain tube round the cage |
| Hub: crown, core, ring, mast, aerial, fins, spokes | 0 to 330 | turned on the model's outlines (`narn_jastat_data/profiles.json`) |
| Docking ports, five | 189, on the ring between the blades | ours, where the model has plain blocks |
| Gun mounts, ten | 746, on the deck between the tubes, over and under | a model of its own after the model's: 1 496 triangles; the hull holds the rings they stand on (`seat_gun_*`) |

- **Left out of the model:** loose sheets inside the blades, needle-thin masts and barrels (drawn again, thicker).
- **The openings are open:** shots and ships pass between the blades and through the ring; collision shapes leave them free.
- **Render sections** are cut at z -340, 190 and 520, with the walls at the cuts held inside the hull (`walls_inside`).

## Paint

- The Narn stations' shared style (`styles/narn_station.py`): bare stone, windows, red and white navigation lights, the mast's red beacon.
- The blades' blue, teal and violet fields are read from the still as ratios to the stone beside them, then taken a little darker (Q540).
- The machinery has the G'Quan's core paint (`styles/narn_gquan.py`): blackened blocks, bright steel pipes. It is not painted red.
- **The red light is baked** (`parts/narn_jastat_light.py`): lamps on posts light the machinery with a falloff and cast its shadows, worked out
  from the shape itself, and the result is laid into the glow map. A real light would show no shadows here: the game draws none that a capital
  casts on itself. So the pattern stays where it is however the sun stands.

## Budgets

95 770 triangles in one 4096 px atlas (0.90 m a texel), 66.7 MB of textures (26.7 MB in the low set). 8 sections: the hub (the bridge), the
core (the reactor), the ring, and a blade each with the link to the next one.

## In the game

`assets/ships/narn_jastat.tres`, catalog id the same, role `station`: a moored hull (`docs/architecture/capital-ships/moored-stations.md`).
`capital spawn narn_jastat 6000` puts one into free flight. It is not in the list of ships to fly.

| | Jastat |
|---|---|
| Hull points | 70 000 |
| Gun mounts, ten | one over and one under each blade; each a twin cannon and a heavy laser |
| Twin particle cannon | 4 km; all round, from 6 degrees below the level to straight up; at rest straight up |
| Heavy laser | 8 km, 1.8 times the weapon's own damage; its red lens stands on a neck over the mount's dome, 20 m off the seat, to see over the tubes |
| Berths, five | before each docking port, 200 m long, 80 m wide and high; while a ship is docked or coming in, no shot of the station crosses its berth |
| Fighters, jump, engines | none |

- **Why lasers too:** a Vorchan's plasma reaches 7 km and its captain stays at 5 to 6. With the cannons alone the station never hit back.
- **Its lasers wait** pointing out past their blade and 40 degrees up. They swing at 3 degrees a second, so the first shot comes 10 to 20 s after the alarm.
- **Where it is weak:** in the blades' own plane. The tubes and the other blades hide it there from all but two to four lasers, and those stand on the
  blades nearest the enemy, which fall first. From 6 degrees over or under it, five bear.
- **Balance:** row `S2` of `tests/balance/fights.json`, alone against three Vorchans.
