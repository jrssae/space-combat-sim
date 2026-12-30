extends GutTest
## The jumpgate in play (M6-T14, AC8) on the real main scene: the player targets the gate, X asks for the jump, the autopilot flies
## it out through the orange vortex and it comes back through the blue one with the controls returned; an AI ship sent by a
## mission comes out of the blue vortex and leaves through the orange one; an encounter's raiders come out of the gate when its
## pools file asks. Standard tier: each boots the scene and flies tens of seconds.

const DT: float = 1.0 / 60.0

var main: Main
var source: FakeInputSource
var gate: Jumpgate


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()
	Settings.reset(&"show_overlay")


func _start(raiders: int = 0, allies: int = 0, pools_path: String = "") -> void:
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.raider_pool_size = raiders
	main.ally_pool_size = allies
	main.waves_auto_start = false
	main.encounter_pools_path = pools_path
	add_child_autofree(main)
	await _ticks(2)
	gate = main.gates.gate()


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


# The player `metres` in front of the gate on its axis, nose on it, at rest.
func _put_player_in_front(metres: float) -> void:
	var at: Vector3 = gate.global_transform * Vector3(0.0, 0.0, -metres)
	main.ship.reset_to(Transform3D(Basis.looking_at(gate.global_position - at, gate.global_basis.y), at))
	await _ticks(3)


