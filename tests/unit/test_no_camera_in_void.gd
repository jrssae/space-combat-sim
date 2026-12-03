extends GutTest
## No cinematic camera stands in the main docking bay's inner void, the hidden space behind the inner doors where ships are loaded
## and unloaded (maintainer, 2026-12-03; `BayVoid`). The takes are resolved in the station's frame, the void as the station manifest
## and `StationAirlock.holds` give it: the docking pool's takes framed on the bay, the departure's takes along the ship's way out,
## whole dockings and departures cut by the sequencer under the director's rule on a stand-in lane, and the Cobra launch's shots
## at every door.

const DOCKING: String = "res://data/station/docking_shots.json"
const COBRA: String = "res://data/launch/cobra_launch.json"
## The ship's place in the void at a departure's start (a shuttle's length from the back wall) and the director's speeds, m/s.
const START_FROM_WALL_M: float = 22.0
const INNER_MPS: float = 20.0
const LANE_MPS: float = 40.0

var pool: ShotPool
var bay: Dictionary = {}
var lock: StationAirlock = null
var mouth := Vector3.ZERO
var doors_along: float = 0.0


func before_each() -> void:
	pool = ShotPool.load_file(DOCKING)
	var hardpoints := StationHardpoints.from_manifest(MeshAssets.read_manifest(Station.ASSET_ID))
	bay = hardpoints.main_docking_bay if hardpoints.valid else {}
	if bay.is_empty():
		return
	# The void in the drum's frame, as `StationAirlock.make` reads it; a point in the bay's frame (the mouth at the origin, +z into
	# the bay) is `mouth` plus it, the drum's turn aside: the void is round about the axis.
	lock = autofree(StationAirlock.new())
	mouth = bay["main_docking_bay_mouth"]
	lock.doors_at = bay["main_docking_bay_doors"]
	lock.axis = (lock.doors_at - mouth).normalized()
	lock.void_depth_m = lock.depth_of(bay["main_docking_bay_airlock"])
	lock.void_radius_m = (bay["main_docking_bay_void_half_m"] as Vector2).length()
	doors_along = (lock.doors_at - mouth).length()


func _in_void(bay_point: Vector3) -> bool:
	return lock.holds(mouth + bay_point)


func _shot(stage: StringName, id: String) -> CinematicShot:
	return CinematicShot.from_dict(StringName(id), {"keys": pool.keys(stage, id)})["shot"]


func test_the_void_is_where_the_manifest_puts_it() -> void:
	if lock == null:
		pending("the babylon5_station asset is not generated")
		return
	assert_true(_in_void(Vector3(0, 0, doors_along + 20.0)), "just behind the inner doors")
	assert_false(_in_void(Vector3(0, 0, doors_along - 5.0)), "the tunnel in front of them")
	assert_false(_in_void(Vector3(0, 0, -50.0)), "out of the mouth")
	assert_gt(lock.void_depth_m, 100.0)


# A take framed on the bay or the drum films from the same place whatever the ship does: none stands in the void, at any turn of
# the drum, from its first key to its last.
func test_no_take_framed_on_the_bay_stands_in_the_void() -> void:
	if lock == null:
		pending("the babylon5_station asset is not generated")
		return
	var checked: int = 0
	for stage: StringName in pool.stages():
		for id: String in pool.ids(stage):
			var keys: Array = pool.keys(stage, id)
			if keys.any(func(k: Dictionary) -> bool: return String(k["position"]["actor"]) == "player"):
				continue
			var shot: CinematicShot = _shot(stage, id)
			var end: float = float(keys[keys.size() - 1]["t"])
			for turn: float in [0.0, 0.7, 2.1, 4.0]:
				var drum := Transform3D(Basis(Vector3.BACK, turn), Vector3.ZERO)
				var poses: Callable = func(actor: String) -> Variant: return drum if actor == "drum" else Transform3D.IDENTITY
				for k: int in 6:
					var camera: Vector3 = shot.pose_at(end * k / 5.0, poses, Callable()).transform.origin
					assert_false(_in_void(camera), "%s/%s at %.1f s stands in the void (%s)" % [stage, id, end * k / 5.0, camera])
			checked += 1
	assert_gt(checked, 10, "the bay's takes were checked")


# The departure's takes were built to stay out of the void wherever the ship is in their stage: not one is left to the director's
# rule. The ship lies in the void, flies out to the doors, through the tunnel and on to the hand-over.
func test_the_departure_takes_stay_out_of_the_void_along_the_way_out() -> void:
	if lock == null:
		pending("the babylon5_station asset is not generated")
		return
	var start: float = doors_along + lock.void_depth_m - START_FROM_WALL_M
	var ways: Dictionary = {&"undock": [start, doors_along, INNER_MPS], &"exit": [doors_along, -15.0, INNER_MPS],
			&"away": [-15.0, -DockingBayLaunch.RELEASE_OUT_M, LANE_MPS]}
	for stage: StringName in ways:
		var way: Array = ways[stage]
		assert_gte(pool.ids(stage).size(), 3, "%s keeps a choice of takes" % stage)
		for id: String in pool.ids(stage):
			var shot: CinematicShot = _shot(stage, id)
			var z: float = way[0]
			while z >= float(way[1]):
				for speed: float in [0.0, float(way[2])]:
					var ship := Transform3D(Basis.IDENTITY, Vector3(0, 0, z))  # nose out, along -z
					var poses: Callable = func(_actor: String) -> Variant: return Transform3D.IDENTITY
					assert_false(BayVoid.take_enters(shot, pool.max_s(stage, id), ship, Vector3(0, 0, -speed), poses, _in_void),
							"%s/%s enters the void with the ship at %.0f m" % [stage, id, z])
				z -= 10.0


