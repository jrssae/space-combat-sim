extends GutTest
## Which maneuvering jets a big ship burns for a turn (`CapitalJets`), and the barrels of a beam that leaves three or more as one
## (`BeamMounts`), on hardpoints of no particular ship.

## Three pods with a jet each, all pushing ahead: one to starboard, one to port, one under the hull.
const JETS: Array = [
	{"name": "jet_r", "position": [30.0, 5.0, 20.0], "thrust": [0.0, 0.0, -1.0]},
	{"name": "jet_l", "position": [-30.0, 5.0, 20.0], "thrust": [0.0, 0.0, -1.0]},
	{"name": "jet_low", "position": [0.0, -10.0, 20.0], "thrust": [0.0, 0.0, -1.0]},
]


func _levels(asked: Vector3) -> Array[float]:
	var out: Array[float] = []
	for turn: Vector3 in CapitalJets.turns_of(JETS, Vector3.ZERO):
		out.append(CapitalJets.level_for(turn, asked))
	return out


func test_only_the_jets_that_push_the_turn_burn() -> void:
	assert_eq(_levels(Vector3.ZERO), [0.0, 0.0, 0.0] as Array[float], "no turn, no jet")
	assert_eq(_levels(Vector3(0.0, 1.0, 0.0)), [1.0, 0.0, 0.0] as Array[float], "to port: the starboard jet")
	assert_eq(_levels(Vector3(0.0, -1.0, 0.0)), [0.0, 1.0, 0.0] as Array[float], "to starboard: the port jet")
	assert_eq(_levels(Vector3(1.0, 0.0, 0.0)), [0.0, 0.0, 1.0] as Array[float], "nose up: the low jet")
	assert_eq(_levels(Vector3(-1.0, 0.0, 0.0)), [0.5, 0.5, 0.0] as Array[float], "nose down: the upper two, on half the arm")


func test_a_roll_and_a_small_correction_light_none() -> void:
	assert_eq(_levels(Vector3(0.0, 0.0, 1.0)), [0.0, 0.0, 0.0] as Array[float], "jets that push ahead roll nothing")
	assert_eq(_levels(Vector3(0.0, 0.05, 0.0)), [0.0, 0.0, 0.0] as Array[float])


func test_the_turn_is_about_the_center_of_mass() -> void:
	var turns: PackedVector3Array = CapitalJets.turns_of(JETS, Vector3(30.0, 0.0, 0.0))
	assert_eq(turns[0].y, 0.0, "on its line: no arm")
	assert_eq(absf(turns[1].y), 1.0)


func test_three_barrels_that_fire_as_one_are_one_mount_with_the_ways_to_the_others() -> void:
	var entry: Dictionary = {"name": "beam", "kind": "beam", "weapon": "drazi_particle_beam", "section": "nose", "position": [0.0, -5.0, -60.0],
			"forward": [0.0, 0.0, -1.0], "arc_deg": 5.0}
	var alone: Dictionary = BeamMounts.of_hardpoints({"weapons": [entry]}, &"x")[0]
	assert_false(alone.has("more_tips"))
	entry["more_tips"] = [[8.0, 5.0, -60.0], [-8.0, 5.0, -60.0]]
	var mounts: Array[Dictionary] = BeamMounts.of_hardpoints({"weapons": [entry]}, &"x")
	assert_eq(mounts.size(), 1, "one weapon")
	assert_eq(mounts[0]["more_tips"], PackedVector3Array([Vector3(8.0, 10.0, 0.0), Vector3(-8.0, 10.0, 0.0)]))
	assert_eq(mounts[0]["packed"], alone["packed"], "the same shot either way: damage, rate and range")
