extends TestSteps
## Lights off darkens every outside light a ship has, on every hull in the catalog, near and far: no surface of the hull, its turning
## sections, guns, doors, marks, bay halls, or far meshes glows, nor any light at its masts; on again, every one is as it was. Engines'
## own light and canopies stay. It goes through the catalog, so a new hull is tested with no line here.

const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh and import first"
const OMEGA: StringName = &"ea_omega"
const HYPERION: StringName = &"ea_hyperion"
const STAR: StringName = &"isa_whitestar"
const SHADOW: String = "shadow_"
## What may glow on a dark ship: a drive's own surface, but one that follows the ship's beam, and a canopy, by the start of the surface's name.
const KEPT: Array[String] = ["drive", "glass", "canopy"]
const RADIUS_M: float = 10000.0
## In the tier: just past its edge, where the full hull and its marks are drawn, and far out, where the far mesh is.
const FAR_M: Array[float] = [11300.0, 16000.0]

var tw: TierWorld
var _saved: Dictionary = {}


func before_each() -> void:
	_saved = TierWorld.save_settings()
	Factions.reset()
	TierWorld.set_tier(RADIUS_M)
	tw = TierWorld.new()
	tw.build(self, 0, 0)
	var camera := Camera3D.new()
	camera.far = 50000.0
	tw.player.ship.add_child(camera)
	camera.make_current()


func after_each() -> void:
	tw.free_world()
	TierWorld.restore_settings(_saved)
	Factions.reset()


func _capital(type: StringName, distance_m: float) -> CapitalShip:
	var ship: CapitalShip = CapitalShip.create(type, ShipCatalog.faction_for(type), String(type), Vector3.ZERO)
	assert_not_null(ship, "%s: %s" % [type, GEN_ASSETS_HINT])
	if ship != null:
		tw.world.spawn(ship, tw.world.to_universe(Vector3(0.0, 0.0, -distance_m)))
	return ship


func _take_away(ship: CapitalShip) -> void:
	ship.leave_play()
	ship.free()


# How strongly `material` glows, whichever kind it is: every strength a hull's shader has counts, by its name.
static func _glow(material: Material) -> float:
	if material is StandardMaterial3D:
		var standard := material as StandardMaterial3D
		return standard.emission_energy_multiplier if standard.emission_enabled else 0.0
	var painted := material as ShaderMaterial
	var out: float = 0.0
	if painted != null and painted.shader in [ShadowSkinMaterial.SHADER, ShadowSkinMaterial.PHASE_SHADER]:
		return 0.0  # it glows only while its beam fires
	if painted != null and painted.shader != null and painted != RenderPiece.nothing_material():
		for uniform: Dictionary in painted.shader.get_shader_uniform_list():
			if String(uniform["name"]).ends_with("_energy"):
				var value: Variant = painted.get_shader_parameter(uniform["name"])
				if value == null:
					value = RenderingServer.shader_get_parameter_default(painted.shader.get_rid(), uniform["name"])
				out = maxf(out, float(value) if value is float or value is int else 0.0)
	return out


static func _is_kept(material: Material) -> bool:
	return material != null and String(material.get_meta(DriveLight.LIT_BY, "")) != DriveLight.BEAM and KEPT.any(func(start: String) -> bool: return material.resource_name.begins_with(start))


# Every surface `node` draws: its place and its material.
static func _surfaces(node: GeometryInstance3D) -> Dictionary[String, Material]:
	var out: Dictionary[String, Material] = {}
	var drawn := node as MeshInstance3D
	if node.material_override != null:
		out["all"] = node.material_override
	elif drawn != null and drawn.mesh != null:
		for i: int in drawn.mesh.get_surface_count():
			out[str(i)] = drawn.get_active_material(i)
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null and (node as MultiMeshInstance3D).multimesh.mesh != null:
		var mesh: Mesh = (node as MultiMeshInstance3D).multimesh.mesh
		for i: int in mesh.get_surface_count():
			out[str(i)] = mesh.surface_get_material(i)
	return out


