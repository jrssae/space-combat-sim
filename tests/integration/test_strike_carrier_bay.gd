extends StrikeCarrierCase
## The raiders' strike carrier's docking bay: the door across its mouth and the lamp in its hall.


func test_its_bay_door_opens_while_its_fighters_launch_and_come_home_and_shuts_after() -> void:
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	var cap := run.carrier as CapitalShip
	run.options["recall_left"] = 0  # only the test calls a fighter home
	var door: BayDoorNode = cap.bay_doors.get("bay_dock")
	assert_not_null(door, "its bay has a door")
	assert_not_null(cap.pad_doors, "held open for its cradles' craft")
	if door == null or cap.pad_doors == null:
		return
	assert_eq(door.bay, "bay_dock")
	assert_eq(door.amount, 0.0, "shut as it comes in with its fighters on their pads")
	assert_not_null(door.glow, "its hall has a glow for its corners")
	if door.glow == null:
		return
	assert_false(door.glow.visible, "dark while the door is shut")
	assert_eq(door.glow.get_parent(), door.get_parent(), "on the hull, beside the door")
	assert_string_contains(_run("carrier status").lines[0], "bay door shut")
	await _fly(60.0, func() -> bool: return cap.pad_doors.is_open())
	assert_gt(cap.pads.busy_count(), 0, "it opens as the first fighter lifts off")
	var t0: float = SimClock.now()
	var away_s: Array[float] = [INF]  # when the last fighter was away
	var watch: Callable = func() -> void:
		if away_s[0] == INF and cap.pads.busy_count() == 0:
			away_s[0] = SimClock.now()
	await _fly(20.0, func() -> bool:
		watch.call()
		return door.amount >= 1.0)
	assert_almost_eq(SimClock.now() - t0, 8.0, 0.5, "a door that tall takes 8 s on the sim's clock")
	await _fly(0.1)  # a frame draws the door where it stopped, and its glow with it
	assert_true(door.glow.visible, "open: its hall's corners glow")
	assert_almost_eq(door.glow.level, 1.0, 1e-6)
	var red: Color = door.glow.shown_colour()
	assert_true(red.r > 4.0 * maxf(red.g, red.b) and red.r < 0.4, "dim and red (%s)" % red)
	assert_eq(cap.bay_lamps.emitters.size(), 1, "with no lamp of its own: the hall's white lamp is its only light")
	assert_string_contains(_run("carrier status").lines[0], "bay door open")
	assert_almost_eq(float(DebugConsole.registry.read("carriers.bay_door")["value"]), 1.0, 1e-6)
	await _fly(60.0, func() -> bool:
		watch.call()
		return away_s[0] < INF)
	assert_eq(cap.pads.busy_count(), 0, "every fighter is away")
	assert_true(cap.pad_doors.is_open(), "it stays open a while after the last one")
	await _fly(30.0, func() -> bool: return door.amount <= 0.0)
	assert_eq(door.amount, 0.0, "then it shuts")
	assert_almost_eq(SimClock.now() - away_s[0], CarrierBayDoors.LINGER_S + 8.0, 1.0, "after its wait and its roll")
	await _fly(0.1)
	assert_false(door.glow.visible, "and the glow is gone with it")
	assert_true(cap.pads.recall(run.fighters[0] as Ship), "a fighter called home")
	await _fly(2.0)
	assert_true(cap.pad_doors.is_open(), "it opens again for one coming home")


func test_its_hall_is_lit_dim_and_white_with_the_door_shut() -> void:
	assert_true(_run("transit docked").ok)
	var cap := carriers.runs()[0].carrier as CapitalShip
	assert_not_null(cap.bay_lamps, "its hall has a lamp")
	var door: BayDoorNode = cap.bay_doors.get("bay_dock")
	if cap.bay_lamps == null or door == null:
		return
	assert_eq(door.amount, 0.0, "the door is shut")
	assert_null(door.emitter, "the door lights nothing: the lamp is steady")
	assert_eq(cap.bay_lamps.emitters.size(), 1)
	var lamp: LightEmitter = cap.bay_lamps.emitters[0]
	assert_gt(lamp.energy, 0.0, "lit all the same: the bridge's gallery looks into the hall")
	assert_eq(lamp.specular, 0.0, "soft: no hot spot on a wall")
	assert_lt(lamp.attenuation, 1.0, "and little falloff across the hall")
	assert_gt(minf(lamp.color.r, minf(lamp.color.g, lamp.color.b)), 0.9, "white")
	assert_true(lamp.interior_only, "it lights the hall, never the hull's outside")
