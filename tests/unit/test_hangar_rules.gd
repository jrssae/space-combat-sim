extends GutTest
## A capital carrier's hangar decisions (M10-T17, D12.10, Q73; Q25 to Q30's recovery): its options by hull, its wings, when the
## next one goes, when its craft come home, and where they sit in its bays (`HangarRules`, `BayBerths`, `BayElevator`).


func _bay(name: String, extra: Dictionary) -> Dictionary:
	var bay: Dictionary = {"name": name, "kind": "bay", "position": [0.0, 0.0, -400.0], "forward": [0.0, 0.0, -1.0],
			"up": [0.0, 1.0, 0.0], "exit": [0.0, 0.0, -470.0], "mouth_m": [62.0, 27.0], "depth_m": 140.0,
			"craft": "starfury_ally", "capacity": 24}
	return bay.merged(extra, true)


func test_the_hulls_wings_are_data() -> void:
	assert_eq(HangarRules.options(&"ea_nova")["wings"], [12, 12], "the Nova launches two wings of 12 (Q73)")
	assert_eq(HangarRules.options(&"ea_omega")["wings"], [8, 8, 8, 8], "the Omega four wings of 8 (the maintainer, 2026-11-26)")
	assert_eq(HangarRules.options(&"ea_hyperion")["wings"], [6], "the Hyperion its 6")
	var nova: Dictionary = HangarRules.options(&"ea_nova")
	for key: String in HangarRules.DEFAULTS:
		assert_true(nova.has(key), "every option is filled in: %s" % key)
	assert_eq(float(CapitalBrainSpec.tuning()[12]), 15000.0, "a carrier counts hostiles within 15 km (D12.10)")


func test_a_bay_whose_berths_are_not_in_use_takes_nobody() -> void:
	var bays: Dictionary = {"bays": [{"name": "bay_dock", "kind": "bay", "exit": [0.0, 0.0, -50.0], "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0],
			"mouth_m": [30.0, 20.0], "depth_m": 80.0, "craft": "ea_shuttle", "capacity": 1}]}
	assert_true(bool(HangarRules.options(&"ea_asimov")["takes_craft"]), "every hull's do unless its data says otherwise")
	assert_eq(BayBerths.of(bays, HangarRules.DEFAULTS).count(), 1)
	assert_eq(BayBerths.of(bays, HangarRules.options(&"io_transfer_station")).count(), 0)


func test_only_the_nova_has_a_prow_to_come_round() -> void:
	assert_eq(float(HangarRules.options(&"ea_nova")["prow_m"]), 200.0)
	for hull: StringName in [&"ea_omega", &"ea_hyperion", &"ea_asimov"]:
		assert_eq(float(HangarRules.options(hull)["prow_m"]), 0.0, String(hull))


func test_how_far_a_wing_goes_is_data() -> void:
	for hull: StringName in [&"ea_nova", &"ea_omega", &"ea_hyperion", &"raider_strike_carrier"]:
		var options: Dictionary = HangarRules.options(hull)
		assert_eq(HangarRules.reach(options, false), Vector2(4000.0, 3500.0), "%s: at will" % hull)
		assert_eq(HangarRules.reach(options, true), Vector2(10000.0, 9500.0), "%s: sent at a target" % hull)
	assert_eq(HangarRules.reach({"wing_reach_m": 0.0, "ordered_reach_m": 100.0, "reach_margin_m": 500.0}, false), Vector2.ZERO,
			"0 is no limit")


func test_a_wing_takes_its_share_and_the_last_the_rest() -> void:
	assert_eq(HangarRules.wing_size([12, 12], 0, 24), 12)
	assert_eq(HangarRules.wing_size([12, 12], 1, 15), 15, "the last wing takes whatever came back aboard too")
	assert_eq(HangarRules.wing_size([12, 12], 0, 5), 5, "no more than are aboard")
	assert_eq(HangarRules.wing_size([12, 12], 2, 10), 0, "every wing has gone")
	assert_eq(HangarRules.wing_size([32], 0, 32), 32)


