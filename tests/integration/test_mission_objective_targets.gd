extends MissionTestCase
## Every active objective of the shipped missions, and the dogfight's one, is in the target menu's OBJECTIVES (the tutorial's flight check only
## while its step is about a ship or a place), and picking it puts the mark on the right thing, before and after what it leads to changes.

const DOGFIGHT: String = "res://data/scenarios/dogfight.json"
const STATION: String = "BABYLON 5"


func before_each() -> void:
	super()
	DebugConsole.flags.invulnerable = true


# The target menu's OBJECTIVES ring: "<objective's words>|<what the row leads to>" -> its place on the ring. Leaves it open.
func _ring() -> Dictionary:
	assert_eq(main.target_menu.open(), "", "the target menu opens")
	var out: Dictionary = {}
	if not run("targetmenu pick objectives").ok:
		return out
	var slots: Array[Dictionary] = main.target_menu._slots()
	for i: int in slots.size():
		if slots[i].has("source"):
			out["%s|%s" % [str(slots[i]["source"]["text"]).to_upper(), slots[i]["source"]["label"]]] = i
	return out


func _words(id: StringName) -> String:
	for objective: Dictionary in main.services.objectives.active():
		if objective["id"] == id:
			return HudStatusLayout.objective_text(objective).to_upper()
	return "no active objective '%s'" % id


# What the menu lists for objective `id`, sorted.
func _leads(id: StringName) -> Array:
	var words: String = _words(id) + "|"
	var out: Array = _ring().keys().filter(func(key: String) -> bool: return key.begins_with(words)) \
			.map(func(key: String) -> String: return key.trim_prefix(words))
	main.target_menu.close()
	out.sort()
	return out


# The marker of the thing called `name` in the scene.
func _marker(name: String) -> Targetable:
	if name == STATION:
		return main.services.far_props.station.targetable
	for buoy: NavBuoy in main.services.buoys:
		if buoy.display_name == name:
			return buoy.get_node(^"Targetable") as Targetable
	for gate: Jumpgate in main.gates.gates:
		if gate.display_name == name:
			return gate.get_node(^"Targetable") as Targetable
	for node: Node in get_tree().get_nodes_in_group(Targetable.GROUP):
		var marker := node as Targetable
		if marker.display_name == name and marker.is_visible_in_tree():
			return marker
	return null


# A frame's input, built as the HUD builds it (in a test it may not have drawn since the script last moved its waypoint).
func _hud_input() -> HudInput:
	var hud: Hud = main.services.hud
	var input: HudInput = hud.input_provider.call() as HudInput
	if hud.extra_input.is_valid():
		hud.extra_input.call(input)
	hud.final_input.call(input)
	return input


# Picks objective `id`'s row for `name` and reads the mark the HUD is given.
func _assert_marks(id: StringName, name: String) -> void:
	_hud_input()  # the game has drawn a frame before the menu opens
	var rows: Dictionary = _ring()
	var key: String = "%s|%s" % [_words(id), name]
	assert_true(rows.has(key), "%s is listed: %s" % [key, rows.keys()])
	if not rows.has(key):
		main.target_menu.close()
		return
	main.target_menu._set_highlight(rows[key])
	main.target_menu.select()
	await _ticks(2)
	var input: HudInput = _hud_input()
	var marker: Targetable = _marker(name)
	assert_not_null(marker, "%s is in the scene" % name)
	assert_true(input.has_waypoint, "%s: a mark" % key)
	assert_eq(input.waypoint_id, marker.get_instance_id(), "%s: on the thing itself" % key)
	assert_almost_eq(input.waypoint_position, marker.global_position, Vector3.ONE * 100.0, "%s: where it is" % key)


# Every objective on the HUD's list has a row in the menu.
func _assert_every_one_listed(when: String, but: Array[StringName] = []) -> void:
	var listed: Array = _ring().keys().map(func(key: String) -> String: return key.get_slice("|", 0))
	main.target_menu.close()
	for objective: Dictionary in main.services.objectives.active():
		assert_eq(listed.has(HudStatusLayout.objective_text(objective).to_upper()), not but.has(objective["id"]), "%s: %s" % [when, objective["id"]])


func _in_play(name: String, max_ticks: int = 3600) -> void:
	await wait_for("%s in play" % name, func() -> bool: return main.mission.stage.local_position(name) != null, max_ticks)


