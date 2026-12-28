extends TestSteps
## The capital ships the player may fly in free flight: a real capital under the pilot's command in place of its brain's. Each hull
## answers every control, brakes on its retros, is seen from outside in third person only, stands clear of the station at the start,
## shows as the player's own ship on the HUD, takes damage, dies and respawns; changing ship works both ways, and nothing it does
## launches fighters. How it feels is (H).

const OMEGA: StringName = &"ea_omega"
const CARRIER: StringName = &"raider_strike_carrier"

var main: Main = null


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	if main != null:
		main.debug_fire = false


func _main(ship: StringName = ShipCatalog.PLAYER_TYPE) -> Main:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)
	return main


func _capitals() -> Array[StringName]:
	return FreeFlightShips.types().filter(func(type: StringName) -> bool: return ShipCatalog.is_capital(type))


func _seat() -> FlownCapital:
	return main.ship as FlownCapital


func test_an_omega_starts_a_free_flight() -> void:
	await _main(OMEGA)
	assert_eq(main.player_type(), OMEGA)
	var seat: FlownCapital = _seat()
	assert_not_null(seat, "the player sits in a capital")
	assert_true(main.player_alive)
	assert_eq(seat.flown_body(), seat.capital)
	assert_eq(seat.capital.pilot, seat)
	assert_almost_eq(seat.global_position, seat.capital.global_position, Vector3.ONE * 0.5, "the seat rides the hull")
	assert_eq(main.combatant.damageable, seat.capital.damageable, "its hull is the capital's")
	assert_null(main.wings.player_wing(), "it flies alone")
	assert_push_error_count(0)


func test_every_hull_answers_every_control() -> void:
	await _main()
	for type: StringName in _capitals():
		assert_eq(main.ship_swap.swap_to(type), "", "%s swaps in" % type)
		await _ticks(3)
		var seat: FlownCapital = _seat()
		seat.set_assist(false)
		main.debug_throttle = 1.0
		await _ticks(30)
		assert_gt(-seat.capital.linear_velocity.dot(seat.capital.global_basis.z), 0.2, "%s: the mains push it ahead" % type)
		main.debug_throttle = 0.0
		for axis: int in 3:
			var turn := Vector3.ZERO
			turn[axis] = 1.0
			var before: float = seat.capital.angular_velocity.dot(seat.capital.global_basis[axis])
			main.debug_rot = turn
			await _ticks(40)
			main.debug_rot = Vector3.ZERO
			assert_ne(signf(seat.capital.angular_velocity.dot(seat.capital.global_basis[axis]) - before), 0.0,
					"%s turns about %s" % [type, "xyz"[axis]])
			seat.reset_to(seat.transform)
			await _ticks(2)
	assert_push_error_count(0)


func test_the_camera_is_third_person_only_and_clears_every_hull() -> void:
	await _main()
	main.camera_rig.set_mode(CameraRig.Mode.COCKPIT)
	for type: StringName in _capitals():
		assert_eq(main.ship_swap.swap_to(type), "")
		await _ticks(2)
		assert_ne(main.camera_rig.mode, CameraRig.Mode.COCKPIT, "%s: seen from outside" % type)
		main.camera_rig.set_mode(CameraRig.Mode.COCKPIT)
		assert_ne(main.camera_rig.mode, CameraRig.Mode.COCKPIT, "%s: and stays outside" % type)
		main.camera_rig.snap_chase()
		var at: Vector3 = _seat().capital.global_transform.affine_inverse() * main.camera_rig.chase_camera.global_position
		var half: Vector3 = _seat().capital.half_extents()
		assert_true(absf(at.x) > half.x or absf(at.y) > half.y or absf(at.z) > half.z, "%s: the camera is out of the hull" % type)
	assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
	await _ticks(2)
	assert_eq(main.camera_rig.mode, CameraRig.Mode.COCKPIT, "a fighter's own view is back")