func test_the_first_wing_goes_on_a_threat_and_the_next_as_it_grows_or_takes_losses() -> void:
	var o: Dictionary = HangarRules.options(&"ea_nova")
	assert_false(HangarRules.first_wing_due(0.0, 0), "nothing within reach")
	assert_true(HangarRules.first_wing_due(1.0, 0), "a single hostile within 15 km")
	assert_false(HangarRules.first_wing_due(5.0, 1), "the first has gone")
	assert_eq(HangarRules.threat(4, 1, float(o["warship_weight"])), 4.0 + float(o["warship_weight"]), "a warship weighs as several")
	assert_false(HangarRules.next_wing_due(6.0, 6.0, 12, 0, o), "the same threat, no losses: the first wing copes")
	assert_true(HangarRules.next_wing_due(9.0, 6.0, 12, 0, o), "the threat grew by half")
	assert_true(HangarRules.next_wing_due(6.0, 6.0, 12, 3, o), "a quarter of the first wing lost")
	assert_false(HangarRules.next_wing_due(6.0, 6.0, 12, 2, o))
	assert_false(HangarRules.next_wing_due(50.0, 6.0, 0, 0, o), "none out yet")


func test_craft_come_home_when_the_fight_is_over_badly_hurt_or_before_a_jump() -> void:
	var o: Dictionary = HangarRules.options(&"ea_omega")
	assert_false(HangarRules.fight_over(float(o["calm_s"]) - 1.0, o))
	assert_true(HangarRules.fight_over(float(o["calm_s"]), o), "nothing hostile within reach for a while")
	assert_true(HangarRules.goes_home(0.15, o), "under a fifth of its hull")
	assert_false(HangarRules.goes_home(0.5, o))
	assert_false(HangarRules.may_leave(3, 10.0, o), "a jump waits for its craft")
	assert_true(HangarRules.may_leave(0, 1.0, o), "everyone aboard")
	assert_true(HangarRules.may_leave(3, float(o["wait_s"]), o), "time up: the rest are left (Q27)")


func test_wings_take_their_factions_callsigns_in_turn() -> void:
	assert_eq(HangarRules.callsign(&"earth_alliance", 0), "Delta")
	assert_eq(HangarRules.callsign(&"earth_alliance", 1), "Echo")
	assert_eq(HangarRules.callsign(&"earth_alliance", 8), "Delta2", "round again with a number")
	assert_eq(Livery.parse_name("Delta 3"), ["Delta", 3], "a Starfury wears its wing's livery")
	assert_false(HangarRules.callsign(&"narn", 0).is_empty(), "a faction with none takes the default")


func test_a_lift_bay_has_two_rows_of_three_on_the_lift() -> void:
	var lift := _bay("bay_fore", {"elevator": [0.0, -9.0, -420.0], "elevator_travel_m": 30.0, "recovers": true})
	var c: CarrierCradles = BayBerths.of({"bays": [lift]}, HangarRules.options(&"ea_nova"))
	assert_eq(c.count(), 6, "two rows of three abreast on the lift: six craft a trip")
	for i: int in c.count():
		var front: bool = i < 3
		var run_in: float = 50.0 + (-7.0 if front else 7.0)  # the rows 14 m apart round the lift's point
		assert_almost_eq(c.positions[i].y, -9.0, 1e-4, "on the floor, a third of the mouth under the exit")
		assert_almost_eq(c.positions[i].z, -470.0 + run_in, 1e-4, "on the lift, %s row" % ("front" if front else "back"))
		assert_almost_eq(c.lift_m[i], 30.0, 1e-4)
		assert_true(c.out_axes[i].is_equal_approx(Vector3.FORWARD), "out of the mouth")
		assert_true((-c.bases[i].z).is_equal_approx(Vector3.FORWARD), "nose out")
		assert_almost_eq(c.launch_m[i], run_in + 40.0, 1e-3, "from the lift past the mouth")
		assert_almost_eq(c.approach_m[i], run_in + 60.0, 1e-3, "and back in from outside it")
	assert_almost_eq(c.positions[2].x - c.positions[0].x, 40.0, 1e-3, "20 m apart")


