extends GutTest
## The defense grid's mounts as data (`data/station/grid_mounts.json`, `StationHardpoints.use_grid_layout`): the reference Babylon 5
## carries the 17 mounts the maintainer placed (Q164), set into the hull (Q167), each with its kind, place, lean and facing, and a
## mount held back joins the grid by moving its line into the list.

## The station frame Q164 counts from: z from the bow tip, which is at this z in the frame piece's own frame.
const BOW_Z: float = -10274.77
## How near a mount stands to its place, m (the places are rounded to the metre).
const NEAR_M: float = 5.0
## Q164's mounts where Q167 set them into the hull, station frame (x, y, z from the bow tip): name, kind and place. The S3 deck
## twins moved under the bow's prongs as E3, E1 under the frame ring.
const Q164: Array[Array] = [
	["S1-Ts", "light_pulse", Vector3(293.0, 970.0, 1449.0)], ["S1-Tp", "light_pulse", Vector3(-293.0, 970.0, 1449.0)],
	["S1-I", "interceptor", Vector3(-20.0, 1063.0, 1972.0)],
	["S2-Rs", "rapid_fire", Vector3(263.0, 1210.0, 2825.0)], ["S2-Rp", "rapid_fire", Vector3(-263.0, 1210.0, 2825.0)],
	["S2-I", "interceptor", Vector3(-20.0, 1196.0, 2750.0)],
	["E3-Ts", "light_pulse", Vector3(309.0, 763.0, 728.0)], ["E3-Tp", "light_pulse", Vector3(-309.0, 763.0, 728.0)],
	["S3-H", "heavy_cannon", Vector3(0.0, 1419.0, 3976.0)],
	["W1-Ts", "light_pulse", Vector3(291.0, 1292.0, 5349.0)], ["W1-Tp", "light_pulse", Vector3(-291.0, 1292.0, 5349.0)],
	["W2-Rs", "rapid_fire", Vector3(343.0, 1280.0, 6302.0)], ["W2-Rp", "rapid_fire", Vector3(-343.0, 1280.0, 6302.0)],
	["C1-Ts", "light_pulse", Vector3(110.0, 1574.0, 12462.0)], ["C1-Tp", "light_pulse", Vector3(-110.0, 1574.0, 12462.0)],
	["E1-Ts", "light_pulse", Vector3(61.0, -469.0, 1444.0)], ["E1-Tp", "light_pulse", Vector3(-61.0, -469.0, 1444.0)],
]
## The casemates: a bay with its mouth in front, set into a wall or back-mounted under a deck (Q167).
const CASEMATES: Array[String] = ["light_pulse", "rapid_fire"]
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
		# A casemate's door lies in the hull: its mouth looks along the hull's normal, its yaw axis along the hull.
		if CASEMATES.has(String(mount["kind"])):
			assert_almost_eq(up.dot(forward), 0.0, 0.02, "%s turns about an axis along the hull" % name)
		if name.begins_with("W"):  # set into the spine's side walls: a level floor, the mouth outboard
			assert_almost_eq(up, Vector3.UP, Vector3.ONE * 1e-3, "%s stands level" % name)
			assert_gt(forward.x * side, 0.95, "%s looks outboard" % name)
			assert_almost_eq(forward.y, 0.0, 1e-3, "%s's mouth is in a wall" % name)
		elif name.begins_with("S3"):  # on the ramp, leaning with it toward the bow
			assert_lt(up.z, -0.2, "%s leans with the ramp" % name)
		elif name.begins_with("S1-T") or name.begins_with("S2-R"):  # back-mounted in the bow deck, the door in the deck
			assert_gt(forward.y, 0.95, "%s opens up out of the deck" % name)
			assert_gt(up.x * side, 0.95, "%s turns about an outboard axis" % name)
		elif name.begins_with("C1"):  # back-mounted in the aft tower's top, turning about the station's axis
			assert_eq(forward, Vector3.UP, "%s opens up out of the tower" % name)
			assert_eq(up, Vector3.BACK, "%s turns about an aft axis" % name)
		elif name.begins_with("E"):  # back-mounted under the bow's prongs (E3) and the frame ring (E1), the door facing down
			assert_lt(forward.y, -0.95, "%s opens under the hull" % name)
			assert_gt(up.x * side, 0.95, "%s turns about an outboard axis" % name)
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
	assert_string_contains(hp.use_grid_layout("s", "user://nowhere.json"), "cannot open")
	DirAccess.remove_absolute(path)


