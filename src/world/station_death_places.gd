class_name StationDeathPlaces
extends RefCounted
## Places on Babylon 5's own hull, a few hundred for each of its sections, where the fire and the scraps of its death are born
## (`StationDeathFx`). Laid out ahead by `scripts/gen_station_death_places.gd`.

const PATH: String = "res://data/station/death_places.f32"
const ASSET_ID: String = "babylon5_station_ref"
## The pieces and, within each, its sections, in the order `StationBreakup` lists them.
const PIECES: PackedStringArray = ["frame", "drum"]
const A_SECTION: int = 400
const STRIDE: int = 6

static var _all := PackedFloat32Array()


## Reads them, once; the flight's loading does, so that nothing is read in flight.
static func load_all() -> void:
	if _all.is_empty():
		_all = FileAccess.get_file_as_bytes(PATH).to_float32_array()


## How many sections there are places for.
static func section_count() -> int:
	load_all()
	return _all.size() / (STRIDE * A_SECTION)


## Place `k` of the section `section`, in its piece's frame.
static func at(section: int, k: int) -> Vector3:
	var i: int = (section * A_SECTION + k) * STRIDE
	return Vector3(_all[i], _all[i + 1], _all[i + 2])


## The way out of the hull there.
static func way(section: int, k: int) -> Vector3:
	var i: int = (section * A_SECTION + k) * STRIDE + 3
	return Vector3(_all[i], _all[i + 1], _all[i + 2])