func test_a_big_hall_launches_from_lanes_at_its_back_and_single_bays_from_mid_hall() -> void:
	var c: CarrierCradles = BayBerths.of({"bays": [_bay("bay_fore", {"capacity": 32})]}, HangarRules.options(&"ea_omega"))
	assert_eq(c.count(), 3)
	assert_almost_eq(c.positions[0].z, -470.0 + 140.0 - BayBerths.BACK_GAP_M, 1e-3, "near the back wall")
	var single := _bay("bay_fury_1_r", {"forward": [1.0, 0.0, 0.0], "exit": [20.0, 40.0, 80.0], "mouth_m": [21.9, 12.1],
			"depth_m": 15.5, "capacity": 1})
	var shuttle := _bay("bay_shuttle", {"forward": [0.0, 0.0, 1.0], "exit": [0.0, 90.0, -20.0], "mouth_m": [30.0, 25.0],
			"depth_m": 40.0, "craft": "ea_shuttle", "capacity": 2, "berths": 1, "poses": {"ea_shuttle": {}, "ea_atmo_shuttle": {}}})
	var h: CarrierCradles = BayBerths.of({"bays": [single, shuttle, {"name": "hangar_door", "kind": "door"}]}, HangarRules.options(&"ea_hyperion"))
	assert_eq(h.count(), 2, "one each: a single-fury bay, a one-berth shuttle bay")
	assert_almost_eq(h.positions[0].x, 20.0 - 7.75, 1e-3, "mid-hall")
	assert_almost_eq(h.positions[0].y, 40.0 - 12.1 / 3.0, 1e-3)
	assert_true(h.takes(1, &"ea_atmo_shuttle") and h.takes(1, &"ea_shuttle") and not h.takes(1, &"starfury_ally"),
			"the shuttle bay takes the Kestrel too (its poses)")
	assert_true(h.takes(0, &"starfury_ally") and not h.takes(0, &"ea_shuttle"))


func test_a_bay_sends_out_and_takes_home_only_what_its_hardpoint_lists() -> void:
	var bow := _bay("bay_fore", {"capacity": 12, "launches": ["starfury_ally"], "recovers": []})
	var flank := _bay("bay_side", {"craft": "ea_shuttle", "capacity": 1, "berth_across_m": [-20.0, 20.0, 0.0], "berth_run_m": [30.0, 30.0, 50.0],
			"berth_height_m": [-9.5, -8.0, -15.0], "berth_craft": ["starfury_ally", "ea_shuttle", ""], "berth_use": ["", "", "visitor"],
			"launches": ["ea_shuttle"], "recovers": ["starfury_ally", "ea_shuttle"]})
	var c: CarrierCradles = BayBerths.of({"bays": [bow, flank]}, HangarRules.DEFAULTS)
	assert_eq(c.count(), 6, "three lanes in the bow, three berths in the flank")
	assert_true(c.launches(0, &"starfury_ally") and not c.recovers(0, &"starfury_ally"), "the bow only sends them out")
	assert_true(c.recovers(3, &"starfury_ally") and not c.launches(3, &"starfury_ally"), "the flank only takes them home")
	assert_true(c.launches(4, &"ea_shuttle") and c.recovers(4, &"ea_shuttle"), "the shuttle does both there")
	assert_true(c.crafts[5].is_empty(), "the visitors' berth names no craft")
	assert_false(c.launches(5, &"ea_shuttle") or c.recovers(5, &"ea_shuttle") or c.recovers(4, &"starfury_ally"))
	assert_eq(c.nearest_taking(Vector3(0.0, 0.0, -600.0), &"starfury_ally"), 3, "a craft coming home passes the bow over")
	var plain: CarrierCradles = BayBerths.of({"bays": [_bay("bay_fore", {"capacity": 12, "recovers": true})]}, HangarRules.DEFAULTS)
	assert_true(plain.launches(0, &"starfury_ally") and plain.recovers(0, &"starfury_ally"), "a bay without lists does both for its craft")


