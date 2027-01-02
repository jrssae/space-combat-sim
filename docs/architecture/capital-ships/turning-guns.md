# Architecture: Factions and capital ships, guns that turn through an arc

Part of [22. Factions and capital ships](../capital-ships.md). The mounts, picks and fire these share with every other capital gun are
in [Weapons](weapons.md) §22.7, the interceptors in §22.8.

### §22.17 Guns that turn through an arc

```
native/src/capital_gun_arcs.rs      the arc's limits, the lay inside it, the neighbor rule, the way back to rest; engine-free, under
                                    test_sim_core's guard; Rust tests in capital_gun_arcs/tests.rs
native/src/capital_gun_rows.rs      + set_mount_arc, set_mount_rest_tilt, set_mount_barrels, set_mount_body; arc_poses, the angles the models show
src/capital/capital_gun_arcs.gd     CapitalGunArcs: a hardpoint's `arc` read into the rows' frame, and joined to the rows
native/src/gun_house.rs             a housing with several weapons on it: its aim, its beams' lines, its launchers' places; gun_house_rows.rs the shell
src/capital/capital_gun_house.gd    CapitalGunHouse: a hull's `gun_houses` read and joined to the rows
src/capital/capital_gun_crest.gd    CapitalGunCrest: what goes round by itself on a turning gun, a body and a picture of its own
src/capital/capital_gun_pair.gd     CapitalGunPair (a CapitalRotor): the model that turns, its body and hit surface, posed from the rows
```

- **The data.** A mount stands on a base or a hinge and turns to one side of its ship when its hardpoint has `rig` (the asset that
  moves), `rig_up` (its turning axis) and `arc`: `from_deg` to `to_deg`, from dead ahead round to the side away from the ship
  (from its `forward` when the axis itself looks dead ahead or astern);
  `rest_deg`; `tilt_deg`, the least and most it lifts from the plane it turns in: below 0 it dips toward its base, as far as its own
  hull allows, and still rests level (a hinge has 0 and 0 and takes only what its level line meets); optionally `floor_deg`, where the
  hull allows less at some bearings than at others: up to 12 `[bearing, lowest tilt]` points from dead ahead round, straight lines
  between them, the same table for the pairs mirrored on the keel and on the middle line; and `neighbor`. A gun or an
  interceptor may have one. A mount without an `arc` runs none of this and behaves as before. No code names a hull.
- **All the way round.** A turret's `arc` runs from -180 to 180 degrees (`side` `round`): it has no end to stop at, so it turns the
  shorter way, past dead astern too, and the picture with it. The brain weighs it by everything over its lowest tilt.
- **Folded away.** A turret with `folds` lies on the hull until its ship fights: [§22.33](big-gun-and-folding-turrets.md).
- **A hinge.** An `arc` with no width (`from_deg` and `to_deg` both 0) only tilts (`Mount::hinged`): the gun lays its own height and
  its ship's helm turns it onto the target, so everything else is a fixed gun's (§22.7). It holds targets up to 25 degrees outside its
  swing for the helm, and fires once its barrels' line meets the hull. `rest_tilt_deg` is how high it rests. The brain counts it as
  locked ahead, so the bow is kept on the target, but never pitches the bow for it (`MOUNT_HINGED`); on its pilot's trigger it lies on the
  point its ship's guns share ([§22.18](flown-capital.md)), or level. The Hyperion's roof cannons (`ea_hyperion_guns.py`): 4 degrees below level to 41 above.
- **A ring round the hull.** Barrels that stand all round a hull on one turning ring are one mount with `meet_m` on its hardpoint, the nearest the
  bolts may meet. The ring turns until its middle line is on the lead, and then every barrel's bolt flies to that point, no nearer than
  `meet_m`, so that all of them hit something smaller than the ring. Nothing of its own ship blocks such a mount: the hull stands inside the ring,
  and the build's test keeps every barrel clear of it at every bearing and tilt. The first is the Centauri blockade platform's.
- **A launcher that turns.** A `missile` mount may have an `arc` too, with `launch_deg`: how far off its tubes' line a target may lie for a round to
  leave, and `turn_deg_s`, how fast it turns. It turns first, by the shorter way and as near as its arc lets it, and a round leaves only once
  the tubes are laid, each from the mouth of the tube whose turn it is (`pitch_muzzles`). A pilot's trigger and the far tier's fire turn it as well.
  Its cone for picking is `launch_deg` past every way it can turn. The first are the Aegis's pods (`ea_aegis_guns.py`), all the way round on their studs.
- **An axis along the ship.** With `rig_up` dead ahead there is no "dead ahead round": bearings count from the mount's own `forward`.
- **A housing with several weapons.** The hardpoints' `gun_houses` (kind `gun_house`) name a turning mount without a weapon of its own: `rig`, `rig_up`,
  `arc`, `turn_dps`, `lift_dps`. A beam or a launcher whose entry says `rides: <its name>` goes with it. It lies on what its beams burn or want, else on
  its ship's target, else on what a launcher on it holds, and goes back to rest with none.
  - Its beams leave the model's muzzles and meet at the target, as a folding turret's do ([§22.33](big-gun-and-folding-turrets.md), `ScsBeamRows.ride`).
  - The model's `rounds` say where each round of a launcher lies and which way it points. A round that steers leaves straight out of its cell, astern too, and
    comes about by its launch turn; one that does not waits until its cell points within 12 degrees of the lead and flies straight there. The picture
    shows the rounds that are left.
  - A part of the model with the motion `spin` goes round about its own upright axis on the housing, with the shapes of the `spinning` piece. It hits, rams, and
    breaks off as a rotating section does, and pushes nothing.
  - A hit on any of it counts for the housing's section, and the housing turns while that stands. Near and far ships take the same step. A
    far one's crescent is drawn at the turn it had last. The first is the Narn defense platform's.
