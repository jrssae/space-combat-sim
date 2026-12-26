extends GutTest
## The ways out through a battlecrab's skin as its hangar reads them (`SkinBays`): one berth at each mark of the generated hull, deep
## enough inside that nothing of a fighter shows, for a fighter of each wave, lost with its section and never with a part of its own.

const CRABS: Array[StringName] = [&"shadow_battlecrab", &"shadow_battlecrab_1500", &"shadow_battlecrab_2000"]
const FIGHTER: String = "shadow_fighter"
## The fighters each size has, in waves of six.
const COUNTS: Array[int] = [6, 12, 18]

var ship: CapitalShip = null


func after_each() -> void:
	if ship != null:
		ship.free()
		ship = null


func test_each_size_has_six_berths_for_its_waves_of_six() -> void:
	for size: int in CRABS.size():
		var type: StringName = CRABS[size]
		ship = CapitalShip.create(type, &"shadows", "T", Vector3.ZERO)
		var hangar: CapitalHangar = ship.hangar
		assert_not_null(hangar, "%s has a hangar" % type)
		if hangar == null:
			return
		assert_eq(int(hangar.stock.get(StringName(FIGHTER), 0)), COUNTS[size], "%s: its loadout's are aboard" % type)
		assert_eq([hangar.capacity_for(StringName(FIGHTER)), hangar.cradles.count(), hangar.options["wings"]], [COUNTS[size], 6, [[6], [6, 6], [6, 6, 6]][size]])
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


func test_the_fighters_aboard_are_gone_with_the_section_they_leave_by() -> void:
	ship = CapitalShip.create(CRABS[0], &"shadows", "T", Vector3.ZERO)
	var gone: String = SkinBays.sections_of(ship.hardpoints()).values()[0]
	assert_eq(ship.hangar.cradles.on_section(gone).size(), 6, "all six lie in the %s" % gone)
	ship.damage.sections[gone].state = CapitalSection.State.DESTROYED
	BayLoss.take(ship.hangar, gone)
	assert_eq(int(ship.hangar.stock.get(StringName(FIGHTER), 0)), 0)


func test_the_next_wave_follows_at_once_while_there_is_an_enemy() -> void:
	for type: StringName in CRABS:
		var options: Dictionary = HangarRules.options(type)
		assert_true(HangarRules.next_wing_due(1.0, 1.0, 6, 0, options), "%s: one enemy left is enough" % type)
		assert_false(HangarRules.next_wing_due(0.0, 1.0, 6, 0, options), "%s: none, and it stays aboard" % type)


func test_a_hull_without_marks_or_craft_has_none() -> void:
	assert_eq(SkinBays.sections_of({"bays": []}).size(), 0)
	var marked: Dictionary = {"bays": [], "marks": [{"name": "a", "role": SkinBays.ROLE, "position": [0, 0, 0], "normal": [0, -1, 0], "up": [0, 0, -1]}]}
	assert_eq(SkinBays.with_bays(marked, {}).size(), 0, "no craft named: nothing leaves by it")
	assert_eq(SkinBays.with_bays(marked, {"skin_craft": FIGHTER}).size(), 1)
