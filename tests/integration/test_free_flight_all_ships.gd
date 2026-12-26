extends TestSteps
## Every free-flight ship is playable (M10-T100, Q119): each one in `FreeFlightShips` is swapped in on one free flight and
## checked as the player flies it: a flight spec with mass and thrust on every axis, the chase camera clear of the hull,
## guns that fire exactly when the spec arms the hull (an unarmed hull's trigger does nothing; a capital's are its own), and a respawn in the same hull.
## Each also starts a free flight as the first hull, leading a wing only in a Starfury or a Thunderbolt (Q120).

var main: Main = null


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	if main != null:
		main.debug_fire = false


func _main() -> Main:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	add_child_autofree(main)
	await _ticks(2)
	return main


## The pilot's every control moves the ship on its own spec and thrusters: forward, back, both strafes and the three turns.
func test_every_ship_has_thrust_and_torque_on_every_axis() -> void:
	for type: StringName in FreeFlightShips.types():
		var spec: ShipSpec = ShipCatalog.hull_spec(type)
		assert_not_null(spec, "%s has a spec" % type)
		if spec == null:
			continue
		assert_gt(spec.mass, 0.0, "%s has mass" % type)
		var layout: ThrusterLayout = _layout_of(type, spec)
		assert_true(layout.valid, "%s: %s" % [type, layout.error])
		if not layout.valid:
			continue
		var model := FlightModel.new(spec, layout)
		var axes: Dictionary = {
			"forward": _force(model, 1.0, 0.0, Vector2.ZERO).z < 0.0,
			"back": _force(model, 0.0, 1.0, Vector2.ZERO).z > 0.0,
			"sway": absf(_force(model, 0.0, 0.0, Vector2(1.0, 0.0)).x) > 0.0,
			"heave": absf(_force(model, 0.0, 0.0, Vector2(0.0, 1.0)).y) > 0.0,
			"pitch": absf(_torque(model, Vector3(1.0, 0.0, 0.0)).x) > 0.0,
			"yaw": absf(_torque(model, Vector3(0.0, 1.0, 0.0)).y) > 0.0,
			"roll": absf(_torque(model, Vector3(0.0, 0.0, 1.0)).z) > 0.0,
		}
		for axis: String in axes:
			assert_true(axes[axis], "%s answers %s" % [type, axis])


# A ship's thrusters from its hardpoints, a capital's as its flight step reads them.
func _layout_of(type: StringName, spec: ShipSpec) -> ThrusterLayout:
	if not ShipCatalog.is_capital(type):
		return Hardpoints.load_file(spec.hardpoints_path()).thruster_layout()
	return CapitalPropulsion.layout(JSON.parse_string(FileAccess.get_file_as_string(spec.hardpoints_path())), false, CapitalPropulsion.is_gravitic(spec))


func _force(model: FlightModel, main_level: float, retro_level: float, strafe: Vector2) -> Vector3:
	var cmd := FlightCommand.new()
	cmd.main_left = main_level
	cmd.main_right = main_level
	cmd.retro_left = retro_level
	cmd.retro_right = retro_level
	cmd.strafe = strafe
	return model.compute(cmd, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, true, 1.0 / 60.0).force_b


func _torque(model: FlightModel, rot: Vector3) -> Vector3:
	var cmd := FlightCommand.new()
	cmd.rot = rot
	return model.compute(cmd, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, true, 1.0 / 60.0).torque_b


## Each ship starts a free flight as the player's first hull, with a clean log: in a Starfury or a Thunderbolt it leads
## ALPHA, in any other hull it flies alone (Q120).
func test_every_ship_starts_a_free_flight() -> void:
	for type: StringName in FreeFlightShips.types():
		var started := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
		started.input_source = FakeInputSource.new()
		started.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
		started.waves_auto_start = false
		started.raider_pool_size = 1
		started.player_ship = type
		add_child(started)
		await _ticks(2)
		assert_eq(started.player_type(), type, "%s starts" % type)
		assert_true(started.player_alive, "%s is in play" % type)
		var wing: Wing = started.wings.player_wing()
		if ShipCatalog.is_wing_hull(type):
			assert_true(wing != null and wing.leader == started.combatant, "%s leads ALPHA" % type)
		else:
			assert_null(wing, "%s flies alone" % type)
		started.queue_free()
		await _ticks(1)
	assert_push_error_count(0)


