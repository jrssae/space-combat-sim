extends TutorialSteps
## The tutorial restarted from each of its checkpoints: the same place, the course's result and the losses kept, and the training
## goes on from there to its end. The checkpoint goes through its file each time, as when the game was closed in between.

const CHECKPOINTS: Array[StringName] = [&"camera_lights", &"combat", &"wing_orders", &"station_orders", &"tour", &"jumpgate", &"raid", &"debrief"]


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
	var checkpoint: Dictionary = checkpoint_on_disk()
	var ships: Dictionary = checkpoint["world"]["ships"]
	for ship_name: String in ["player", "INSTRUCTOR"]:
		assert_at_kept(_body(ship_name), ships[MissionWorld.key(ship_name)], 60.0, "%s as the checkpoint is saved" % ship_name)
	ships["player"][1] = float(ships["player"][1]) + 700.0  # not where a skip alone would leave the player
	await refly(checkpoint)
	DebugConsole.flags.invulnerable = true
	for ship_name: String in ["player", "INSTRUCTOR"]:
		assert_at_kept(_body(ship_name), ships[MissionWorld.key(ship_name)], 60.0, "%s is back" % ship_name)
	assert_eq(int(api().fact(&"starfuries_lost")), 1, "who was lost stays lost")
	assert_gt(api().time_s(), 200.0, "and the time counts on")
	assert_eq(api().objective_state(&"qualify"), ObjectiveBook.ACTIVE)
	assert_eq(api().objective_state(&"defend"), ObjectiveBook.ACTIVE if step in [&"raid", &"debrief"] else ObjectiveBook.HIDDEN)
	assert_false(main.controls_locked(), "the pilot has the controls")
	await _play(step)
	if not api().has_ended():
		assert_eq(api().step_name(), api().steps()[api().steps().find(step) + 1], "%s is flown to its end" % step)
		for next: StringName in api().steps().slice(api().steps().find(step) + 2):
			await goto(next)
		assert_true(run("mission skip").ok)
	await wait_for("the debrief screen", func() -> bool: return debrief() != null, 2400)
	assert_ended(true)
	var notes: String = " | ".join(debrief().model.extra_lines)
	assert_string_contains(notes, "Starfuries lost: 1")
	assert_string_contains(notes, "Buoy course: %s" % ("par" if step == &"camera_lights" else "exemplary"))


func _body(ship_name: String) -> Node3D:
	return main.ship if ship_name == "player" else _ship(ship_name).ship


# Flies the running step `step` to its end as a pilot does: every check answered with its control, the drones shot down, the gate
# jumped.
func _play(step: StringName) -> void:
	var skips: int = _journaled_skips()
	var limit: int = 30000
	while not api().has_ended() and api().step_name() == step and limit > 0:
		if api().checks.is_active():
			await _follow(api().checks.current.id)
		elif step == &"combat" and _said(&"instructor_drones_free"):
			for drone: String in Script_.GUNNERY_DRONES:
				_ship(drone).damageable.kill()
		elif step == &"wing_orders" and api().alive("DRONE 4") and main.wings.player_wing().order == AiContext.Order.ATTACK_MY_TARGET:
			_ship("DRONE 4").damageable.kill()
		elif step == &"jumpgate" and _said(&"instructor_gate_cue") and api().fact(&"gate_jumps") < 1.0 and not main.gates.jump.is_active():
			_put_player(UniversePos.new(0.0, 0.0, 0.0, main.world.origin.system_id).offset_to(api().gate_point(1500.0)))
			await _ticks(5)
			if _said(&"instructor_gate_hold"):
				assert_true(run("gate jump").ok)
		await _ticks(5)
		limit -= 5
	assert_gt(limit, 0, "%s is played to its end" % step)
	assert_eq(_journaled_skips(), skips, "nothing of it skipped")


func _journaled_skips() -> int:
	return Array(api().journal).filter(func(line: String) -> bool: return line.contains("skip")).size()


# The pilot does what check `id` asks for.
func _follow(id: StringName) -> void:
	var orders: Dictionary = {&"wing_form": AiContext.Order.FORM_ON_ME, &"wing_attack": AiContext.Order.ATTACK_MY_TARGET,
			&"wing_cover": AiContext.Order.COVER_ME}
	await _ticks(5)
	if orders.has(id):
		if id == &"wing_attack":
			assert_true(main.ship.targeting.select_by_name("DRONE 4"))
		assert_true(bool(main.wings.give_order(orders[id])["ok"]))
	elif id == &"target_gate":
		assert_true(main.ship.targeting.select_by_name("JUMPGATE"))
	elif id == &"target_station":
		assert_true(main.ship.targeting.select_by_name("BABYLON 5"))
	elif id == &"grid_on":
		assert_true(run("stationcmd grid on").ok)
	elif id == &"come_to_rest":
		main.ship.linear_velocity = main.world.rest_velocity()
	elif id == &"free_look":
		source.hold(&"camera_look", 1.0, true)
		await _ticks(2)
		source.push_mouse(Vector2(600.0, 0.0))
		await _ticks(5)
		source.release(&"camera_look")
	else:
		await _press(api().checks.current.actions[-1])
	await _ticks(5)


# The debrief may begin while the pilot is on his way into the bay. A restart that put the ship at rest on the lane, or in the
# bay, would leave it in the way of the doors; it stands where the raid began for him, out by the gate.
func test_a_checkpoint_saved_while_docking_leaves_the_pilot_out_of_the_lane() -> void:
	await _fly()
	DebugConsole.flags.invulnerable = true
	await goto(&"defense")
	_put_player(place_of(main.far_props.station) + Vector3(0.0, 0.0, 6000.0))
	assert_true(run("dock player").ok, run("dock player").text())
	await _ticks(30)
	assert_true(main.docking.locks_controls())
	await goto(&"debrief")
	assert_true(main.docking.locks_controls(), "still docking as the checkpoint is saved")
	var checkpoint: Dictionary = checkpoint_on_disk()
	assert_eq(str(checkpoint["step"]), "debrief")
	assert_false((checkpoint["world"]["ships"] as Dictionary).has("player"))
	assert_false((checkpoint["world"]["lost"] as Array).has("player"))
	await refly(checkpoint)
	assert_false(main.controls_locked())
	assert_true(api().alive("player"))
	assert_lt(main.ship.global_position.distance_to(main.gates.gate().global_position), 9000.0, "out by the gate")


func test_skipping_the_training_leaves_the_checkpoint_of_the_tour() -> void:
	await _fly()
	await goto(&"flight_checks")
	assert_eq(main.mission.checkpoint(), {}, "none in the first lesson")
	assert_eq(main.mission.take_skip(), "")
	await wait_for("the tour", func() -> bool: return api().step_name() == &"tour", 600)
	assert_eq(api().checkpoint_data["step"], &"tour")
