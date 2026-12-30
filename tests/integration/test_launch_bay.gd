extends LaunchBayCase
## Cobra-bay launches, the first wave: the scenario's start on its rack, the hand-over with the drum's velocity, a skip
## landing in the same state, the wingmen from the next doors, the doors' leaves, and a rebase mid-launch.


# A World state put back in the drum's frame at `drum_angle`: the point and the velocity against the turning drum.
func _in_drum(xform: Transform3D, velocity: Vector3, drum_angle: float) -> Dictionary:
	var station_xform: Transform3D = station.global_transform
	var turn := Basis(Vector3.BACK, drum_angle)
	var arm: Vector3 = station_xform.affine_inverse() * xform.origin - station.drum_origin
	var v: Vector3 = station_xform.basis.inverse() * (velocity - main.world.rest_velocity())
	var relative: Vector3 = v - Vector3(0.0, 0.0, station.spin.rate_rad_s).cross(arm)
	return {"point": turn.inverse() * arm, "velocity": turn.inverse() * relative}


# Nose first, let go `release_extra_m` past the station's release point at the rail's speed there.
func _expected_release(bay_name: String) -> Dictionary:
	var bay: Dictionary = station.hardpoints.bay(bay_name)
	var profile: LaunchProfile = main.launches.profile
	var out: Vector3 = (bay["release_direction"] as Vector3).normalized()
	# The fighter turns about its arm's bearing where the layout gives one, and drops from where the turn left it.
	var pivot: Array = station.hardpoints.cobra_arm.get("turn_pivot_m", [0.0, 0.0])
	var shift: Vector3 = LaunchSequence.door_frame(bay).basis * LaunchFit.turn_shift(Vector3(0.0, float(pivot[0]), float(pivot[1])),
			profile.stored_basis(), profile.launch_basis())
	var aside: Vector3 = shift - shift.project((bay["rail_end"] as Vector3) - (bay["rail_start"] as Vector3))
	var start: Vector3 = (bay["rail_start"] as Vector3) + shift
	var end: Vector3 = (bay["rail_end"] as Vector3) + aside
	var point: Vector3 = (bay["release"] as Vector3) + out * profile.release_extra_m + aside
	var rail: float = start.distance_to(end) + point.distance_to(end)
	return {"point": point, "velocity": out * (2.0 * rail / profile.drop_s), "nose": out}


func test_the_scenario_starts_the_player_on_its_rack_with_the_wingmen_beside() -> void:
	await _start()
	assert_not_null(station, "the scenario anchors on Babylon 5")
	assert_eq(main.launches.start_bay, "cobra_bay_alpha_3")
	assert_true(main.controls_locked(), "the controls are held on the rack")
	var bays: Dictionary = {"PLAYER": "cobra_bay_alpha_3", "ALPHA 2": "cobra_bay_alpha_4", "ALPHA 3": "cobra_bay_alpha_5",
			"ALPHA 4": "cobra_bay_alpha_6"}
	for ship_name: String in bays:
		var ship: Ship = main.ship if ship_name == "PLAYER" else _ship(ship_name).ship
		var rack: Vector3 = _on_drum(station.hardpoints.bay(bays[ship_name])["rail_start"])
		assert_almost_eq(ship.global_position, rack, Vector3.ONE * 0.05, "%s hangs on %s's rack" % [ship_name, bays[ship_name]])
		assert_eq(ship.collision_layer, 0, "%s touches nothing while it rides the drum" % ship_name)
	# Stored at 90 degrees to the launch: nose along the arm, as the station's rack pose has it.
	var bay: Dictionary = station.hardpoints.bay("cobra_bay_alpha_3")
	var drum_basis: Basis = station.global_basis * Basis(Vector3.BACK, station.drum_angle)
	assert_almost_eq(main.ship.global_basis * Vector3.FORWARD, drum_basis * (bay["forward"] as Vector3), Vector3.ONE * 0.01,
			"stored nose along the arm")
	assert_almost_eq(main.ship.global_basis * Vector3.UP, drum_basis * (bay["up"] as Vector3), Vector3.ONE * 0.01,
			"its top toward the drum's axis")
	# Carried with the drum: a second later still on its rack, which has moved some 36 m with the turn.
	var before: Vector3 = main.ship.global_position
	await _ticks(60)
	var seq: LaunchSequence = main.launches.launches[0]["seq"]
	var rack_now: Vector3 = _on_drum(seq.local_pose(main.combatant.display_name).origin)  # its turn about a bearing may have begun
	assert_almost_eq(main.ship.global_position, rack_now, Vector3.ONE * 0.05, "still on the rack")
	assert_lt(rack_now.distance_to(_on_drum(station.hardpoints.bay("cobra_bay_alpha_3")["rail_start"])), 0.5, "where it hangs")
	assert_gt(main.ship.global_position.distance_to(before), 25.0, "which turned with the drum")
	var hang: Vector3 = station.hardpoints.bay("cobra_bay_alpha_3")["rail_start"]
	assert_almost_eq(main.ship.linear_velocity.length(), station.spin.rate_rad_s * Vector2(hang.x, hang.y).length(), 0.5,
			"at the drum's speed there")
	var cut: Array = main.launches.launches[0]["cut"]
	assert_eq(cut[0]["phase"], "rack", "the cut opens on the rack")
	assert_eq(shots_seen[0], String(cut[0]["variant"]), "the launch camera opens with the cut's rack shot")

	assert_eq(DebugConsole.registry.execute("get launch.player")[0].lines[0], "launch.player = true")