func test_every_ship_is_seen_from_where_it_looks_as_large_as_the_others() -> void:
	await _main()
	for type: StringName in FreeFlightShips.types():
		assert_eq(main.ship_swap.swap_to(type), "")
		await _ticks(1)
		var own: Vector3 = main.ship.get_chase_offset()
		var at: Vector3 = main.camera_rig.chase_config.offset_local
		var wanted: float = ChasePlaces.distance_m(ShipCatalog.entry_text(type, "asset"))
		assert_gt(wanted, 0.0, "%s has a place (scripts/chase_views.py)" % type)
		assert_almost_eq(at.length(), wanted, 0.001 * wanted, "%s: as far out as its place says" % type)
		assert_almost_eq(at.normalized(), own.normalized(), Vector3.ONE * 1e-4, "%s: from its own side" % type)
		if ShipCatalog.is_capital(type):
			assert_gt(at.z - _seat().capital.outline().end.z, 0.5 * _seat().capital.outline().size.z, "%s: well behind its stern" % type)


func test_a_death_blows_it_up_and_a_respawn_brings_it_back_whole() -> void:
	await _main(CARRIER)
	var seat: FlownCapital = _seat()
	var died: Array[int] = [0]
	main.director.player_destroyed.connect(func(_info: HitInfo) -> void: died[0] += 1)
	assert_true(seat.capital.damageable.kill())
	await _ticks(3)
	assert_eq(died[0], 1, "the player is lost once")
	assert_false(main.player_alive)
	main.respawn()
	await _ticks(3)
	assert_true(main.player_alive)
	assert_eq(main.ship, seat, "the same ship")
	assert_true(seat.capital.visible)
	assert_true(seat.capital.damageable.is_active(), "whole again")
	assert_push_error_count(0)


func test_no_capital_is_left_when_the_player_changes_ship() -> void:
	await _main()
	assert_eq(main.ship_swap.swap_to(OMEGA), "")
	await _ticks(2)
	var omega: CapitalShip = _seat().capital
	assert_eq(main.ship_swap.swap_to(CARRIER), "")
	await _ticks(2)
	assert_false(is_instance_valid(omega), "the Omega went with its pilot")
	assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
	await _ticks(2)
	assert_eq(get_tree().get_nodes_in_group(CapitalShip.GROUP).filter(func(n: Node) -> bool:
		return (n as CapitalShip).pilot != null).size(), 0)
	assert_push_error_count(0)


func test_its_fighters_wait_on_their_racks_for_an_order() -> void:
	await _main(CARRIER)
	var cap: CapitalShip = _seat().capital
	assert_eq(cap.hangar.fighters_aboard(), 18, "one on every rack")
	assert_true(cap.hangar.wings.by_order, "on orders only")
	assert_null(CarrierComplement.of(cap), "no captain sends them out")


## What the console puts ahead of the player starts from the bow, not from inside the hull.
func test_a_ship_spawned_ahead_is_clear_of_the_bow() -> void:
	await _main(OMEGA)
	assert_true(_exec("spawn raider").ok)
	await _ticks(1)
	var half: Vector3 = _seat().capital.half_extents()
	assert_eq(main.ships.alive(ShipPool.DEFAULT_TYPE).size(), 1)
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		var at: Vector3 = _seat().capital.global_transform.affine_inverse() * c.ship.global_position
		assert_lt(at.z, -half.z, "ahead of the bow")


## The brake key works on a hull with weak retros: it slows at the retros' share of the mains' push, never the wrong way.
func test_the_brake_slows_a_hull_with_weak_retros() -> void:
	await _main(&"centauri_vorchan")
	var cap: CapitalShip = _seat().capital
	var ahead: Vector3 = -cap.global_basis.z
	main.ship.linear_velocity += ahead * 40.0
	await _ticks(2)
	var before: float = cap.linear_velocity.dot(ahead)
	assert_gt(before, 30.0, "a velocity written to the player's ship moves the hull")
	(main.input_source as FakeInputSource).hold(&"brake")
	await _ticks(60)
	(main.input_source as FakeInputSource).release(&"brake")
	var lost: float = before - cap.linear_velocity.dot(ahead)
	var retro: float = 2.0 * cap.spec.pod_retro_thrust / cap.spec.mass
	assert_between(lost, 0.6 * retro, 1.3 * retro, "a second on the retros")


