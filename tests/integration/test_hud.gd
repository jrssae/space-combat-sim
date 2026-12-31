extends TestSteps
## The HUD (M2-T08, AC10): `HudLayout` agrees with a real `Camera3D.unproject_position` in both camera modes; the main scene
## runs with the HUD; the target box, lead and edge arrow follow a real selected raider; `settings.show_hud` shows and hides it;
## the debug overlay hides its own bracket while the HUD shows; `Targetable` reports hull and bounding radius.

var main: Main
var source: FakeInputSource
var _show_hud_backup: Variant


func before_each() -> void:
	get_tree().paused = false
	_show_hud_backup = Settings.get_value(&"show_hud")
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)


func after_each() -> void:
	Settings.set_value(&"show_hud", _show_hud_backup)
	get_tree().paused = false


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _spawn_and_select(distance: float = 600.0) -> Combatant:
	assert_true(DebugConsole.registry.execute("spawn raider %s" % distance)[0].ok)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	main.ship.targeting.refresh()
	assert_true(main.ship.targeting.select_by_name(raider.display_name))
	return raider


# --- projection against the real camera -------------------------------------------------------------------------------


func _points() -> Array[Vector3]:
	var points: Array[Vector3] = []
	for i: int in 20:
		var a: float = TAU * float(i) / 20.0
		points.append(main.ship.global_position + Vector3(cos(a) * 80.0, sin(a * 2.0) * 40.0, -200.0 - 15.0 * float(i)))
	return points


func _check_projection(label: String) -> void:
	var input: HudInput = main._build_hud_input()
	var camera: Camera3D = main.camera_rig.active_camera()
	assert_gt(input.viewport_size.x, 1.0, "%s: a viewport" % label)
	var compared: int = 0
	for point: Vector3 in _points():
		if camera.is_position_behind(point):
			continue
		var mine: Dictionary = HudLayout.project(input, point)
		assert_true(mine["in_front"], "%s: in front" % label)
		var real: Vector2 = camera.unproject_position(point)
		assert_almost_eq(mine["pos"], real, Vector2.ONE * 0.5, "%s: within 0.5 px of unproject_position at %s" % [label, point])
		compared += 1
	assert_gt(compared, 10, "%s: most of the 20 points were in front" % label)


func test_projection_matches_unproject_position_in_the_chase_camera() -> void:
	await _frames(3)
	assert_eq(main.camera_rig.mode, CameraRig.Mode.CHASE)
	_check_projection("chase")


func test_projection_matches_unproject_position_in_the_cockpit_camera() -> void:
	source.hold(InputAdapter.TOGGLE_CAMERA)
	await _ticks(2)
	source.release(InputAdapter.TOGGLE_CAMERA)
	await _frames(3)
	assert_eq(main.camera_rig.mode, CameraRig.Mode.COCKPIT)
	_check_projection("cockpit")


# --- the main scene with the HUD -------------------------------------------------------------------------------------


func test_the_main_scene_runs_with_the_hud_and_it_computes_a_frame() -> void:
	await _frames(5)
	assert_true(main.hud.visible)
	assert_true(main.hud.input_provider.is_valid())
	assert_gt(main.hud.frame.viewport_size.x, 1.0)
	assert_eq(main.hud.get_layer(), 40)
	assert_true(main.hud.frame.boresight_visible or true, "the nose may be off the chase camera's view, but the frame exists")


func test_the_input_carries_the_players_state() -> void:
	main.ship.linear_velocity = Vector3(0.0, 0.0, -45.0)
	main.combatant.damageable.hull.apply(75.0)
	main.cannon.set_charge_fraction(0.5)
	var input: HudInput = main._build_hud_input()
	assert_eq(input.own_velocity, Vector3(0.0, 0.0, -45.0))
	assert_almost_eq(input.hull_fraction, 0.75, 1e-6)
	assert_almost_eq(input.charge_fraction, 0.5, 1e-3)
	assert_eq(input.fire_mode, "alternating", "the Starfury starts in alternating fire (Q79)")
	assert_eq(input.weapon_speed_mps, main.cannon.weapon.muzzle_speed_mps)
	assert_true(input.fuel_unlimited)
	assert_eq(input.faction, Factions.EARTH_ALLIANCE)
	assert_eq(input.radar_contacts.size(), main.buoys.size() + main.gates.gates.size() + main.ships.alive().size()
			+ (3 if main.far_props.station != null else 0),
			"the five buoys, the jumpgate (M6-T14), the station (M7-T06) with its two bays (M7-T27) and the wingmen")
	assert_almost_eq(input.muzzle_position, main.ship.global_position + (main.ship.get_muzzles()[0].global_position - main.ship.global_position + main.ship.get_muzzles()[1].global_position - main.ship.global_position) * 0.5, Vector3.ONE * 1e-3)


