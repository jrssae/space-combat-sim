extends TestSteps
## What the two Drazi hawks, the Warbird and the Sunhawk, are held to in the real main scene, on the generated asset: a hawk spawns from its
## catalog entry as a cruiser, its three fuselage barrels fire one beam, its pod guns and its twelve racks fire at a warship ahead under its
## own brain, its drive shows no plume and its pods' jets burn as it turns. A ship's own test extends this and names the ship.

const DRAZI: StringName = &"drazi"

var main: Main
var _tier_backup: Variant = null


# The ship under test.
func type() -> StringName:
	return &""


func before_each() -> void:
	get_tree().paused = false
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)  # every ship here a real body
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


# A capital `ahead_m` along the player's nose, its bow along the player's turned by `yaw_deg`; it holds still, or its brain flies it.
func _spawn(id: StringName, faction: StringName, ahead_m: float, yaw_deg: float = 0.0, brain: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(id, faction, "%s %s" % [id, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % id)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	var basis: Basis = nose.rotated(nose.y, deg_to_rad(yaw_deg))
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), basis)
	if not brain:
		cap.set_course(-basis.z, rest)
	return cap


func test_it_spawns_as_a_cruiser_with_its_loadout_no_plume_and_six_jets() -> void:
	var cap: CapitalShip = _spawn(type(), DRAZI, 3000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq([cap.faction, cap.capital_class], [DRAZI, &"cruiser"])
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(type()))["hull"]), "the loadout's hull points")
	assert_eq(cap.damage.sections.size(), 12)
	var beams: Array[Dictionary] = BeamMounts.of_hardpoints(cap.hardpoints(), type())
	assert_eq(beams.map(func(m: Dictionary) -> String: return m["weapon"]), ["drazi_particle_beam"])
	assert_eq((beams[0]["more_tips"] as PackedVector3Array).size(), 2, "from three barrels")
	assert_not_null(CapitalPlumes.of(cap).drive_light, "its light is its drive")
	assert_null(CapitalPlumes.of(cap).multimesh, "and draws no plume")
	assert_almost_eq(cap.spec.engine_idle_glow, 0.2, 1e-6)
	assert_not_null(CapitalJets.jets_of(cap))
	assert_eq((cap.hardpoints()["jets"] as Array).size(), 6)
	assert_false(cap.spec.can_open_jump_point, "it goes by gate")


func test_its_jets_burn_as_it_turns_and_are_dark_on_course() -> void:
	var cap: CapitalShip = _spawn(type(), DRAZI, 3000.0)
	if cap == null:
		return
	await wait_physics_frames(120)
	var jets: CapitalJets = CapitalJets.jets_of(cap)
	assert_eq(jets.multimesh.visible_instance_count, 0, "on its course")
	cap.set_course(cap.global_basis.x, main.world.rest_velocity())
	var most: float = 0.0
	for k: int in 60:
		await get_tree().physics_frame
		await get_tree().process_frame
		for i: int in jets.glow_count():
			most = maxf(most, jets.glow_level(i))
	assert_gt(most, 0.3, "while it comes about")
	assert_ne(jets.multimesh.visible_instance_count, 0, "and drawn")


func test_its_brain_turns_its_bow_to_a_warship_and_every_weapon_lands() -> void:
	var enemy: CapitalShip = _spawn(&"ea_hyperion", Factions.EARTH_ALLIANCE, 4500.0)
	var cap: CapitalShip = _spawn(type(), Factions.RAIDERS, 2000.0, 90.0, true)
	if cap == null or enemy == null:
		return
	enemy.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(enemy, true)
	CapitalBeams.of(main.world).hold(enemy, true)
	var most_lines: int = 0
	var landed: Array[int] = [0]
	enemy.damageable.hits_landed.connect(func(summary: HitSummary) -> void: landed[0] += summary.hits if summary.last_shooter == cap.get_instance_id() else 0)
	for k: int in 60 * 40:
		await get_tree().physics_frame
		most_lines = maxi(most_lines, BeamDraw.of(main.world).lines_shown().size())
		if landed[0] > 0 and most_lines >= 3:
			break
	assert_eq(most_lines, 3, "one shot, a line from each barrel")
	assert_gt(landed[0], 0, "it lands")
	assert_gt(-cap.global_basis.z.dot((enemy.global_position - cap.global_position).normalized()), 0.9, "with its bow on it")


func test_its_captain_lets_one_missile_go_at_a_time() -> void:
	var enemy: CapitalShip = _spawn(&"ea_hyperion", Factions.EARTH_ALLIANCE, 4500.0)
	var cap: CapitalShip = _spawn(type(), Factions.RAIDERS, 2000.0)
	if cap == null or enemy == null:
		return
	enemy.damageable.invulnerable = true
	for ship: CapitalShip in [cap, enemy]:
		CapitalBeams.of(main.world).hold(ship, true)
	CapitalGuns.of(main.world).hold(enemy, true)
	CapitalGuns.of(main.world).hold_interceptors(enemy, true)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var at: Array[int] = []
	for tick: int in 60 * 14:
		var before: int = guns.missiles_launched
		await get_tree().physics_frame
		for _k: int in guns.missiles_launched - before:
			at.append(tick)
	assert_between(at.size(), 11, 15, "about one a second, as many as its racks' cycle gives")
	for k: int in range(1, at.size()):
		assert_gt(at[k] - at[k - 1], 57, "never two together")