## The engines burn on while the bow comes round: none goes out and flares up again as the turn starts, stops or changes its side.
func test_a_turn_under_thrust_does_not_make_the_engines_blink() -> void:
	for type: StringName in [&"ea_omega", &"ea_nova", &"ea_warlock"] as Array[StringName]:
		if main == null:
			await _main(type)
		else:
			assert_eq(main.ship_swap.swap_to(type), "", "%s swaps in" % type)
		var input := main.input_source as FakeInputSource
		input.hold(&"main_left")
		input.hold(&"main_right")
		await _ticks(60)
		var plumes: ThrusterVisuals = main.combatant.thrusters
		var least: float = 1.0
		var fastest: float = 0.0
		for action: StringName in [&"yaw_right", &"", &"yaw_left", &"yaw_right", &""] as Array[StringName]:
			for side: StringName in [&"yaw_right", &"yaw_left"] as Array[StringName]:
				input.release(side)
			if action != &"":
				input.hold(action)
			for i: int in 24:
				await _ticks(1)
				plumes.advance(1.0 / 60.0)
				fastest = maxf(fastest, main.ship.angular_velocity.length())
				for k: int in plumes.glow_count():
					least = minf(least, plumes.glow_level(k))
		assert_gt(least, 0.95, "%s: every engine stays at full through the turns" % type)
		assert_gt(fastest, 0.01, "%s did turn" % type)
		input.release_all()


## With the reactor or the bridge gone nobody can fly it: it is lost at once, not left as a hulk with its pilot aboard.
func test_a_disabled_capital_is_lost() -> void:
	await _main(CARRIER)
	var cap: CapitalShip = _seat().capital
	for s: CapitalSection in cap.damage.sections.values():
		if s.kind == CapitalSection.BRIDGE:
			var info := HitInfo.new(cap.get_instance_id(), 0, &"", s.hp, cap.global_transform * s.box.get_center(), Vector3.ZERO, 0.0,
					HitInfo.CAUSE_CONSOLE)
			info.set_meta(CapitalShip.SECTION_META, s.name)
			info.set_meta(CapitalShip.REST_POINT_META, s.box.get_center())
			cap.damageable.apply_hit(info)
	await _ticks(3)
	assert_false(main.player_alive, "the pilot's ship is gone")
	assert_false(_seat().capital.is_hulk(), "no hulk is left")


func test_with_no_room_for_the_hull_it_starts_off_the_docking_sphere() -> void:
	await _main()
	var station: Station = main.services.docking.lane.station()
	main.ship.reset_to(Transform3D(Basis.IDENTITY, station.position + station.basis * main.services.docking.lane.plan.mouth))
	await _ticks(2)
	assert_eq(main.ship_swap.swap_to(OMEGA), "")
	await _ticks(3)
	assert_true(_seat().has_room(), "no part of it is in the station")
	assert_almost_eq((station.global_transform.affine_inverse() * main.ship.global_position).distance_to(
			main.services.docking.outside_pose(_seat().capital.half_extents().length()).origin), 0.0, 60.0, "the oversize start")
	assert_true(main.player_alive)


func test_the_console_changes_ship_and_says_which() -> void:
	await _main()
	assert_true(_exec("changeship ea_nova").ok)
	await _ticks(2)
	assert_string_contains(_exec("state ship_choice").text(), "ea_nova")
	assert_false(_exec("changeship capital_test_cruiser").ok, "the test hull is not offered")


## The HUD reads the hull it flies: its own wireframe, its damage and its speed, and no contact of itself.
func test_the_hud_shows_the_hull_as_the_players_own() -> void:
	await _main(OMEGA)
	await get_tree().process_frame
	await get_tree().process_frame
	var cap: CapitalShip = _seat().capital
	assert_eq(HudWires.hull_key_of(main.ship.flown_body()), String(OMEGA))
	var contacts: Array = CapitalContacts.gather(get_tree(), main.ship.flown_body(), 50000.0)
	for contact: Variant in contacts:
		assert_false(str(contact).contains(cap.targetable.display_name), "it is no contact of its own")
	assert_ne(main.ship.targeting.selected_id(), cap.targetable.get_instance_id())
