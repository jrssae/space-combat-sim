class_name StationModel
extends RefCounted
## Which generated model Babylon 5 is built from (`settings.station_model`): `reference`, converted from a reference model and
## the default; `procgen`, the old 8 km station; `procgen_scaled`, the same one at the reference model's length (about 20.5 km). Every reader of the
## station's asset asks here for its id, so a scene never mixes them. Read when a station is built: `station model <name>` sets it
## and reloads the scenario.

const SETTING: StringName = &"station_model"
const PROCGEN: StringName = &"procgen"
const PROCGEN_SCALED: StringName = &"procgen_scaled"
const REFERENCE: StringName = &"reference"
const ASSET_IDS: Dictionary[StringName, String] = {PROCGEN: "babylon5_station", PROCGEN_SCALED: "babylon5_station_scaled",
		REFERENCE: Station.ASSET_ID}

static var _problems: Dictionary = {}  # asset path -> why it cannot be used, "" when it can
static var _warned: Dictionary[String, bool] = {}  # by asset id


## The asset of `model`, whether or not it is generated.
static func id_of(model: StringName) -> String:
	return ASSET_IDS.get(model, Station.ASSET_ID)


## The model an asset id belongs to.
static func model_of(asset_id: String) -> StringName:
	var model: Variant = ASSET_IDS.find_key(asset_id)
	return model if model != null else REFERENCE


## The asset the setting picks; the reference station, with one warning, while another one is missing or incomplete.
static func current_id(asset_root: String = ShipSpec.ASSET_ROOT) -> String:
	var wanted: String = id_of(StringName(Settings.get_value(SETTING)))
	if wanted == Station.ASSET_ID:
		return wanted
	var why: String = problem(wanted, asset_root)
	if why.is_empty():
		return wanted
	if not _warned.has(wanted):
		_warned[wanted] = true
		push_warning("StationModel: %s cannot be used (%s); the reference station stands in" % [wanted, why])
	return Station.ASSET_ID


## Why a station cannot be built from `asset_id`, or "". The manifest is read once.
static func problem(asset_id: String, asset_root: String = ShipSpec.ASSET_ROOT) -> String:
	var path: String = asset_root.path_join(asset_id)
	if not _problems.has(path):
		_problems[path] = _problem_of(MeshAssets.read_manifest(asset_id, asset_root))
	return _problems[path]


## Forgets what was read and warned of (tests that swap assets).
static func reset() -> void:
	_problems.clear()
	_warned.clear()


## The console's `station model [name]`: without a name it says which model stands; with one it sets the setting and
## reloads the scenario, since the traffic, the grid, docked ships, target locks and the core's rows all hang from the station.
static func command(station: Station, wanted: String) -> ConsoleResult:
	var standing: String = "station model %s (%s, %.0f m)" % [model_of(station.asset_id), station.asset_id, station.length_m]
	if wanted.is_empty():
		return ConsoleResult.line(standing)
	if not ASSET_IDS.has(StringName(wanted)):
		return ConsoleResult.failure("station model %s" % "|".join(ASSET_IDS.keys()))
	var why: String = problem(id_of(StringName(wanted)))
	if not why.is_empty():
		return ConsoleResult.failure("%s cannot be used (%s); %s stays" % [id_of(StringName(wanted)), why, standing])
	Settings.set_value(SETTING, StringName(wanted))
	var tree: SceneTree = station.get_tree() if station.is_inside_tree() else null
	if tree == null or tree.current_scene == null:
		return ConsoleResult.line("settings.%s = %s (no current scene to reload)" % [SETTING, wanted])
	tree.reload_current_scene.call_deferred()
	return ConsoleResult.line("station model %s: reloading the scenario" % wanted)


static func _problem_of(manifest: Dictionary) -> String:
	if manifest.is_empty():
		return "not generated"
	var pieces: Dictionary = manifest.get("pieces", {})
	if not pieces.has("drum") or not pieces.has("frame"):
		return "no drum and frame pieces"
	var collision: CollisionPieces = CollisionPieces.from_manifest(manifest)
	if not collision.valid:
		return collision.error
	return StationHardpoints.from_manifest(manifest).error
