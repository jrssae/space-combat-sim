extends TestSteps
## A big ship whose three bow barrels fire as one beam, with four locked plasma guns, a ring of missile racks and small maneuvering jets,
## under the player and under a brain, in the real main scene. It is the framework's gray test cruiser with a weapon list and jets of the
## test's own, so it holds for any hull that brings them.

const CRUISER: StringName = &"capital_test_cruiser"
const SPEC_PATH: String = "res://assets/ships/capital_test_cruiser.tres"
const FITTED: String = "user://test_fused_beam_hardpoints.json"
const BEAM: String = "drazi_particle_beam"
const PLASMA: String = "drazi_plasma_medium"
const RACK: String = "drazi_missile"
const RACKS: int = 12
const TIPS: Array = [[0.0, -14.0, -150.0], [12.0, 14.0, -150.0], [-12.0, 14.0, -150.0]]

var main: Main = null
var _spec: ShipSpec = null
var _tier_backup: Variant = null


# The cruiser's spec with its hardpoints read from the test's file.
class FittedSpec:
	extends ShipSpec

	func hardpoints_path() -> String:
		return FITTED


func before_all() -> void:
	var file: String = FileAccess.get_file_as_string((load(SPEC_PATH) as ShipSpec).hardpoints_path())
	var hardpoints: Dictionary = JSON.parse_string(file)
	hardpoints["weapons"] = _weapons()
	hardpoints["bays"] = []
	hardpoints["jets"] = []
	for jet: Array in [["jet_r", 25.0, 0.0], ["jet_l", -25.0, 0.0], ["jet_low", 0.0, -20.0]]:
		(hardpoints["jets"] as Array).append({"name": jet[0], "section": "reactor", "position": [jet[1], jet[2], 130.0], "thrust": [0.0, 0.0, -1.0],
				"exhaust": [0.0, 0.0, 1.0], "radius_m": 1.0, "throat": {"half_m": [1.0, 1.0], "floor": 0.8, "depth_m": 1.0}})
	var out: FileAccess = FileAccess.open(FITTED, FileAccess.WRITE)
	out.store_string(JSON.stringify(hardpoints))
	out.close()


func after_all() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FITTED))


func before_each() -> void:
	get_tree().paused = false
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)
	CapitalHangar.stocked_on_spawn = false
	DebugConsole.flags.invulnerable = true
	var real := load(SPEC_PATH) as ShipSpec
	_spec = FittedSpec.new()
	for property: Dictionary in real.get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			_spec.set(property["name"], real.get(property["name"]))
	_spec.main_plumes = false
	_spec.take_over_path(SPEC_PATH)  # whoever loads the cruiser's spec gets this one


func after_each() -> void:
	if main != null:
		main.debug_fire = false
	_spec = null
	ResourceLoader.load(SPEC_PATH, "", ResourceLoader.CACHE_MODE_REPLACE)
	Settings.set_value(&"tier_radius_m", _tier_backup)
	CapitalHangar.stocked_on_spawn = true
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


