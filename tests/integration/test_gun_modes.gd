extends TestSteps
## The fire modes of every craft the player can fly, in the real main scene: one with several guns has linked and alternating fire, the
## weapon key goes through them and the HUD names them; one with a single gun has neither, and the key does nothing to it.

## The craft with one gun: what the HUD calls it (beams a press switches on, or nothing at all).
const ONE_GUN: Dictionary = {&"shadow_fighter": "", &"vorlon_fighter": "beams"}

var main: Main = null


func before_each() -> void:
	get_tree().paused = false


func _fly(type: StringName) -> void:
	if main != null:
		main.free()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)


func _press_weapon_key() -> void:
	(main.input_source as FakeInputSource).hold(InputAdapter.WEAPON_NEXT)
	await _ticks(2)
	(main.input_source as FakeInputSource).release(InputAdapter.WEAPON_NEXT)
	await _ticks(2)


# The mode the HUD names, and the line it draws it in.
func _shown() -> Array[String]:
	var input: HudInput = main._build_hud_input()
	return [input.fire_mode, HudLayout.compute(input).charge_text] as Array[String]


func test_only_a_craft_with_several_guns_has_linked_and_alternating_fire() -> void:
	var seen: Array[StringName] = []
	for type: StringName in FreeFlightShips.types():
		if ShipCatalog.is_capital(type):
			continue
		await _fly(type)
		var before: Array[String] = _shown()
		var mode: PulseCannonGate.Mode = main.cannon.mode()
		await _press_weapon_key()
		var after: Array[String] = _shown()
		if main.cannon.gate.muzzle_count > 1:
			var names: Array[String] = [before[0], after[0]]
			await _press_weapon_key()  # past the missiles, for a craft that has them
			names.append(_shown()[0])
			assert_true("linked" in names and "alternating" in names, "%s: the key goes through %s" % [type, names])
			continue
		seen.append(type)
		assert_eq(main.cannon.mode(), mode, "%s: the key does nothing" % type)
		assert_eq(before, after, "%s: nor on the HUD" % type)
		assert_eq(before[0], ONE_GUN.get(type, "?"), "%s's one gun" % type)
		for word: String in ["LINKED", "ALTERNATING"]:
			assert_false(word in before[1], "%s: %s" % [type, before[1]])
		assert_false("  " in before[1].trim_prefix("CHARGE  "), "no hole in %s" % before[1])
	assert_eq(seen.size(), ONE_GUN.size(), "the craft with one gun: %s" % [seen])


func test_the_weapon_key_takes_no_press_from_a_craft_with_one_beam() -> void:
	await _fly(&"vorlon_fighter")
	var cmd := CombatCommand.new()
	cmd.fire_tapped = true
	main.cannon.set_combat_command(cmd)
	assert_true(main.cannon.is_beam_lit())
	var cycle := CombatCommand.new()
	cycle.weapon_next = true
	main.cannon.set_combat_command(cycle)
	assert_true(main.cannon.is_beam_lit(), "no other mode to go to")