func test_the_player_jumps_out_and_comes_back_through_the_blue_vortex() -> void:
	await _start()
	assert_not_null(gate, "free flight places the gate")
	assert_not_null(main.far_props.station, "free flight places the station's stand-in (M6-T09)")
	assert_almost_eq(gate.global_position.distance_to(main.far_props.station.global_position), 50000.0, 10.0,
			"on the station's rail, 50 km from it (M6-T09)")
	await _put_player_in_front(1900.0)
	assert_false(main.gates.jump_offered(), "not offered until the gate is targeted")
	assert_true(main.ship.targeting.select_id(gate.targetable.get_instance_id()))
	await _ticks(2)
	assert_true(main.gates.jump_offered())
	assert_eq(main.gates.prompt_line(), GateJumpPrompt.TEXT, "the HUD's prompt")
	assert_eq(main.interactions.prompt_line(), "HOLD X / TAB / MOUSE 4: " + GateJumpPrompt.LABEL, "the hold's prompt (M7-T27)")
	source.hold(InputAdapter.AUTOTRACK)
	await _ticks(60)
	assert_false(main.gates.jump.is_active(), "a second of holding X is not yet the jump (M7-T27)")
	assert_gt(main.adapter.last.ui.interact_progress, 0.4, "the bar fills")
	await _ticks(65)
	source.release(InputAdapter.AUTOTRACK)
	assert_true(main.gates.jump.is_active(), "a 2 s hold of X asked for the jump")
	assert_false(main.adapter.autotrack_on, "and did not switch auto-track on")
	assert_true(main.controls_locked())
	var saw_departure_open: bool = false
	var saw_hidden: bool = false
	var came_back_blue: bool = false
	var came_out_ahead: bool = false
	var shot_seen: bool = false
	var shrank_going: float = 1.0
	var shrank_coming: float = 1.0
	var transits: VortexTransits = VortexTransits.attach(main.world)
	var clearing_ticks: int = 0
	var glow_coming: float = 0.0  # its brightest main nozzle on the way out, where it coasts
	var glow_slowing: float = -1.0  # and once normal space takes its speed, a moment for the light to go out
	var shot_on: CinematicShot = null
	var shot_from: int = 0  # the tick the take on screen began
	var last_take_ticks: int = -1  # how long the take on screen when control came back had played
	var planned_left_s: float = INF  # the way out's planned end, as the director saw it the tick before control came back
	for i: int in 60 * 60:
		await _ticks(1)
		var take_ticks: int = i - shot_from  # before this tick's change: the take that was on screen
		if main.camera_rig.playing_shot() != shot_on:
			shot_on = main.camera_rig.playing_shot()
			shot_from = i
		saw_departure_open = saw_departure_open or gate.vortex.is_open_for(JumpVortex.Direction.DEPARTURE)
		saw_hidden = saw_hidden or not main.ship.visible
		shot_seen = shot_seen or main.camera_rig.is_playing_shot()
		if main.gates.jump.state == GateJump.State.RUN_IN:
			shrank_going = minf(shrank_going, transits.scale_of(main.ship))
		if main.gates.jump.state == GateJump.State.CLEARING:
			clearing_ticks += 1
			shrank_coming = minf(shrank_coming, transits.scale_of(main.ship))
			glow_coming = maxf(glow_coming, ThrusterVisuals.of(main.ship).glow_level(0))
			var passage: VortexPassage = transits._by_body.get(main.ship)
			if passage != null and passage.clear_s > 0.6:
				glow_slowing = maxf(glow_slowing, ThrusterVisuals.of(main.ship).glow_level(0))
			if clearing_ticks == 1:
				came_back_blue = gate.vortex.is_open_for(JumpVortex.Direction.ARRIVAL)
				assert_gt(gate.local_of(main.ship.global_position).z, gate.fit.depth_m * 0.9,
						"it comes back out of the funnel's ring (M6-T22)")
			var local: Vector3 = gate.local_of(main.ship.global_position)
			var shots: GateShotDirector = main.gates.shots
			if shots.stage() == GateShotPool.ARRIVAL_OUT:
				planned_left_s = shots.planned_left_s()
			came_out_ahead = came_out_ahead or (local.z < 0.0
					and main.ship.linear_velocity.dot(gate.global_basis * Vector3.FORWARD) > 100.0)
		if not main.gates.jump.is_active():
			last_take_ticks = take_ticks
			break
	assert_eq(main.gates.jump.completed, 1, "the jump finished (%s)" % main.gates.jump.ended_why)
	# The way out's takes share the time the host planned to control's return: the last is never cut off under its second.
	assert_gte(last_take_ticks, roundi(GateShotPool.MIN_HOLD_S * 60.0) - 1, "the last take had its second when control came back")
	assert_almost_eq(planned_left_s, 0.0, 0.1, "the way out's takes were planned to end as control came back")
	assert_true(saw_departure_open, "it went in through the orange (departure) vortex")
	assert_true(saw_hidden, "out of sight while away")
	assert_true(came_back_blue, "it came back while the blue (arrival) vortex was open")
	assert_true(came_out_ahead, "flying out of the gate's front")
	assert_true(shot_seen, "the cinematic followed it")
	assert_lt(shrank_going, 0.5, "it shrank flying down the funnel to the ring")
	assert_lt(shrank_coming, 0.5, "and came out shrunk, growing")
	assert_eq(transits.scale_of(main.ship), 1.0, "whole at the end")
	assert_gt(glow_coming, 0.9 * GateJump.ENGINE_GLOW_FLOOR, "its engines glow as it coasts out")
	assert_between(glow_slowing, 0.0, 0.01, "dark while it slows down: no engine does that")
	assert_eq(ThrusterVisuals.of(main.ship).main_glow_floor, 0.0, "until it is out")
	assert_eq(gate.departed, 1)
	assert_eq(gate.arrived, 1)
	assert_true(main.ship.visible)
	assert_false(main.controls_locked(), "the controls are back")
	assert_false(main.camera_rig.is_playing_shot())