# Whole dockings and departures on a stand-in lane, cut by the sequencer under the director's rule (`BayVoid`, the ship flying on
# as it flies): over many seeds, no frame on screen is filmed from the void, though the ship goes deep into it and starts there.
func test_cut_dockings_and_departures_never_film_from_the_void() -> void:
	if lock == null:
		pending("the babylon5_station asset is not generated")
		return
	var inward := Basis(Vector3.UP, PI)
	var stop: float = doors_along + 40.0
	var docking: Array = [-1500.0, [&"approach", 7.0, 140.0, inward], [&"lane", 5.0, 40.0, inward], [&"roll", 6.0, 3.0, inward],
			[&"entry", 10.0, 30.0, inward], [&"entry", (stop - (-302.0 + 300.0)) / 20.0, 20.0, inward], [&"entry", 2.0, 0.0, inward],
			[&"wait", 6.0, 0.0, inward]]
	var start: float = doors_along + lock.void_depth_m - START_FROM_WALL_M
	var departure: Array = [start, [&"wait", 4.0, 0.0, Basis.IDENTITY], [&"undock", 3.0, 0.0, Basis.IDENTITY],
			[&"undock", (start - doors_along) / INNER_MPS, -INNER_MPS, Basis.IDENTITY],
			[&"exit", (doors_along + 15.0) / INNER_MPS, -INNER_MPS, Basis.IDENTITY],
			[&"away", (DockingBayLaunch.RELEASE_OUT_M - 15.0) / LANE_MPS, -LANE_MPS, Basis.IDENTITY]]
	for seed_value: int in 30:
		for plan: Array in [docking, departure]:
			var bad: PackedStringArray = _fly(plan, seed_value)
			assert_eq(bad.size(), 0, "seed %d: %s" % [seed_value, "; ".join(bad)])


# The Cobra launch's shots, framed on the launching door or on the fighter from its rack to well out of the door, at every door:
# none stands in the void (the doors are on the arms, far from the docking bay; this keeps it so).
func test_no_cobra_launch_shot_stands_in_the_void() -> void:
	if lock == null:
		pending("the babylon5_station asset is not generated")
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(COBRA))
	var points: Array[Dictionary] = []
	_collect_points(data, points)
	assert_gt(points.size(), 20, "the launch's camera keys were found")
	var hardpoints := StationHardpoints.from_manifest(MeshAssets.read_manifest(Station.ASSET_ID))
	for door: Dictionary in hardpoints.cobra_bays:
		var frame: Transform3D = LaunchSequence.door_frame(door)
		for point: Dictionary in points:
			var offset: Vector3 = point["offset"]
			if point["actor"] == "bay":
				assert_false(lock.holds(frame * offset), "%s: a bay-framed camera in the void" % door["name"])
				continue
			for out: float in [-10.0, 0.0, 50.0, 150.0, 300.0]:
				var fighter := Transform3D(frame.basis, frame.origin + frame.basis.y * out)
				assert_false(lock.holds(fighter * offset), "%s: a fighter-framed camera in the void" % door["name"])


func _collect_points(node: Variant, into: Array[Dictionary]) -> void:
	if node is Dictionary:
		var d: Dictionary = node
		if d.get("position") is Dictionary and (d["position"] as Dictionary).has("actor"):
			var off: Array = (d["position"] as Dictionary).get("offset", [0, 0, 0])
			into.append({"actor": String(d["position"]["actor"]), "offset": Vector3(off[0], off[1], off[2])})
		for value: Variant in d.values():
			_collect_points(value, into)
	elif node is Array:
		for value: Variant in node:
			_collect_points(value, into)


# One sequence over `plan` (the ship's z at the start, then `[stage, seconds, speed along z, nose]` each), the director's void rule
# on the sequencer: the frames whose camera stood in the void.
func _fly(plan: Array, seed_value: int) -> PackedStringArray:
	var ship: Array = [Transform3D.IDENTITY, Vector3.ZERO]
	var poses: Callable = func(actor: String) -> Variant: return ship[0] if actor == "player" else Transform3D.IDENTITY
	var seq := ShotSequencer.new(pool, "void")
	seq.actor_pose = poses
	seq.barred = func(stage: StringName, id: String) -> bool:
		return BayVoid.take_enters(_shot(stage, id), pool.max_s(stage, id), ship[0], ship[1], poses, _in_void)
	var on: Array = [null, 0.0]
	var play: Callable = func(shot: CinematicShot) -> void:
		on[0] = shot
		on[1] = seq.clock_s
	var bad := PackedStringArray()
	var dt: float = 1.0 / 30.0
	ship[0] = Transform3D(Basis.IDENTITY, Vector3(0, 0, plan[0]))
	for k: int in range(1, plan.size()):
		var step: Array = plan[k]
		ship[0] = Transform3D(step[3], (ship[0] as Transform3D).origin)
		ship[1] = Vector3(0, 0, float(step[2]))
		if k == 1:
			seq.begin(step[0], play, seed_value)
		else:
			seq.to_stage(step[0], play)
		for i: int in roundi(float(step[1]) / dt):
			ship[0] = Transform3D(step[3], (ship[0] as Transform3D).origin + ship[1] * dt)
			seq.tick(dt, play)
			var camera: Vector3 = (on[0] as CinematicShot).pose_at(seq.clock_s - float(on[1]), poses, Callable()).transform.origin
			if _in_void(camera) and not bad.has(String((on[0] as CinematicShot).id)):
				bad.append("%s (ship at %.0f m)" % [(on[0] as CinematicShot).id, (ship[0] as Transform3D).origin.z])
	return bad
