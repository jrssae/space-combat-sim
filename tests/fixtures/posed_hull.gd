extends ShipSpec
## The plain test cruiser with what it has not got of its own, for the tests: its ring stands still and swings between two poses, two
## paints of which a fifth of its ships wear the second, four emitters round its bow and the point they meet at. Only its data is
## changed, on its way into the game.

const ASSET: String = "capital_test_cruiser"
const PART: String = "rotor"
const CLOSED_DEG: float = -60.0
const MOVE_S: float = 2.0
const HARDPOINTS_FILE: String = "user://posed_hull_hardpoints.json"

## The swing its ring has, and the entries put into its hardpoints.
var swing: Variant = {"closed_deg": CLOSED_DEG, "move_s": MOVE_S}
var entries: Dictionary = {}


## The entries of four emitters round the bow and their meeting point.
static func focus_entries() -> Dictionary:
	var emitters: Array = []
	for k: int in 4:
		emitters.append({"name": "emitter_%d" % (k + 1), "section": "bow", "position": [8.0 if k % 2 == 0 else -8.0, 5.0 if k < 2 else -5.0, -150.0],
				"forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]})
	return {"emitters": emitters, "meeting_point": {"name": "meeting", "position": [0.0, 0.0, -150.0]}}


## Forgets the cruiser's meshes `MeshAssets` keeps by file, so the two paints stay in the tests that ask for them. Such a test calls it
## before and after itself.
static func forget_meshes() -> void:
	for key: Variant in MeshAssets._cache.keys():
		if String(key).begins_with(ShipSpec.ASSET_ROOT.path_join(ASSET) + "/"):
			MeshAssets._cache.erase(key)


static func make(p_entries: Dictionary = focus_entries()) -> ShipSpec:
	var out: ShipSpec = (load("res://tests/fixtures/posed_hull.gd") as GDScript).new()
	var plain: ShipSpec = load("res://assets/ships/capital_test_cruiser.tres")
	for property: Dictionary in plain.get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(property["usage"]) & PROPERTY_USAGE_STORAGE:
			out.set(property["name"], plain.get(property["name"]))
	out.set("entries", p_entries)
	return out


func manifest() -> Dictionary:
	var out: Dictionary = super.manifest().duplicate(true)  # the game's is read only
	var part: Dictionary = (out["pieces"] as Dictionary)[PART]
	part["spin_rad_s"] = 0.0
	part["swing"] = swing
	for piece: Dictionary in (out["pieces"] as Dictionary).values():
		for surface: Dictionary in (piece["mesh"] as Dictionary)["surfaces"]:
			if not bool(surface.get("blend", false)):
				surface["sheen"] = {HullSheenMaterial.VARIANT_SHARE: 0.2}
	return out


func hardpoints_path() -> String:
	var hardpoints: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(super.hardpoints_path()))
	hardpoints.merge(entries)
	var file := FileAccess.open(HARDPOINTS_FILE, FileAccess.WRITE)
	file.store_string(JSON.stringify(hardpoints))
	file.close()
	return HARDPOINTS_FILE
