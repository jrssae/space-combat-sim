extends TestSteps
## The survey shuttle in the game: it imports with its low texture set and its cockpit, is an unarmed Earth Alliance civilian with a name from
## the civilian list, pulls its poles and wires in for a bay and lets them out again, fits Babylon 5's docking bay, and breaks into its chunks. Skips, saying why, without the generated asset.

const TYPE: StringName = &"ea_survey_shuttle"
const GEAR: PackedStringArray = ["poles", "pole_tips", "wires", "wire_tips"]

var main: Main


func _skipped() -> bool:
	if Hardpoints.load_file(ShipCatalog.spec_for(TYPE).hardpoints_path()).valid:
		return false
	pending("%s is not generated (run scripts/gen_assets.sh and import first)" % TYPE)
	return true


func _spawn() -> Combatant:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(3)
	assert_eq(main.ensure_pool(TYPE, 1), 1, "the pool builds one")
	var at: Vector3 = main.ship.global_position + Vector3(400.0, 0.0, -600.0)
	var craft: Combatant = main.ships.acquire("SURVEY", main.world.to_universe(at), Basis.IDENTITY, Vector3.ZERO, IdleBrain.new(true), TYPE)
	assert_not_null(craft, "the pool gives one")
	await _ticks(2)
	return craft


func test_it_imports_with_its_low_set_and_its_size() -> void:
	if _skipped():
		return
	var section: Dictionary = MeshAssets.read_manifest(TYPE).get("mesh", {})
	var mesh: Mesh = MeshAssets.for_asset(TYPE)
	assert_not_null(mesh)
	if mesh == null:
		return
	assert_eq(mesh.get_faces().size() / 3, int(section["triangles"]))
	assert_almost_eq(mesh.get_aabb().size.z, 47.5, 0.02, "47.5 m over all")
	var low: Dictionary = ((section["surfaces"] as Array)[0] as Dictionary).get("detail", {}).get("low", {})
	for key: String in ["albedo", "normal", "orm", "emissive"]:
		assert_not_null(load(ShipSpec.ASSET_ROOT.path_join(TYPE).path_join(String(low.get(key, "")))) as Texture2D, "the low %s map" % key)


func test_only_its_poles_and_wires_move_and_they_pull_up_into_it() -> void:
	if _skipped():
		return
	var hp: Hardpoints = Hardpoints.load_file(ShipCatalog.spec_for(TYPE).hardpoints_path())
	var fold: Dictionary = WingFold.of_asset(TYPE)
	var chunks: Array = hp.raw.get("chunks", []) as Array
	assert_true(WingFold.has_parts(chunks, fold), "every moving piece is a chunk with its joint")
	assert_true(WingFold.folds_for_station(TYPE), "it folds for Babylon 5's bay")
	for raw: Variant in chunks:
		var piece: String = str((raw as Dictionary)["name"])
		assert_eq(WingFold.moves(piece, fold), GEAR.has(piece), piece)
	var out: AABB = _box(hp.collision)
	var pulled_in: AABB = _box(WingFold.turned_volumes(hp.collision, chunks, fold, 1.0))
	assert_almost_eq(out.size.y, 22.4, 0.3, "the wires hang 5 m under the craft in flight")
	assert_almost_eq(pulled_in.size.y, 17.2, 0.3, "and for a bay nothing does")
	assert_almost_eq(pulled_in.end.y, out.end.y, 0.01, "nothing comes out on top")
	assert_true((hp.raw.get("docking_ports", []) as Array).is_empty(), "it docks in bays only")
	if DockingBayFit.bay().valid:
		assert_true(DockingBayFit.fits(TYPE), "it fits the station's bay")


func test_in_play_it_is_a_civilian_that_folds_spreads_and_breaks_up() -> void:
	if _skipped():
		return
	var craft: Combatant = await _spawn()
	if craft == null:
		return
	assert_true(craft.civilian)
	assert_eq(craft.faction, Factions.EARTH_ALLIANCE)
	assert_eq(craft.ship.get_hardpoints().turrets.size() + craft.ship.get_hardpoints().muzzles.size(), 0, "unarmed")
	assert_eq(ShipNames.pool_of(TYPE), &"earth_civilian")
	assert_not_null(craft.ship.get_node_or_null(^"RunningLights"))
	var gear: WingFoldNode = WingFoldNode.attach(craft.ship)
	assert_not_null(gear, "its gear folds")
	if gear == null:
		return
	assert_true(gear.is_spread(), "out in flight")
	gear.set_folded(true)
	await _ticks(int(gear.fold_s * Engine.physics_ticks_per_second) + 5)
	assert_true(gear.is_folded(), "in for a bay")
	assert_false(craft.ship.hull.visible, "drawn in its pieces")
	gear.set_folded(false)
	await _ticks(int(gear.fold_s * Engine.physics_ticks_per_second) + 5)
	assert_true(gear.is_spread(), "out again")
	var before: int = main.debris.active_chunk_count()
	craft.damageable.apply_hit(HitInfo.new(craft.ship.get_instance_id(), 0, Factions.RAIDERS, craft.damageable.hull.max_hp * 2.0,
			craft.ship.global_position, Vector3.UP, 0.0))
	await _ticks(1)
	assert_eq(main.debris.active_chunk_count() - before, 10, "the hull in three, two drums, the rack, and the poles and the wires in two lengths each")


func test_no_ship_is_dealt_the_kept_name() -> void:
	assert_false(FileAccess.get_file_as_string("res://data/ships/names.json").to_lower().contains("skydancer"))


func _box(volumes: Array[Dictionary]) -> AABB:
	var whole := AABB()
	for entry: Dictionary in volumes:
		var box: AABB = (entry["transform"] as Transform3D) * (entry["shape"] as Shape3D).get_debug_mesh().get_aabb()
		whole = whole.merge(box) if whole.has_volume() else box
	return whole
