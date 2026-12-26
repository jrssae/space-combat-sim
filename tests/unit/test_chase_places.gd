extends GutTest
## How far behind each hull the chase camera stands (`ChasePlaces`, `data/camera/chase_places.json`): every hull has a place worked
## out for the hull as it is now, and from there it looks about as large as any other.

## The visual size every ship is brought to, a share of the view's height (`scripts/chase_views.py`), and the slack of its measuring.
const LEAST: float = 0.24
const MOST: float = 0.40
const SLACK: float = 0.006


func _assets() -> PackedStringArray:
	var out := PackedStringArray()
	for type: StringName in ShipCatalog.data().ids():
		var asset: String = ShipCatalog.entry_text(type, "asset")
		if not out.has(asset):
			out.append(asset)
	return out


func test_every_hull_has_a_place_measured_on_the_hull_as_it_is() -> void:
	for asset: String in _assets():
		assert_gt(ChasePlaces.distance_m(asset), 0.0, "%s has a chase place: run scripts/chase_views.py" % asset)
		var box: AABB = ChaseCameraMath.outline(MeshAssets.read_manifest(asset))
		var measured: Array = ChasePlaces.places().get(asset, {}).get("hull_m", [0.0, 0.0, 0.0])
		for axis: int in 3:
			assert_almost_eq(float(measured[axis]), box.size[axis], 0.1 + 0.02 * box.size[axis],
					"%s was measured on this hull: run scripts/chase_views.py" % asset)


func test_every_ship_looks_about_equally_large() -> void:
	for asset: String in _assets():
		var place: Dictionary = ChasePlaces.places().get(asset, {})
		var fills: float = float(place.get("fills", 0.0))
		assert_lt(fills, MOST + SLACK, "%s is not too large" % asset)
		if not place.has("held_by"):
			assert_gt(fills, LEAST - SLACK, "%s is not too small" % asset)


func test_the_two_ships_that_felt_right_stay_and_the_battlecrab_comes_nearer() -> void:
	assert_almost_eq(ChasePlaces.distance_m("raider_strike_carrier"), 519.0, 10.0)
	assert_almost_eq(ChasePlaces.distance_m("ea_omega"), 2120.0, 42.0)
	assert_lt(ChasePlaces.distance_m("shadow_battlecrab"), 0.7 * 1856.0)


func test_a_hull_not_in_the_file_has_no_place() -> void:
	assert_eq(ChasePlaces.distance_m("no_such_hull"), 0.0)
