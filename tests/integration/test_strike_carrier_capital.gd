extends StrikeCarrierCase
## The strike carrier as a capital ship: its sections and what hangs on them (its cradles, its docked fighters), the hulk it
## becomes, who holds its bay door open, and a pooled carrier used for a second raid.

const TYPE: StringName = &"raider_strike_carrier"


# A carrier on its own, no raid: built and spawned as a mission or the line-up would.
func _lone_carrier() -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(TYPE, Factions.RAIDERS, "STRIKE 1", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(Vector3(0.0, 3000.0, 0.0)), Basis.IDENTITY)
	await wait_physics_frames(2)
	return cap


# The carrier of a raid just arrived, its six fighters still on their cradles.
func _arrived_docked() -> CarrierRun:
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	await _fly(1.0)
	assert_eq(run.carrier.pads.docked_count(), 6)
	var complement: CarrierComplement = CarrierComplement.of(run.carrier)
	assert_true(complement == null or not complement.enabled, "a raid brings its own six: the carrier fills no cradle itself")
	return run


func test_it_has_the_frameworks_sections_cradles_and_far_mesh_and_no_craft_of_its_own() -> void:
	var cap: CapitalShip = await _lone_carrier()
	var manifest: Dictionary = MeshAssets.read_manifest(String(TYPE))
	assert_eq(cap.damage.sections.size(), (manifest["sections"] as Array).size(), "every section of its manifest takes damage")
	assert_true(cap.damage.sections.has("reactor") and cap.damage.sections.has("bridge"), "a reactor and a bridge among them")
	assert_not_null(cap.pads, "its cradle dock is the framework's child")
	assert_eq(cap.pads.cradles.count(), 18)
	for i: int in cap.pads.cradles.count():
		assert_true(cap.damage.sections.has(cap.pads.cradles.sections[i]), "cradle %d stands on a section of the hull" % i)
	assert_not_null(cap.pad_doors, "its cradles' craft hold its bay door")
	assert_not_null(cap.hangar, "its bay is a hangar for visiting craft")
	assert_eq(cap.hangar.stock.size(), 0, "with no craft of its own in it: its fighters ride its cradles")
	assert_false(FarMeshRange.lod_of(manifest.get("mesh", {})).is_empty(), "its manifest lists a far mesh")
	assert_eq(ShipCatalog.entry_text(TYPE, "name"), "Raider strike carrier")


func test_a_lost_ring_takes_its_cradles_and_the_fighters_docked_on_them() -> void:
	var run: CarrierRun = await _arrived_docked()
	var cap := run.carrier as CapitalShip
	var pads: CarrierDock = cap.pads
	var index: int = pads.cradles.first_in(CarrierCradles.State.DOCKED)
	var ring: String = pads.cradles.sections[index]
	var on_ring: int = 0
	for i: int in pads.cradles.on_section(ring):
		on_ring += 1 if pads.cradles.states[i] == CarrierCradles.State.DOCKED else 0
	assert_gt(cap.damage.hit_part(ring, (cap.damage.sections[ring] as CapitalSection).max_hp + 1.0), 0.0)
	await wait_physics_frames(3)
	assert_false(cap.damageable.hull.destroyed, "a ring is not what blows it")
	var dead: int = 0
	for body: RigidBody3D in run.fighters:
		dead += 1 if Damageable.of(body).hull.destroyed else 0
	assert_eq(dead, on_ring, "the fighters docked on the ring die with it")
	assert_eq(pads.lost_docked, on_ring)
	assert_eq(pads.docked_count(), 6 - on_ring, "the others ride on")
	for i: int in pads.cradles.on_section(ring):
		assert_eq(pads.cradles.states[i], CarrierCradles.State.LOST, "its cradles take nobody now")
	pads.cradles.set_state(index, CarrierCradles.State.FREE)
	assert_eq(pads.cradles.states[index], CarrierCradles.State.LOST, "and stay lost")


