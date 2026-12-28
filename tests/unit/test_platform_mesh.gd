extends GutTest
## Where a group of platforms stands (`PlatformMesh`): neighbors one spacing apart in every shape, each platform within its guns' reach of the
## ones beside it, the mesh filling space, the same entry giving the same places, and what an entry may not say.

const PLATFORM: String = "centauri_blockade_platform"
const COUNTS: Array[int] = [2, 4, 6, 12, 13, 40]


# The distance from each place to its nearest neighbor.
func _nearest(at: PackedVector3Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i: int in at.size():
		var best: float = INF
		for j: int in at.size():
			if i != j:
				best = minf(best, at[i].distance_to(at[j]))
		out.append(best)
	return out


func test_neighbors_stand_one_spacing_apart_in_every_shape() -> void:
	for shape: String in PlatformMesh.SHAPES:
		for count: int in COUNTS:
			var at: PackedVector3Array = PlatformMesh.offsets(shape, count, 750.0)
			assert_eq(at.size(), count)
			for near: float in _nearest(at):
				assert_between(near, 745.0 if shape != "shell" else 640.0, 755.0 if shape != "shell" else 1150.0, "%s of %d" % [shape, count])
			var middle := Vector3.ZERO
			for one: Vector3 in at:
				middle += one / count
			assert_almost_eq(middle.length(), 0.0, 60.0 if shape == "shell" else 0.1, "%s of %d stands round its middle" % [shape, count])


func test_a_mesh_fills_space_and_a_wall_is_flat() -> void:
	var four: PackedVector3Array = PlatformMesh.offsets("mesh", 4, 750.0)
	for i: int in 4:
		for j: int in i:
			assert_almost_eq(four[i].distance_to(four[j]), 750.0, 0.5, "four stand at the corners of a pyramid")
	var spread := AABB(Vector3.ZERO, Vector3.ZERO)
	for at: Vector3 in PlatformMesh.offsets("mesh", 40, 750.0):
		spread = spread.expand(at)
	assert_gt(spread.size[spread.size.min_axis_index()], 1500.0)
	for at: Vector3 in PlatformMesh.offsets("wall", 40, 750.0):
		assert_almost_eq(at.z, 0.0, 0.01)


func test_the_same_entry_gives_the_same_places() -> void:
	for shape: String in PlatformMesh.SHAPES:
		assert_eq(PlatformMesh.offsets(shape, 17, 600.0), PlatformMesh.offsets(shape, 17, 600.0))


func test_what_an_entry_may_say() -> void:
	assert_eq(PlatformMesh.problem({"type": PLATFORM}), "")
	assert_eq(PlatformMesh.problem({"type": PLATFORM, "count": 12, "shape": "shell", "spacing_m": 900, "centre": [0, 0, -4000], "forward": [0, 1, 0]}), "")
	for wrong: Dictionary in [{"type": "centauri_vorchan"}, {}, {"type": PLATFORM, "count": 0}, {"type": PLATFORM, "count": 1.5}, {"type": PLATFORM, "count": 5000},
			{"type": PLATFORM, "shape": "heap"}, {"type": PLATFORM, "spacing_m": 20}, {"type": PLATFORM, "forward": [0, 0, 0]}, {"type": PLATFORM, "faction": "nobody"},
			{"type": PLATFORM, "spacing": 750}] as Array[Dictionary]:
		assert_ne(PlatformMesh.problem(wrong), "", str(wrong))
