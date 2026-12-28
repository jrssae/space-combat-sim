extends GutTest
## The HUD's damage wireframes on the real main scene: every flyable and every finished hull has one, the
## YOU panel shows the hull the player flies (a Thunderbolt's own, not a Starfury's), the view holds still and draws only on a
## change, a capital target is drawn from its far meshes with its lines coloured by section and its mounts marked by kind, and
## a new target is framed for its own size in the frame it is first drawn.

const OMEGA: StringName = &"ea_omega"
const PRIMUS: StringName = &"centauri_primus"
## The hulls drawn from a wire mesh of their own: their far mesh is a tangle at the panel's size.
const OWN_WIRE_TYPES: Array[StringName] = [PRIMUS, &"centauri_primus_driver", &"minbari_sharlin"]  # their hull; the mass driver has a far mesh

var main: Main


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false  # the Omega is alone here: its hangar stays empty


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	WirePreview.clear_cache()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 4  # a raider to target
	add_child_autofree(main)
	await wait_physics_frames(2)


func after_each() -> void:
	WirePreview.clear_cache()


# Frames until `wire` has found its edges (at most `limit`).
func _built(wire: WirePreview, limit: int = 600) -> void:
	for _i: int in limit:
		if wire.has_hull() and not wire.building:
			return
		await get_tree().process_frame


func test_every_flyable_and_finished_hull_has_a_wireframe() -> void:
	var catalog: ShipCatalogData = ShipCatalog.data()
	for type: StringName in FreeFlightShips.types():
		assert_not_null(ShipCatalog.hull_spec(type), "%s is in the catalogue" % type)
		assert_gt(HudWires.parts_of_type(type).size(), 0, "%s: a menu can draw it" % type)
	for type: StringName in catalog.ids():
		var spec: ShipSpec = load(catalog.spec_path(type)) as ShipSpec
		var mesh_entry: Dictionary = MeshAssets.read_manifest(spec.asset_id).get("mesh", {})
		var mesh: Mesh = null
		var lod: Dictionary = FarMeshRange.lod_of(mesh_entry)
		if catalog.role(type) == &"capital" and not lod.is_empty():
			mesh = MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join(spec.asset_id), lod)
		else:
			assert_true(catalog.role(type) != &"capital", "%s: a capital has a far mesh" % type)
			mesh = MeshAssets.for_asset(spec.asset_id)
		assert_not_null(mesh, "%s: its mesh is generated (scripts/gen_assets.sh)" % type)
		if mesh != null:
			assert_gt(FeatureEdges.from_mesh(mesh).size(), 0, "%s: its wireframe has lines" % type)


func test_every_hull_that_can_be_unknown_has_its_outline() -> void:
	# Q181: every ship and capital of the catalogue (with a freighter's pods), the station and the display models: each mesh
	# entry a wireframe is drawn from has its outline solid, built with the asset.
	var assets: Array[String] = [Station.ASSET_ID]
	assets.append_array(DisplayModel.ASSETS)
	var catalog: ShipCatalogData = ShipCatalog.data()
	for type: StringName in catalog.ids():
		var spec: ShipSpec = load(catalog.spec_path(type)) as ShipSpec
		if not assets.has(spec.asset_id):
			assets.append(spec.asset_id)
	for asset_id: String in assets:
		var manifest: Dictionary = MeshAssets.read_manifest(asset_id)
		assert_false(manifest.is_empty(), "%s is generated (scripts/gen_assets.sh)" % asset_id)
		var entries: Dictionary = {}
		if not (manifest.get("mesh", {}) as Dictionary).is_empty():
			entries["mesh"] = manifest["mesh"]
		for piece: String in (manifest.get("pieces", {}) as Dictionary):
			entries["piece " + piece] = manifest["pieces"][piece]["mesh"]
		if manifest.has("pod"):
			entries["pod"] = manifest["pod"]["mesh"]
		assert_false(entries.is_empty(), "%s has a mesh" % asset_id)
		for name: String in entries:
			var entry: Dictionary = entries[name]
			var outline: Dictionary = entry.get("outline", {})
			assert_false(outline.is_empty(), "%s %s: its outline is built" % [asset_id, name])
			var mesh: Mesh = OutlineAssets.outline_mesh(ShipSpec.ASSET_ROOT.path_join(asset_id), entry)
			assert_not_null(mesh, "%s %s: its outline is imported" % [asset_id, name])
			if mesh != null:
				assert_eq(mesh.get_surface_count(), 1, "%s %s: one plain solid" % [asset_id, name])
				assert_gt(int(outline.get("triangles", 0)), 0, "%s %s" % [asset_id, name])