func test_a_craft_stands_on_a_bays_floor_and_hangs_by_its_middle_in_a_hall_that_gives_the_middles_place() -> void:
	var hall := _bay("bay_top", {"berths": 1, "berth_across_m": [0.0], "berth_run_m": [48.0], "berth_height_m": [1.5]})
	var c: CarrierCradles = BayBerths.of({"bays": [_bay("bay_fore", {"capacity": 1}), hall]}, HangarRules.DEFAULTS)
	var box := AABB(Vector3(-5.5, -2.0, -10.0), Vector3(11.0, 4.6, 22.0))
	assert_almost_eq(c.meets(0, box, 0.05), Vector3(0.0, -2.05, 1.0), Vector3.ONE * 1e-5, "its belly on the floor")
	assert_almost_eq(c.meets(1, box, 0.05), Vector3(0.0, 0.3, 1.0), Vector3.ONE * 1e-5, "its middle in the lane")


func test_returning_craft_share_a_bays_lane_and_wait_their_turn() -> void:
	var c: CarrierCradles = BayBerths.of({"bays": [_bay("bay_fore", {"capacity": 32})]}, HangarRules.options(&"ea_omega"))
	c.set_state(0, CarrierCradles.State.BUSY)
	c.set_state(1, CarrierCradles.State.BUSY)
	c.set_state(2, CarrierCradles.State.BUSY)
	assert_eq(c.nearest_free(Vector3(0.0, 0.0, -600.0)), -1, "every lane in use")
	assert_true(c.nearest_taking(Vector3(0.0, 0.0, -600.0), &"starfury_ally") >= 0, "a returning craft still has a lane to wait at")
	assert_eq(c.nearest_taking(Vector3.ZERO, &"ea_shuttle"), -1, "but not one that does not take it")


func test_a_lift_sinks_for_a_trip_rises_with_it_and_takes_craft_down() -> void:
	var lift := BayElevator.new()
	assert_true(lift.is_free() and is_equal_approx(lift.height(), 1.0), "flush with the floor")
	assert_true(lift.fetch())
	assert_false(lift.fetch(), "busy")
	var ended: int = -1
	var t: float = 0.0
	while ended != BayElevator.State.DOWN:
		ended = lift.advance(0.1)
		t += 0.1
	assert_almost_eq(t, lift.travel_s, 0.11)
	assert_almost_eq(lift.height(), 0.0, 1e-6)
	assert_true(lift.rise())
	lift.advance(0.5 * lift.travel_s)
	assert_almost_eq(lift.height(), 0.5, 1e-4, "eased as the kernel's lift")
	lift.advance(0.5 * lift.travel_s)
	assert_true(lift.is_free() and lift.trips_up == 1)
	assert_true(lift.lower())
	lift.advance(lift.travel_s)
	assert_eq(lift.state, BayElevator.State.RETURNING, "craft off at the deck, it comes back up empty")
	lift.advance(lift.travel_s)
	assert_true(lift.is_free() and lift.trips_down == 1)


func test_a_scenario_capital_may_carry_its_loadouts_craft() -> void:
	var read: Variant = ScenarioWings.capitals([{"type": "ea_nova", "hangar": false}, {"type": "ea_omega"}], "test")
	assert_true(read is Array, str(read))
	if read is Array:
		assert_false(bool((read as Array)[0]["hangar"]), "a parked line-up ship opts out")
		assert_true(bool((read as Array)[1]["hangar"]), "full by default")
	var showcase: Dictionary = ScenarioLoader.load("res://data/scenarios/ship_showcase.json")
	var carriers: int = 0
	for entry: Dictionary in showcase.get("capitals", []):
		if String(entry["type"]).begins_with("ea_") and String(entry["type"]) not in ["ea_asimov", "ea_mining_transport"]:
			carriers += 1
			assert_false(bool(entry["hangar"]), "the showcase's parked %s launches nothing" % entry["type"])
	assert_gt(carriers, 0, "the line-up has its carriers")


func test_after_the_players_recall_only_a_new_threat_launches_again() -> void:
	# Q101: new means more hostiles within the launch reach than the fewest since the recall.
	var fewest := Vector2i(3, 1)
	assert_false(HangarRules.new_threat(3, 1, fewest), "the same hostiles as at the recall")
	assert_false(HangarRules.new_threat(2, 0, fewest), "fewer")
	assert_true(HangarRules.new_threat(4, 1, fewest), "a fighter not counted then")
	assert_true(HangarRules.new_threat(0, 2, fewest), "a warship not counted then")
