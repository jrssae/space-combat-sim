extends TestSteps
## The lock on the real Minbari ships, in the main scene with the Minbari hostile to the Earth Alliance: a warship and a fighter
## lock the Sharlin at 6 and 3 km, the Nial and the Flyer at 3 and 1.2 km, near and far alike; one friend's lock serves the whole
## side and lasts 5 s after it; the ship is seen as ever but its broadcast is silent to its enemies, on the radar, the far marks,
## the target list and to the AI, until a lock names it; a disabled ship hides no more.

const MINBARI: StringName = &"minbari"
const SHARLIN: StringName = &"minbari_sharlin"
const NIAL: StringName = &"minbari_nial"
const FLYER: StringName = &"minbari_flyer"
const OMEGA: StringName = &"ea_omega"
const KM: float = 1000.0

var main: Main
var core: Object
var _tier_backup: Variant = null


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 200.0 * KM)  # every ship a body, unless a test says otherwise
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	Factions.apply_overrides([{"a": MINBARI, "b": Factions.EARTH_ALLIANCE, "relation": Factions.Relation.HOSTILE}] as Array[Dictionary])
	DebugConsole.flags.invulnerable = true
	core = SimCore.for_tree(get_tree()).core


func after_each() -> void:
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	Factions.apply_overrides([] as Array[Dictionary])
	ContactScan.invalidate()


# A point `ahead_m` past the player's nose and `aside_m` to its right, World-local.
func _at(ahead_m: float, aside_m: float = 0.0) -> Vector3:
	var nose: Basis = main.ship.global_basis
	return main.ship.global_position - nose.z * ahead_m + nose.x * aside_m