# M7-T28: a ship just back from a jump is in front of the gate flying away from it. Asked to jump again (three seconds later,
# then at once), each jump opens the vortex once going and once coming back, and the cinematic stays on the ship, facing the gate.
# Three jumps in a row: the first from rest in front of the gate, the second 3 s out of the gate and the third at once. Each
# opens the vortex once each way and keeps the camera on the ship. The second and third are asked rolled about the nose (60
# and 180 degrees) as the ship comes out: it turns round and flies in without rolling; the run-in once rolled it level
# with the gate, up to half a turn at 90 degrees a second.
func test_jumping_again_opens_the_vortex_once_each_way_and_the_camera_stays_on_the_ship_and_does_not_roll() -> void:
	await _start()
	await _put_player_in_front(1900.0)
	var axis: Vector3 = gate.global_basis * gate.departure_forward
	assert_true(main.ship.targeting.select_id(gate.targetable.get_instance_id()), "the gate targeted, as in play")
	Settings.set_value(&"show_overlay", true)  # its bracket draws only with the readout up
	var waits: Array[int] = [0, 180, 1]  # ticks after the jump before, before asking again
	var rolls_deg: Array[float] = [0.0, 60.0, 180.0]  # the roll about the nose each jump is asked at
	# Takes placed off the ship itself (M8-T29: trailing it, close or wide), and takes aimed at it; the gate's own takes watch it
	# from afar or frame the gate.
	var on_ship: Dictionary = {}
	var at_ship: Dictionary = {}
	var looks_in: Dictionary = {}  # trailing takes aimed along the ship's nose, into the gate
	var pool: GateShotPool = main.gates.shots.pool
	for slot: StringName in GateShotPool.SLOTS:
		for id: String in pool.ids(slot):
			var keys: Array = pool.keys(slot, id, "gate")
			var name := StringName("gate_%s_%s" % [slot, id])
			on_ship[name] = keys.all(func(key: Dictionary) -> bool: return String(key["position"]["actor"]) == "player")
			at_ship[name] = keys.all(func(key: Dictionary) -> bool: return String(key["look_at"]["actor"]) == "player")
			looks_in[name] = bool(on_ship[name]) and keys.all(func(key: Dictionary) -> bool:
				var aim: Vector3 = _offset(key["look_at"]) - _offset(key["position"])
				return rad_to_deg(aim.angle_to(Vector3.FORWARD)) < 30.0)
	var openings: Array[String] = []
	var view := DrawnView.new()
	view.main = main
	view.gate = gate
	view.on_ship = on_ship
	view.at_ship = at_ship
	view.looks_in = looks_in
	view.axis = axis
	add_child_autofree(view)
	for n: int in waits.size():
		await _ticks(waits[n])
		var label: String = "jump %d" % (n + 1)
		if rolls_deg[n] != 0.0:
			var moving: Vector3 = main.ship.linear_velocity
			main.ship.reset_to(Transform3D(main.ship.global_basis * Basis(Vector3.BACK, deg_to_rad(rolls_deg[n])),
					main.ship.global_position))
			main.ship.linear_velocity = moving
			await _ticks(2)
			label += " rolled %.0f degrees" % rolls_deg[n]
		var openings_before: int = gate.vortex.openings
		main.camera_rig.cuts.clear()
		view.clear()
		assert_eq(main.gates.start_jump(gate), "", label)
		var departures: int = 0
		var arrivals: int = 0
		var was_active: bool = gate.vortex.is_active()  # the last jump's blue vortex may still be open (M8-T29: quicker jumps)
		var was_direction: JumpVortex.Direction = gate.vortex.direction  # the arrival opens the tick the departure ends (M8-T29)
		var squares: int = 0
		var line_up_shots: int = 0
		var first_nose_deg: float = -1.0
		var cuts_seen: int = 0
		var seen_pilot_cuts := PackedStringArray()  # cuts back to the pilot's camera on a same angle, in sight
		var rolled_rad: float = 0.0  # the roll about the nose while it lines up and runs in, summed
		var fastest_rad: float = 0.0
		for i: int in 90 * 60:
			await _ticks(1)
			if main.gates.jump.state == GateJump.State.LINE_UP or main.gates.jump.state == GateJump.State.RUN_IN:
				var about_nose: float = absf(main.ship.angular_velocity.dot(main.ship.global_basis.z))
				rolled_rad += about_nose * DT
				fastest_rad = maxf(fastest_rad, about_nose)
			# A cut back to the pilot's camera on nearly the same angle is allowed only under the black or the flash, unseen (the
			# mouth's last take into the hard cut to black, Q137).
			var entries: Array[Dictionary] = main.camera_rig.cuts.entries
			while cuts_seen < entries.size():
				var cut: Dictionary = entries[cuts_seen]
				cuts_seen += 1
				var hidden: bool = main.gates.jump.black_level >= 0.99 or main.gates.jump.flash_level >= 0.99
				if cut["to"] == CutLog.PILOT and not bool(cut["new"]) and not hidden:
					seen_pilot_cuts.append(String(cut["text"]))
			var active: bool = gate.vortex.is_active()
			if active and (not was_active or gate.vortex.direction != was_direction):
				if gate.vortex.direction == JumpVortex.Direction.DEPARTURE:
					departures += 1
				else:
					arrivals += 1
			was_active = active
			was_direction = gate.vortex.direction
			var state: GateJump.State = main.gates.jump.state
			if main.camera_rig.is_playing_shot() and main.overlay.bracket().is_shown():
				squares += 1
			# Q135: the line-up and the run-in's turn are the pilot's free look; the shots start on the straight final run.
			if state == GateJump.State.LINE_UP and main.camera_rig.is_playing_shot():
				line_up_shots += 1
			if state == GateJump.State.RUN_IN and main.camera_rig.is_playing_shot() and first_nose_deg < 0.0:
				first_nose_deg = rad_to_deg((-main.ship.global_basis.z).angle_to(axis))
			if not main.gates.jump.is_active():
				break
		assert_eq(main.gates.jump.completed, n + 1, "%s finished (%s)" % [label, main.gates.jump.ended_why])
		assert_lt(rad_to_deg(rolled_rad), 10.0, "%s: no roll on the way in (all of it summed)" % label)
		assert_lt(rad_to_deg(fastest_rad), 5.0, "%s: never rolling faster than 5 degrees a second" % label)
		assert_eq(departures, 1, "%s: the orange vortex opened once" % label)
		assert_eq(arrivals, 1, "%s: the blue vortex opened once" % label)
		assert_eq(gate.vortex.openings - openings_before, 2, "%s: two openings in all" % label)
		assert_gt(view.frames, 0, "%s: the camera was seen" % label)
		assert_eq(view.watched_other, 0, "%s: the cinematic camera follows the player's own ship every frame" % label)
		assert_eq(line_up_shots, 0, "%s: no shot while it lines up (Q135)" % label)
		assert_between(first_nose_deg, 0.0, GateAutopilot.FINAL_RUN_DEG + 1.0, "%s: the shots start with its nose on the axis" % label)
		assert_lt(view.farthest_m, 800.0, "%s: a trailing camera stays by the ship (the wide trail is at most about 710 m back)" % label)
		var opening: String = main.gates.shots.sequence()[0]
		# Q136: the cut from the free look into the opening lands on a new angle. Q137: from the default view (behind the ship, on
		# the gate) several approach takes keep it, so no jump opens as the last one did.
		var into: Array = main.camera_rig.cuts.entries.filter(func(c: Dictionary) -> bool: return c["from"] == CutLog.PILOT)
		assert_false(into.is_empty(), "%s: the cut from the pilot's camera is logged" % label)
		if not into.is_empty():
			assert_true(bool(into[0]["new"]), "%s: the opening is a new angle on the free look (%s)" % [label, into[0]["text"]])
		for back: int in range(maxi(openings.size() - GateShotDirector.OPENER_WINDOW, 0), openings.size()):
			assert_ne(opening, openings[back], "%s opens as jump %d did" % [label, back + 1])
		assert_eq(seen_pilot_cuts, PackedStringArray(), "%s: no cut back to the pilot's camera on a same angle in sight" % label)
		openings.append(opening)
		gut.p("%s opened on %s" % [label, opening])
		assert_lt(view.worst_off_ship_deg, 30.0, "%s: with the ship in the picture" % label)
		assert_lt(view.worst_off_axis_deg, 35.0, "%s: looking into the gate all the way in, not swinging round with a turning ship" % label)
		assert_eq(squares, 0, "%s: no target square over the gate while the cinematic plays" % label)
		assert_false(main.camera_rig.is_playing_shot(), "%s: the shot ended" % label)
		assert_false(main.controls_locked(), "%s: the controls are back" % label)
	assert_eq(gate.departed, 3)
	assert_eq(gate.arrived, 3)