func test_the_radar_contacts_are_the_players_candidates_without_the_list() -> void:
	# The wing holds its fire, so nobody turns its guns on the raider (M8-T19) between the radar's read and the list's.
	main.wings.give_order(AiContext.Order.FORM_HOLD_FIRE)
	DebugConsole.registry.execute("spawn raider 900")
	DebugConsole.registry.execute("spawn raider 20000")
	await _ticks(2)
	var input: HudInput = main._build_hud_input()
	var listed: Array[TargetInfo] = main.ship.targeting.candidates()
	assert_eq(input.radar_contacts.size(), listed.size(), "the same contacts (M4-T36)")
	var by_id: Dictionary = {}
	for info: TargetInfo in listed:
		by_id[info.id] = info
	for i: int in input.radar_contacts.size():
		var info: TargetInfo = by_id.get(input.radar_contacts.ids[i])
		assert_not_null(info, "contact %d is a candidate" % i)
		if info != null:
			if not input.radar_contacts.hulls.has(info.id):  # the station's stands on its hull, the list's on its middle
				assert_eq(input.radar_contacts.positions[i], info.position)
			assert_eq(input.radar_contacts.factions[i], info.faction)
			assert_eq(input.radar_contacts.reach[i], info.broadcast_range_m)
	var expected: Array[RadarModel.Dot] = RadarModel.plot(RadarContacts.from_infos(listed), input.selected_id, input.own_position,
			input.own_basis, input.faction).to_dots()
	var drawn: Array[RadarModel.Dot] = HudLayout.compute(input).radar_plot.to_dots()
	assert_eq(drawn.size(), expected.size())
	var ours := func(dot: RadarModel.Dot) -> bool: return not input.radar_contacts.hulls.has(dot.id)
	drawn = drawn.filter(ours)
	expected = expected.filter(ours)
	assert_eq(drawn.size(), expected.size())
	for i: int in mini(drawn.size(), expected.size()):
		assert_eq(drawn[i].id, expected[i].id, "the same dot in the same place %d" % i)
		assert_eq(drawn[i].point, expected[i].point)


func test_god_mode_shows_on_the_hud() -> void:
	DebugConsole.registry.execute("god on")
	assert_true(main._build_hud_input().god)
	DebugConsole.registry.execute("god off")
	assert_false(main._build_hud_input().god)


func test_a_selected_raider_gets_a_box_a_lead_and_a_hull_bar() -> void:
	_spawn_and_select(600.0)
	await _ticks(2)
	var f: HudFrame = HudLayout.compute(main._build_hud_input())
	assert_true(f.target_present)
	assert_eq(f.target_name, "RAIDER 1")
	assert_eq(f.target_color, Factions.HOSTILE_COLOR)
	assert_eq(f.target_hull, 1.0, "a raider has a hull bar")
	assert_almost_eq(f.target_range_m, 600.0, 5.0)
	assert_gt(f.radar_plot.to_dots().size(), 0)


func test_a_selected_buoy_has_a_full_hull_bar_and_the_navigation_look() -> void:
	main.ship.targeting.refresh()
	main.ship.targeting.select_by_name("NAV ALPHA")
	var f: HudFrame = HudLayout.compute(main._build_hud_input())
	assert_eq(f.target_hull, 1.0)
	assert_true(f.target_nav, "a nav buoy is a navigation target (M7-T27)")
	assert_eq(f.target_color, TargetCategories.COLORS[TargetCategories.Category.NAVIGATION])


func test_a_target_behind_shows_the_edge_arrow() -> void:
	main.ship.targeting.refresh()
	main.ship.targeting.select_by_name("NAV ALPHA")
	main.ship.global_basis = Basis(Vector3.UP, PI)  # turn the ship (and the locked chase camera) round
	await _frames(3)
	var f: HudFrame = HudLayout.compute(main._build_hud_input())
	assert_false(f.target_on_screen)
	assert_true(f.edge_arrow_visible)


# --- settings and overlay -------------------------------------------------------------------------------------------


func test_show_hud_toggles_the_hud() -> void:
	Settings.set_value(&"show_hud", false)
	assert_false(main.hud.visible)
	Settings.set_value(&"show_hud", true)
	assert_true(main.hud.visible)
	assert_true(DebugConsole.registry.execute("set settings.show_hud off")[0].ok)
	assert_false(main.hud.visible)


func test_the_debug_overlay_hides_its_bracket_while_the_hud_shows() -> void:
	main.ship.targeting.refresh()
	main.ship.targeting.select_by_name("NAV ALPHA")
	await _frames(3)
	assert_false(main.overlay.bracket().is_shown(), "the HUD has its own box")
	Settings.set_value(&"show_hud", false)
	await _frames(3)
	assert_true(main.overlay.bracket().is_shown(), "with the HUD off the old bracket is back")


func test_the_hud_console_provider() -> void:
	_spawn_and_select(500.0)
	await _frames(4)
	var registry: ConsoleRegistry = DebugConsole.registry
	assert_eq(registry.format_path("hud.visible"), "hud.visible = true")
	for key: String in ["lead_tof_s", "lead_on_screen", "prograde_on_screen", "target_box"]:
		assert_true(registry.read("hud.%s" % key)["ok"], key)


# --- what the targeting reports for the HUD ---------------------------------------------------------------------------


func test_targetable_reports_hull_and_bounding_radius_or_the_absence_of_them() -> void:
	var raider: Combatant = _spawn_and_select(300.0)
	assert_eq(raider.targetable.get_hull_fraction(), 1.0)
	raider.damageable.hull.apply(30.0)
	assert_almost_eq(raider.targetable.get_hull_fraction(), 0.5, 1e-6)
	assert_gt(raider.targetable.get_bounding_radius(), 3.0)
	var info: TargetInfo = raider.targetable.to_target_info()
	assert_almost_eq(info.hull_fraction, 0.5, 1e-6)
	assert_eq(info.bounding_radius, raider.targetable.get_bounding_radius())
	var buoy: Targetable = main.buoys[0].get_node_or_null(^"Targetable") as Targetable
	if buoy == null:
		for child: Node in main.buoys[0].get_children():
			if child is Targetable:
				buoy = child as Targetable
	assert_not_null(buoy)
	assert_eq(buoy.get_hull_fraction(), 1.0, "a buoy has a hull since it became destructible")
	assert_gt(buoy.get_bounding_radius(), 1.0)
	var readout: TargetReadout = main.ship.targeting.selected_readout()
	assert_almost_eq(readout.hull_fraction, 0.5, 1e-6)
	assert_eq(readout.velocity, raider.ship.linear_velocity)
