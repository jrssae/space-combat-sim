extends GutTest
## A bay whose fighters wait in sight beside its lanes (the Victory's), read from a hull's `bays` entry: a place for each, one emptied by a
## launch and filled by a landing, the stock in step with what is seen; lanes that turn on their way out; and the roof ahead of the door.

const BAY: Dictionary = {"name": "bay_fore", "kind": "bay", "exit": [0.0, -10.0, -100.0], "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0],
		"mouth_m": [60.0, 60.0], "depth_m": 180.0, "craft": "starfury_ally", "capacity": 4, "berths": 3,
		"berth_use": ["own", "own", "own"], "berth_craft": ["starfury_ally", "starfury_ally", "ea_atmo_shuttle"],
		"berth_across_m": [0.0, 0.0, 0.0], "berth_run_m": [-20.0, -20.0, 80.0], "berth_height_m": [-7.0, 7.0, 0.0],
		"berth_alone": [false, false, true], "berth_stands": [[[21.0, -1.0, 0.0], [-21.0, -1.0, 0.0]], [[21.0, 1.0, 0.0], [-21.0, 1.0, 0.0]], []],
		"porch_m": 75.0, "lane": {"bend_m": 300.0, "out": [0.0, -0.6, -0.8], "round_m": 600.0}}
const FURY: StringName = &"starfury_ally"


func _cradles() -> CarrierCradles:
	return BayBerths.of({"bays": [BAY]}, HangarRules.DEFAULTS)


func test_the_berths_say_who_waits_where_and_who_needs_the_door() -> void:
	var cradles: CarrierCradles = _cradles()
	assert_eq(cradles.count(), 3)
	assert_eq(cradles.on_deck, [true, true, false] as Array[bool], "the fighters' lanes start ahead of the door")
	assert_eq(cradles.alone, [false, false, true] as Array[bool], "the shuttle needs all of it")
	assert_eq([cradles.stands[0].size(), cradles.stands[1].size(), cradles.stands[2].size()], [2, 2, 0])
	assert_almost_eq(cradles.positions[0], Vector3(0.0, -7.0, -120.0), Vector3.ONE * 1e-4)


func test_a_lane_that_turns_leads_out_and_then_down() -> void:
	var cradles: CarrierCradles = _cradles()
	assert_almost_eq(cradles.lane_point(2, 60.0), cradles.positions[2] + Vector3(0.0, 0.0, -60.0), Vector3.ONE * 1e-3, "straight out of the hall")
	assert_almost_eq(cradles.far_axis(2), Vector3(0.0, -0.6, -0.8), Vector3.ONE * 1e-4)
	var bend: LaneBend = cradles.bend_of(2)
	for out_m: float in [10.0, 350.0, 420.0, 900.0]:
		assert_almost_eq(bend.along(Vector3.FORWARD, bend.at(Vector3.FORWARD, out_m).origin), out_m, 0.01, "%.0f m out" % out_m)
	assert_null(LaneBend.of_bay({"name": "plain"}, 10.0), "a bay without one flies straight")


func test_a_launch_empties_a_place_and_a_landing_fills_one() -> void:
	var stands: HangarStands = HangarStands.make(_cradles())
	add_child_autofree(stands)
	assert_eq(stands.get_child_count(), 4)
	stands.match_stock({FURY: 4}, {})
	assert_eq(stands.count(), 4)
	assert_false(stands.has_places(2), "the shuttle waits out of sight")
	assert_eq(stands.take(0), Vector3(21.0, -1.0, 0.0), "from where it stood")
	assert_eq([stands.count(), stands.full_at(0), stands.full_at(1)], [3, 1, 2])
	assert_eq(stands.take(0), Vector3(-21.0, -1.0, 0.0))
	assert_false(stands.has_craft(0))
	assert_eq(stands.take(0), Vector3.ZERO, "nothing left there")
	assert_eq(stands.keep(0, 77), Vector3(21.0, -1.0, 0.0), "an empty place for one coming home")
	assert_eq([stands.count(), stands.full_at(0)], [2, 1], "kept, not yet filled")
	assert_false(stands.has_craft(0), "one still flying in cannot launch")
	stands.put(77)
	assert_true(stands.has_craft(0), "once it stands there it can")
	assert_eq(stands.count(), 3)
	assert_eq(stands.get_children().filter(func(n: Node) -> bool: return (n as Node3D).visible).size(), 3, "as many as are seen")


func test_the_places_follow_the_stock() -> void:
	var stands: HangarStands = HangarStands.make(_cradles())
	add_child_autofree(stands)
	stands.match_stock({FURY: 3}, {})
	assert_eq([stands.count(), stands.full_at(0), stands.full_at(1)], [3, 2, 1], "one beside each lane before a second beside any")
	stands.match_stock({FURY: 1}, {})
	assert_eq(stands.count(), 1)
	stands.keep(1, 5)
	stands.match_stock({FURY: 1}, {})
	assert_eq(stands.full_at(1), 0, "a place kept for a craft that never came is given up")
	assert_null(HangarStands.make(BayBerths.of({"bays": [BAY.merged({"berth_stands": [[], [], []]}, true)]}, HangarRules.DEFAULTS)))


func test_a_lost_lane_takes_only_its_own_craft_along() -> void:
	var cradles: CarrierCradles = _cradles()
	cradles.sections = PackedStringArray(["port", "starboard", "starboard"])
	var bays: HangarBays = autofree(HangarBays.new())
	bays.setup(cradles)
	bays.build_bays(cradles)
	bays.stock = {FURY: 4}
	bays.match_stands()
	bays.on_section_changed("port", CapitalSection.State.DESTROYED)
	assert_eq([cradles.states[0], cradles.states[1]], [CarrierCradles.State.LOST, CarrierCradles.State.FREE] as Array[int])
	assert_true(bays.stands.visible, "the other lane's craft are still seen")
	assert_eq([bays.stands.full_at(0), bays.stands.full_at(1)], [0, 2])
	assert_eq(bays.stands.get_children().filter(func(n: Node) -> bool: return (n as Node3D).visible).size(), 2, "only the lost lane's are gone")
	bays.stands.take(1)
	bays.match_stands()
	assert_eq([bays.stands.full_at(0), bays.stands.full_at(1)], [0, 2], "the rest of the stock comes to the lane that is left")
	cradles.mend()
	bays.match_stands()
	assert_eq(bays.stands.count(), 4, "whole again, both are used")


func test_the_light_under_the_roof_ahead_of_the_door_is_the_halls() -> void:
	var volume: Dictionary = InteriorZones.bay_volumes({"bays": [BAY]})[0]
	var box := AABB(volume["centre"] - 0.5 * (volume["size"] as Vector3), volume["size"])
	assert_almost_eq(Vector2(box.position.z, box.end.z), Vector2(-175.0, 80.0), Vector2(0.01, 0.01))
	var plain: Dictionary = BAY.duplicate()
	plain.erase("porch_m")
	assert_almost_eq(((InteriorZones.bay_volumes({"bays": [plain]})[0]["size"]) as Vector3).z, 180.0 - InteriorZones.MOUTH_INSET_M, 0.01)
