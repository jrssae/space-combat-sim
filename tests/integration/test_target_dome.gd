extends GutTest
## The dome of light on the raider fighter's dash on the real main scene: it holds the target's own wireframe, scaled to fit whatever its
## size and turned as the target is turned relative to the ship; it is empty with no target, an unknown contact shows as its outline
## only, and nothing of it is drawn with the cockpit out of view or the HUD off. A cabin without a dome has none.

const OMEGA: StringName = &"ea_omega"

var main: Main


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	WirePreview.clear_cache()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 4
	add_child_autofree(main)
	await wait_physics_frames(2)


func after_each() -> void:
	WirePreview.clear_cache()
	Settings.reset(&"show_hud")


func _dome() -> TargetDome:
	return main.ship.cockpit_screens.dome if main.ship.cockpit_screens != null else null


# The dome's place in the hardpoints of the ship the player flies.
func _place() -> Dictionary:
	return Hardpoints.load_file(main.ship.spec.hardpoints_path()).target_dome


func _fly_the_raider() -> void:
	assert_eq(main.ship_swap.swap_to(&"raider_fighter"), "")
	await wait_physics_frames(2)
	await _view(CameraRig.Mode.COCKPIT)


func _view(mode: CameraRig.Mode) -> void:
	main.camera_rig.set_mode(mode)
	await _frames(3)


func _frames(count: int) -> void:
	for _i: int in count:
		await get_tree().process_frame


# A raider ahead, `range_m` off and turned by `turn`, selected; its wireframe found.
func _target_a_raider(range_m: float = 800.0, turn: Basis = Basis.IDENTITY) -> Ship:
	var at: UniversePos = main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * range_m)
	var raider: Combatant = main.ships.acquire("Dome raider", at, turn, Vector3.ZERO, IdleBrain.new())
	raider.damageable.invulnerable = true
	await _select(raider.ship)
	return raider.ship


func _select(body: Node3D) -> void:
	await wait_physics_frames(2)
	main.ship.targeting.select_id(Targetable.of(body).get_instance_id())
	await wait_physics_frames(3)
	for _i: int in 600:
		await get_tree().process_frame
		if main.hud.wires.target.has_hull() and not main.hud.wires.target.building:
			break
	await _frames(2)


# How far the hull's farthest point stands from the dome's middle, in the ship's meters.
func _reach(dome: TargetDome) -> float:
	var out: float = 0.0
	for node: MeshInstance3D in dome.body_nodes():
		var at: Transform3D = dome.global_transform.affine_inverse() * node.global_transform
		var arrays: Array = node.mesh.surface_get_arrays(0)
		for point: Vector3 in arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array:
			out = maxf(out, (at * point).length())
	return out


func test_with_no_target_the_dome_is_empty() -> void:
	await _fly_the_raider()
	assert_not_null(_dome(), "the raider's dash has a dome")
	assert_almost_eq(_dome().position, _place()["center"] as Vector3, Vector3.ONE * 1e-4, "where the cabin has it")
	main.ship.targeting.clear_selection()
	await _frames(3)
	assert_eq(_dome().hull_key, "")
	assert_eq(_dome().line_nodes().size(), 0)


func test_a_fighter_shows_as_its_own_wireframe_in_white_inside_the_dome() -> void:
	await _fly_the_raider()
	await _target_a_raider()
	var dome: TargetDome = _dome()
	assert_eq(dome.hull_key, "raider_fighter")
	assert_true(dome.is_visible_in_tree())
	assert_gt(dome.line_nodes().size(), 0)
	for node: MeshInstance3D in dome.line_nodes():
		assert_eq((node.material_override as ShaderMaterial).get_shader_parameter(&"line_color"), TargetDome.WHITE)
	var radius: float = _place()["radius_m"]
	assert_between(_reach(dome) / radius, 0.7, 1.0, "it fills the dome and stays inside it")
	main.ship.targeting.clear_selection()
	await _frames(3)
	assert_eq(dome.hull_key, "", "the target gone, the dome is empty")
	assert_eq(dome.body_nodes().size(), 0)
	assert_eq(dome.line_nodes().size(), 0)