func test_the_season_1_layout_has_only_twins_and_interceptors_in_the_same_places() -> void:
	var today: StationHardpoints = _layout()
	var older := StationHardpoints.new()
	assert_eq(older.use_grid_layout(Station.ASSET_ID, StationHardpoints.GRID_LAYOUT_PATH, &"season_1"), "", "the layout reads")
	assert_eq(older.grid_mounts.size(), today.grid_mounts.size(), "as many mounts")
	var kinds: Dictionary = {}
	for i: int in mini(today.grid_mounts.size(), older.grid_mounts.size()):
		var now: Dictionary = today.grid_mounts[i]
		var then: Dictionary = older.grid_mounts[i]
		assert_eq(then["name"], now["name"], "the same places in the same order")
		kinds[then["kind"]] = int(kinds.get(then["kind"], 0)) + 1
		if now["kind"] in ["light_pulse", "interceptor"]:
			assert_eq(then, now, "%s is as today" % now["name"])
			continue
		# A twin's door lies in the skin over the bay it stands in: the skin is this far behind the pivot (over it, for the heavy
		# cannon's deck bay), and the middle of the mouth this far up the base.
		var heavy: bool = now["kind"] == "heavy_cannon"
		var out: Vector3 = now["up"] if heavy else now["forward"]
		var bay: Vector3 = (now["position"] as Vector3) + (out * 1.7 if heavy else (now["up"] as Vector3) * 10.5 - out * 14.0)
		var door: Vector3 = (then["position"] as Vector3) - (then["forward"] as Vector3) * 5.0 + (then["up"] as Vector3) * 12.6
		assert_almost_eq(then["forward"], out, Vector3.ONE * 1e-3, "%s opens out of the hull as today" % now["name"])
		assert_almost_eq((then["up"] as Vector3).dot(then["forward"]), 0.0, 1e-3, "%s turns about an axis along the hull" % now["name"])
		assert_almost_eq((door - bay).dot(out), 0.0, 0.05, "%s: its door is in the skin" % now["name"])
		assert_lt(door.distance_to(bay), 2.0, "%s: over the middle of the bay" % now["name"])
	assert_eq(kinds, {"light_pulse": 15, "interceptor": 2}, "15 twins and 2 interceptors, nothing else")


func test_todays_grid_is_the_default_and_its_file_as_it_is() -> void:
	var raw: Array = (JSON.parse_string(FileAccess.get_file_as_string(StationHardpoints.GRID_LAYOUT_PATH)) as Dictionary)["mounts"]
	var named := StationHardpoints.new()
	assert_eq(named.use_grid_layout(Station.ASSET_ID, StationHardpoints.GRID_LAYOUT_PATH, &"season_2"), "")
	assert_eq(named.grid_mounts, _layout().grid_mounts, "season 2 is the default")
	assert_eq(named.grid_mounts.map(func(m: Dictionary) -> String: return m["name"]), raw.map(func(m: Dictionary) -> String: return m["name"]))
	assert_true(StationGridLayouts.changes_of(&"season_2").get("mounts", [0]).is_empty(), "it changes nothing of the file")
	assert_true(named.tour_captions.is_empty())


func test_an_unknown_layout_gives_no_grid_and_says_which_there_are() -> void:
	var hp := StationHardpoints.new()
	var why: String = hp.use_grid_layout(Station.ASSET_ID, StationHardpoints.GRID_LAYOUT_PATH, &"season_9")
	assert_string_contains(why, "season_9")
	assert_string_contains(why, "season_1")
	assert_true(hp.grid_mounts.is_empty())