func test_the_player_is_handed_over_with_the_bays_velocity() -> void:
	await _start()
	main.camera_rig.cuts.clear()
	var rig: LightRig = LightRig.of(main)
	assert_true(await _until(func() -> bool: return main.launches.fill != null, 400), "the drop is lit by its fill")
	assert_true(rig.has_emitter(main.launches.fill), "through the scene's light rig (the LightPicker's budget)")
	var drop_fill: LightEmitter = main.launches.fill
	assert_true(await _until(func() -> bool: return not main.launches.last_handoff.is_empty(), 900), "the player is let go")
	var handoff: Dictionary = main.launches.last_handoff
	assert_eq(handoff["bay"], "cobra_bay_alpha_3")
	assert_false(bool(handoff["skipped"]))
	var drum: Dictionary = _in_drum(handoff["transform"], handoff["velocity"], float(handoff["drum_angle"]))
	var expected: Dictionary = _expected_release("cobra_bay_alpha_3")
	assert_almost_eq(drum["point"], expected["point"], Vector3.ONE * 0.01, "at the release point")
	assert_almost_eq(drum["velocity"], expected["velocity"], Vector3.ONE * 0.01, "moving with the drum plus the rail's speed")
	var turn := Basis(Vector3.BACK, float(handoff["drum_angle"]))
	assert_almost_eq((handoff["transform"] as Transform3D).basis * Vector3.FORWARD,
			station.global_basis * turn * (expected["nose"] as Vector3), Vector3.ONE * 0.01, "nose first, out of the drum")
	assert_false(main.launches.locks_controls(), "the controls come back at the hand-off")
	assert_ne(main.ship.collision_layer, 0, "it collides again")
	assert_false(main.ship.custom_integrator, "and thrust moves it again")
	# Jolt flies it on from the hand-off state: one step later it has moved a tick's worth at that velocity.
	var at: Vector3 = (handoff["transform"] as Transform3D).origin
	assert_almost_eq(main.ship.global_position, at + (handoff["velocity"] as Vector3) * DT, Vector3.ONE * 0.05,
			"flies on from the release point")
	# Its engines light as it clears: a second later it is moving faster along its nose than it was let go.
	var nose: Vector3 = (handoff["transform"] as Transform3D).basis * Vector3.FORWARD
	await _ticks(60)
	assert_gt((main.ship.linear_velocity - (handoff["velocity"] as Vector3)).dot(nose), 5.0, "under thrust, nose first")
	await _ticks(320)
	var played := PackedStringArray()
	var log: Array[Dictionary] = main.launches.sequencer.log
	for k: int in log.size():
		played.append(String(log[k]["variant"]))
		if k > 0:
			assert_gte(float(log[k]["start"]) - float(log[k - 1]["start"]), main.launches.profile.min_shot_s - 1e-6,
					"each shot held at least a second")
	assert_eq(shots_seen, played, "the launch camera played its cut as the sequencer called it")
	assert_true(played.size() >= 4, "rack, turn, drop and chase at least (%s)" % played)
	var cuts: Array[Dictionary] = main.camera_rig.cuts.between_shots()
	gut.p("cuts: %s" % "; ".join(cuts.map(func(c: Dictionary) -> String: return c["text"])))
	assert_eq(CutLog.same_angle(cuts), PackedStringArray(), "the launch: every cut lands on a clearly new angle (maintainer, 2026-12-03)")
	assert_false(main.camera_rig.is_playing_shot(), "and gave the view back")
	assert_null(main.launches.fill, "the fill went out with its shot")
	assert_false(rig.has_emitter(drop_fill), "and left the light rig")
	var door: Vector3 = _on_drum(station.hardpoints.bay("cobra_bay_alpha_3")["door"])
	assert_gt(main.ship.global_position.distance_to(door), 30.0, "it has left the bay")


