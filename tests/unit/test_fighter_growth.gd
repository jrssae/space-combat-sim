extends GutTest
## A battlecrab grows its lost fighters again (`FighterGrowth`): one every five minutes of game time and never sooner, up to its number,
## while the section they leave by stands; the wing's row on the HUD counts them; no other hull does.

const CRABS: Dictionary[StringName, int] = {&"shadow_battlecrab": 6, &"shadow_battlecrab_1500": 12, &"shadow_battlecrab_2000": 18}
const FIGHTER: StringName = &"shadow_fighter"
const EVERY_S: float = 300.0

var ship: CapitalShip = null
var _clock_s: float = 0.0


func before_each() -> void:
	_clock_s = SimClock.sim_time_s


func after_each() -> void:
	SimClock.sim_time_s = _clock_s
	if ship != null:
		ship.free()
		ship = null


func _make(type: StringName) -> CapitalHangar:
	if ship != null:
		ship.free()
	ship = CapitalShip.create(type, &"shadows", "T", Vector3.ZERO)
	return ship.hangar


func _aboard() -> int:
	return int(ship.hangar.stock.get(FIGHTER, 0))


# Takes `count` of those aboard away, from their wings too.
func _lose(count: int) -> void:
	ship.hangar.stock[FIGHTER] = _aboard() - count
	BayLoss.lose_from_wings(ship.hangar.wings, count)
	ship.hangar.growth.step()


func _after(seconds: float) -> int:
	SimClock.sim_time_s += seconds
	ship.hangar.growth.step()
	return _aboard()


func test_each_size_grows_one_every_five_minutes_up_to_its_number() -> void:
	for type: StringName in CRABS:
		var full: int = CRABS[type]
		_make(type)
		assert_eq([_aboard(), HangarRules.carried(type), _after(1000.0)], [full, full, full], "%s has all of its own" % type)
		_lose(3)
		assert_eq(_after(EVERY_S - 1.0), full - 3, "not before its time")
		assert_eq(_after(2.0), full - 2, "one")
		assert_eq(_after(EVERY_S - 2.0), full - 2, "the next has its own time")
		assert_eq(_after(2.0), full - 1)
		assert_eq(_after(10.0 * EVERY_S), full, "no more than it had")
		assert_false(ship.hangar.growth.is_growing())


func test_out_of_play_the_time_counts_too() -> void:
	_make(&"shadow_battlecrab_2000")
	_lose(5)
	assert_eq(_after(3.0 * EVERY_S + 1.0), 16, "three in one look")
	assert_almost_eq(ship.hangar.growth.next_in_s(), EVERY_S - 1.0, 0.01)


func test_none_grows_once_the_section_they_leave_by_is_lost() -> void:
	var hangar: CapitalHangar = _make(&"shadow_battlecrab")
	_lose(2)
	_after(200.0)
	BayLoss.take(hangar, SkinBays.sections_of(ship.hardpoints()).values()[0])
	assert_eq(_after(3.0 * EVERY_S), 0)
	assert_false(hangar.growth.is_growing())
	hangar.cradles.mend()
	hangar.growth.step()
	assert_eq([_after(EVERY_S - 1.0), _after(2.0)], [0, 1], "whole again it starts anew")


func test_a_ship_given_fewer_grows_no_more_than_those() -> void:
	var hangar: CapitalHangar = _make(&"shadow_battlecrab_1500")
	hangar.wings.keep_fighters(4)
	assert_eq(_after(5.0 * EVERY_S), 4)
	_lose(1)
	assert_eq(_after(5.0 * EVERY_S), 4)
	hangar.empty()
	assert_eq(_after(5.0 * EVERY_S), 0)


func test_the_flown_ships_rows_count_the_new_one() -> void:
	var hangar: CapitalHangar = _make(&"shadow_battlecrab_1500")
	hangar.wings.fly_by_order(Callable())
	var labels: Callable = func() -> Array: return CapitalStatus.wing_rows(WingPage.states(ship)).map(func(row: Dictionary) -> String: return row["label"])
	var whole: Array = labels.call()
	_lose(1)
	assert_ne(labels.call(), whole)
	_after(EVERY_S + 1.0)
	assert_eq(labels.call(), whole)
	assert_eq(hangar.wings.list.map(func(w: CarrierWing) -> Array: return [hangar.wings.ready_of(w), w.lost]), [[6, 0], [6, 0]], "and a launch sends it")


func test_no_other_hull_grows_any() -> void:
	for type: String in CapitalData.table("carrier_launch")["hulls"]:
		assert_eq(float(HangarRules.options(StringName(type))["regrow_s"]), EVERY_S if CRABS.has(StringName(type)) else 0.0, type)
	var hangar: CapitalHangar = _make(&"ea_hyperion")
	hangar.stock.clear()
	hangar.growth.step()
	assert_eq([_after(5.0 * EVERY_S), hangar.fighters_aboard()], [0, 0])
