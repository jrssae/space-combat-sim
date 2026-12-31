class_name StationFlyby
extends MenuView
## The main menu's flight along Babylon 5, after the third season's title sequence (`StationFlybyPath`): the station's drawn
## pieces with their drum turning (`StationPieces`) and all their outside lights (`StationLights`), under the true sky of its
## place at a chosen moment, with Epsilon III and the star where the ephemeris has them. No bodies, bays or guns: nothing here is played.
##
## The station is turned so that the star and the planet stand where the flight wants them, seen from it: the star high and aft, so
## that the reactor, the spine and the drum are lit, and the planet ahead to port, where it comes out from behind the reactor as
## the camera draws back. The moment is one at which the nebula lies behind the bow in the last stretch.

const SYSTEM: StringName = &"local"
const PLACE: StringName = &"babylon5"
const PLANET: StringName = &"epsilon_iii"
## Which way the planet and the star are from the station, in the station's frame. The star keeps to the plane of the two; how
## far apart they are is `EPOCH_S`'s.
const TO_PLANET := Vector3(-0.371, 0.139, -0.918)
const TO_STAR := Vector3(-0.1, 0.8, 0.6)
## The moment of the system's clock that is shown, s.
const EPOCH_S: float = 12449400.0

var _pieces: StationPieces = null
var _lights: StationLights = null


func files() -> PackedStringArray:
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID, asset_root)
	var dir: String = asset_root.path_join(Station.ASSET_ID)
	var out: PackedStringArray = []
	for file: String in mesh_files(manifest) + map_files(manifest):
		out.append(dir.path_join(file))
	if not out.is_empty():
		out.append_array(ScaledSpace.files_of(StarSystem.load_system(SYSTEM)))
	return out


func build_steps() -> Array[Callable]:
	return StationPieces.preparations(asset_root) + ([_build_pieces, _build_lights, _take_sky] as Array[Callable])


func _build_pieces() -> bool:
	_pieces = StationPieces.create(asset_root)
	if _pieces == null:
		return false
	add_child(_pieces)
	return true


func _build_lights() -> bool:
	var hardpoints: StationHardpoints = StationHardpoints.from_manifest(MeshAssets.read_manifest(Station.ASSET_ID, asset_root))
	_lights = StationLights.over(_pieces, hardpoints, _pieces.frame_piece, _pieces.drum_piece, _pieces.drum_pivot)
	if _lights != null:
		_lights.held_time_s = 0.0
		add_child(_lights)
	return true


func _take_sky() -> bool:
	var system: StarSystem = StarSystem.load_system(SYSTEM)
	if system.is_valid():
		basis = facing(system, to_planet(), to_star(), epoch_s())
		if environment != null:
			environment.scaled_space.stand_at(system, PLACE, epoch_s())
	return true


## The files of the station's sections, far meshes and props, by name.
static func mesh_files(manifest: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for piece: Dictionary in (manifest.get("pieces", {}) as Dictionary).values():
		var mesh: Dictionary = piece.get("mesh", {})
		var listed: Array = (mesh.get("sections", []) as Array) + (mesh.get("lods", []) as Array)
		listed += ((piece.get("props", {}) as Dictionary).get("kinds", {}) as Dictionary).values()
		for entry: Dictionary in listed:
			for key: String in ["file", "interior_file"]:
				var file: String = String(entry.get(key, ""))
				if not file.is_empty() and not out.has(file):
					out.append(file)
	return out


## The files of the maps they are painted with, in the texture set the settings ask for.
static func map_files(manifest: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for piece: Dictionary in (manifest.get("pieces", {}) as Dictionary).values():
		var mesh: Dictionary = piece.get("mesh", {})
		var surfaces: Array = [(piece.get("props", {}) as Dictionary).get("surface", {})] + (mesh.get("surfaces", []) as Array)
		for lod: Dictionary in mesh.get("lods", []):
			surfaces += lod.get("surfaces", []) as Array
		for surface: Dictionary in surfaces:
			for file: String in maps_of(surface):
				if not out.has(file):
					out.append(file)
	return out


func release() -> void:
	if environment != null and is_instance_valid(environment) and is_loaded():
		environment.scaled_space.stand_at(null)


func is_loaded() -> bool:
	return _pieces != null


## The flight's own placing of the sky: which way the planet and the star are, in the station's frame, and the moment shown.
func to_planet() -> Vector3:
	return TO_PLANET


func to_star() -> Vector3:
	return TO_STAR


func epoch_s() -> float:
	return EPOCH_S


## How the station lies in the game's axes at `at_s`, so that the planet is `planet` from it and the star on `star`'s side.
static func facing(system: StarSystem, planet: Vector3, star: Vector3, at_s: float) -> Basis:
	return _axes(_toward(system, PLANET, at_s), _toward(system, system.star_id(), at_s)) * _axes(planet, star).transposed()


static func _toward(system: StarSystem, body: StringName, at_s: float) -> Vector3:
	var at: PackedFloat64Array = ScaledSpace.body_from_place(system, PLACE, body, at_s)
	var length: float = sqrt(at[0] * at[0] + at[1] * at[1] + at[2] * at[2])
	return Vector3(at[0] / length, at[1] / length, at[2] / length)


# Right-angled axes with the first along `first` and `second` in the plane of the first two.
static func _axes(first: Vector3, second: Vector3) -> Basis:
	var x: Vector3 = first.normalized()
	var z: Vector3 = x.cross(second).normalized()
	return Basis(x, z.cross(x), z)


func _process(_delta: float) -> void:
	if _lights != null:
		_lights.held_time_s = _elapsed_s


func fov_deg() -> float:
	return StationFlybyPath.FOV_DEG


func period() -> float:
	return StationFlybyPath.period()


func leg_name() -> String:
	return StationFlybyPath.leg(_elapsed_s)


func camera_pose() -> Transform3D:
	return Transform3D(basis, Vector3.ZERO) * path_pose(_elapsed_s)


## The camera's pose `time_s` into the flight, in the station's frame.
func path_pose(time_s: float) -> Transform3D:
	return StationFlybyPath.pose(time_s)


## The station's drawn pieces, or null.
func pieces() -> StationPieces:
	return _pieces