func test_a_hulk_is_a_kill_that_ends_its_raid_keeps_its_fighters_clamped_and_can_be_shot_apart() -> void:
	# Clear of the point it came by (a point whose opener is disabled collapses on whoever is in its mouth), two on its pads.
	var run: CarrierRun = await _bring_in_docked(false)
	var cap := run.carrier as CapitalShip
	run.options["recall_left"] = 0
	for i: int in 2:
		assert_true(cap.pads.dock_now(run.fighters[i] as Ship))
	assert_true(cap.pads.recall(run.fighters[2] as Ship), "one on its way home")
	var launched: int = cap.pads.launches
	var facts := MissionFacts.new()
	facts.setup(main.services)
	var told: Array[CapitalBody] = []
	carriers.carrier_disabled.connect(func(c: CapitalBody) -> void: told.append(c))
	assert_true(cap.scuttle(), "its crew scuttles it")
	await _fly(1.0)
	assert_true(cap.is_hulk())
	assert_eq(run.state, CarrierRun.State.DONE, "its raid is over")
	assert_eq(carriers.runs().size(), 0)
	assert_eq(told, [cap] as Array[CapitalBody], "and it is told as a kill")
	assert_eq(carriers.carriers_disabled, 1)
	assert_eq(int(facts.counts[&"capitals_destroyed"]), 1, "a mission counts it destroyed")
	assert_null(run.departure, "it opens no point to leave by")
	assert_true(cap.is_inside_tree() and cap.visible, "the wreck stays in play")
	assert_eq(carriers.free_count(), carriers.size() - 1, "not back in its pool")
	assert_false(cap.pads.has_power())
	assert_eq(cap.pads.launch_all(), 0, "no power: nothing leaves its cradles")
	assert_eq(cap.pads.scramble(), 0)
	assert_eq(cap.pads.returning_count(), 0, "the one coming home is let go: it fights on")
	await _fly(10.0)
	assert_eq(cap.pads.docked_count(), 2, "the docked ones stay clamped to the hulk")
	assert_eq(cap.pads.launches, launched)
	cap.damageable.kill()
	await _fly(1.0)
	assert_true(cap.damageable.hull.destroyed, "the wreck can still be shot apart")
	assert_eq(cap.pads.lost_docked, 2, "its clamped fighters go with it")
	assert_eq(int(facts.counts[&"capitals_destroyed"]), 1, "and that is no second kill")
	assert_eq(carriers.free_count(), carriers.size(), "destroyed, it is its pool's again")


func test_a_hulk_taken_away_leaves_no_mark_on_the_hull_flown_again() -> void:
	# A mission's skip dismisses the wreck; the pool hands the same hull to the next raid, and killing that one is a kill.
	var run: CarrierRun = await _bring_in_docked(false)
	var cap := run.carrier as CapitalShip
	var facts := MissionFacts.new()
	facts.setup(main.services)
	assert_true(cap.scuttle())
	await _fly(1.0)
	assert_true(carriers.is_wreck(cap))
	assert_eq(int(facts.counts[&"capitals_destroyed"]), 1, "the hulk is a kill")
	carriers.dismiss(cap)
	assert_false(carriers.is_wreck(cap), "taken away: no wreck of a raid any more")
	assert_eq(carriers.free_count(), carriers.size(), "and its pool's again")
	assert_true(_run("transit docked").ok)
	var again: CarrierRun = carriers.runs()[0]
	assert_eq(again.carrier, cap, "the same hull is taken again")
	await _fly(1.0)
	assert_false(cap.is_hulk(), "whole again")
	cap.damageable.kill()
	await _fly(1.0)
	assert_true(cap.damageable.hull.destroyed)
	assert_eq(int(facts.counts[&"capitals_destroyed"]), 2, "destroyed outright on its next raid: a second kill")