# Every surface drawn under `root` by "node path:surface", but for the engines' plumes, the points at the masts, and the cockpit's inside.
static func _drawn(root: Node) -> Dictionary[String, Material]:
	var out: Dictionary[String, Material] = {}
	for node: Node in root.find_children("*", "GeometryInstance3D", true, false):
		if node is CapitalPlumes or node is CapitalTipLights or node is RunningLights or node.get_parent() is RunningLights \
				or node.name == &"CockpitInterior":
			continue
		var surfaces: Dictionary[String, Material] = _surfaces(node as GeometryInstance3D)
		for key: String in surfaces:
			out["%s:%s" % [root.get_path_to(node), key]] = surfaces[key]
	return out


# The surfaces of `drawn` that glow, without what may.
static func _glowing(drawn: Dictionary[String, Material]) -> Array[String]:
	var out: Array[String] = []
	for key: String in drawn:
		if not _is_kept(drawn[key]) and _glow(drawn[key]) > 0.0:
			out.append(key)
	return out


# Whether any point at the masts is lit; `drive`: of those that are part of a drive's light instead.
static func _tips_lit(ship: CapitalShip, drive: bool = false) -> bool:
	if ship.tip_lights == null:
		return false
	for i: int in ship.tip_lights.tints.size():
		if (ship.tip_lights.engines[i] >= 0) == drive and ship.tip_lights.drawn(i).get_luminance() > 0.0:
			return true
	return false


# The surfaces of `ship`'s bay halls, which nobody sees behind their doors.
func _behind_doors(ship: CapitalShip) -> Array[String]:
	var out: Array[String] = []
	if not ship.bay_doors.is_empty():
		for piece: RenderPiece in ship.lights._pieces():
			var halls: Array[Node] = piece.interior_nodes()
			var fittings := piece.get_node_or_null(^"Fittings") as HangarFittings
			if fittings != null:
				halls.append_array(fittings.inner_nodes())
			for hall: Node in halls:
				for key: String in _surfaces(hall as GeometryInstance3D):
					out.append("%s:%s" % [ship.get_path_to(hall), key])
	return out


func test_every_capital_goes_dark_and_comes_back_as_it_was() -> void:
	for type: StringName in ShipCatalog.types_where("role", "capital"):
		var ship: CapitalShip = _capital(type, 4000.0)
		if ship == null:
			continue
		await _ticks(2)
		var lit: Dictionary[String, Material] = _drawn(ship)
		assert_eq(_glowing(lit).is_empty(), String(type).begins_with(SHADOW), "%s: lit as it comes, but for the Shadows" % type)
		ship.lights.on = false
		await _ticks(1)
		var dark: Dictionary[String, Material] = _drawn(ship)
		assert_eq(dark.size(), lit.size(), "%s: nothing hidden" % type)
		var hidden: Array[String] = _behind_doors(ship)
		assert_eq(_glowing(dark).filter(func(key: String) -> bool: return not key in hidden), [] as Array[String], "%s: what still glows" % type)
		assert_false(_tips_lit(ship), "%s: the lights at its masts" % type)
		assert_eq(_tips_lit(ship, true), ship.tip_lights != null and ship.tip_lights.has_drive(), "%s: its drive's stay" % type)
		for i: int in ship.bay_lamps.emitters.size() if ship.bay_lamps != null else 0:
			assert_true(ship.bay_lamps.emitters[i].energy == 0.0 or ship.bay_lamps._behind_door[i], "%s: an open hall's lamp" % type)
		for key: String in lit:
			if _is_kept(lit[key]):
				assert_same(dark[key], lit[key], "%s: %s keeps its light" % [type, key])
		ship.lights.on = true
		await _ticks(1)
		var again: Dictionary[String, Material] = _drawn(ship)
		assert_eq(again.keys().filter(func(key: String) -> bool: return again[key] != lit[key]), [], "%s: on again as it was" % type)
		assert_eq(_tips_lit(ship), ship.tip_lights != null, "%s: and its masts" % type)
		_take_away(ship)
	assert_push_error_count(0)


