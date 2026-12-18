extends GutTest
## The defense grid's mounts as data (`data/station/grid_mounts.json`, `StationHardpoints.use_grid_layout`): the reference Babylon 5
## carries the 17 mounts the maintainer placed (Q164), each with its kind, place, lean and facing, and a mount held back joins the
## grid by moving its line into the list.

## The station frame Q164 counts from: z from the bow tip, which is at this z in the frame piece's own frame.
const BOW_Z: float = -10274.77
## How near a mount stands to Q164's place, m (Q164 rounds to the metre; E1's twins sit 2 to 4 m off the rounded figure).
const NEAR_M: float = 5.0
## Q164, station frame (x, y, z from the bow tip): name, kind and place.
const Q164: Array[Array] = [
	["S1-Ts", "light_pulse", Vector3(340.0, 965.0, 1450.0)], ["S1-Tp", "light_pulse", Vector3(-340.0, 965.0, 1450.0)],
	["S1-I", "interceptor", Vector3(-20.0, 1063.0, 1970.0)],
	["S2-Rs", "rapid_fire", Vector3(288.0, 1196.0, 2825.0)], ["S2-Rp", "rapid_fire", Vector3(-288.0, 1196.0, 2825.0)],
	["S2-I", "interceptor", Vector3(-20.0, 1196.0, 2750.0)],
	["S3-Ts", "light_pulse", Vector3(304.0, 1284.0, 4050.0)], ["S3-Tp", "light_pulse", Vector3(-304.0, 1284.0, 4050.0)],
	["S3-H", "heavy_cannon", Vector3(0.0, 1420.0, 3975.0)],
	["W1-Ts", "light_pulse", Vector3(288.0, 1292.0, 5350.0)], ["W1-Tp", "light_pulse", Vector3(-288.0, 1292.0, 5350.0)],
	["W2-Rs", "rapid_fire", Vector3(341.0, 1280.0, 6302.0)], ["W2-Rp", "rapid_fire", Vector3(-341.0, 1280.0, 6302.0)],
	["C1-Ts", "light_pulse", Vector3(108.0, 1569.0, 12475.0)], ["C1-Tp", "light_pulse", Vector3(-108.0, 1569.0, 12475.0)],
	["E1-Ts", "light_pulse", Vector3(380.0, 783.0, 900.0)], ["E1-Tp", "light_pulse", Vector3(-380.0, 783.0, 900.0)],
]
const LEFT_OUT: Array[String] = ["E2-Ts", "E2-Tp", "C2-Rs", "C2-Rp", "C1b-Ts", "C1b-Tp"]


func _layout() -> StationHardpoints:
	var hp := StationHardpoints.new()
	assert_eq(hp.use_grid_layout(Station.ASSET_ID), "", "the layout reads")
	return hp


func test_the_reference_station_carries_q164s_seventeen_mounts() -> void:
	var hp: StationHardpoints = _layout()
	assert_eq(hp.grid_mounts.size(), Q164.size(), "17 mounts")
	for row: Array in Q164:
		var mount: Dictionary = hp.mount(row[0])
		assert_false(mount.is_empty(), "%s is there" % row[0])
		if mount.is_empty():
			continue
		assert_eq(mount["kind"], row[1], "%s's kind" % row[0])
		assert_eq(mount["body"], StationHardpoints.FRAME, "%s is on the frame" % row[0])
		var at: Vector3 = (mount["position"] as Vector3) - Vector3(0.0, 0.0, BOW_Z)
		assert_lt(at.distance_to(row[2]), NEAR_M, "%s at %s, Q164 says %s" % [row[0], at, row[2]])
	var kinds: Dictionary = {}
	for mount: Dictionary in hp.grid_mounts:
		kinds[mount["kind"]] = int(kinds.get(mount["kind"], 0)) + 1
	assert_eq(kinds, {"light_pulse": 10, "rapid_fire": 4, "interceptor": 2, "heavy_cannon": 1}, "10 twins, 4 rapids, 2 interceptors, 1 heavy")


