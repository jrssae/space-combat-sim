extends GutTest
## The target box's wireframe read back from the GPU: switching between a raider fighter and an Omega, both ways and again
## once their edges are known, the frame each is first drawn in shows it filling the box, not framed for the hull before.
## Needs the real renderer: headless runs mark it pending. Run with a window:
## `.tools/godot/godot --path . -s addons/gut/gut_cmdln.gd -gtest=res://tests/integration/test_hud_wires_gpu.gd -gexit`

## The drawn hull's box spans at least this share of the view's width or height.
const MIN_FILL: float = 0.55

var main: Main


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false  # the Omega is alone here: its hangar stays empty


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true
	WirePreview.clear_cache()


func test_a_new_target_fills_the_box_in_the_first_frame_drawn() -> void:
	if RenderingServer.get_rendering_device() == null:
		pending("needs the real renderer (no RenderingDevice headless)")
		return
	WirePreview.clear_cache()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 4
	add_child_autofree(main)
	await wait_physics_frames(2)
	var at: UniversePos = main.world.to_universe(main.ship.global_position).plus_local(Vector3(0.0, 0.0, -800.0))
	var raider: Combatant = main.ships.acquire("Wire raider", at, Basis.IDENTITY, Vector3.ZERO, IdleBrain.new())
	raider.damageable.invulnerable = true
	var cap: CapitalShip = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "EAS Agamemnon", main.world.rest_velocity())
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	if cap == null:
		return
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 3000.0), Basis.IDENTITY)
	await wait_physics_frames(2)
	var wire: WirePreview = main.hud.wires.target
	for round: int in 2:
		for body: Node in [raider.ship, cap, raider.ship, cap]:
			var key: String = HudWires.hull_key_of(body)
			main.ship.targeting.select_id(Targetable.of(body).get_instance_id())
			for _i: int in 30:
				if wire.hull_key == key:
					break
				await get_tree().process_frame
			assert_eq(wire.hull_key, key)
			await RenderingServer.frame_post_draw
			var drawn: Rect2i = _drawn(wire.get_texture().get_image())
			var view := Vector2(wire.size)
			var label: String = "round %d, %s: drawn %s in %s" % [round, key, drawn, wire.size]
			assert_gt(maxf(drawn.size.x / view.x, drawn.size.y / view.y), MIN_FILL, label + ": it fills the box")
			assert_true(drawn.size.x < wire.size.x - 2 and drawn.size.y < wire.size.y - 2, label + ": all of it inside the box")
			for _i: int in 600:
				if not wire.building:
					break
				await get_tree().process_frame


# The box round the picture's drawn pixels (the hull's ground and lines; nothing else is opaque).
func _drawn(image: Image) -> Rect2i:
	var box := Rect2i()
	var any: bool = false
	for y: int in image.get_height():
		for x: int in image.get_width():
			if image.get_pixel(x, y).a > 0.5:
				box = box.expand(Vector2i(x, y)) if any else Rect2i(x, y, 1, 1)
				any = true
	return box
