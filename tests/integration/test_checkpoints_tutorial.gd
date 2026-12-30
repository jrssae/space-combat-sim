extends TutorialSteps
## The tutorial restarted from each of its checkpoints: the same place, the course's result and the losses kept, and the training
## goes on from there to its end. The checkpoint goes through its file each time, as when the game was closed in between.

const CHECKPOINTS: Array[StringName] = [&"camera_lights", &"combat", &"wing_orders", &"tour", &"jumpgate", &"raid", &"debrief"]


func _checkpoint_on_disk() -> Dictionary:
	return (CheckpointStore.load_file(checkpoints_file)[String(SCENARIO_ID)] as Dictionary)["checkpoint"]


func _refly(checkpoint: Dictionary) -> void:
	main.free()
	main = null
	Game.flow = GameFlow.new()
	await _fly(5, checkpoint)
	await wait_for("the checkpoint's step", func() -> bool: return str(api().step_name()) == str(checkpoint["step"]) and not api().is_skipping(), 900)


func _place_of(ship_name: String) -> Vector3:
	var ship: Node3D = main.ship if ship_name == "player" else _ship(ship_name).ship
	return UniversePos.new(0.0, 0.0, 0.0, main.world.origin.system_id).offset_to(main.world.to_universe(ship.global_position))


func test_a_restart_from_each_checkpoint_goes_on_to_the_end(step: StringName = use_parameters(CHECKPOINTS)) -> void:
	await _fly()
	DebugConsole.flags.invulnerable = true
	if step != &"camera_lights":
		api().note(&"course", TutorialRules.EXEMPLARY)
	await goto(api().steps()[api().steps().find(step) - 1])
	main.mission.stage.facts.set_count(&"starfuries_lost", 1)
	api().world.time_s += 200.0
	await goto(step)
	assert_eq(api().checkpoint_data["step"], step)
	var checkpoint: Dictionary = _checkpoint_on_disk()
	var ships: Dictionary = checkpoint["world"]["ships"]
	ships["player"][1] = float(ships["player"][1]) + 700.0  # not where a skip alone would leave the player
	await _refly(checkpoint)
	DebugConsole.flags.invulnerable = true
	for ship_name: String in ["player", "INSTRUCTOR"]:
		var at: Array = ships[MissionWorld.key(ship_name)]
		assert_almost_eq(_place_of(ship_name).distance_to(Vector3(at[0], at[1], at[2])), 0.0, 60.0, "%s is back where it was" % ship_name)
	assert_eq(int(api().fact(&"starfuries_lost")), 1, "who was lost stays lost")
	assert_gt(api().time_s(), 200.0, "and the time counts on")
	assert_eq(api().objective_state(&"qualify"), ObjectiveBook.ACTIVE)
	assert_eq(api().objective_state(&"defend"), ObjectiveBook.ACTIVE if step in [&"raid", &"debrief"] else ObjectiveBook.HIDDEN)
	assert_false(main.controls_locked(), "the pilot has the controls")
	for next: StringName in api().steps().slice(api().steps().find(step) + 1):
		await goto(next)
	assert_true(run("mission skip").ok)
	await wait_for("the debrief screen", func() -> bool: return debrief() != null, 2400)
	assert_ended(true)
	var notes: String = " | ".join(debrief().model.extra_lines)
	assert_string_contains(notes, "Starfuries lost: 1")
	assert_string_contains(notes, "Buoy course: %s" % ("par" if step == &"camera_lights" else "exemplary"))


func test_skipping_the_training_leaves_the_checkpoint_of_the_tour() -> void:
	await _fly()
	await goto(&"flight_checks")
	assert_eq(main.mission.checkpoint(), {}, "none in the first lesson")
	assert_eq(main.mission.take_skip(), "")
	await wait_for("the tour", func() -> bool: return api().step_name() == &"tour", 600)
	assert_eq(api().checkpoint_data["step"], &"tour")