# A capital held where it is put, pilot and all.
func _capital(type: StringName, faction: StringName, label: String, at: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, label, main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	main.world.spawn(cap, main.world.to_universe(at), main.ship.global_basis)
	cap.damageable.invulnerable = true
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	return cap


func _craft(type: StringName, label: String, at: Vector3) -> Combatant:
	main.ships.prepare(type, 1)
	var c: Combatant = main.ships.acquire(label, main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity(), IdleBrain.new(), type)
	c.damageable.invulnerable = true
	return c


# Puts `body` at `at`, still against the place, and lets the next shared pass run (every 15 ticks).
func _put(body: RigidBody3D, at: Vector3, ticks: int = 17) -> void:
	body.global_position = at
	body.linear_velocity = main.world.rest_velocity()
	await _ticks(ticks)


func _state(viewer: Node, target: Targetable) -> PackedInt64Array:
	return Stealth.lock_state(viewer.get_instance_id(), target.get_instance_id())


func _locked(viewer: Node, target: Targetable) -> bool:
	return _state(viewer, target)[Stealth.Lock.LOCKED] != 0


func test_the_real_ships_are_locked_at_their_distances() -> void:
	var omega: CapitalShip = _capital(OMEGA, Factions.EARTH_ALLIANCE, "EAS TEST", _at(0.0, 60.0 * KM))
	var sharlin: CapitalShip = _capital(SHARLIN, MINBARI, "SHARLIN", _at(30.0 * KM))
	var targets: Array[Array] = [[sharlin, sharlin.targetable, 6.0, 3.0]]
	for type: StringName in [NIAL, FLYER]:
		var c: Combatant = _craft(type, String(type).to_upper(), _at(-30.0 * KM, 5.0 * KM * targets.size()))
		targets.append([c.ship, c.targetable, 3.0, 1.2])
	await _ticks(3)
	for entry: Array in targets:
		var body: RigidBody3D = entry[0]
		var marker: Targetable = entry[1]
		for viewer: Array in [[omega, float(entry[2])], [main.ship, float(entry[3])]]:
			var from: Vector3 = (viewer[0] as Node3D).global_position
			var away: Vector3 = main.ship.global_basis.y  # up, where nothing else is
			var range_m: float = float(viewer[1]) * KM
			await _put(body, from + away * (range_m + 60.0), 3)
			assert_eq(_state(viewer[0], marker)[Stealth.Lock.NEEDED], 1)
			assert_false(_locked(viewer[0], marker), "%s from %s: 60 m past %.1f km" % [marker.display_name, viewer[0].name, viewer[1]])
			await _put(body, from + away * (range_m - 60.0), 3)
			assert_true(_locked(viewer[0], marker), "%s from %s: 60 m inside %.1f km" % [marker.display_name, viewer[0].name, viewer[1]])
			# Out of the way until a side's lock on it has run out, so the next viewer sees with its own eyes.
			await _put(body, _at(-40.0 * KM, 9.0 * KM), 320 if body == sharlin else 1)


func test_one_friend_locks_the_sharlin_for_the_whole_side_and_the_lock_lasts_five_seconds() -> void:
	var sharlin: CapitalShip = _capital(SHARLIN, MINBARI, "SHARLIN", _at(9.0 * KM))
	var omega: CapitalShip = _capital(OMEGA, Factions.EARTH_ALLIANCE, "EAS TEST", _at(0.0, 3.0 * KM))
	var scout: Combatant = _craft(ShipPool.ALLY_TYPE, "ALPHA 2", _at(5.5 * KM))
	await _ticks(17)
	assert_false(_locked(omega, sharlin.targetable) or _locked(main.ship, sharlin.targetable), "no one is near enough")
	assert_eq(Stealth.spotted(sharlin.get_instance_id()), Stealth.Spotted.HIDDEN)
	await _put(scout.ship, sharlin.global_position + main.ship.global_basis.z * 2.5 * KM)
	for viewer: Node in [omega, main.ship]:
		assert_eq(Array(_state(viewer, sharlin.targetable)), [1, 1, scout.ship.get_instance_id(), 0], "%s has the scout's lock" % viewer.name)
	assert_eq(Array(_state(scout.ship, sharlin.targetable)), [1, 1, scout.ship.get_instance_id(), 1], "the scout gives it")
	assert_eq(Stealth.spotted(sharlin.get_instance_id()), Stealth.Spotted.SPOTTED)
	var beat: int = SimClock.ticks
	await _put(scout.ship, _at(-2.0 * KM), 1)
	while _locked(main.ship, sharlin.targetable) and SimClock.ticks < beat + 600:
		await get_tree().physics_frame
	assert_between(SimClock.ticks - beat, 300 - 16, 300 + 3, "5 s after the last look at it (one every 15 ticks)")
	assert_eq(Stealth.spotted(sharlin.get_instance_id()), Stealth.Spotted.HIDDEN)


func test_a_nials_lock_is_not_shared() -> void:
	var nial: Combatant = _craft(NIAL, "NIAL 1", _at(4.0 * KM))
	var scout: Combatant = _craft(ShipPool.ALLY_TYPE, "ALPHA 2", _at(3.2 * KM))
	await _ticks(17)
	assert_true(_locked(scout.ship, nial.targetable))
	assert_false(_locked(main.ship, nial.targetable), "each ship for itself")
	assert_eq(Stealth.spotted(nial.ship.get_instance_id()), Stealth.Spotted.SPOTTED)


func test_a_far_sharlin_and_a_far_friend_play_by_the_same_rule() -> void:
	var sharlin: CapitalShip = _capital(SHARLIN, MINBARI, "SHARLIN", _at(20.0 * KM))
	var omega: CapitalShip = _capital(OMEGA, Factions.EARTH_ALLIANCE, "EAS TEST", _at(14.5 * KM))
	Settings.set_value(&"tier_radius_m", 5.0 * KM)
	await _ticks(20)
	assert_true(sharlin.is_tier_parked() and omega.is_tier_parked(), "both are far rows")
	assert_eq(Array(_state(main.ship, sharlin.targetable)), [1, 1, omega.get_instance_id(), 0], "the far cruiser gives the player the lock")


func test_the_sharlin_is_seen_but_silent_until_it_is_locked_and_then_it_is_named() -> void:
	var sharlin: CapitalShip = _capital(SHARLIN, MINBARI, "SHARLIN", _at(9.0 * KM))
	var id: int = sharlin.targetable.get_instance_id()
	await _ticks(17)
	assert_gt(sharlin.targetable.broadcast_range_m, 40.0 * KM, "a destroyer broadcasts far")
	assert_false(core.hears(main.ship.get_instance_id(), id))
	var radar: RadarContacts = RadarContacts.gather(get_tree(), main.ship, 25.0 * KM)
	assert_true(radar.ids.has(id), "it is on the radar")
	assert_eq(radar.reach[radar.ids.find(id)], 0.0, "as an unknown contact")
	var targeting: TargetingController = main.ship.targeting
	assert_true(targeting.select_id(id), "it can be selected")
	await _ticks(2)
	assert_false(targeting.selection_identified, "without a name")
	assert_eq(_mark(id)["label"], TargetMenu.UNKNOWN_LABEL)
	assert_true(bool(_mark(id)["unknown"]))
	# A friend's lock names it, at any distance.
	var scout: Combatant = _craft(ShipPool.ALLY_TYPE, "ALPHA 2", sharlin.global_position + main.ship.global_basis.z * 2.5 * KM)
	await _ticks(17)
	radar = RadarContacts.gather(get_tree(), main.ship, 25.0 * KM)
	assert_gt(radar.reach[radar.ids.find(id)], 0.0, "known on the radar")
	assert_true(targeting.selection_identified, "the lock names the ship")
	assert_false(bool(_mark(id)["unknown"]))
	assert_ne(_mark(id)["label"], TargetMenu.UNKNOWN_LABEL)
	assert_true(scout.ship.is_inside_tree())


func test_past_the_sensors_a_sharlin_is_not_there_and_a_neutral_one_nearer_is_named() -> void:
	var sharlin: CapitalShip = _capital(SHARLIN, MINBARI, "SHARLIN", _at(30.0 * KM))
	var id: int = sharlin.targetable.get_instance_id()
	await _ticks(17)
	assert_true(_mark(id).is_empty(), "no far mark")
	assert_false(RadarContacts.gather(get_tree(), main.ship, 25.0 * KM).ids.has(id), "no radar contact")
	assert_false(main.ship.targeting.select_id(id), "no target")
	assert_null(TargetScan.nearest_hostile(get_tree(), main.ship, main.ship.global_position, Factions.EARTH_ALLIANCE, 25.0 * KM))
	assert_false(_heard_by_ai(id), "the AI hears nothing")
	Settings.set_value(&"tier_radius_m", 5.0 * KM)
	await _ticks(17)
	assert_true(sharlin.is_tier_parked())
	assert_eq(TierTargets.gather(get_tree(), main.ship.global_position, main.ship.get_instance_id(), 25.0 * KM).ids.find(id), -1, "nor as a far row")
	assert_false(_heard_by_ai(id))
	Factions.apply_overrides([{"a": MINBARI, "b": Factions.EARTH_ALLIANCE, "relation": Factions.Relation.NEUTRAL}] as Array[Dictionary])
	await _ticks(17)
	assert_eq(_state(main.ship, sharlin.targetable)[Stealth.Lock.NEEDED], 0, "a neutral's ship takes no lock")
	assert_false(core.hears(main.ship.get_instance_id(), id), "a stranger's is heard no farther than the sensors see")
	assert_false(main.ship.targeting.select_id(id))
	Settings.set_value(&"tier_radius_m", 200.0 * KM)
	await _ticks(17)
	await _put(sharlin, _at(24.0 * KM), 17)
	assert_true(core.hears(main.ship.get_instance_id(), id))
	assert_true(_heard_by_ai(id))
	assert_eq(_mark(id)["label"], sharlin.targetable.class_label if not sharlin.targetable.class_label.is_empty() else "SHARLIN")
	assert_true(main.ship.targeting.select_id(id))
	Settings.set_value(&"tier_radius_m", 5.0 * KM)
	await _ticks(17)
	assert_true(sharlin.is_tier_parked())
	assert_gt(TierTargets.gather(get_tree(), main.ship.global_position, main.ship.get_instance_id(), 25.0 * KM).ids.find(id), -1)


func test_a_pilot_loses_a_selected_sharlin_past_its_sensors() -> void:
	var sharlin: CapitalShip = _capital(SHARLIN, MINBARI, "SHARLIN", _at(15.0 * KM))
	var pilot: Combatant = _craft(ShipPool.ALLY_TYPE, "ALPHA 2", _at(0.0, 200.0))
	await _ticks(17)
	var targeting: TargetingController = pilot.ship.targeting
	assert_true(targeting.select_id(sharlin.targetable.get_instance_id()))
	await _ticks(5)
	assert_eq(targeting.selected_id(), sharlin.targetable.get_instance_id(), "in reach it stays selected")
	await _put(sharlin, _at(35.0 * KM), 5)
	assert_gt(sharlin.targetable.broadcast_range_m, 40.0 * KM, "its broadcast would reach")
	assert_ne(targeting.selected_id(), sharlin.targetable.get_instance_id(), "but nobody hears it")


func test_the_menu_lists_a_sharlins_parts_only_with_a_lock() -> void:
	var sharlin: CapitalShip = _capital(SHARLIN, MINBARI, "SHARLIN", _at(9.0 * KM))
	var id: int = sharlin.targetable.get_instance_id()
	await _ticks(17)
	assert_eq(main.target_menu._subsystems_of(id).size(), 0, "a ship without a name shows no parts")
	var scout: Combatant = _craft(ShipPool.ALLY_TYPE, "ALPHA 2", sharlin.global_position + main.ship.global_basis.z * 2.5 * KM)
	await _ticks(17)
	assert_gt(main.target_menu._subsystems_of(id).size(), 0, "the scout's lock tells them")
	assert_true(scout.ship.is_inside_tree())


func test_a_disabled_sharlin_hides_no_more() -> void:
	var sharlin: CapitalShip = _capital(SHARLIN, MINBARI, "SHARLIN", _at(9.0 * KM))
	await _ticks(17)
	assert_eq(Stealth.spotted(sharlin.get_instance_id()), Stealth.Spotted.HIDDEN)
	SimCore.set_disabled(sharlin.get_instance_id(), true)
	await _ticks(2)
	assert_eq(Array(_state(main.ship, sharlin.targetable)), [0, 1, 0, 0])
	assert_eq(Stealth.spotted(sharlin.get_instance_id()), Stealth.Spotted.NO_STEALTH)
	assert_eq(sharlin.targetable.broadcast_to(main.ship.get_instance_id()), 0.0, "past 7.5 km it is an unknown contact, as any enemy warship")
	await _put(sharlin, _at(7.0 * KM), 2)
	assert_gt(sharlin.targetable.broadcast_to(main.ship.get_instance_id()), 0.0, "nearer it is known, with no lock")


func test_the_console_tells_and_sets_it() -> void:
	var omega: CapitalShip = _capital(OMEGA, MINBARI, "TARGET", _at(9.0 * KM))
	await _ticks(17)
	assert_true(main.ship.targeting.select_id(omega.targetable.get_instance_id()))
	assert_string_contains(_console("get stealth.target").text(), "not needed")
	assert_true(_console("stealth set big").ok)
	await _ticks(17)
	assert_string_contains(_console("get stealth.target").text(), "none")
	var scout: Combatant = _craft(ShipPool.ALLY_TYPE, "ALPHA 2", omega.global_position + main.ship.global_basis.z * 2.5 * KM)
	await _ticks(17)
	assert_string_contains(_console("get stealth.target").text(), "from ALPHA 2")
	assert_string_contains(_console("stealth").text(), "TARGET: earth_alliance from ALPHA 2")
	assert_true(scout.ship.is_inside_tree())
	assert_string_contains(_console("get stealth.own").text(), "none")
	assert_true(_console("stealth set small player").ok)
	await _ticks(2)
	assert_string_contains(_console("get stealth.own").text(), "hidden")
	assert_true(_console("stealth set none player").ok)
	assert_true(_console("stealth set none").ok)
	await _ticks(2)
	assert_string_contains(_console("get stealth.target").text(), "not needed")


# The far mark of the capital with marker `id`, empty when the HUD is not offered it.
func _mark(id: int) -> Dictionary:
	for c: Dictionary in CapitalContacts.gather(get_tree(), main.ship, 50.0 * KM):
		if int(c["id"]) == id:
			return c
	return {}


# Whether an AI pilot in the player's place hears the target with marker `id`.
func _heard_by_ai(id: int) -> bool:
	ContactScan.invalidate()
	for c: Contact in ContactScan.shared_broadcasts().broadcasts_for(main.ship.get_instance_id(), main.ship.global_position,
			Factions.EARTH_ALLIANCE):
		if c.id == id:
			return true
	return false