func test_a_starfury_fits_the_real_arm_nose_first() -> void:
	await _start()
	var manifest: Dictionary = MeshAssets.read_manifest("starfury_aurora")
	var lo: Array = manifest["aabb_min"]
	var hi: Array = manifest["aabb_max"]
	var box := AABB(Vector3(lo[0], lo[1], lo[2]), Vector3(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]))
	var fit: Dictionary = LaunchSequence.clearances(box, station.hardpoints.cobra_arm, main.launches.profile)
	gut.p("clearances: %s" % fit)
	for key: String in fit:
		# The reference arm turns it about a bearing: its bounds' corners pass 0.25 m inside the doors' plane, its mesh about 1.2 m.
		var least: float = 0.2 if key == "turn_floor_m" and station.hardpoints.cobra_arm.has("turn_pivot_m") else 1.0
		assert_gt(float(fit[key]), least, "%s: %.2f m to spare" % [key, fit[key]])
	var seq: LaunchSequence = main.launches.launches[0]["seq"]
	for bay: Dictionary in seq.bays:
		assert_almost_eq(seq.stored_pose_offset_deg(bay), 0.0, 0.5, "%s: the station's rack pose is the stored pose" % bay["name"])
		var leaf: float = LaunchSequence.leaf_clearance(box, bay, 1.0, main.launches.profile)
		assert_gt(leaf, 2.0, "%s: its leaves slid back leave %.2f m beside the wings" % [bay["name"], leaf])


func test_skipping_lands_in_the_same_state() -> void:
	await _start()
	await _ticks(30)
	source.hold(InputAdapter.PAUSE)
	await _ticks(1)
	source.release(InputAdapter.PAUSE)
	await _ticks(2)
	assert_false(main.launches.last_handoff.is_empty(), "Start skips to the hand-off")
	var handoff: Dictionary = main.launches.last_handoff
	assert_true(bool(handoff["skipped"]))
	assert_false(main.pause_menu.is_open(), "Start skipped; it did not pause")
	var drum: Dictionary = _in_drum(handoff["transform"], handoff["velocity"], float(handoff["drum_angle"]))
	var expected: Dictionary = _expected_release("cobra_bay_alpha_3")
	assert_almost_eq(drum["point"], expected["point"], Vector3.ONE * 0.01, "the same release point")
	assert_almost_eq(drum["velocity"], expected["velocity"], Vector3.ONE * 0.01, "the same velocity against the drum")
	assert_false(main.camera_rig.is_playing_shot(), "the shot is cut")
	assert_false(main.controls_locked(), "the controls are back")
	await _ticks(30)
	assert_eq(main.launches.launches.size(), 1, "the wingmen go on with their launch")