func test_an_unknown_target_shows_its_outline_only_and_a_known_one_its_wireframe() -> void:
	# Q181: out of identification range the target box draws the big parts' outline alone, fading (Q176), no damage.
	var far_m: float = TargetCategories.IDENT_RANGE_M + 3000.0
	var at: UniversePos = main.world.to_universe(main.ship.global_position).plus_local(Vector3(0.0, 0.0, -far_m))
	var raider: Combatant = main.ships.acquire("Far raider", at, Basis.IDENTITY, Vector3.ZERO, IdleBrain.new())
	raider.damageable.invulnerable = true
	await wait_physics_frames(2)
	main.ship.targeting.select_id(Targetable.of(raider.ship).get_instance_id())
	await wait_physics_frames(3)
	await get_tree().process_frame
	assert_false(main.ship.targeting.selection_identified, "out of identification range")
	var target: WirePreview = main.hud.wires.target
	assert_true(target.has_hull(), "the target box shows it")
	assert_true(target.outline_only, "as its outline only")
	assert_eq(target.edge_count, 0, "no lines inside the outline")
	var outline: Array[Dictionary] = HudWires.outline_parts_of(raider.ship)
	assert_false(outline.is_empty(), "the raider has an outline")
	assert_not_null(main.hud.frame.target_wire, "the frame carries it")
	assert_eq(main.hud.frame.target_layout, DamageZones.Layout.NONE, "no damage")
	assert_true(bool(DebugConsole.registry.read("hud_wires.target_outline")["value"]))
	var lowest: float = 1.0
	for _i: int in 150:
		await get_tree().process_frame
		lowest = minf(lowest, main.hud.wires.target_alpha())
	assert_lt(lowest, 0.1, "it fades in and out")
	raider.ship.global_position = main.ship.global_position - main.ship.global_basis.z * 800.0
	await wait_physics_frames(3)
	await get_tree().process_frame
	assert_true(main.ship.targeting.selection_identified, "identified close by")
	await _built(target)
	assert_false(target.outline_only, "an identified target shows its wireframe")
	assert_gt(target.edge_count, 0)
	assert_almost_eq(main.hud.wires.target_alpha(), 1.0, 1e-6, "drawn whole")


func test_the_you_panel_shows_the_hull_the_player_flies_held_still() -> void:
	var own: WirePreview = main.hud.wires.own
	await _built(own)
	assert_eq(own.hull_key, "starfury_aurora")
	assert_true(own.fixed)
	assert_gt(own.edge_count, 0)
	assert_not_null(main.hud.frame.own_wire, "the frame carries the drawing to every canvas")
	assert_almost_eq(rad_to_deg(own.yaw()), WireFraming.FIXED_YAW_DEG, 1e-3, "held still, bow toward the camera")
	var renders: int = own.renders
	for _i: int in 20:
		await get_tree().process_frame
	assert_eq(own.renders, renders, "nothing changed: no frame drawn")
	assert_almost_eq(rad_to_deg(own.yaw()), WireFraming.FIXED_YAW_DEG, 1e-3, "no turn")
	assert_eq(main.ship_swap.swap_to(&"ea_thunderbolt"), "")
	await wait_physics_frames(2)
	await _built(own)
	assert_eq(own.hull_key, "ea_thunderbolt", "the Thunderbolt shows its own hull, not a Starfury's")
	assert_eq(main.ship.spec.asset_id, "ea_thunderbolt")
	assert_not_null(main.hud.frame.own_wire)


func test_a_small_window_draws_them_smaller_so_thin_lines_hold() -> void:
	assert_eq(HudWires.view_px(1080.0), HudWires.VIEW_PX)
	assert_eq(HudWires.view_px(2160.0), HudWires.VIEW_PX, "never larger")
	assert_eq(HudWires.view_px(540.0), HudWires.VIEW_PX / 2, "the smallest window: still twice the panel")
	await get_tree().process_frame
	var want: Vector2i = HudWires.view_px(get_viewport().get_visible_rect().size.y)
	assert_eq(main.hud.wires.own.size, want)
	assert_eq(main.hud.wires.target.size, want)


