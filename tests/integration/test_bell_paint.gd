extends GutTest
## A renegade capital's engine bells are red outside, on each Earth Alliance hull the renegades fly, disguised or found out: it is what
## gives a hidden one away. A loyal ship has nothing drawn for it. How it looks is (H).

const HULLS: Array[StringName] = [&"ea_omega", &"ea_nova", &"ea_hyperion"]
const RENEGADES: StringName = &"renegades"

var world: WorldFrame


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	world = WorldFrame.new()
	add_child_autofree(world)


func _spawn(type: StringName, faction: StringName) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, "Test", Vector3.ZERO)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		world.spawn(cap, UniversePos.new(0.0, 0.0, 0.0), Basis.IDENTITY)
	return cap


# The hull's meshes that wear a paint, and that paint's material.
func _painted(cap: CapitalShip) -> Dictionary[String, ShaderMaterial]:
	var out: Dictionary[String, ShaderMaterial] = {}
	for node: Node in cap.hull_piece.find_children("*", "MeshInstance3D", true, false):
		if (node as MeshInstance3D).material_overlay != null:
			out[str(node.name)] = (node as MeshInstance3D).material_overlay as ShaderMaterial
	return out


func test_a_renegades_bells_are_red_while_it_hides_and_after() -> void:
	for type: StringName in HULLS:
		var cap: CapitalShip = _spawn(type, RENEGADES)
		if cap == null:
			continue
		assert_true(cap.targetable.is_disguised())
		var painted: Dictionary[String, ShaderMaterial] = _painted(cap)
		assert_eq(painted.keys(), ["Sec_Stern"], "%s: on the stern alone" % type)
		var material: ShaderMaterial = painted.values()[0]
		assert_eq(material.get_shader_parameter(&"paint"), Factions.table().bell_paint(RENEGADES))
		assert_eq(material.get_shader_parameter(&"bell_count"), (cap.hardpoints()["engines"] as Array).size(), "%s: every bell" % type)
		cap.targetable.reveal()
		assert_eq(_painted(cap), painted, "%s: found out, the same" % type)
		cap.set_faction(Factions.EARTH_ALLIANCE)
		assert_eq(_painted(cap).size(), 0, "%s: and off again" % type)
		cap.free()


func test_a_loyal_or_a_raiders_ship_has_none() -> void:
	for faction: StringName in [Factions.EARTH_ALLIANCE, Factions.RAIDERS]:
		var cap: CapitalShip = _spawn(&"ea_omega", faction)
		if cap != null:
			assert_eq(_painted(cap).size(), 0, str(faction))


func test_the_paint_leaves_the_light_alone() -> void:
	var loyal: CapitalShip = _spawn(&"ea_omega", Factions.EARTH_ALLIANCE)
	var renegade: CapitalShip = _spawn(&"ea_omega", RENEGADES)
	if loyal == null or renegade == null:
		return
	assert_same(CapitalPlumes.of(renegade).material_override, CapitalPlumes.of(loyal).material_override, "it burns as a loyal ship does")


# Each bell's housing holds the outside of the bell: the paint must find it where the hull is.
func test_every_housing_reaches_out_past_its_mouth() -> void:
	for type: StringName in HULLS:
		var cap: CapitalShip = _spawn(type, RENEGADES)
		if cap == null:
			continue
		for engine: Dictionary in cap.hardpoints()["engines"]:
			var housing: Dictionary = engine["housing"]
			assert_gt(float(housing["radius_m"]), float((engine["throat"]["half_m"] as Array)[0]), "%s %s" % [type, engine["name"]])
			assert_gt(float(housing["length_m"]), 20.0, "%s %s" % [type, engine["name"]])