# A key's offset in its actor's frame (none: the actor's origin).
func _offset(point: Dictionary) -> Vector3:
	var o: Array = point.get("offset", [0.0, 0.0, 0.0])
	return Vector3(o[0], o[1], o[2])


# M7-T28: the gate takes the player's request only from within 2 km; farther out it answers "out of range" and nothing starts.
func test_a_jump_is_refused_beyond_two_km() -> void:
	await _start()
	await _put_player_in_front(GateJumpRequest.range_m() + 300.0)
	assert_true(main.ship.targeting.select_id(gate.targetable.get_instance_id()))
	assert_false(main.gates.can_request_jump(), "2.3 km out: too far")
	assert_eq(main.gates.jump_refusal(), GateJumpRequest.out_of_range_text())
	assert_eq(main.gates.start_jump(), GateJumpRequest.out_of_range_text(), "the request is refused with the answer")
	assert_false(main.gates.jump.is_active(), "and no jump starts")
	assert_false(main.controls_locked())
	assert_eq(gate.vortex.openings, 0)
	var refused: ConsoleResult = main.gates._cmd_gate({&"action": &"jump"})
	assert_false(refused.ok, "the console's jump obeys the same rule")
	assert_false(main.gates.jump.is_active())
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "1.8"}).ok, "the console approaches to a given distance")
	await _ticks(3)
	assert_almost_eq(main.ship.global_position.distance_to(gate.global_position), 1800.0, 5.0)
	assert_true(main.gates.can_request_jump(), "1.8 km out: the gate takes it")
	assert_true(main.gates._cmd_gate({&"action": &"jump"}).ok)
	assert_true(main.gates.jump.is_active())
	main.gates.cancel_jump()