func test_the_wingmen_launch_from_the_next_doors_in_the_wave_order() -> void:
	await _start()
	var released: Array[String] = []
	var times: Array[float] = []
	var seq: LaunchSequence = main.launches.launches[0]["seq"]
	for i: int in 1200:
		await _ticks(1)
		for f: Dictionary in seq.fighters:
			if f["phase"] == LaunchSequence.Phase.RELEASED and not released.has(String(f["id"])):
				released.append(String(f["id"]))
				times.append(float(f["released_at"]))
		if released.size() == 4:
			break
	assert_eq(released, [main.combatant.display_name, "ALPHA 2", "ALPHA 3", "ALPHA 4"] as Array[String],
			"the player first, then the wing in order")
	for k: int in range(1, 4):
		assert_between(times[k] - times[k - 1], main.launches.profile.stagger_min_s - DT, main.launches.profile.stagger_max_s + DT,
				"the doors ripple a quarter to half a second apart")
	var wingman: Ship = _ship("ALPHA 4").ship
	assert_ne(wingman.collision_layer, 0, "the last wingman flies free")
	assert_gt(wingman.global_position.distance_to(_on_drum(station.hardpoints.bay("cobra_bay_alpha_6")["rail_start"])), 15.0,
			"and has left its rack")


func test_a_launch_is_heard_the_doors_the_drop_the_arm_and_the_doors_again() -> void:
	await _start()
	var heard: Array[StringName] = []
	for _i: int in 2400:
		await _ticks(1)
		for sound: StringName in LaunchSounds.SOUND_OF.values():
			if not heard.has(sound) and main.audio.times_played(sound) > 0:
				heard.append(sound)
		if main.launches.launches.is_empty():
			break
	assert_eq(heard, [&"cobra_bay_doors_open", &"cobra_bay_fighter_launch", &"cobra_bay_arm_retracts", &"cobra_bay_doors_close"] as Array[StringName])
	for sound: StringName in heard:
		assert_between(main.audio.times_played(sound), 1, 4, "%s: at most once for each of the four fighters" % sound)