- **Two guns in one housing.** Two mounts at one place with the same `rig` and `arc`; the second says `housing_of`, the first's name, and has no model
  of its own (`housemates.rs`). The housing is laid on the first one's target; the second takes that target as well, and fires once the barrels
  point within 8 degrees of its own line. While the first has nothing to fire at, the housing follows the second. The first are the Omega's four
  forward houses: heavy plasma leads, pulse follows.
- **One shot, two barrels.** A weapon of one bolt a shot on a model with more barrels fires out of each in turn. With `barrels_meet` in the
  `arc`, shots from barrels side by side meet at the target.
- **The neighbor rule.** `neighbor` names the pair beside it (`name`) and the rule the two share: only one of them at a time turns
  past abeam toward the other, which keeps `keep_off_deg` off its own way back; within `near_deg` of that way a pair is raised
  `near_tilt_deg` or more. The lay holds each pose to it every tick (`refresh`, `lay`), not only the picks; a pair waits beside the
  limit until the other has left.
- **The floor.** Picks, aim, the way back to rest and the fire keep to `floor_deg` (`Floor` in the arc). A gun turning to a bearing with a
  higher floor rises first and waits beside it until it is high enough, so no pose on the way is under the floor either.
- **Aim and fire.** It picks only what its arc reaches (`bears`), slews at its weapon's rates, and fires from its own model's muzzles
  once its barrels point at the lead. A battery turns to its next shot shortly before it may fire. With nothing to aim at for 2 s a
  pair goes back to rest, where it is clear of its neighbor. The aiming runs in `ScsCapitalGuns.step`, in mount order, with nothing
  allocated: 1 and 6 threads give the same poses and shots.
- **The model.** `CapitalAssembly` adds a `CapitalGunPair` for each: a body whose shapes are the `pair` piece in the rig manifest's
  `collision`, a hit surface of its own (hits are its section's), and the picture. `CapitalGuns` hands it the rows' angles after each step.
  A housing that turns but never tilts (the rig's `carriage` piece) is a second such body beside it, with no picture (`turns_only`).
  Neither blocks its own mount's line of fire (`Mount::body`), but both block the others'. When the hull breaks up it goes with its
  section's chunk. The hull's far mesh does not have the pairs: each is drawn beside it until its length spans 0.005 rad, or the rig's own
  `seen_rad` for a model as big as a part of the hull, such as the Aegis's pods.
- **Far and the brain.** The far tier's rolls (§22.14) take the same arc and neighbor rule. The brain weighs such a mount by a cone round
  the arc's middle, an approximation.
- **Known gap.** No shot meets the turning guns of a ship in the far tier: it passes them and meets the hull behind. The rolls keep no
  angles for them, so nothing out there knows where their barrels are, and placing every pair would cost each far Nova, Primus or
  Hyperion a pose a pair a tick. A far hull's own sections still take the hit.
- **Building a model.** `tools/procgen/parts/capital_gun_rigs.py` writes a rig with its `pair` piece (what tilts) and, for a gun whose
  housing turns but does not tilt, a `carriage` piece in the yaw node's frame.
- **The Nova** (`tools/procgen/parts/ea_nova_guns.py`): 8 swivel pairs on the fore and aft brackets, 180 degrees outboard and 1 below level to 45 of tilt; 4 interceptor
  pairs, the same but down to 10 below level (`floor_deg`: less ahead and astern), so that two level Novas meet each other's bolts; and
  2 hangar pairs, 180 degrees and level. An interceptor pair cannot meet a shot coming in steeper than its tilt.
- **Tests.** Rust `capital_gun_arcs::tests`; `capital_gun_kernels::tests::house`; `capital_gun_kernels::tests::hinged` and `::housemates`; `capital_gun_kernels::tests::pods` (launchers that turn); GUT `test_ea_hyperion` (the hinge), `test_capital_gun_pairs` (arc, tilt, neighbor, body, fire, wreck),
  `test_capital_gun_pair_threads` (two Novas, 1 against 6 threads, the cost), `test_turning_guns_aim` (every hull with turning guns, flown by the computer and by a pilot: each shot leaves a drawn muzzle along its barrel; and the list of guns that swing with their barrels drawn still), `test_capital_gun_mounts`, `test_capital_interceptors`, `test_narn_defense_platform` (the housing);
  Python `test_ea_nova` (the arcs, the shapes, no pose reaching a crossing line).

#### Add one to a hull

1. Sweep the gun first: every pose of its arc clear of the hull and of its own base, and two pairs that can reach each other kept
   apart by a `neighbor` rule. Move the pin or shorten the tail until it is, then show the maintainer the poses.
2. Put on the hull only what stands still (the base, the frame). Build what moves as an asset of its own: a turret rig with a yaw and
   a pitch node, its trunnion and its muzzles, and a `pair` piece in its manifest's `collision` with the shapes of what tilts.
3. Give the mount its `rig`, `rig_up` and `arc`; each pair of a neighbor rule names the other.
4. In the hull's build test: the shapes cover the gun and little else, and no pose reaches a line of the guns locked ahead (§22.7),
   since the crossing sweep sees no turning pair.
5. In the game, extend `test_capital_gun_pairs` when the hull has a kind of pair the Nova does not.