func test_the_players_damage_colours_its_zone() -> void:
	var own: WirePreview = main.hud.wires.own
	await _built(own)
	var hull: Damageable = main.combatant.damageable
	assert_eq(own.zone_color(DamageZones.UPPER_RIGHT), Factions.HUD_LINE_COLOR)
	var renders: int = own.renders
	hull.zones.record(Vector3(5.0, 2.0, 0.0), hull.hull.max_hp * DamageZones.ZONE_SHARE)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(own.zone_color(DamageZones.UPPER_RIGHT), HudLayout.RED, "the upper right arm wrecked")
	assert_eq(own.zone_color(DamageZones.CABIN), Factions.HUD_LINE_COLOR, "the cabin untouched")
	assert_gt(own.renders, renders, "a change draws a frame")


func test_a_capital_target_is_drawn_from_its_far_meshes_by_section() -> void:
	var cap: CapitalShip = CapitalShip.create(OMEGA, Factions.EARTH_ALLIANCE, "EAS Agamemnon", main.world.rest_velocity())
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	if cap == null:
		return
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 3000.0), Basis.IDENTITY)
	await wait_physics_frames(2)
	var parts: Array[Dictionary] = HudWires.parts_of(cap)
	var far_meshes: Array[Mesh] = []
	for piece: Node in cap.find_children("*", "RenderPiece", true, false):
		if (piece as RenderPiece).far_node != null:
			far_meshes.append((piece as RenderPiece).far_node.mesh)
	assert_gt(parts.size(), 1, "the hull's far mesh and the drum's")
	for part: Dictionary in parts:
		assert_true(far_meshes.has(part["mesh"]), "only far meshes")
	main.ship.targeting.select_id(Targetable.of(cap).get_instance_id())
	await wait_physics_frames(2)
	var target: WirePreview = main.hud.wires.target
	await _built(target)
	assert_eq(target.hull_key, String(OMEGA))
	assert_not_null(main.hud.frame.target_wire)
	var wire: WireDamage = HudWires.damage_of(cap)
	assert_eq(wire.zone_count, cap.damage.sections.size() + WireDamage.MOUNT_KINDS.size())
	assert_false(wire.marks.is_empty(), "its weapon mounts are marked")
	var first: String = cap.damage.sections.keys()[0]
	assert_eq(target.zone_color(0), Factions.HUD_LINE_COLOR)
	var renders: int = target.renders
	cap.damage.hit_part(first, cap.damage.sections[first].max_hp * 0.9)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(target.zone_color(0), HudLayout.RED, "%s at a tenth" % first)
	assert_gt(target.renders, renders)
	main.ship.targeting.clear_selection()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_null(main.hud.frame.target_wire, "no target, no drawing")