func test_the_doors_toothed_leaves_slide_apart_for_the_launch_and_shut_after() -> void:
	# M8-T02: the player's door (Alpha 3) through its launch: shut, sliding, open for the ejection, sliding, shut; and the ripple.
	await _start()
	var seq: LaunchSequence = main.launches.launches[0]["seq"]
	var bay_name: String = "cobra_bay_alpha_3"
	var bay: Dictionary = station.hardpoints.bay(bay_name)
	var index: int = -1
	for k: int in seq.bays.size():
		if seq.bays[k]["name"] == bay_name:
			index = k
	assert_gt(index, -1)
	var leaves: StationDoorLeaves = main.launches.door_leaves()
	assert_not_null(leaves, "the director found the drum's leaves")
	assert_eq(leaves.count(), 24, "two leaves on each of the 24 doors")
	assert_eq(leaves.leaf_count(bay_name), 2)
	var normal: Vector3 = (bay["normal"] as Vector3).normalized()
	var across: Vector3 = (bay["across"] as Vector3).normalized()
	var travel: float = float((bay["leaves"] as Array)[0]["travel_m"])
	var shut: Array[Transform3D] = []
	for which: int in 2:
		var now: Transform3D = leaves.leaf_transform(bay_name, which)
		shut.append(Transform3D(now.basis, now.origin - leaves.slide_direction(bay_name, which) * leaves.slide_m(bay_name, which)))
	assert_almost_eq(shut[0].origin, shut[1].origin, Vector3.ONE * 1e-4, "shut, the two leaves lie on one door (their teeth mesh)")
	var states: Array[int] = [int(seq.doors[index]["state"])]
	var first_tick: Dictionary = {}  # state -> the tick it was first seen
	var last_share: float = leaves.open_share(bay_name)
	var opened_at: Dictionary = {}  # bay index -> tick its door began to open
	var dropped_ajar: bool = false
	for tick: int in 900:
		var state: int = int(seq.doors[index]["state"])
		if state != states[-1]:
			states.append(state)
			first_tick[state] = tick
		for k: int in seq.doors.size():
			if int(seq.doors[k]["state"]) != LaunchSequence.DoorState.CLOSED and not opened_at.has(k):
				opened_at[k] = tick
		var share: float = leaves.open_share(bay_name)
		assert_almost_eq(share, seq.door_share(index), 1e-6, "the drawn leaves follow the sequence")
		if state == LaunchSequence.DoorState.OPENING:
			assert_gte(share, last_share, "sliding back")
		elif state == LaunchSequence.DoorState.CLOSING:
			assert_lte(share, last_share, "sliding shut")
		last_share = share
		for which: int in 2:
			var moved: Vector3 = leaves.leaf_transform(bay_name, which).origin - shut[which].origin
			var side: float = 1.0 if which == 0 else -1.0
			assert_almost_eq(moved, across * side * share * travel, Vector3.ONE * 1e-3, "each leaf slides across the arm, away from the other")
			assert_almost_eq(moved.dot(normal), 0.0, 1e-3, "in the doors' plane: it never swings out")
			assert_true(leaves.leaf_transform(bay_name, which).basis.is_equal_approx(shut[which].basis), "and never turns")
		var player: Dictionary = seq.fighter(main.combatant.display_name)
		if player["phase"] == LaunchSequence.Phase.DROPPING and share < 1.0:
			dropped_ajar = true
		if states.size() > 1 and state == LaunchSequence.DoorState.CLOSED:
			break
		await _ticks(1)
	var names: Array[String] = []
	for state: int in states:
		names.append(LaunchSequence.DOOR_NAMES[state])
	if names[0] == "closed":
		names.remove_at(0)
	assert_eq(names, ["opening", "open", "closing", "closed"] as Array[String], "shut, sliding, open, sliding, shut")
	assert_false(dropped_ajar, "the fighter is ejected only through a fully open door")
	assert_eq(leaves.open_share(bay_name), 0.0, "shut again")
	for which: int in 2:
		assert_almost_eq(leaves.leaf_transform(bay_name, which).origin, shut[which].origin, Vector3.ONE * 1e-5, "back on its door")
	var profile: LaunchProfile = main.launches.profile
	assert_almost_eq(float(int(first_tick[LaunchSequence.DoorState.CLOSED]) - int(first_tick[LaunchSequence.DoorState.CLOSING])) * DT, profile.door_close_s,
			2.0 * DT, "the closing time kept")
	assert_gt(travel - float((bay["leaves"] as Array)[0]["reach_m"]), (bay["door_half_m"] as Vector2).x, "open, the teeth are out of the well")
	# The ripple kept: the wave's four doors (the player's, then the wingmen's aft of it) start a quarter to half a second apart.
	var starts: Array[int] = []
	for k: int in opened_at:
		starts.append(int(opened_at[k]))
	starts.sort()
	assert_eq(starts.size(), 4, "a door for the player and each of the three wingmen")
	for k: int in range(1, starts.size()):
		assert_between(float(starts[k] - starts[k - 1]) * DT, profile.stagger_min_s - DT, profile.stagger_max_s + DT, "the doors ripple open")


