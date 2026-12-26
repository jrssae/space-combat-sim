extends GutTest
## The ways out through a battlecrab's skin as its hangar reads them (`SkinBays`): one berth at each mark of the generated hull, deep
## enough inside that nothing of a fighter shows, lost with its section and never with a part of its own.

const CRABS: Array[StringName] = [&"shadow_battlecrab", &"shadow_battlecrab_1500", &"shadow_battlecrab_2000"]
const FIGHTER: String = "shadow_fighter"

var ship: CapitalShip = null


func after_each() -> void:
	if ship != null:
		ship.free()
		ship = null


func test_each_size_has_six_berths_for_its_six_fighters() -> void:
	for type: StringName in CRABS:
		ship = CapitalShip.create(type, &"shadows", "T", Vector3.ZERO)
		var hangar: CapitalHangar = ship.hangar
		assert_not_null(hangar, "%s has a hangar" % type)
		if hangar == null:
			return
		assert_eq(int(hangar.stock.get(StringName(FIGHTER), 0)), 6, "its loadout's six are aboard")
		assert_eq([hangar.capacity_for(StringName(FIGHTER)), hangar.cradles.count(), hangar.wing_count()], [6, 6, 1])
		assert_eq(ship.damage.bays.size(), 0, "no part to shoot off")
		var tail_m: float = 0.5 * 40.0 + 4.0
		for i: int in hangar.cradles.count():
			var out: Vector3 = hangar.cradles.out_axes[i]
			assert_almost_eq(out, Vector3.DOWN, Vector3.ONE * 1e-4, "down, out of the underside")
			assert_almost_eq(-hangar.cradles.bases[i].z, Vector3.DOWN, Vector3.ONE * 1e-4, "nose first")
			assert_gt(hangar.cradles.run_in_m[i], 20.0, "its nose is inside the skin")
			assert_gt(hangar.cradles.launch_m[i] - hangar.cradles.run_in_m[i], tail_m, "let go once its tail is out")
			assert_true(ship.bay_works(hangar.cradles.bays[i]))
		assert_eq(CapitalBrainSpec.brain_numbers(ship)[5], 1.0, "its brain counts hostiles for it")
		ship.free()
		ship = null


func test_a_way_out_is_lost_with_its_section() -> void:
	ship = CapitalShip.create(CRABS[0], &"shadows", "T", Vector3.ZERO)
	var ways: Dictionary[String, String] = SkinBays.sections_of(ship.hardpoints())
	assert_eq(ways.size(), 6)
	for bay: String in ways:
		var section: CapitalSection = ship.damage.sections[ways[bay]]
		section.state = CapitalSection.State.DESTROYED
		assert_false(ship.bay_works(bay), "%s, in %s" % [bay, ways[bay]])
		section.state = CapitalSection.State.INTACT
		assert_true(ship.bay_works(bay))


func test_a_hull_without_marks_or_craft_has_none() -> void:
	assert_eq(SkinBays.sections_of({"bays": []}).size(), 0)
	var marked: Dictionary = {"bays": [], "marks": [{"name": "a", "role": SkinBays.ROLE, "position": [0, 0, 0], "normal": [0, -1, 0], "up": [0, 0, -1]}]}
	assert_eq(SkinBays.with_bays(marked, {}).size(), 0, "no craft named: nothing leaves by it")
	assert_eq(SkinBays.with_bays(marked, {"skin_craft": FIGHTER}).size(), 1)