func test_each_mount_stands_square_to_its_base_and_looks_the_way_it_was_placed() -> void:
	var hp: StationHardpoints = _layout()
	for mount: Dictionary in hp.grid_mounts:
		var up: Vector3 = mount["up"]
		# A mount gives the way its bay looks (resting level) or, the heavy cannon, where its barrels rest.
		var forward: Vector3 = mount.get("forward", mount.get("rest", Vector3.ZERO))
		assert_ne(mount.has("forward"), mount.has("rest"), "%s gives a forward or a rest, one of them" % mount["name"])
		assert_almost_eq(up.length(), 1.0, 1e-3, "%s's up is a direction" % mount["name"])
		assert_almost_eq(forward.length(), 1.0, 1e-3, "%s's forward is a direction" % mount["name"])
		if mount.has("forward"):
			# The bay's way is laid flat on the base (`TurretMount.base_basis_toward`): it needs only to be well off the base's up.
			assert_lt(absf(up.dot(forward)), 0.5, "%s looks out along its base, not into it" % mount["name"])
		var name: String = mount["name"]
		var side: float = signf((mount["position"] as Vector3).x)
		if name.begins_with("W"):  # set into the spine's side walls: a level floor, the mouth outboard
			assert_almost_eq(up, Vector3.UP, Vector3.ONE * 1e-3, "%s stands level" % name)
			assert_gt(forward.x * side, 0.95, "%s looks outboard" % name)
			assert_almost_eq(forward.y, 0.0, 1e-3, "%s's mouth is in a wall" % name)
		elif name.begins_with("S3"):  # on the ramp, leaning with it toward the bow
			assert_lt(up.z, -0.2, "%s leans with the ramp" % name)
		elif name.begins_with("C1"):
			assert_eq(forward, Vector3.BACK, "%s faces aft" % name)
		elif name.begins_with("E1"):  # under the bow's prongs
			assert_lt(up.y, -0.9, "%s hangs under the hull" % name)
			assert_gt(forward.x * side, 0.95, "%s looks outboard" % name)
	# Q166: the heavy cannon faces up. Its base leans with the ramp; its barrels rest pointing at the station's zenith, 70
	# degrees up from the base toward the stern (the rest's way laid flat on the ramp).
	var heavy: Dictionary = hp.mount("S3-H")
	assert_eq(heavy.get("rest", Vector3.ZERO), Vector3.UP, "the heavy cannon rests pointing at the zenith")
	assert_almost_eq(rad_to_deg((heavy["up"] as Vector3).angle_to(Vector3.UP)), 20.0, 1.0, "the ramp's 20 degrees")
	var rest: Array = StationGrid.rest_of(heavy["up"], heavy["rest"], Vector3.ZERO)
	assert_almost_eq(float(rest[1]), 70.0, 1.0, "70 degrees over its leaning base")
	var base: Basis = TurretMount.base_basis_toward(heavy["up"], rest[0])
	assert_gt((-base.z).z, 0.9, "its rest's way, laid on the ramp, points aft")


func test_a_mount_held_back_joins_by_moving_its_line() -> void:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(StationHardpoints.GRID_LAYOUT_PATH))
	var held: Array = raw["left_out"]
	assert_eq(PackedStringArray(held.map(func(e: Dictionary) -> String: return e["name"])), PackedStringArray(LEFT_OUT),
			"the ring's twins, the cone's rapids, a second aft pair")
	raw["mounts"] = (raw["mounts"] as Array) + held
	var path: String = "user://test_grid_layout_all.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(raw))
	file.close()
	var hp := StationHardpoints.new()
	assert_eq(hp.use_grid_layout(Station.ASSET_ID, path), "")
	assert_eq(hp.grid_mounts.size(), Q164.size() + LEFT_OUT.size())
	assert_false(hp.mount("E2-Ts").is_empty())
	DirAccess.remove_absolute(path)


func test_another_station_or_a_broken_file_has_no_mounts() -> void:
	var hp := StationHardpoints.new()
	assert_eq(hp.use_grid_layout("some_other_station"), "", "the layout is for the reference station alone")
	assert_true(hp.grid_mounts.is_empty())
	var path: String = "user://test_grid_layout_broken.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"station": "s", "mounts": [{"name": "X", "body": "hull"}]}))
	file.close()
	assert_string_contains(hp.use_grid_layout("s", path), "drum or frame")
	assert_true(hp.grid_mounts.is_empty(), "a broken file gives no half grid")
	assert_string_contains(hp.use_grid_layout("s", "user://nowhere.json"), "missing")
	DirAccess.remove_absolute(path)