func test_the_tutorials_objectives_lead_somewhere_through_the_flight() -> void:
	await fly(&"tutorial", 5)
	await goto(&"flight_checks")
	_assert_every_one_listed("in the first lessons", [&"qualify"])
	await goto(&"x_button")
	await _assert_marks(&"qualify", "INSTRUCTOR")
	await goto(&"course")
	for name: String in ["NAV 1", "NAV 2"]:
		await wait_for("%s next" % name, func() -> bool: return api().waypoint_name == name, 300)
		assert_eq(_leads(&"qualify"), [name], "the next buoy, and not the instructor")
		await _assert_marks(&"qualify", name)
		main.mission.stage.place("player", main.world.to_universe(_marker(name).global_position + Vector3(0.0, 120.0, 0.0)))
	await goto(&"combat")
	await _in_play("DRONE 3")
	assert_eq(_leads(&"qualify"), ["DRONE 1", "DRONE 2", "DRONE 3"], "the drones to shoot")
	main.mission.stage.release("DRONE 2")
	await _ticks(2)
	assert_eq(_leads(&"qualify"), ["DRONE 1", "DRONE 3"], "those still there")

	await goto(&"jumpgate")
	await wait_for("the call to target the gate", func() -> bool: return journal_has("check target_gate hint"), 1500)
	main.ship.targeting.clear_selection()
	await _assert_marks(&"qualify", "JUMPGATE")
	assert_eq(main.ship.targeting.selected_name(), "JUMPGATE", "picked as the objective, it is the target the call asks for")
	assert_true(journal_has("check target_gate passed"))

	await goto(&"raid")
	await _in_play("ALPHA 2")
	_assert_every_one_listed("at the alarm", [&"qualify"])
	await _assert_marks(&"defend", STATION)
	await _assert_marks(&"flight", "ALPHA 2")

	await goto(&"defense")
	await _in_play("RAIDER CARRIER")
	_assert_every_one_listed("with the carrier there", [&"qualify"])
	await _assert_marks(&"carrier", "RAIDER CARRIER")


func test_the_escorts_objectives_lead_to_the_ship_to_nav_beta_and_to_each_carrier() -> void:
	await fly(&"civilian_escort", 1)
	await goto(&"depart")
	var civilian: String = api().filled(ScenarioLoader.CIVILIAN_PLACEHOLDER)
	_assert_every_one_listed("at the hand-over")
	var both: Array = [civilian, "NAV BETA"]
	both.sort()
	assert_eq(_leads(&"escort"), both, "the ship and where it is bound")
	await _assert_marks(&"escort", civilian)
	await _assert_marks(&"escort", "NAV BETA")
	await _assert_marks(&"home", "ALPHA 2")

	for wave: int in [1, 2]:
		await goto(&"wave_one" if wave == 1 else &"wave_two")
		var carrier: String = "RAIDER CARRIER %d" % wave
		await _in_play(carrier)
		_assert_every_one_listed("wave %d" % wave)
		await _assert_marks(&"carrier", carrier)


func test_the_dogfights_objective_leads_to_the_nearest_enemy_until_none_is_left() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = DOGFIGHT
	holder.add_child(main)
	await wait_for("the objective", func() -> bool: return not main.services.objectives.active().is_empty(), 300)
	assert_null(main.mission, "still no mission: nothing about how it ends has changed")
	assert_eq(main.services.objectives.active()[0]["text"], "Destroy the raiders")
	var raiders: Array = main.ships.alive().filter(func(c: Combatant) -> bool: return c.display_name.begins_with("RAIDER"))
	assert_eq(raiders.size(), 6)
	while not raiders.is_empty():
		var own: Vector3 = main.ship.global_position
		raiders.sort_custom(func(a: Combatant, b: Combatant) -> bool:
			return own.distance_squared_to(a.ship.global_position) < own.distance_squared_to(b.ship.global_position))
		var nearest: Combatant = raiders.pop_front()
		await _assert_marks(&"enemies", nearest.display_name)
		main.ships.release(nearest)
		await _ticks(2)
	await wait_for("done", func() -> bool: return main.services.objectives.active().is_empty(), 180)
	assert_eq(main.services.objectives.snapshot()[0]["state"], ObjectiveBook.DONE)
	assert_eq(_ring(), {}, "nothing left to lead to")
	main.target_menu.close()


func test_a_mission_cannot_take_the_enemy_objective() -> void:
	var root: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/scenarios/tutorial.json"))
	root["enemy_objective"] = "Destroy the raiders"
	var made: Dictionary = ScenarioLoader.parse(JSON.stringify(root), "tutorial")
	assert_false(made["ok"])
	assert_string_contains(str(made["error"]), "enemy_objective is for a scenario without a mission")
