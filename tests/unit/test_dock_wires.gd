extends GutTest
## Every docking place has a wireframe for the target menu (architecture §18.20): the walk over every hull in the catalogue and the
## station, and over what each ship's dock offers the player. A hull that gains a bay without one fails here.

const STATION: String = "babylon5_station_ref"


func _hardpoints(asset_id: String) -> Dictionary:
	var path: String = ShipSpec.ASSET_ROOT.path_join(asset_id).path_join("hardpoints.json")
	var read: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return read if read is Dictionary else {}


func _check(asset_id: String, place: String) -> void:
	var parts: Array[Dictionary] = DockWires.parts(DockWires.key(asset_id, place))
	assert_eq(parts.size(), 1, "%s's docking place %s has a wireframe (tools/procgen/core/dock_mesh.py)" % [asset_id, place])
	if parts.size() == 1:
		assert_gt((parts[0]["mesh"] as Mesh).get_faces().size(), 90, "%s %s" % [asset_id, place])


func test_every_bay_and_cradle_of_every_hull_has_a_wireframe() -> void:
	var walked: Dictionary = {}
	for asset: String in ShipCatalog.data().by_asset("name"):
		var hardpoints: Dictionary = _hardpoints(asset)
		for bay: Dictionary in hardpoints.get("bays", []):
			if str(bay.get("kind", "")) == "bay":
				_check(asset, str(bay["name"]))
				walked[asset] = true
		for cradle: Dictionary in hardpoints.get("cradles", []):
			if cradle.get("joined", false):
				continue  # a ship that is part of the hull until it comes apart, not a place to dock at
			_check(asset, str(cradle["name"]))
			walked[asset] = true
	if walked.is_empty():
		pending("no built hull with a docking place here (scripts/gen_assets.sh)")


func test_every_dock_a_ship_offers_the_player_has_a_wireframe() -> void:
	var docks: int = 0
	for type: StringName in ShipCatalog.data().ids():
		if not ShipCatalog.is_capital(type) or _hardpoints(ShipCatalog.entry_text(type, "asset")).is_empty():
			continue
		var ship: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "T", Vector3.ZERO)
		var dock: ShipDock = ShipDock.make(ship)
		if dock != null:
			ShipDockNav.add_points(dock, func(_place: Variant) -> void: pass)
			for point: NavPoint in [dock.nav, dock.bay_nav]:
				if point != null:
					docks += 1
					assert_eq(DockWires.parts(point.wire).size(), 1, "%s: %s" % [type, point.targetable.display_name])
			dock.free()
		ship.free()
	if docks == 0:
		pending("no built hull with a dock here (scripts/gen_assets.sh)")


func test_the_stations_bays_have_their_own() -> void:
	if not FileAccess.file_exists(ShipSpec.ASSET_ROOT.path_join(STATION).path_join("manifest.json")):
		pending("the station is not built here")
		return
	_check(STATION, "main_docking_bay")
	_check(STATION, "cargo_bay")
	assert_ne(DockWires.parts(DockWires.key(STATION, "main_docking_bay"))[0]["mesh"], DockWires.parts(DockWires.key(STATION, "cargo_bay"))[0]["mesh"])


func test_bays_of_one_kind_share_a_mesh_and_a_place_unknown_has_none() -> void:
	if _hardpoints("ea_warlock").is_empty():
		pending("the Warlock is not built here")
		return
	var right: Array[Dictionary] = DockWires.parts(DockWires.key("ea_warlock", "bay_side_r"))
	assert_eq(right[0]["mesh"], DockWires.parts(DockWires.key("ea_warlock", "bay_side_l"))[0]["mesh"], "one kind, one drawing")
	assert_ne(right[0]["mesh"], DockWires.parts(DockWires.key("ea_warlock", "bay_fore"))[0]["mesh"])
	assert_eq(DockWires.parts(DockWires.key("ea_warlock", "no_such_bay")).size(), 0)
	assert_eq(DockWires.parts("").size(), 0)