static func _weapons() -> Array:
	var out: Array = [{"name": "beam", "kind": "beam", "weapon": BEAM, "section": "bow", "position": TIPS[0], "more_tips": TIPS.slice(1),
			"forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0], "arc_deg": 0.0, "crosses_ahead": true, "nearest_crossing_m": 400.0}]
	for at: Array in [[40.0, 6.0], [40.0, -6.0], [-40.0, 6.0], [-40.0, -6.0]]:
		out.append({"name": "plasma_%d" % out.size(), "kind": "turret", "weapon": PLASMA, "section": "bow", "position": [at[0], at[1], -120.0],
				"forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0], "traverse_deg": 0.0, "elevation_deg": [0.0, 0.0], "barrel_m": 10.0, "barrels": 1,
				"crosses_ahead": true, "nearest_crossing_m": 400.0})
	for k: int in RACKS:
		var way := Vector2.from_angle(TAU * k / RACKS)
		out.append({"name": "rack_%d" % k, "kind": "missile", "weapon": RACK, "section": "magazine", "position": [30.0 * way.x, 30.0 * way.y, -20.0],
				"forward": [way.x, way.y, 0.0], "up": [0.0, 0.0, -1.0], "cells": [1, 1], "cell_m": 2.0})
	return out


func _main(player: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.player_ship = player
	add_child_autofree(main)
	await _ticks(3)


# A silent Hyperion that does not die, `at` in the frame of `from`.
func _target(from: Node3D, at: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.EARTH_ALLIANCE, "Target", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(from.global_transform * at), from.global_basis.rotated(from.global_basis.y, PI / 2.0))
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	cap.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	return cap


# Checks that the lines shown are one shot of `cap`: one from each barrel, all to one place, sharing the beam's width.
func _assert_one_shot(cap: CapitalShip, lines: Array[BeamDraw.Line]) -> void:
	assert_eq(lines.size(), TIPS.size(), "a line from each barrel")
	var width: float = 0.0
	for k: int in lines.size():
		var from: Vector3 = cap.global_transform.affine_inverse() * (main.world.global_transform * lines[k].from)
		assert_almost_eq(from, Vector3(TIPS[k][0], TIPS[k][1], TIPS[k][2]), Vector3.ONE * 5.0, "from barrel %d" % k)
		assert_eq(lines[k].to, lines[0].to, "to the same place")
		width += lines[k].width_m
	assert_almost_eq(width, WeaponSpec.of_weapon(StringName(BEAM)).beam_width_m, 1e-4)


func _next_mode() -> void:
	(main.input_source as FakeInputSource).hold(InputAdapter.WEAPON_NEXT)
	await _ticks(2)
	(main.input_source as FakeInputSource).release(InputAdapter.WEAPON_NEXT)
	await _ticks(2)


# Takes the ship's bridge, so it drifts without power.
func _disable(cap: CapitalShip) -> void:
	for section: String in cap.damage.sections:
		if (cap.damage.sections[section] as CapitalSection).kind == CapitalSection.BRIDGE:
			cap.damage.hit(section, Vector3.ZERO, 1.0e6)


func test_the_player_fires_all_three_on_the_trigger() -> void:
	await _main(CRUISER)
	var seat := main.ship as FlownCapital
	assert_eq(Array(seat.weapons.mode_names()), ["guns", "beams", "missiles"])
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var fired: Dictionary = {}
	guns.shot_fired.connect(func(_at: Vector3, weapon: String, _ship: int) -> void: fired[weapon] = int(fired.get(weapon, 0)) + 1)
	await _ticks(60)
	assert_eq([fired, guns.missiles_launched], [{}, 0], "nothing by itself")
	main.debug_fire = true
	await _ticks(20)
	main.debug_fire = false
	assert_eq(fired, {PLASMA: 4}, "one bolt from each barrel")
	await _next_mode()
	main.debug_fire = true
	var lines: Array[BeamDraw.Line] = []
	for _k: int in 90:
		await _ticks(1)
		lines = BeamDraw.of(main.world).lines_shown()
		if not lines.is_empty():
			break
	main.debug_fire = false
	_assert_one_shot(seat.capital, lines)
	await _next_mode()
	main.debug_fire = true
	await _ticks(20)
	main.debug_fire = false
	assert_eq(guns.missiles_launched, RACKS, "one from every rack")


func test_a_brain_lands_all_three_on_a_warship() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	var cap: CapitalShip = CapitalShip.create(CRUISER, Factions.RAIDERS, "Brain", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(main.ship.global_transform * Vector3(0.0, 0.0, -3000.0)), main.ship.global_basis)
	var enemy: CapitalShip = _target(cap, Vector3(0.0, 0.0, -2500.0))
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var bolts: Array[int] = [0]
	guns.shot_fired.connect(func(_at: Vector3, weapon: String, ship: int) -> void: bolts[0] += int(weapon == PLASMA and ship == cap.get_instance_id()))
	beams.set_hit_log(true)
	var shown: Array[BeamDraw.Line] = []
	for _k: int in 60 * 40:
		await _ticks(1)
		if shown.is_empty():
			shown = BeamDraw.of(main.world).lines_shown()
		if beams.hit_log_size() > 0 and bolts[0] > 0 and guns.missiles_launched > 0:
			break
	assert_gt(beams.hit_log_size(), 0, "its beam landed")
	assert_gt(bolts[0], 0, "its plasma guns fired")
	assert_gt(guns.missiles_launched, 0, "its racks launched")
	_assert_one_shot(cap, shown)
	if beams.hit_log_size() > 0:
		var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(BEAM))
		assert_almost_eq(float(beams.hit_log()[0][3]), spec.damage * BeamMounts.damage_scale(CRUISER, spec), 0.01, "one shot's damage, not three")
	assert_false(enemy.damageable.hull.destroyed)


func test_the_jets_follow_the_turn_and_go_out() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	var cap: CapitalShip = CapitalShip.create(CRUISER, Factions.EARTH_ALLIANCE, "Jets", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(main.ship.global_transform * Vector3(0.0, 0.0, -2000.0)), main.ship.global_basis)
	var rest: Vector3 = main.world.rest_velocity()
	var bow: Basis = cap.global_basis
	cap.set_course(-bow.z, rest)
	var jets: CapitalJets = CapitalJets.jets_of(cap)
	assert_not_null(jets)
	await _ticks(60)
	assert_eq(jets.glow_count(), 3)
	assert_eq(jets.multimesh.visible_instance_count, 0, "holding its bow: dark, nothing drawn")
	cap.set_course(-bow.z.rotated(bow.y, deg_to_rad(60.0)), rest)  # to port
	var most: Array[float] = [0.0, 0.0, 0.0]
	for _k: int in 60:
		await _ticks(1)
		for i: int in 3:
			most[i] = maxf(most[i], jets.glow_level(i))
	assert_gt(most[0], 0.3, "the starboard jet pushes the bow to port")
	assert_lt(most[1], 0.1, "the port one does not")
	assert_true(jets.instance_transform(0).basis.y.normalized().is_equal_approx(Vector3.BACK), "its plume goes aft")
	assert_string_contains(jets.describe(), "of 3 lit")
	cap.set_course(-bow.z.rotated(bow.y, deg_to_rad(-90.0)), rest)
	_disable(cap)
	await _ticks(90)
	assert_eq(jets.glow_level(0) + jets.glow_level(1) + jets.glow_level(2), 0.0, "a hulk's are out")


func test_a_jet_goes_out_with_its_section_in_the_middle_of_a_steady_turn() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	var cap: CapitalShip = CapitalShip.create(CRUISER, Factions.EARTH_ALLIANCE, "Jets", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(main.ship.global_transform * Vector3(0.0, 0.0, -2000.0)), main.ship.global_basis)
	var jets: CapitalJets = CapitalJets.jets_of(cap)
	jets._sections[0] = "bow"  # the others stay on the reactor
	var bow: Basis = cap.global_basis
	cap.set_course(-bow.z.rotated(bow.y, deg_to_rad(120.0)), main.world.rest_velocity())
	for _k: int in 120:
		await _ticks(1)
		if jets._settled and jets.glow_level(0) > 0.3:
			break
	assert_gt(jets.glow_level(0), 0.3)
	var asked: Vector3 = jets._asked
	cap.damage.hit("bow", Vector3.ZERO, 1.0e6)
	await _ticks(20)
	assert_eq(jets._asked, asked, "the same turn still")
	assert_lt(jets.glow_level(0), 0.1)


func test_a_hull_with_no_jets_gets_none() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	var cap: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.EARTH_ALLIANCE, "None", Vector3.ZERO)
	assert_null(CapitalJets.jets_of(cap))
	cap.free()