func test_a_rebase_mid_launch_moves_nothing_on_screen() -> void:
	await _start()
	await _ticks(150)  # nose first on the rail (the ejection runs 2.3 s to 3.05 s)
	var seq: LaunchSequence = main.launches.launches[0]["seq"]
	assert_eq(seq.fighter(main.combatant.display_name)["phase"], LaunchSequence.Phase.DROPPING, "dropping down the rail")
	var offset := Vector3(4000.0, -1500.0, 2500.0)
	var in_station: Vector3 = station.global_transform.affine_inverse() * main.ship.global_position
	var screen: Vector3 = main.ship.global_position - main.camera_rig.get_viewport().get_camera_3d().global_position
	main.world.rebase(offset)
	assert_almost_eq(station.global_transform.affine_inverse() * main.ship.global_position, in_station, Vector3.ONE * 1e-3,
			"the fighter stays where it was on the station")
	assert_almost_eq(main.ship.global_position - main.camera_rig.get_viewport().get_camera_3d().global_position, screen,
			Vector3.ONE * 1e-3, "and where it was on screen")
	await _ticks(1)
	var expected: Vector3 = station.global_transform * seq.state_of(main.combatant.display_name, station.drum_origin)["transform"].origin
	# Within about a tick's way at the drum's surface speed there (the rebase shifts by kilometres).
	var near_m: float = maxf(1.0, station.spin.rate_rad_s * Vector2(in_station.x, in_station.y).length() * DT * 1.2)
	assert_lt(main.ship.global_position.distance_to(expected), near_m, "the next tick carries it on down the rail")
	assert_true(await _until(func() -> bool: return not main.launches.last_handoff.is_empty(), 400))
	var handoff: Dictionary = main.launches.last_handoff
	var drum: Dictionary = _in_drum(handoff["transform"], handoff["velocity"], float(handoff["drum_angle"]))
	assert_almost_eq(drum["point"], _expected_release("cobra_bay_alpha_3")["point"], Vector3.ONE * 0.01,
			"handed over at the release point all the same")

func test_the_arm_turns_the_fighter_about_its_bearing_under_a_still_tower_and_the_bay_goes_red_while_the_doors_are_open() -> void:
	await _start()
	var seq: LaunchSequence = main.launches.launches[0]["seq"]
	var bay_name: String = "cobra_bay_alpha_3"
	var index: int = -1
	for k: int in seq.bays.size():
		if seq.bays[k]["name"] == bay_name:
			index = k
	await _ticks(1)
	var hall: StationLaunchHall = main.launches.launch_hall()
	assert_not_null(hall, "the director found the bay's props")
	assert_eq(hall.arm_count(), 48, "a carriage and its arm for each fighter, two a door")
	assert_true(main.launches.hall_light.interior_only, "the bay's light stays inside it, off the hull and the shut doors")
	var up: Transform3D = hall.arm_transform(bay_name)
	var rest: Transform3D = hall.carriage_transform(bay_name)
	var pivot_m: Array = station.hardpoints.cobra_arm["turn_pivot_m"]
	var pivot := Vector3(0.0, float(pivot_m[0]), float(pivot_m[1]))
	assert_gt(pivot.z, 1.0, "the layout names the arm's bearing, behind the fighter")
	var turned_red: bool = false
	for tick: int in 400:
		await _ticks(1)
		assert_almost_eq(hall.arm_share(bay_name, 1), seq.arm_share(index, 1), 1e-6, "the drawn arm follows the sequence")
		assert_almost_eq(hall.carriage_transform(bay_name).origin, rest.origin, Vector3.ONE * 1e-4, "its tower stands still")
		assert_almost_eq(hall.arm_transform(bay_name) * pivot, up * pivot, Vector3.ONE * 1e-4, "the arm turns about its bearing")
		if seq.door_share(index) > 0.0:
			turned_red = turned_red or hall.is_open("top")
		if seq.fighter(main.combatant.display_name)["phase"] == LaunchSequence.Phase.DROPPING:
			break
	assert_true(turned_red, "red once its doors open")
	assert_eq(main.launches.hall_light.color, StationLaunchHall.LIGHT_OPEN)
	assert_false(LightRig.of(main.launches).has_emitter(hall.light_white), "no white light while the doors are open")
	var down: Transform3D = hall.arm_transform(bay_name)
	assert_almost_eq(down.basis * Vector3.UP, up.basis * Vector3.BACK, Vector3.ONE * 1e-4, "a quarter turn: the arm from over the back to fore of it")
	var bay: Dictionary = seq.bays[index]
	var moved: Vector3 = seq.local_pose(main.combatant.display_name).origin - (bay["rail_start"] as Vector3)
	assert_almost_eq(LaunchSequence.door_frame(bay).basis.inverse() * moved, Vector3(0.0, pivot.y + pivot.z, pivot.z - pivot.y),
			Vector3.ONE * 0.05, "the fighter turned about the bearing with its arm: lower and aft of where it hung")
	assert_true(await _until(func() -> bool: return hall.grip_share(bay_name) == 1.0, 60), "the grip opens as the fighter drops")
	assert_true(await _until(func() -> bool: return seq.finished(), 1200), "the launch ends")
	assert_false(hall.is_open("top"), "its doors shut, the bay is red and white again")
	assert_eq(hall.arm_share(bay_name), 0.0, "the arm back up")
	assert_eq(hall.grip_share(bay_name), 0.0, "its grip shut for the next fighter")
	assert_almost_eq(hall.arm_transform(bay_name).origin, up.origin, Vector3.ONE * 1e-3, "its arm back over the door")
	await _ticks(2)
	assert_null(main.launches.hall_light, "the bay's light goes out with the launch")


