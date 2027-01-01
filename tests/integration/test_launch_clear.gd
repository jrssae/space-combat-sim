extends GutTest
## A wingman just launched flies clear of the station first (`LaunchClear`); what it is told meanwhile is flown after that, and when the
## player is moved elsewhere, to the gate for one, it comes along and follows through it.

var main: Main


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func _until(done: Callable, seconds: float) -> bool:
	for i: int in int(seconds * 60.0):
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


func _say(line: String) -> ConsoleResult:
	var result: ConsoleResult = DebugConsole.registry.execute(line)[0]
	assert_true(result.ok, "%s: %s" % [line, "\n".join(result.lines)])
	return result


# Free flight, three of Alpha just let go by the station as the player's wingmen.
func _launch_three() -> Array[Combatant]:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.raider_pool_size = 1
	main.waves_auto_start = false
	add_child_autofree(main)
	await _until(func() -> bool: return false, 0.1)
	assert_eq(main.launches.launch_wing("alpha", 3), "")
	assert_true(await _until(func() -> bool: return _out().size() == 3, 90.0), "three on their way out")
	await _until(func() -> bool: return false, 0.5)
	return main.wings.player_wing().members()


func _out() -> Array:
	var wing: Wing = main.wings.player_wing()
	return wing.members().filter(func(c: Combatant) -> bool: return LaunchClear.is_out(_pilot(c))) if wing != null else []


func _pilot(c: Combatant) -> AiPilot:
	return c.driver.brain as AiPilot


func _behaviour(c: Combatant) -> String:
	return String(_pilot(c).describe()["behaviour"])


func _from_player(c: Combatant) -> float:
	return TierDirector.flying_position(c.ship).distance_to(main.ship.global_position)


# The player flies at the gate until a jump may be asked, and asks.
func _closing_on(g: Jumpgate) -> bool:
	main.ship.linear_velocity = main.world.rest_velocity() + (g.global_position - main.ship.global_position).normalized() * 300.0
	return main.gates.start_jump(g).is_empty()


func test_one_still_on_its_way_out_follows_the_player_through_the_gate() -> void:
	var wing: Array[Combatant] = await _launch_three()
	for c: Combatant in wing:
		assert_eq(_behaviour(c), "follow_path", "%s flies clear" % c.display_name)
	_say("goto jumpgate")
	await _until(func() -> bool: return false, 8.0)
	for c: Combatant in wing:
		assert_lt(_from_player(c), 1000.0, "%s came along and stays" % c.display_name)
		assert_eq(_behaviour(c), "formation")
	var g: Jumpgate = main.gates.gate()
	assert_true(await _until(_closing_on.bind(g), 60.0), "the jump is asked")
	assert_true(await _until(func() -> bool: return not main.gates.jump.is_active(), 180.0), "out and back")
	assert_eq(main.gates.wing_jump.carried, 3, "all three went through and came back with the player")
	for c: Combatant in wing:
		assert_lt(_from_player(c), 2500.0, "%s is beside the player" % c.display_name)


func test_far_wingmen_come_along_when_the_player_is_moved() -> void:
	var wing: Array[Combatant] = await _launch_three()
	assert_true(await _until(func() -> bool: return wing.all(func(c: Combatant) -> bool: return _behaviour(c) == "formation"), 20.0))
	for c: Combatant in wing:
		assert_gt(_from_player(c), TierDirector.radius_m(), "%s is in the low-attention tier" % c.display_name)
	_say("goto jumpgate")
	await _until(func() -> bool: return false, 3.0)
	for c: Combatant in wing:
		assert_lt(_from_player(c), 1000.0, "%s is with the player" % c.display_name)


func test_an_order_given_on_the_way_out_is_flown_once_clear() -> void:
	var wing: Array[Combatant] = await _launch_three()
	_say("spawn raider idle 1500")
	assert_true(main.ship.targeting.select_nearest_hostile(), "the player selects the raider")
	_say("wing order attack")
	assert_true(await _until(func() -> bool: return wing.all(func(c: Combatant) -> bool: return _behaviour(c) == "attack"), 60.0), "they attack (%s)" % [wing.map(_behaviour)])
	_say("wing order form_hold")
	assert_true(await _until(func() -> bool: return wing.all(func(c: Combatant) -> bool: return _behaviour(c) == "formation"), 5.0), "they form up")


func test_forming_up_is_ordered_on_the_way_out() -> void:
	var wing: Array[Combatant] = await _launch_three()
	_say("wing order form")
	assert_true(await _until(func() -> bool: return wing.all(func(c: Combatant) -> bool: return _behaviour(c) == "formation"), 20.0), "they form up")
	assert_true(await _until(func() -> bool: return wing.all(func(c: Combatant) -> bool: return _from_player(c) < 1000.0), 90.0), "round the player")


func test_a_recall_on_the_way_out_turns_them_home() -> void:
	var wing: Array[Combatant] = await _launch_three()
	_say("stationcmd recall")
	assert_true(await _until(func() -> bool: return not wing.any(func(c: Combatant) -> bool: return LaunchClear.is_out(_pilot(c))), 2.0),
			"at once: the way in has its own way clear")
	assert_eq(main.docking.returning("alpha"), 3, "all three are on their way home")
