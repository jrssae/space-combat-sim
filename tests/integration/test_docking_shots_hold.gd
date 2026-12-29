extends DockingCase
## The docking's cinematic holds until the ship is clear (Q648): from the first lane shot the camera is never the pilot's on the
## way in, through the repair and the relaunch and on the way out, until the whole hull is out of the bay it leaves from (the
## docking bay's mouth, or a Cobra bay's doors); then the pilot has it soon. Flown for a Starfury, a Thunderbolt, the longest hull
## the docking bay takes and a cargo ship, with no skip. The skip, a lost ship and a lane the ship was pushed off keep their own rules.

## The camera is the pilot's again within this once the ship is clear: a feature take plays out, a launch's engines burn.
const SOON_S: float = 4.0

var _void_shots := PackedStringArray()


func before_each() -> void:
	super()
	_void_shots.clear()


func _playing() -> bool:
	return main.camera_rig.is_playing_shot()


# Notes a shot whose camera stands in the station's inner void (never, whoever stands in for whom).
func _note_void() -> void:
	if station.airlock == null or not _playing():
		return
	var camera: Vector3 = station.global_transform.affine_inverse() * main.camera_rig.active_camera().global_position
	if station.airlock.holds(camera):
		_void_shots.append(String(main.camera_rig.playing_shot().id))


# Whether the whole hull is out of the bay it leaves from, once it has been in.
func _clear(reach: Vector2) -> bool:
	if _state() == "none":  # off a Cobra bay's rail: beyond the doors' floor
		var from_axis: Vector3 = _local(main.ship) - station.drum_origin
		return Vector2(from_axis.x, from_axis.y).length() - maxf(reach.x, reach.y) > float(station.hardpoints.cobra_arm["door_floor_r"])
	return _state() == "undock" and _on_lane(main.ship).x + reach.y <= 0.0  # its stern out of the docking bay's mouth


func _holds_until_clear(hull: StringName) -> void:
	if not await _start(SCENARIO, hull):
		pending("the babylon5_station_ref asset is not generated")
		return
	var reach: Vector2 = StationAirlock.hull_reach(main.ship)
	assert_eq(main.docking.start_player(DockVisit.WHY_CONSOLE), "", "it may dock")
	_fast()
	var filmed: bool = false
	var left: bool = false  # it has been inside and is on its way out
	var clear_at: float = INF
	var let_go_at: float = INF
	var dropped := PackedStringArray()
	var flashed := PackedStringArray()
	var onscreen: String = ""
	var since: float = SimClock.now()
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < 300.0 and is_inf(let_go_at):
		await get_tree().physics_frame
		_note_shot()
		_note_void()
		var on: String = String(main.camera_rig.playing_shot().id) if _playing() else ""
		if on != onscreen:
			if not onscreen.is_empty() and SimClock.now() - since < 1.0 - 0.02:
				flashed.append("%s for %.2f s" % [onscreen, SimClock.now() - since])
			onscreen = on
			since = SimClock.now()
		left = left or _state() == "launching" or _state() == "undock"
		if left and is_inf(clear_at) and _clear(reach):
			clear_at = SimClock.now()
		filmed = filmed or _playing()
		if filmed and not _playing():
			if not is_inf(clear_at):
				let_go_at = SimClock.now()
			elif dropped.size() < 8:
				dropped.append("%.2f s %s, %.0f m into the bay" % [SimClock.now() - t0, _state(), _on_lane(main.ship).x])
	assert_true(filmed, "the docking was filmed")
	assert_eq(dropped, PackedStringArray(), "the camera never went back to the pilot before the ship was clear")
	assert_false(is_inf(clear_at), "the ship came out and cleared the bay (%s)" % main.docking.describe())
	assert_lt(let_go_at - clear_at, SOON_S, "and soon after the camera is the pilot's")
	assert_eq(_void_shots, PackedStringArray(), "no shot from the inner void (maintainer, 2026-12-03)")
	assert_eq(flashed, PackedStringArray(), "no shot flashes by: each a second or more (maintainer, 2026-11-19)")
	gut.p("shots: %s" % ", ".join(shots_seen))


func test_a_starfury_is_filmed_until_it_is_clear_of_its_cobra_bay() -> void:
	await _holds_until_clear(&"starfury_aurora")


func test_a_thunderbolt_is_filmed_until_it_is_clear_of_its_cobra_bay() -> void:
	await _holds_until_clear(&"ea_thunderbolt")


func test_the_longest_hull_the_bay_takes_is_filmed_until_its_stern_is_out() -> void:
	await _holds_until_clear(&"ea_panama")


func test_a_cargo_ship_is_filmed_until_its_stern_is_out() -> void:
	await _holds_until_clear(&"narn_transport")


func test_a_hyperion_may_not_dock_and_starts_no_shot() -> void:
	if not await _start(SCENARIO, &"ea_hyperion"):
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_string_contains(main.docking.start_player(DockVisit.WHY_CONSOLE), "too big for the docking bay")
	await _ticks(10)
	assert_false(_playing())
	assert_false(main.docking.shots.is_running())


func test_shots_begun_hold_while_a_ship_pushed_off_the_lane_lines_up_again() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_true(_run("dock player").ok)
	_fast()
	assert_true(await _until(func() -> bool: return _playing() and _state() == "lane", 120.0), "the lane's shots start")
	var off: Vector3 = station.global_basis.x * 4.0 * main.docking.corridor_m
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + off))
	var free: int = 0
	var lined_up_again: int = 0
	for i: int in 600:
		await get_tree().physics_frame
		lined_up_again += int(_state() == "approach")
		free += int(not _playing())
	assert_gt(lined_up_again, 0, "it was off the lane and lined up again")
	assert_eq(free, 0, "the camera stayed with the docking")


func test_a_lost_ship_releases_the_camera() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_true(_run("dock player").ok)
	_fast()
	assert_true(await _until(func() -> bool: return _playing() and _state() == "lane", 120.0), "the lane's shots start")
	var hp: float = main.combatant.damageable.hull.max_hp
	main.combatant.damageable.apply_hit(HitInfo.new(0, 0, &"", 10.0 * hp, main.ship.global_position))
	await _ticks(3)
	assert_false(main.player_alive, "lost")
	assert_null(main.docking.player_visit())
	assert_false(main.docking.shots.is_running(), "the docking's shots are over")


func test_the_skip_still_ends_the_shots_on_the_way_out() -> void:
	if not await _start(SCENARIO, &"narn_transport"):
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_eq(main.docking.start_player(DockVisit.WHY_CONSOLE), "", "it may dock")
	main.docking.skip()  # straight through the doors
	_fast()
	assert_true(await _until(func() -> bool: return _state() == "undock" and _playing(), 60.0), "filmed on the way out")
	source.hold(InputAdapter.PAUSE)
	await _ticks(2)
	source.release(InputAdapter.PAUSE)
	await _ticks(2)
	assert_null(main.docking.player_visit(), "out at the hand-over")
	assert_false(main.docking.shots.is_running())
	assert_false(_playing(), "the camera is the pilot's")
	assert_false(main.controls_locked())