func test_a_carrier_destroyed_and_broken_up_comes_back_whole_for_its_next_raid() -> void:
	var run: CarrierRun = await _arrived_docked()
	var cap := run.carrier as CapitalShip
	var blasts: int = main.audio.times_played(&"explosion_capital")
	cap.damageable.kill()
	var wrecks: CapitalWrecks = CapitalWrecks.of(main.world)
	await _fly(1.0)
	assert_true(cap.damageable.hull.destroyed, "destroyed")
	assert_eq(main.audio.times_played(&"explosion_capital"), blasts + 1, "heard once, as a capital going up")
	assert_eq(wrecks.started, 1, "and breaking up, section by section")
	assert_eq(carriers.free_count(), carriers.size(), "the hull itself is its pool's again at once")
	assert_false(cap.surfaces_held(), "off the core's rows")
	# The next raid here comes in where the last one died: its break-up is played out and swept first, so no blast of the old
	# wreck marks the new arrival.
	await _fly(120.0, func() -> bool: return wrecks.playing().is_empty())
	assert_true(wrecks.playing().is_empty(), "its break-up over")
	wrecks.clear()
	assert_true(_run("transit docked").ok)
	var again: CarrierRun = carriers.runs()[0]
	assert_eq(again.carrier, cap, "the same hull is taken again")
	await _fly(1.0)
	assert_true(cap.visible and cap.is_inside_tree(), "in play")
	assert_true(cap.surfaces_held(), "on the core's rows")
	assert_false(cap.damageable.hull.destroyed)
	assert_false(cap.is_hulk())
	assert_eq(cap.damageable.hull.fraction(), 1.0, "whole")
	for section: String in cap.damage.sections:
		assert_eq((cap.damage.sections[section] as CapitalSection).state, CapitalSection.State.INTACT, "%s stands" % section)
	assert_eq(cap.pads.cradles.count_in(CarrierCradles.State.LOST), 0, "every cradle takes a fighter")
	assert_eq(cap.pads.docked_count(), 6, "six aboard")
	for child: Node in cap.get_children():
		if child is RenderPiece or child is MeshInstance3D:
			assert_true((child as Node3D).visible, "%s is drawn" % child.name)
	await _fly(60.0, func() -> bool: return again.state == CarrierRun.State.STANDOFF)
	assert_eq(again.state, CarrierRun.State.STANDOFF, "and its helm flies it")


func test_its_bay_door_stays_open_while_anyone_holds_it() -> void:
	var cap: CapitalShip = await _lone_carrier()
	var bay: String = cap.bay_doors.keys()[0]
	assert_false(cap.bay_door_open(bay), "shut at rest")
	assert_true(cap.set_bay_door(bay, true, true, &"pads"))
	assert_true(cap.set_bay_door(bay, true, true))
	assert_true(cap.bay_door_open(bay))
	cap.set_bay_door(bay, false, true)
	assert_true(cap.bay_door_open(bay), "the hangar lets go: the cradles' craft still hold it")
	cap.set_bay_door(bay, false, true, &"pads")
	assert_false(cap.bay_door_open(bay), "nobody holds it: shut")


func test_a_pooled_carrier_comes_back_whole_for_its_next_raid() -> void:
	var run: CarrierRun = await _arrived_docked()
	var cap := run.carrier as CapitalShip
	var ring: String = cap.pads.cradles.sections[cap.pads.cradles.first_in(CarrierCradles.State.DOCKED)]
	cap.damage.hit_part(ring, (cap.damage.sections[ring] as CapitalSection).max_hp + 1.0)
	assert_true(_run("carrier charge").ok)
	assert_true(_run("carrier recall").ok)
	await _fly(120.0, func() -> bool: return run.state == CarrierRun.State.DONE)
	assert_eq(run.state, CarrierRun.State.DONE, "it jumped out")
	assert_eq(carriers.free_count(), carriers.size(), "back in its pool")
	assert_false(cap.surfaces_held(), "stowed: off the core's rows")
	for left: Combatant in main.ships.alive().duplicate():  # with no pilots they drift where the next carrier comes out
		main.ships.release(left)
	assert_true(_run("transit docked").ok)
	var again: CarrierRun = carriers.runs()[0]
	assert_eq(again.carrier, cap, "the same hull is taken again")
	await _fly(1.0)
	assert_true(cap.surfaces_held(), "in play again")
	assert_eq(cap.damageable.hull.fraction(), 1.0, "whole")
	assert_eq(cap.pads.cradles.count_in(CarrierCradles.State.LOST), 0, "its cradles mended")
	assert_eq(cap.pads.docked_count(), 6)
	await _fly(60.0, func() -> bool: return again.state == CarrierRun.State.STANDOFF)
	assert_eq(again.state, CarrierRun.State.STANDOFF, "and its helm flies it")
