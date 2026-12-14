extends GutTest
## The HUD's damage wireframes on the real main scene: every flyable and every finished hull has one, the
## YOU panel shows the hull the player flies (a Thunderbolt's own, not a Starfury's), the view holds still and draws only on a
## change, and a capital target is drawn from its far meshes with its lines coloured by section and its mounts marked by kind.

const OMEGA: StringName = &"ea_omega"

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
		assert_true(ShipCatalog.has_type(type), "%s is in the catalogue" % type)
		assert_ne(catalog.role(type), &"capital", "%s: the free-flight list flies no capital" % type)
	for type: StringName in catalog.ids():
		var spec: ShipSpec = load(catalog.spec_path(type)) as ShipSpec
		var mesh_entry: Dictionary = MeshAssets.read_manifest(spec.asset_id).get("mesh", {})
		var mesh: Mesh = null
		var lod: Dictionary = FarMeshRange.lod_of(mesh_entry)
		if catalog.role(type) == &"capital" and not lod.is_empty():
			mesh = MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join(spec.asset_id), lod)
		else:
			# The raider strike carrier, a capital from its own generator, has no far mesh: its own mesh is drawn.
			assert_true(catalog.role(type) != &"capital" or type == &"raider_strike_carrier", "%s: a capital has a far mesh" % type)
			mesh = MeshAssets.for_asset(spec.asset_id)
		assert_not_null(mesh, "%s: its mesh is generated (scripts/gen_assets.sh)" % type)
		if mesh != null:
			assert_gt(FeatureEdges.from_mesh(mesh).size(), 0, "%s: its wireframe has lines" % type)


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