func test_every_capital_in_the_tier_goes_dark_and_comes_back() -> void:
	for type: StringName in ShipCatalog.types_where("role", "capital"):
		for distance_m: float in FAR_M:
			var ship: CapitalShip = _capital(type, distance_m)
			if ship == null:
				continue
			await _ticks(4)
			assert_true(ship.is_tier_parked(), "%s is a tier row" % type)
			var hulls: FarHulls = FarHulls.of(tw.world)
			hulls.refresh()
			var lit: Array = Array(hulls.batches_drawn())
			assert_false(lit.is_empty(), "%s is drawn" % type)
			var what: String = "%s at %.1f km" % [type, distance_m / 1000.0]
			if not String(type).begins_with(SHADOW):
				assert_false(_far_glow(hulls).is_empty(), "%s: lit" % what)
			ship.lights.on = false
			hulls.refresh()
			assert_false(hulls.batches_drawn().is_empty(), "%s: still drawn" % what)
			assert_eq(_far_glow(hulls), [] as Array[String], "%s: what still glows" % what)
			ship.lights.on = true
			hulls.refresh()
			assert_eq(Array(hulls.batches_drawn()), lit, "%s: on again as it was" % what)
			_take_away(ship)
			await _ticks(1)
	assert_push_error_count(0)


# What glows of the batches drawn in the tier.
func _far_glow(hulls: FarHulls) -> Array[String]:
	var out: Array[String] = []
	for index: int in hulls.batches_drawn():
		var node: MultiMeshInstance3D = hulls.batch(index).node
		if hulls.batch(index).mesh == CapitalTipLights.shared_quad():
			out.append("the lights at its masts")
			continue
		for key: String in _glowing(_surfaces(node)):
			out.append("batch %d, %s" % [index, key])
	return out


func test_every_small_craft_goes_dark_but_for_its_engines_and_comes_back() -> void:
	var hulls: FarHulls = FarHulls.attach(tw.world)
	var nozzles: int = 0
	for type: StringName in ShipCatalog.types_where("role", "fighter") + ShipCatalog.types_where("role", "civilian"):
		var ship: Ship = Ship.create(ShipCatalog.spec_for(type), tw.world)
		tw.world.spawn(ship, tw.world.to_universe(Vector3(0.0, 0.0, -400.0)))
		await _ticks(1)
		if ship.hull_mesh() == null:
			fail_test("%s: %s" % [type, GEN_ASSETS_HINT])
			ship.free()
			continue
		var lit: Dictionary[String, Material] = _drawn(ship)
		ship.running_lights = false
		var dark: Dictionary[String, Material] = _drawn(ship)
		assert_eq(_glowing(dark), [] as Array[String], "%s: what still glows" % type)
		assert_false((ship.get_node(^"RunningLights") as RunningLights).markers_shown(), "%s: its markers" % type)
		for key: String in dark:
			var engine := dark[key].next_pass as ShaderMaterial if dark[key] != null and dark[key] != lit[key] else null
			if engine != null and engine.shader == LightsOut.NOZZLES_SHADER:
				nozzles += 1
				assert_gt(int(engine.get_shader_parameter(&"mouth_count")), 0, "%s: its engines' light is drawn again" % type)
				assert_not_null(engine.get_shader_parameter(&"emissive_map"), "%s: from its own glow map" % type)
		for batch: int in hulls._looks[hulls.class_of_ship(ship)].batches:
			assert_eq(_glowing(_surfaces(hulls._node_of(batch))), [] as Array[String], "%s: in the tier" % type)
		ship.running_lights = true
		var again: Dictionary[String, Material] = _drawn(ship)
		assert_eq(again.keys().filter(func(key: String) -> bool: return again[key] != lit[key]), [], "%s: on again as it was" % type)
		ship.free()
	assert_gt(nozzles, 0, "some craft's engine light is painted in the same map as their windows")
	assert_push_error_count(0)


