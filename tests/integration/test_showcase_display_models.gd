extends TestSteps
## The cargo pod and the maintenance bot in the ship line-up (M10-T97, the maintainer 2026-12-03): shown as display models on the
## Earth Alliance row, named and targetable, while their place in the game stays as it was: props of the station, never ships, never
## traffic, never flown. The placing test skips, saying why, when either asset is not generated.

const SHOWCASE: String = "res://data/scenarios/ship_showcase.json"
## Most a model may sit off the row, m.
const ROW_SLACK_M: float = 100.0
const SHOWN: Dictionary = {"cargo_pod_craft": "CARGO POD", "maintenance_bot": "MAINTENANCE BOT"}


func before_each() -> void:
	get_tree().paused = false


func test_the_line_up_lists_both_as_display_models_on_the_ea_row() -> void:
	var scenario: Dictionary = ScenarioLoader.load(SHOWCASE)
	assert_eq(String(scenario.get("error", "")), "", "the line-up loads")
	var found: Dictionary = {}
	for prop: Dictionary in scenario.get("props", []):
		if prop["type"] == DisplayModel.TYPE:
			found[prop["asset"]] = prop["name"]
	assert_eq(found, SHOWN, "the pod and the bot, each by name")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SHOWCASE))
	var row_x: float = INF
	for entry: Dictionary in raw["props"]:
		if entry["name"] == "EARTH ALLIANCE CIVILIAN":
			row_x = float(entry["position"][0])
	for entry: Dictionary in raw["props"]:
		if entry["type"] == "display_model":
			assert_almost_eq(float(entry["position"][0]), row_x, ROW_SLACK_M, "%s is on the Earth Alliance row" % entry["name"])


func test_neither_is_a_ship_a_traffic_hull_or_a_free_flight_choice() -> void:
	var catalogue: ShipCatalogData = ShipCatalog.data()
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SHOWCASE))
	for asset: String in DisplayModel.ASSETS:
		assert_false(catalogue.has(StringName(asset)), "%s is not a catalogue type" % asset)
		assert_false(catalogue.by_asset("name").has(asset), "no catalogue ship is built on %s" % asset)
		assert_does_not_have(catalogue.civilian_pool(), StringName(asset), "%s is not civilian traffic" % asset)
		assert_does_not_have(catalogue.pooled_ids(), StringName(asset), "%s is not pooled" % asset)
		assert_false(FreeFlightShips.has(StringName(asset)), "%s is not a free-flight ship" % asset)
		assert_false((raw["pools"] as Dictionary).has(asset), "the line-up builds no %s from a pool" % asset)
		for key: String in ["spawns", "capitals"]:
			for entry: Dictionary in raw.get(key, []):
				assert_ne(String(entry["type"]), asset, "%s is not spawned as a ship" % asset)


func test_the_line_up_places_both_models_named_and_still() -> void:
	for asset: String in DisplayModel.ASSETS:
		if not FileAccess.file_exists("res://assets/generated/%s/manifest.json" % asset):
			pending("%s is not generated (scripts/gen_assets.sh)" % asset)
			return
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SHOWCASE
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(3)
	var placed: Dictionary = {}
	for node: Node in main.targets.get_children():
		if node is DisplayModel:
			placed[(node as DisplayModel).asset_id] = node
	assert_eq(placed.size(), 2, "the pod and the bot are placed")
	for asset: String in SHOWN:
		var model := placed.get(asset) as DisplayModel
		if model == null:
			continue
		assert_eq(model.targetable.display_name, SHOWN[asset], "%s carries its name" % asset)
		assert_eq(model.targetable.kind, Targetable.Kind.PROP, "%s is a prop to the targeting, not a ship" % asset)
		assert_false(model.find_children("*", "MeshInstance3D", true, false).is_empty(), "%s's model is drawn" % asset)
		assert_null(Damageable.of(model), "%s has no hull" % asset)
		var where: Vector3 = model.global_position
		await _ticks(30)
		assert_almost_eq(model.global_position.distance_to(where), 0.0, 0.01, "%s stands still" % asset)
	var rig := (placed.get("cargo_pod_craft") as Node).get_node_or_null(^"Rig") as CargoPodRig
	assert_not_null(rig, "the pod is its rigged model")
	if rig != null:
		assert_eq([rig.extend, rig.wrist_deg, rig.jaw_open], [0.0, 0.0, 1.0], "the pod's arms are in their neutral pose")
	for c: Combatant in main.scenario_ships:
		assert_false(DisplayModel.ASSETS.has(c.ship.spec.asset_id), "no line-up ship is a pod or a bot")
