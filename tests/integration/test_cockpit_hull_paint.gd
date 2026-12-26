extends GutTest
## The player's own hull seen from the seat wears the paint it has outside: on every ship to fly that has a cabin, the cockpit view draws the
## hull in the very materials of its textured mesh, maps, markings and livery, without the canopy, from both sides, and the far side of the
## camera switch is the plain hull again. What the view leaves out is the generator's rule (`tools/procgen/core/cockpit_hull.py`).

var world: WorldFrame
var projectiles: Node3D


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles = Node3D.new()
	world.add_child(projectiles)


# The ships to fly whose pilot sits in a cabin.
func _types() -> Array[StringName]:
	var out: Array[StringName] = []
	for type: StringName in FreeFlightShips.types():
		var spec: ShipSpec = ShipCatalog.hull_spec(type)
		if spec != null and spec.has_cockpit_interior and not ShipCatalog.is_capital(type):
			out.append(type)
	return out


func _ship(type: StringName) -> Ship:
	var built: Combatant = ShipAssembly.build(ShipCatalog.hull_spec(type), world, projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: "PLAYER",
		ShipAssembly.OPT_CONSOLE_OWNER: true,
	})
	world.spawn(built.ship, world.to_universe(Vector3.ZERO))
	return built.ship


# The paint map a surface is drawn with, or null for a flat color.
func _albedo(material: Material) -> Texture2D:
	if material is ShaderMaterial:
		return (material as ShaderMaterial).get_shader_parameter(&"albedo_map") as Texture2D
	return (material as BaseMaterial3D).albedo_texture if material is BaseMaterial3D else null


func test_every_cockpit_view_draws_the_hull_in_its_own_paint() -> void:
	var types: Array[StringName] = _types()
	assert_gt(types.size(), 19, "the ships with a cabin")
	for type: StringName in types:
		var ship: Ship = _ship(type)
		var outside: Mesh = ship.hull.mesh
		var paints: Array[Material] = []
		for i: int in outside.get_surface_count():
			paints.append(outside.surface_get_material(i))
		ship.set_cockpit_interior_visible(true)
		var inside: Mesh = ship.hull.mesh
		assert_ne(inside, outside, "%s: the canopy is left out" % type)
		assert_true(ship.hull.visible, "%s: its hull is in view" % type)
		for i: int in inside.get_surface_count():
			var drawn: Material = ship.hull.get_active_material(i)
			assert_not_null(_albedo(drawn), "%s: surface %d has its paint map" % [type, i])
			assert_true(drawn in paints, "%s: surface %d is drawn as outside" % [type, i])
		ship.set_cockpit_interior_visible(false)
		assert_same(ship.hull.mesh, outside, "%s: outside as before" % type)
		ship.free()


func test_the_lights_put_out_stay_out_in_the_cockpit() -> void:
	var ship: Ship = _ship(&"starfury_aurora")
	ship.set_running_lights(false)
	ship.set_cockpit_interior_visible(true)
	var paint: Material = ship.hull.mesh.surface_get_material(0)
	assert_not_null(_albedo(paint), "its paint")
	assert_ne(ship.hull.get_active_material(0), paint, "the painted lamps are out")
	ship.set_running_lights(true)
	assert_same(ship.hull.get_active_material(0), paint)
