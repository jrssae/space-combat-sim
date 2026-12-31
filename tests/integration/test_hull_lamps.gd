extends TestSteps
## The lights painted on a small craft's hull go out with its running lights: the Centauri shuttle's rows of wing lamps, a `lamps`
## surface of their own, and its windows, on the player's ship and on a lean AI ship alike, and stay out when the hull is drawn again.
## Skips, saying why, without the generated assets.

const SHUTTLE: StringName = &"centauri_shuttle"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh and import first"


func _skipped() -> bool:
	if MeshAssets.for_asset(ShipCatalog.spec_for(SHUTTLE).asset_id) == null:
		pending("%s is not generated (%s)" % [SHUTTLE, GEN_ASSETS_HINT])
		return true
	return false


# How strongly a surface's material glows (0: dark), whichever kind of hull material it is.
static func _glow(material: Material) -> float:
	if material is StandardMaterial3D:
		var standard := material as StandardMaterial3D
		return standard.emission_energy_multiplier if standard.emission_enabled and standard.emission_texture != null else 0.0
	if material is ShaderMaterial:
		var value: Variant = (material as ShaderMaterial).get_shader_parameter(&"emission_energy")
		return float(value) if value is float or value is int else 0.0
	return 0.0


func _lamp_surfaces(mesh: Mesh) -> Array[int]:
	var out: Array[int] = []
	for i: int in mesh.get_surface_count():
		if mesh.surface_get_material(i).resource_name.begins_with("lamps"):
			out.append(i)
	return out


# A dark ship still shows its engine.
func _is_drive(mesh: Mesh, surface: int) -> bool:
	return mesh.surface_get_material(surface).resource_name.begins_with("drive")


func test_the_shuttles_wing_lamps_are_a_surface_of_their_own_and_glow() -> void:
	if _skipped():
		return
	var mesh: Mesh = MeshAssets.for_asset(ShipCatalog.spec_for(SHUTTLE).asset_id)
	var lamps: Array[int] = _lamp_surfaces(mesh)
	assert_eq(lamps.size(), 1, "one lamps surface")
	for i: int in lamps:
		assert_gt(_glow(mesh.surface_get_material(i)), 0.0, "the lamps glow as built")
		assert_eq(_glow(LightsOut.twin(mesh.surface_get_material(i))), 0.0, "their twin is dark")


func test_switching_the_running_lights_off_puts_every_lamp_and_window_out() -> void:
	if _skipped():
		return
	var world := WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	var ships: Array[Ship] = []
	for lean: bool in [false, true]:
		var ship: Ship = Ship.create(ShipCatalog.spec_for(SHUTTLE), world)
		ship.lean = lean
		world.spawn(ship, world.to_universe(Vector3(300.0 * ships.size(), 0.0, 0.0)))
		ships.append(ship)
	await _ticks(1)
	for ship: Ship in ships:
		var hull: MeshInstance3D = ship.hull
		var lamps: Array[int] = _lamp_surfaces(hull.mesh)
		assert_false(lamps.is_empty(), "the shuttle has its lamps")
		for i: int in lamps:
			assert_gt(_glow(hull.get_active_material(i)), 0.0, "lit at spawn")
		ship.running_lights = false
		for i: int in hull.mesh.get_surface_count():
			assert_eq(_glow(hull.get_active_material(i)) > 0.0, _is_drive(hull.mesh, i), "lean %s: surface %d out, unless it is the drive" % [ship.lean, i])
		ship.running_lights = true
		for i: int in hull.mesh.get_surface_count():
			assert_same(hull.get_active_material(i), hull.mesh.surface_get_material(i), "surface %d as built" % i)
	ships[0].running_lights = false
	ships[1].running_lights = false
	var lamp: int = _lamp_surfaces(ships[0].hull.mesh)[0]
	assert_same(ships[0].hull.get_active_material(lamp), ships[1].hull.get_active_material(lamp), "dark ships share one material")


func test_the_dark_lamps_survive_a_hull_redraw() -> void:
	if _skipped():
		return
	var world := WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	var ship: Ship = Ship.create(ShipCatalog.spec_for(SHUTTLE), world)
	world.spawn(ship, world.to_universe(Vector3.ZERO))
	await _ticks(1)
	ship.running_lights = false
	ship.set_far_dot(true)
	ship.set_far_dot(false)  # redraws the hull, which clears its overrides
	for i: int in ship.hull.mesh.get_surface_count():
		assert_eq(_glow(ship.hull.get_active_material(i)) > 0.0, _is_drive(ship.hull.mesh, i), "surface %d still out, unless it is the drive" % i)
