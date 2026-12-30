extends CivilianEscortCase
## The escorted ship is in the target menu's OBJECTIVES all through the mission: picking it makes it the target and the waypoint,
## and picking again moves between it and NAV BETA, before, during and after each wave, near it and far off.

const POINTS: Array[StringName] = [&"depart", &"wave_one", &"breather_one", &"wave_two", &"breather_two", &"wave_three",
		&"last_leg"]
## How far the player is from the ship as it looks, m: beside it, out after a raider, and left behind.
const RANGES: Array[float] = [600.0, 12000.0, 40000.0]


# The ring's place of the escort objective's row for `name`; -1 for none. Leaves the ring open.
func _row(name: String) -> int:
	assert_eq(main.target_menu.open(), "")
	assert_true(run("targetmenu pick objectives").ok, "the ring has objectives")
	var slots: Array[Dictionary] = main.target_menu._slots()
	for i: int in slots.size():
		if slots[i].has("source") and str(slots[i]["source"].get("label", "")) == name:
			return i
	return -1


# The first of `raiders` that is in play and off its carrier; null for none yet.
func _launched(raiders: Array[String]) -> Combatant:
	for raider: String in raiders:
		var c: Combatant = main.mission.stage.combatant_of(raider) if api().alive(raider) else null
		if c != null and not c.ship.has_meta(CarrierJumps.RIDING_META):
			return c
	return null


func _pick(name: String, when: String) -> void:
	var row: int = _row(name)
	assert_gt(row, -1, "%s: %s is on the ring" % [when, name])
	if row < 0:
		main.target_menu.close()
		return
	assert_true(run("targetmenu pick %d" % row).ok)
	await _ticks(2)
	assert_eq(str(DebugConsole.registry.read("target_menu.waypoint")["value"]), name.to_upper(), "%s: the waypoint" % when)


func test_the_escorted_ship_is_picked_and_left_for_nav_beta_at_every_point(step: StringName = use_parameters(POINTS)) -> void:
	await _fly()
	DebugConsole.flags.invulnerable = true
	await goto(step)
	var civilian: Combatant = _civilian()
	civilian.damageable.invulnerable = true
	var name: String = _civilian_name()
	if step in [&"wave_one", &"wave_two", &"wave_three"]:
		var raiders: Array[String] = WAVE_ONE + WAVE_TWO + WAVE_THREE
		await _run_on(90.0, func() -> bool: return _launched(raiders) != null)
		main.mission.stage.place("player", _at(_launched(raiders)).plus_local(Vector3(0.0, 1500.0, 0.0)))
		await _ticks(3)
		assert_true(main.ship.targeting.select_nearest_hostile(), "a raider is the target meanwhile")
	for range_m: float in RANGES:
		var when: String = "%s, %d m off" % [step, roundi(range_m)]
		main.mission.stage.place("player", _at(civilian).plus_local(Vector3(0.0, range_m, 0.0)))
		await _ticks(3)
		await _pick(name, when)
		assert_eq(main.ship.targeting.selected_name(), name, "%s: the ship is the target" % when)
		await _pick("NAV BETA", when)
		await _pick(name, when)
		assert_eq(main.ship.targeting.selected_name(), name, "%s: and again, back from NAV BETA" % when)
		await _ticks(30)
		assert_eq(main.ship.targeting.selected_name(), name, "%s: it stays the target" % when)
		main.ship.targeting.clear_selection()