## Each ship, swapped in as the pause menu does: the camera sits outside it, it fires when armed, and it respawns as itself.
func test_every_ship_flies_fires_and_respawns_as_the_player() -> void:
	await _main()
	for type: StringName in FreeFlightShips.types():
		assert_eq(main.ship_swap.swap_to(type), "", "%s swaps in" % type)
		await _ticks(2)
		var ship: Ship = main.ship
		assert_eq(main.player_type(), type)
		assert_eq(ship.spec, ShipCatalog.hull_spec(type), "%s flies its own spec" % type)
		assert_false(ship.lean, "%s is built as the player's ship, not the AI's lean one" % type)
		assert_not_null(ship.get_flight_output(), "%s has a flight model" % type)
		_assert_chase_camera_clear(type, ship)
		if not ShipCatalog.is_capital(type):  # a capital's own guns: test_flown_capital
			await _assert_fires_when_armed(type, ship)
		main.respawn()
		await _ticks(2)
		assert_eq(main.ship, ship, "%s respawns as the same hull" % type)
		assert_eq(main.player_type(), type)


# The chase camera stands outside the sphere round the hull, so no part of any hull fills the view from inside.
func _assert_chase_camera_clear(type: StringName, ship: Ship) -> void:
	main.camera_rig.snap_chase()
	var cam: Vector3 = main.camera_rig.chase_camera.global_position
	var away: float = cam.distance_to(ship.global_position)
	assert_gt(away, ship.bounding_radius(), "%s: the chase camera (%.1f m out) clears the hull (%.1f m)" % [type, away,
			ship.bounding_radius()])


# A held trigger fires an armed hull's guns, a tap those whose hold raises the shield; on an unarmed hull it fires nothing (and logs nothing).
func _assert_fires_when_armed(type: StringName, ship: Ship) -> void:
	var armed: bool = ship.spec.weapon != null
	assert_eq(not ship.get_muzzles().is_empty(), armed, "%s has muzzles exactly when its spec names a gun" % type)
	var shots: Array[int] = [0]
	var count := func(_muzzle: int, _at: Vector3) -> void: shots[0] += 1
	main.cannon.shot_fired.connect(count)
	var taps: bool = armed and ship.spec.weapon.gathers()
	main.debug_fire = true
	await _ticks(5 if taps else 30)
	main.debug_fire = false
	await _ticks(25 if taps else 0)
	main.cannon.shot_fired.disconnect(count)
	if armed:
		assert_gt(shots[0], 0, "%s fires" % type)
	else:
		assert_eq(shots[0], 0, "%s is unarmed: the trigger does nothing" % type)


## The Centauri shuttle's wings fold for a bay (M10-T58); folded or spread, the player still flies it.
func test_the_centauri_shuttle_flies_with_its_wings_folded() -> void:
	await _main()
	assert_eq(main.ship_swap.swap_to(&"centauri_shuttle"), "")
	await _ticks(2)
	var fold: WingFoldNode = WingFoldNode.attach(main.ship)
	assert_not_null(fold, "the shuttle has folding wings")
	fold.snap(true)
	var speed: float = main.ship.linear_velocity.length()
	main.debug_throttle = 1.0
	main.debug_rot = Vector3(0.0, 1.0, 0.0)
	await _ticks(20)
	main.debug_throttle = 0.0
	main.debug_rot = Vector3.ZERO
	assert_gt(main.ship.linear_velocity.length(), speed + 0.5, "the main engines push it with the wings folded")
	assert_gt(absf(main.ship.angular_velocity.dot(main.ship.global_basis.y)), 0.01, "and it turns")
	fold.set_folded(false)
	await _ticks(2)
	assert_true(main.player_alive, "the fold hurts nobody")