func test_the_track_brings_the_second_wave_over_the_doors() -> void:
	await _start()
	var hall: StationLaunchHall = main.launches.launch_hall()
	var bay_name: String = "cobra_bay_beta_3"
	var bay: Dictionary = station.hardpoints.bay(bay_name)
	var arm: String = bay["arm"]
	assert_true(bool(bay.get("conveyor", false)), "the reference's bays launch from a track")
	var first: Transform3D = hall.carriage_transform(bay_name, 1)
	var second: Transform3D = hall.carriage_transform(bay_name, 2)
	assert_almost_eq((second.origin - first.origin).length(), float(station.hardpoints.cobra_arm["slot_pitch_m"]), 1e-3,
			"the second wave's carriage a slot aft of the first's")
	assert_eq(main.launches.launch_wing("beta", 12), "", "a full wing from the next arm")
	var seq: LaunchSequence = main.launches.launches[-1]["seq"]
	assert_true(await _until(func() -> bool: return seq.track_share() > 0.0, 3600), "the track moves once the first wave has gone")
	assert_true(seq.first_wave_done_s >= 0.0, "not before")
	assert_true(await _until(func() -> bool: return hall.track_share(arm) == 1.0, 900), "a whole slot")
	assert_almost_eq(hall.carriage_transform(bay_name, 2).origin, first.origin, Vector3.ONE * 1e-3, "over the door")


# Notes, after everything else in a frame has moved, where the bay's red light shines in the frame of the drum as drawn.
class LightWatch:
	extends Node

	var station: Station = null
	var rig: LightRig = null
	var lamp: LightEmitter = null
	var seen: Array[Vector3] = []
	var ticks: Dictionary = {}

	func _init() -> void:
		process_priority = 2000

	func _process(_delta: float) -> void:
		var slot: int = rig.picked().find(lamp)
		if slot >= 0:
			seen.append(station.drum_pivot.global_transform.affine_inverse() * (rig.get_node("Slot%d" % (slot + 1)) as OmniLight3D).global_position)
			ticks[Engine.get_physics_frames()] = true


func test_the_bays_lights_ride_the_drum_as_drawn_so_the_towers_do_not_flicker() -> void:
	await _start()
	await _ticks(5)
	var watch := LightWatch.new()
	watch.station = station
	watch.rig = LightRig.of(main.launches)
	watch.lamp = main.launches.hall_light
	add_child_autofree(watch)
	# Frames the drum is drawn between two ticks as well as at one.
	assert_true(await _until(func() -> bool: return watch.ticks.size() >= 12 and watch.seen.size() >= 24, 400), "the light shines")
	var step_m: float = 0.0
	for i: int in range(1, watch.seen.size()):
		step_m = maxf(step_m, watch.seen[i].distance_to(watch.seen[i - 1]))
	assert_lt(step_m, 0.02, "the light hangs still in the bay from frame to frame, over %d frames of %d ticks" % [watch.seen.size(),
			watch.ticks.size()])