func test_a_fleet_going_dark_shares_its_materials() -> void:
	var first: CapitalShip = _capital(OMEGA, 4000.0)
	var second: CapitalShip = _capital(OMEGA, 6000.0)
	if first == null or second == null:
		return
	await _ticks(1)
	first.lights.on = false
	var made: int = LightsOut._lit.size()
	assert_false(_glowing(_drawn(second)).is_empty(), "a sister stays lit")
	second.lights.on = false
	assert_eq(LightsOut._lit.size(), made, "the second makes no material")
	var a: Dictionary[String, Material] = _drawn(first)
	var b: Dictionary[String, Material] = _drawn(second)
	for key: String in a:
		if b.has(key) and _glow(LightsOut._lit.get(a[key])) > 0.0:
			assert_same(a[key], b[key], "%s: drawn with one material" % key)


func test_an_open_bays_hall_is_lit_while_a_craft_goes_through_it() -> void:
	var ship: CapitalShip = _capital(OMEGA, 4000.0)
	if ship == null:
		return
	await _ticks(1)
	var bay: String = ship.hangar.bay_names()[0]
	var hall: Array[Node] = ship.hull_piece.interior_nodes()
	assert_false(hall.is_empty(), "the Omega's hall is seen from outside")
	var lamp: LightEmitter = ship.bay_lamps.emitters[0]
	var energy: float = lamp.energy
	assert_true(_tips_lit(ship), "the lamps on the posts round its mouth")
	ship.lights.on = false
	assert_eq(lamp.energy, 0.0, "dark at rest")
	assert_false(_tips_lit(ship), "its posts too")
	ship.lights.set_bay_in_use(bay, true)
	assert_eq(lamp.energy, energy, "lit for the craft")
	assert_false(_tips_lit(ship), "but not its posts, which are seen from outside")
	var lit_halls: int = 0
	for node: Node in hall:
		lit_halls += _glowing(_surfaces(node as GeometryInstance3D)).size()
	var halls: Array[String] = []
	for node: Node in hall:
		for key: String in _surfaces(node as GeometryInstance3D):
			halls.append("%s:%s" % [ship.get_path_to(node), key])
	assert_gt(lit_halls, 0)
	assert_eq(_glowing(_drawn(ship)).filter(func(key: String) -> bool: return not key in halls), [] as Array[String], "the hull stays dark")
	ship.lights.set_bay_in_use(bay, false)
	assert_eq(lamp.energy, 0.0, "and dark after it")
	assert_eq(_glowing(_drawn(ship)), [] as Array[String])
	ship.lights.on = true
	assert_true(_tips_lit(ship), "lit again with the switch")


func test_a_disabled_ships_lights_stay_out_whatever_the_switch_says() -> void:
	var ship: CapitalShip = _capital(HYPERION, 4000.0)
	if ship == null:
		return
	await _ticks(1)
	var lit: Dictionary[String, Material] = _drawn(ship)
	ship.lights.start_dying()
	ship.lights.fade(0.0)
	for on: bool in [false, true]:
		ship.lights.on = on
		assert_eq(_glowing(_drawn(ship)), [] as Array[String], "disabled, switch %s" % on)
		assert_false(_tips_lit(ship), "its masts, switch %s" % on)
	ship.lights.on = false
	ship.lights.come_back()
	assert_eq(_glowing(_drawn(ship)).filter(func(key: String) -> bool: return not key in _behind_doors(ship)), [] as Array[String], "whole again, switched off")
	ship.lights.on = true
	var again: Dictionary[String, Material] = _drawn(ship)
	assert_eq(again.keys().filter(func(key: String) -> bool: return again[key] != lit[key]), [], "and on, as built")


func test_a_door_in_the_skin_comes_back_dark() -> void:
	var ship: CapitalShip = _capital(STAR, 4000.0)
	if ship == null:
		return
	await _ticks(1)
	ship.lights.on = false
	for shown: bool in [false, true]:
		ship.hull_piece.show_shut_door(shown)
		var hidden: Array[String] = _behind_doors(ship)
		assert_eq(_glowing(_drawn(ship)).filter(func(key: String) -> bool: return not key in hidden), [] as Array[String], "door shut: %s" % shown)
	ship.lights.on = true
	assert_false(_glowing(_drawn(ship)).is_empty())