func test_an_ai_ship_arrives_through_the_gate_and_leaves_through_it() -> void:
	await _start(0, 2)
	await _put_player_in_front(6000.0)
	var stage := MissionStage.new()
	stage.setup(main.services, null)
	var parsed: Variant = ScenarioLoader.parse_spawn({"type": "starfury_ally", "name": "VISITOR", "anchor": "origin",
			"behaviour": {"type": "ai", "profile": "ally_starfury", "orders": "engage"}}, "spawn", &"local")
	assert_true(parsed is Dictionary, str(parsed))
	var entry: Dictionary = parsed
	entry["arrival"] = &"gate"
	assert_eq(stage.spawn_through_gate(entry), "VISITOR")
	assert_eq(main.ships.alive(&"starfury_ally").size(), 0, "not in play until the vortex is open")
	assert_eq(gate.vortex.direction_name(), &"arrival", "the blue vortex opens")
	var placed_while_open: bool = false
	for i: int in 8 * 60:
		await _ticks(1)
		if gate.arrived == 1:
			placed_while_open = gate.vortex.is_open_for(JumpVortex.Direction.ARRIVAL)
			break
	assert_true(placed_while_open, "it came out once the blue vortex was open")
	var visitor: Combatant = main.ships.alive(&"starfury_ally")[0] if not main.ships.alive(&"starfury_ally").is_empty() else null
	assert_not_null(visitor)
	if visitor == null:
		return
	var transits: VortexTransits = VortexTransits.of(main.world)
	if transits.is_passing(visitor.ship):
		assert_gt(gate.local_of(visitor.ship.global_position).z, gate.fit.depth_m * 0.9, "out of the funnel's ring (M6-T22)")
	else:
		# 6 km off it is under 2 px on screen: it comes out in place, with only the ring's flash (M6-T22).
		assert_eq(transits.arrivals_unseen, 1, "too small on screen to fly the funnel")
		assert_lt(gate.local_of(visitor.ship.global_position).distance_to(gate.arrival_point), 50.0, "at the arrival point")
	assert_true(stage.depart("VISITOR"))
	var saw_orange: bool = false
	for i: int in 90 * 60:
		await _ticks(1)
		saw_orange = saw_orange or gate.vortex.is_open_for(JumpVortex.Direction.DEPARTURE)
		if gate.departed == 1:
			break
	assert_eq(gate.departed, 1, "it went through")
	assert_true(saw_orange, "through the orange vortex")
	assert_eq(main.ships.alive(&"starfury_ally").size(), 0, "and left play, back to its pool")
	stage.teardown()


