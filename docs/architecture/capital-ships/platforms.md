# Architecture: Factions and capital ships, platforms that hold a post

### §22.36 A platform on the capital framework

```
src/capital/capital_post.gd            CapitalPost: gives a hull whose loadout says `post` its place, and hands the place to the core
native/src/capital_helm/post.rs        the way home: the velocity that takes a hull back to its place, near the player or far
native/src/capital_brain/on_post.rs    its captain: which target it faces, and how it lies; never where it goes
native/src/capital_gun_rows.rs         `set_mount_meeting`: barrels all round a hull whose bolts meet (§22.17, "A ring round the hull")
src/capital/capital_overheat.gd        CapitalOverheat: heat exchangers, the countdown once they are gone, and what is seen of it (HeatVents, two shaders)
src/capital/platform_mesh.gd           PlatformMesh: where a group's platforms stand, and spawning them
src/capital/platform_console.gd        the `platform` command and provider
data/capitals/loadouts.json            a hull's `post`
```

An armed platform is a hull of the capital framework, built, painted, hit, lit and broken up as any `CapitalShip`, that keeps a place in space.
There are the Centauri blockade platform (`centauri_blockade_platform`, [its page](../../assets-capital/ships/centauri_blockade_platform.md); its
guns reach 5 km, near the player and in the far, coarse simulation alike), the Earth Alliance's Aegis (`ea_aegis`,
[its page](../../assets-capital/ships/ea_aegis.md)) and the Narn defense platform (`narn_defense_platform`,
[its page](../../assets-capital/ships/narn_defense_platform.md)).
A station tied to the World's anchor is something else: [§22.35](moored-stations.md).

- **The post.** With `"post": true` in its loadout entry, `CapitalAssembly` gives the hull a `CapitalPost`. The place where it enters play is
  its post, and so is the way it lies there. It is a real body with a helm: a ram or a blast pushes it off and turns it, and its thrusters
  bring it back, at 15 m/s at most and slower over the last stretch, to within a meter.
- **Places in the core.** The core measures from the anchor itself, a World's `UniversePos` from where the scenario starts beside it:
  `CapitalPost.take` adds `WorldFrame.anchor_offset`.
- **Its captain** picks a target as any warship's does and turns the whole hull onto it, its top as near its own as that leaves, so its guns
  keep near the middle of their tilt. It takes a warship within 1.3 times its guns' reach first and a small craft there only without one, and lies as it was
  put with neither. It never closes, circles, makes room for others, runs, jumps, joins a fleet, or takes an order.
- **It rolls for its pods.** A hull with launchers that turn about a stud (§22.17) is rolled on its own axis as it turns onto its target, until the
  studs stand square to the way it still has to turn: then its pods bear on the target long before its fixed gun does.
- **Heat exchangers.** `heat_exchangers` in its loadout entry names the damage `sections` that cool the reactor, `explodes_after_s`, and `from_m`, how
  far off the axis they begin. With all of them lost the reactor overheats: after that time (`SimClock`) it blows as if shot, wherever the ship
  is and whoever looks. A lost one is charred and vents gas, the body glows from the reactor outward, and the target display says
  `OVERHEATING 42 S` (`TargetInfo.warning`). A repair stops it. A hulk never starts one, and one that was counting goes dark but still blows.
- **One that only leans.** A hull whose guns turn all round by themselves has `post_leans_past_deg` in its loadout entry: it lies as it was put while
  its target is no more than that many degrees above or below its level, and tips by the rest, toward or away, never round. It leans for the part of a
  ship its guns are laid on (`leaning` in `on_post.rs`). Give it a little less than its guns tilt.
- **No crew.** It has no captain's voice, no escape pods, and no pilot: the catalogue's role `platform` (`ShipCatalog.is_platform`) keeps it out of
  fleets, encounters, and the ships to fly.
- **Groups.** `PlatformMesh` lays a group at rest, each platform covering its neighbors. A scenario's `platforms[]`
  ([the schema](../../missions/scenario-schema.md)) and the console's `platform lay` use the same entry. No random numbers: the same entry gives the
  same places. Its keys:

  | Key | Type | Default | Meaning |
  |---|---|---|---|
  | `type` | str | required | a platform of the catalogue (`centauri_blockade_platform`, `ea_aegis`, `narn_defense_platform`) |
  | `faction` | str | the type's | whose they are |
  | `name` | str | the type's | each gets a number after it |
  | `count` | int | 1 | 1 to 200 |
  | `shape` | str | `mesh` | `mesh` (a filled lump in three dimensions, up to twelve neighbors each; four make a pyramid), `wall` (one layer across `forward`), `shell` (over a ball round `centre`), `ring`, or `line` |
  | `spacing_m` | num | 750 | from one to the next, 150 or more |
  | `centre` | vec3 | zero | the group's middle |
  | `forward` | vec3 | `[0, 0, -1]` | the way they face with nothing to fight |

- **Console.** `platform list`, `lay`, `push <m/s>` (off their places, to watch them come back), `overheat [name]` (starts the countdown), and `clear`; `state platform`. The `capital` command
  works on a platform too. The scenarios `centauri_blockade`, `ea_aegis_post` and `narn_defense` are the sandboxes.
- **Add one.** Build the hull by `docs/howto-capital-ship.md`, give its loadout `"post": true` and its catalogue row the role `platform`, and enter
  its thrusters in `data/capitals/handling.json`.
- **Tests.** Rust `capital_helm::tests::post`, `capital_brain::tests::on_post`; GUT `test_platform_mesh`, `test_centauri_blockade_platform`,
  `test_ea_aegis`, `test_narn_defense_platform`, `test_platform_threads`, `test_narn_platform_threads`.