func test_every_capital_and_the_station_draw_their_rotating_sections_from_far_meshes() -> void:
	var catalog: ShipCatalogData = ShipCatalog.data()
	var rotors: int = 0
	var spot: int = 0
	for type: StringName in catalog.ids():
		if catalog.role(type) != &"capital":
			continue
		var spec: ShipSpec = load(catalog.spec_path(type)) as ShipSpec
		if not MeshAssets.read_manifest(spec.asset_id).get("pieces") is Dictionary:
			continue  # one hull mesh (the strike carrier): its own test
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "Wire %s" % type, main.world.rest_velocity())
		assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
		if cap == null:
			continue
		spot += 1
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position + Vector3.RIGHT * 12000.0 * spot), Basis.IDENTITY)
		await wait_physics_frames(1)
		var meshes: Array[Mesh] = _meshes(HudWires.parts_of(cap))
		var pieces: Array[Node] = cap.find_children("*", "RenderPiece", true, false)
		assert_eq(meshes.size(), pieces.size(), "%s: one part a piece" % type)
		if type == &"capital_test_cruiser":  # its few-sided rotor is lighter than a far mesh would be, so it has none
			pieces = pieces.filter(func(n: Node) -> bool: return (n as RenderPiece).far_node != null)
		var full: bool = HudWires.FULL_MESH_TYPES.has(type)
		for node: Node in pieces:
			var piece := node as RenderPiece
			assert_not_null(piece.far_node, "%s: its %s has a far mesh" % [type, piece.name])
			if full:
				assert_true(meshes.has(piece.whole_mesh()), "%s: its %s's full mesh is drawn" % [type, piece.name])
			elif OWN_WIRE_TYPES.has(type) and piece.name == "Hull":
				assert_true(meshes.has(piece.wire_mesh()) and piece.wire_mesh() != piece.far_node.mesh, "%s: its own wire mesh is drawn" % type)
			elif piece.far_node != null:
				assert_true(meshes.has(piece.far_node.mesh), "%s: its %s's far mesh is drawn" % [type, piece.name])
		for rotor: CapitalRotor in cap.rotors:
			if rotor is CapitalGunPair:
				continue  # a gun on the hull, its picture no piece of the ship's own mesh
			rotors += 1
			var turning: Array[Node] = rotor.visual_pivot.find_children("*", "RenderPiece", true, false)
			assert_eq(turning.size(), 1, "%s: the rotor's picture" % type)
			if turning.size() == 1:
				var picture := turning[0] as RenderPiece
				assert_true(meshes.has(picture.whole_mesh() if full else picture.wire_mesh()), "%s: its rotating %s is drawn" % [type, rotor.name])
		cap.queue_free()
	assert_gt(rotors, 1, "the Omega's drum and the Asimov's band at least")
	assert_eq(HudWires.FULL_MESH_TYPES, [&"ea_asimov"] as Array[StringName], "only the Asimov is drawn from its full pieces")
	var station: Station = main.far_props.station
	assert_not_null(station)
	if station == null:
		return
	var meshes: Array[Mesh] = _meshes(HudWires.parts_of(station))
	var pieces: Array[Node] = station.find_children("*", "RenderPiece", true, false)
	assert_eq(pieces.size(), 2, "Babylon 5's frame and its turning drum")
	for node: Node in pieces:
		var piece := node as RenderPiece
		assert_not_null(piece.far_node, "Babylon 5's %s has a far mesh" % piece.name)
		# Its far level is a 20 km hull, too fine for lines: the wireframe has a coarse mesh of its own.
		assert_true(meshes.has(piece.wire_mesh()), "Babylon 5's %s is drawn from its wireframe's mesh" % piece.name)
		if piece.far_node != null:
			assert_ne(piece.wire_mesh(), piece.far_node.mesh, "Babylon 5's %s: not from its far level" % piece.name)


func test_a_hull_with_its_own_wire_mesh_draws_it_everywhere() -> void:
	# The Primus's far mesh gave a tangle at the panel's size: its wire mesh holds its large shapes alone.
	var cap: CapitalShip = CapitalShip.create(PRIMUS, &"centauri", "Wire Primus", main.world.rest_velocity())
	assert_not_null(cap, "the Primus is generated (scripts/gen_assets.sh)")
	if cap == null:
		return
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + Vector3.RIGHT * 12000.0), Basis.IDENTITY)
	await wait_physics_frames(1)
	var entry: Dictionary = MeshAssets.read_manifest(String(PRIMUS))["pieces"]["hull"]["mesh"]
	var parts: Array[Dictionary] = HudWires.parts_of(cap)
	assert_eq(_meshes(parts), _meshes(HudWires.parts_of_type(PRIMUS)), "the ship list draws what the HUD draws")
	assert_eq(parts.size(), 1)
	assert_eq(String(entry["outline"]["source"]), String(entry["wire"]["file"]), "an unknown one's outline is made from it")
	var wire: Mesh = parts[0]["mesh"]
	assert_ne(wire, (cap.find_children("*", "RenderPiece", true, false)[0] as RenderPiece).far_node.mesh, "not its far mesh")
	var lines: PackedVector3Array = FeatureEdges.from_mesh(wire)
	var omega: int = 0
	for part: Dictionary in HudWires.parts_of_type(OMEGA):
		omega += FeatureEdges.from_mesh(part["mesh"]).size()
	assert_lt(lines.size(), omega, "fewer lines than the Omega's")
	var zones: Dictionary = HudWires.damage_of(cap).split(lines, parts[0]["transform"])
	for zone: int in cap.damage.sections.size():
		assert_true(zones.has(zone), "%s has lines to show its damage" % cap.damage.sections.keys()[zone])