func test_a_capital_fits_the_same_dome() -> void:
	await _fly_the_raider()
	var cap: CapitalShip = CapitalShip.create(OMEGA, Factions.EARTH_ALLIANCE, "EAS Agamemnon", main.world.rest_velocity())
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	if cap == null:
		return
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 3000.0), Basis.IDENTITY)
	await _select(cap)
	assert_eq(_dome().hull_key, String(OMEGA))
	assert_gt(_dome().body_nodes().size(), 1, "its hull and its drum")
	for node: MeshInstance3D in _dome().line_nodes():
		var drawn: int = (node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() >> 1
		assert_between(drawn, 1, TargetDome.MOST_LINES, "few enough lines to read at the dome's size")
	assert_between(_reach(_dome()) / float(_place()["radius_m"]), 0.7, 1.0)


func test_only_the_longest_lines_are_drawn() -> void:
	var lines := PackedVector3Array()
	for length: float in [1.0, 5.0, 0.2, 3.0, 4.0]:
		lines.append_array(PackedVector3Array([Vector3.ZERO, Vector3(length, 0.0, 0.0)]))
	assert_eq(_lengths(TargetDome.longest(lines, 2, 0.5)), [5.0, 4.0], "the two longest, in their own order")
	assert_eq(_lengths(TargetDome.longest(lines, 9, 0.5)), [1.0, 5.0, 3.0, 4.0], "none shorter than the least")
	assert_true(TargetDome.longest(PackedVector3Array(), 9, 0.5).is_empty())


func _lengths(lines: PackedVector3Array) -> Array:
	var out: Array = []
	for i: int in range(0, lines.size(), 2):
		out.append(lines[i].distance_to(lines[i + 1]))
	return out


func test_the_shape_shows_before_its_lines_are_found() -> void:
	await _fly_the_raider()
	var raider: Ship = await _target_a_raider()
	WirePreview.clear_cache()
	main.ship.targeting.clear_selection()
	await _frames(3)
	main.ship.targeting.select_id(Targetable.of(raider).get_instance_id())
	for _i: int in 60:
		await get_tree().process_frame
		if _dome().has_hull():
			break
	assert_true(_dome().has_hull(), "the body stands there at once")
	assert_eq(_dome().line_nodes().size(), 0, "while the target box looks for the lines")


func test_it_turns_as_the_target_is_turned_relative_to_the_ship() -> void:
	await _fly_the_raider()
	var turn := Basis.from_euler(Vector3(0.4, 1.1, -0.3))
	var raider: Ship = await _target_a_raider(800.0, turn)
	for round: int in 2:
		var want: Basis = main.ship.global_basis.orthonormalized().inverse() * raider.global_basis.orthonormalized()
		var shown: Basis = main.ship.global_basis.orthonormalized().inverse() * _dome().turn_node().global_basis.orthonormalized()
		assert_almost_eq(shown.x, want.x, Vector3.ONE * 0.02)
		assert_almost_eq(shown.z, want.z, Vector3.ONE * 0.02)
		raider.global_basis = Basis.from_euler(Vector3(-0.7, 2.0, 0.2))
		await wait_physics_frames(4)
		await _frames(2)


func test_nothing_is_drawn_with_the_cockpit_out_of_view_or_the_hud_off() -> void:
	await _fly_the_raider()
	await _target_a_raider()
	await _view(CameraRig.Mode.CHASE)
	assert_false(_dome().is_visible_in_tree(), "the chase view")
	assert_eq(_dome().body_nodes().size(), 0, "and it holds nothing")
	await _view(CameraRig.Mode.COCKPIT)
	assert_true(_dome().is_visible_in_tree())
	assert_gt(_dome().line_nodes().size(), 0, "back in the cockpit it shows the target again")
	Settings.set_value(&"show_hud", false)
	await _frames(2)
	assert_false(_dome().is_visible_in_tree(), "the HUD off, its instruments go dark")


func test_an_unknown_contact_shows_its_outline_only() -> void:
	await _fly_the_raider()
	await _target_a_raider(TargetCategories.IDENT_RANGE_M + 3000.0)
	assert_false(main.ship.targeting.selection_identified, "out of identification range")
	assert_true(_dome().has_hull(), "its shape stands in the dome")
	assert_eq(_dome().line_nodes().size(), 0, "with no lines inside it")


func test_a_cabin_without_a_dome_has_none_and_the_console_tells() -> void:
	assert_true(_place().is_empty(), "the Starfury")
	assert_null(_dome())
	assert_eq(str(DebugConsole.registry.read("screens.dome")["value"]), "none")
	await _fly_the_raider()
	await _target_a_raider()
	assert_string_starts_with(str(DebugConsole.registry.read("screens.dome")["value"]), "raider_fighter")