func test_an_encounter_raid_comes_out_of_the_gate_when_its_file_asks() -> void:  # via the gate (M6-T23)
	DebugConsole.flags.invulnerable = true
	await _start(0, 0, "res://tests/fixtures/encounters/gate_raids.json")
	await _put_player_in_front(6000.0)
	var director: EncounterDirector = main.encounter_director
	assert_not_null(director)
	director.enable()
	var e: EncounterEvent = director.take_forced(&"raid")
	assert_true(director.start(e))
	assert_eq(director.in_transit, e.count(), "the raiders wait for the vortex")
	assert_eq(gate.vortex.direction_name(), &"arrival")
	for i: int in 8 * 60:
		await _ticks(1)
		if director.in_transit == 0:
			break
	assert_eq(director.alive_of(&"raid"), e.count(), "every raider came through")
	assert_eq(director.gate_events, 1)
	assert_eq(CarrierJumps.attach(main.world).carriers_used, 0, "a raid through the gate needs no carrier (M6-T23)")
	assert_eq(director.jumps.opened, 0, "and opens no jump point")
	for c: Combatant in director.alive():
		assert_lt(gate.local_of(c.ship.global_position).length(), gate.fit.depth_m + 100.0,
				"%s came out of the gate's funnel" % c.display_name)


# What the jump's camera shows, taken once a drawn frame after the camera rig has moved: between frames the ship flies on and the
# camera does not, so a machine that runs several ticks a frame would measure an angle nobody sees.
class DrawnView extends Node:
	var main: Main
	var gate: Jumpgate
	var on_ship: Dictionary
	var at_ship: Dictionary
	var looks_in: Dictionary
	var axis: Vector3
	var frames: int = 0
	var watched_other: int = 0
	var worst_off_axis_deg: float = 0.0
	var worst_off_ship_deg: float = 0.0
	var farthest_m: float = 0.0

	func _init() -> void:
		process_priority = 1000

	func clear() -> void:
		frames = 0
		watched_other = 0
		worst_off_axis_deg = 0.0
		worst_off_ship_deg = 0.0
		farthest_m = 0.0

	func _process(_delta: float) -> void:
		var state: GateJump.State = main.gates.jump.state
		var filmed: bool = state == GateJump.State.CLEARING or (state == GateJump.State.RUN_IN and main.gates.shot_eta_s >= 0.0)
		if not main.ship.visible or not filmed:
			return
		frames += 1
		var cam: Camera3D = main.camera_rig.active_camera()
		var pose: Transform3D = main.ship.get_global_transform_interpolated()
		var to_ship: Vector3 = pose.origin - cam.global_position
		if cam != main.camera_rig.cinematic_camera or main.gates._actor_pose("player") != pose:
			watched_other += 1
		var shot_id: StringName = main.camera_rig.playing_shot().id if main.camera_rig.is_playing_shot() else &""
		if bool(on_ship.get(shot_id, true)):
			farthest_m = maxf(farthest_m, to_ship.length())
		# Whole, in front of the mouth: down the funnel it shrinks, and a small lag is a large angle at that size.
		if gate.local_of(main.ship.global_position).z < 0.0 and bool(at_ship.get(shot_id, true)):
			worst_off_ship_deg = maxf(worst_off_ship_deg, rad_to_deg((-cam.global_basis.z).angle_to(to_ship)))
		if state == GateJump.State.RUN_IN and bool(looks_in.get(shot_id, true)):
			worst_off_axis_deg = maxf(worst_off_axis_deg, rad_to_deg((-cam.global_basis.z).angle_to(axis)))