func test_the_strike_carrier_is_drawn_from_its_far_mesh() -> void:
	var carrier: CapitalShip = CapitalShip.create(&"raider_strike_carrier", Factions.RAIDERS, "Wire carrier", main.world.rest_velocity())
	main.world.spawn(carrier, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 3000.0), Basis.IDENTITY)
	await wait_physics_frames(1)
	assert_not_null(carrier.spec, "the strike carrier is generated (scripts/gen_assets.sh)")
	var lod: Dictionary = FarMeshRange.lod_of(MeshAssets.read_manifest("raider_strike_carrier").get("mesh", {}))
	assert_false(lod.is_empty(), "its manifest lists a far mesh")
	var parts: Array[Dictionary] = HudWires.parts_of(carrier)
	assert_eq(parts.size(), 1)
	if parts.size() == 1 and not lod.is_empty():
		assert_eq(parts[0]["mesh"], MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join("raider_strike_carrier"), lod))
		assert_ne(parts[0]["mesh"], carrier.drawn_mesh(), "not its full hull")
	assert_eq(HudWires.hull_key_of(carrier), "raider_strike_carrier")


func test_a_new_target_is_framed_for_its_own_size_in_the_frame_it_is_shown() -> void:
	var at: UniversePos = main.world.to_universe(main.ship.global_position).plus_local(Vector3(0.0, 0.0, -800.0))
	var raider: Combatant = main.ships.acquire("Wire raider", at, Basis.IDENTITY, Vector3.ZERO, IdleBrain.new())
	raider.damageable.invulnerable = true
	var cap: CapitalShip = CapitalShip.create(OMEGA, Factions.EARTH_ALLIANCE, "EAS Agamemnon", main.world.rest_velocity())
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	if cap == null:
		return
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 3000.0), Basis.IDENTITY)
	await wait_physics_frames(2)
	var target: WirePreview = main.hud.wires.target
	# Twice each way: the second time the edges are known, so the frame the target is shown in is the only one drawn.
	for round: int in 2:
		for body: Node in [raider.ship, cap, raider.ship, cap]:
			await _shows_framed(target, body, "round %d" % round)
			await _built(target)


# Targets `body` and checks the target box in the frame it first shows it: one frame drawn, framed for this hull's size, and
# the camera and the hull drawn where they stand, not blended from the hull shown before.
func _shows_framed(wire: WirePreview, body: Node, label: String) -> void:
	var key: String = HudWires.hull_key_of(body)
	var renders: int = wire.renders
	main.ship.targeting.select_id(Targetable.of(body).get_instance_id())
	for _i: int in 30:
		if wire.hull_key == key:
			break
		await get_tree().process_frame
	assert_eq(wire.hull_key, key, "%s: %s is shown" % [label, key])
	assert_gt(wire.renders, renders, "%s, %s: a frame is drawn" % [label, key])
	var bounds := AABB()
	var first: bool = true
	for part: Dictionary in HudWires.parts_of(body):
		var box: AABB = (part["transform"] as Transform3D) * (part["mesh"] as Mesh).get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	var camera := wire.get_node("Camera") as Camera3D
	var hull := wire.get_node("Pivot/Hull") as Node3D
	var height: float = WireFraming.fixed_view_height(bounds, deg_to_rad(WireFraming.FIXED_YAW_DEG),
			float(wire.size.x) / float(wire.size.y))
	assert_almost_eq(camera.size, height, height * 0.01, "%s, %s: the view fits this hull" % [label, key])
	assert_almost_eq(camera.position.length(), WireFraming.radius(bounds) * 2.0, WireFraming.radius(bounds) * 0.02,
			"%s, %s: the camera stands off by this hull's size" % [label, key])
	assert_true(camera.get_global_transform_interpolated().origin.is_equal_approx(camera.global_position),
			"%s, %s: the camera is drawn where it stands, not on its way from the last hull's place" % [label, key])
	assert_true(hull.get_global_transform_interpolated().origin.is_equal_approx(hull.global_position),
			"%s, %s: the hull is drawn centred, not on its way from the last hull's place" % [label, key])


func _meshes(parts: Array[Dictionary]) -> Array[Mesh]:
	var out: Array[Mesh] = []
	for part: Dictionary in parts:
		out.append(part["mesh"] as Mesh)
	return out
