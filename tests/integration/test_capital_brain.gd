extends GutTest
## The `capital` brain in the real main scene (M10-T16, D12.10): two hostile Omegas released to their brains approach bow-on,
## engage at 0.7 x their main weapon's range and stay bow to bow, their bow pods firing and their heavy weapons ordered onto
## each other; an Omega whose pods are both gone, and a hull that does not ask to fight bow-on, turn to bring their other
## mounts to bear; an Omega on orders holds its course and still names its target; one under a third of its hull withdraws through its
## own jump point, and with no exit it fights on; Earth Alliance fighters fly attack runs on a raider Omega, raiders never take
## an Earth Alliance one; the console's `capbrain` command and `capital_brain` provider.

const SPEED_UP: float = 8.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false  # its capitals are alone here: their hangars stay empty (M10-T17)


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)  # every ship a real body: a tier row's capital keeps its last cruise
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


# An Omega for `faction`, `ahead_m` along the player's nose, its bow along the player's turned by `yaw_deg`, at rest and
# left to its brain.
func _omega(display_name: String, faction: StringName, ahead_m: float, yaw_deg: float = 0.0) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(&"ea_omega", faction, display_name, rest)
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	var basis: Basis = nose.rotated(nose.y, deg_to_rad(yaw_deg))
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), basis)
	return cap


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


func _brains() -> CapitalBrains:
	return CapitalBrains.of(main.world)


func _state(cap: CapitalShip) -> StringName:
	return _brains().brain_state(cap).get("state", &"")


func _bearing(cap: CapitalShip, other: CapitalShip) -> float:
	return (-cap.global_basis.z).dot((other.global_position - cap.global_position).normalized())


# `cap`'s hull down to `fraction` of its points, its sections whole (below the withdraw line, above a hulk's).
func _hurt(cap: CapitalShip, fraction: float) -> void:
	cap.damageable.hull.hp = fraction * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute_tokens(line.split(" ", false))


func test_two_omegas_approach_then_engage_at_their_range_bow_to_bow() -> void:
	var a: CapitalShip = _omega("Omega A", Factions.EARTH_ALLIANCE, 3000.0, 20.0)
	var b: CapitalShip = _omega("Raider Omega", Factions.RAIDERS, 11000.0, 180.0)
	if a == null or b == null:
		return
	CapitalGuns.of(main.world).hold(a, true)  # a long look: nobody dies first
	CapitalGuns.of(main.world).hold(b, true)
	CapitalBeams.of(main.world).hold(a, true)
	CapitalBeams.of(main.world).hold(b, true)
	await _fly(25.0)
	assert_eq(_state(a), &"approach", "8 km apart, it closes")
	assert_eq(int(_brains().brain_state(a)["order"]), b.get_instance_id(), "its heavy weapons ordered onto the other")
	assert_gt(_bearing(a, b), 0.9, "bow on while it closes")
	var gap: float = a.global_position.distance_to(b.global_position)
	await _fly(400.0, func() -> bool: return _state(a) == &"engage" and _state(b) == &"engage")
	assert_eq(_state(a), &"engage", "in range it engages")
	assert_lt(a.global_position.distance_to(b.global_position), gap, "they closed")
	await _fly(150.0)
	var held: float = a.global_position.distance_to(b.global_position)
	var main_range: float = 7000.0  # the Omega's beams carry its most dps
	assert_almost_eq(held, 0.7 * main_range, 0.35 * main_range, "it holds about 0.7 of its main weapon's range")
	for pair: Array in [[a, b], [b, a]]:
		assert_eq(int(_brains().brain_state(pair[0])["attitude"]), 0, "bow-on, so its locked pods bear")
		assert_gt(_bearing(pair[0], pair[1]), cos(deg_to_rad(1.0)), "%s holds its bow within a degree of the other" % pair[0].name)
	# With one pod gone it stays bow-on; with both gone it turns its other mounts to bear.
	_lose_locked(a, true)
	await _fly(20.0)
	assert_eq(int(_brains().brain_state(a)["attitude"]), 0, "one pod left still fires ahead")
	_lose_locked(a, false)
	await _fly(200.0)
	assert_ne(int(_brains().brain_state(a)["attitude"]), 0, "both pods gone: the attitude that bears the most")
	assert_lt(_bearing(a, b), 0.6, "it turned its hull to bring its other mounts round")
	assert_gt(_bearing(b, a), cos(deg_to_rad(1.0)), "the other, its pods whole, keeps its bow on")


# Shoots away `ship`'s guns and beams locked ahead: the port pod's (`one`), or all of them.
func _lose_locked(ship: CapitalShip, one: bool) -> void:
	for m: Dictionary in _locked(ship):
		if not one or (m["position"] as Vector3).x < 0.0:
			ship.damage.hit_mount(m["name"], 1e6)
			assert_false(ship.mount_works(m["name"]), "%s is gone" % m["name"])
	ship.damage.hull_hp = ship.damage.hull_max  # such hits take the hull with them: only the mounts are to go
	_hurt(ship, 1.0)


# `ship`'s guns and beams locked ahead.
func _locked(ship: CapitalShip) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m: Dictionary in CapitalGunMounts.of_hardpoints(ship.hardpoints(), ship.type_id):
		if float(m["half_deg"]) == 0.0:
			out.append(m)
	for m: Dictionary in BeamMounts.of_hardpoints(ship.hardpoints(), ship.type_id):
		if float(m["arc_half_deg"]) == 0.0:
			out.append(m)
	return out


func test_only_a_hull_whose_loadout_asks_is_told_to_fight_bow_on() -> void:
	for type: StringName in [&"ea_omega", &"ea_hyperion"]:
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "Asked", Vector3.ZERO)
		var numbers: PackedFloat64Array = CapitalBrainSpec.brain_numbers(cap)
		assert_eq(numbers[6], 1.0 if type == &"ea_omega" else 0.0, String(type))
		assert_false(_locked(cap).is_empty(), "%s: both have weapons locked ahead, one asks" % type)
		cap.free()


func test_an_omegas_pods_bear_on_its_target_for_most_of_a_fight() -> void:
	var a: CapitalShip = _omega("Omega A", Factions.EARTH_ALLIANCE, 3000.0)
	var b: CapitalShip = _omega("Raider Omega", Factions.RAIDERS, 6500.0, 90.0)
	if a == null or b == null:
		return
	b.set_course(-b.global_basis.z, main.world.rest_velocity() - 20.0 * b.global_basis.z)  # it crosses ahead at 20 m/s
	b.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(b, true)
	CapitalBeams.of(main.world).hold(b, true)
	var seen: Array[int] = [0, 0]
	await _fly(120.0, func() -> bool:
		seen[0] += 1
		seen[1] += 1 if _bearing(a, b) > cos(deg_to_rad(4.0)) else 0
		return false)
	assert_gt(float(seen[1]) / float(seen[0]), 0.8, "its bow is on the target (%d of %d ticks)" % [seen[1], seen[0]])
	var fired: int = 0
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	for k: int in guns.mounts_of(a):
		var s: Dictionary = guns.state(k)
		fired += int(s["shots"]) if float(s["mount"]["half_deg"]) == 0.0 else 0
	assert_gt(fired, 60, "its pods' pulse cannons fire (%d shots)" % fired)


# The part of `target` its heavy weapons aim at (`CapitalBrainSpec.points`' key), "" when none.
func _aimed_part(shooter: CapitalShip, target: CapitalShip) -> String:
	var aim: Variant = _brains().brain_state(shooter).get("aim")
	if aim == null:
		return ""
	var parts: Dictionary = CapitalBrainSpec.points(target)
	for k: int in (parts["keys"] as PackedStringArray).size():
		if (parts["aims"] as PackedVector3Array)[k].distance_to(aim as Vector3) < 0.01:
			return (parts["keys"] as PackedStringArray)[k]
	return "?"


func test_its_heavy_weapons_go_for_a_vital_spot_they_can_reach_else_the_nearest_part() -> void:
	var a: CapitalShip = _omega("Omega A", Factions.EARTH_ALLIANCE, 3000.0, 90.0)
	var b: CapitalShip = _omega("Raider Omega", Factions.RAIDERS, 6000.0, 90.0)
	if a == null or b == null:
		return
	for cap: CapitalShip in [a, b]:
		CapitalGuns.of(main.world).hold(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
	a.set_course(-a.global_basis.z, main.world.rest_velocity())  # broadside on, held: the geometry stays
	await _fly(5.0, func() -> bool: return int(_brains().brain_state(a).get("thinks", 0)) > 2)
	var first: String = _aimed_part(a, b)
	assert_true(first.begins_with("section:"), "it aims at a part of the hull (%s)" % first)
	var section: String = first.trim_prefix("section:")
	gut.p("aimed at %s (%s)" % [section, b.damage.sections[section].kind])
	# Lose that part: the next think moves on to another standing one.
	b.damage.hit(section, b.damage.sections[section].box.get_center(), b.damage.sections[section].max_hp * 2.0)
	CapitalBrains.of(main.world).refresh(b)
	if not is_instance_valid(b) or b.damage.is_destroyed:
		pass_test("the part it took blew the target (%s)" % section)
		return
	await _fly(2.0)
	var next: String = _aimed_part(a, b)
	assert_ne(next, first, "a lost part gives way (%s, then %s)" % [first, next])
	assert_true(next.begins_with("section:") and not b.damage.sections[next.trim_prefix("section:")].lost(), "to a standing one")


func test_on_orders_it_holds_its_course_and_still_names_its_target() -> void:
	var a: CapitalShip = _omega("Omega A", Factions.EARTH_ALLIANCE, 3000.0, 90.0)
	var b: CapitalShip = _omega("Raider Omega", Factions.RAIDERS, 11000.0, 90.0)
	if a == null or b == null:
		return
	var rest: Vector3 = main.world.rest_velocity()
	var bow: Vector3 = -a.global_basis.z
	a.set_course(bow, rest)
	await _fly(20.0)
	var s: Dictionary = _brains().brain_state(a)
	assert_eq(s["state"], &"hold", "on orders")
	assert_true(bool(s["held"]))
	assert_eq(int(s["order"]), b.get_instance_id(), "it still names its target")
	assert_gt((-a.global_basis.z).dot(bow), 0.999, "the bow stayed where the orders put it")
	assert_lt((a.linear_velocity - rest).length(), 1.0, "and it holds still")
	a.release_helm()
	await _fly(20.0)
	assert_has([&"approach", &"engage"], _state(a), "released, its brain steers again")


func test_under_a_third_of_its_hull_it_withdraws_through_its_own_point() -> void:
	var a: CapitalShip = _omega("Omega A", Factions.EARTH_ALLIANCE, 3000.0)
	var b: CapitalShip = _omega("Raider Omega", Factions.RAIDERS, 9000.0)
	if a == null or b == null:
		return
	CapitalGuns.of(main.world).hold(b, true)
	CapitalBeams.of(main.world).hold(b, true)
	b.global_position += main.ship.global_basis.x * 1500.0  # so it turns off to the left, clear of the station
	_hurt(a, 0.25)
	await _fly(180.0, func() -> bool: return not _brains().withdrawing_via(a).is_empty())  # it turns off its enemy and runs first
	assert_eq(_brains().withdrawing_via(a), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	assert_eq(_state(a), &"withdraw")
	var gone: Array[bool] = [false]
	_brains().withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == a)
	await _fly(240.0, func() -> bool: return gone[0])
	assert_true(gone[0], "it went through and left play")


func test_with_no_way_out_it_fights_on() -> void:
	var a: CapitalShip = _omega("Omega A", Factions.EARTH_ALLIANCE, 3000.0)
	var b: CapitalShip = _omega("Raider Omega", Factions.RAIDERS, 6000.0)
	if a == null or b == null:
		return
	CapitalGuns.of(main.world).hold(b, true)
	CapitalBeams.of(main.world).hold(b, true)
	a.jump_drive.fire(SimClock.now())  # its drive just emptied: no point of its own
	for gate: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		gate.remove_from_group(Jumpgate.GROUP)  # and no gate: nowhere to go
	_hurt(a, 0.25)
	await _fly(10.0, func() -> bool: return bool(_brains().brain_state(a).get("withdraw_asked", false)))
	assert_true(bool(_brains().brain_state(a)["withdraw_asked"]), "it wanted out")
	await _fly(2.0)
	assert_eq(_brains().withdrawing_via(a), &"", "nowhere to go")
	assert_true(_state(a) == &"engage" or _state(a) == &"approach", "so it fights on (%s)" % _state(a))


func test_a_hull_with_no_drive_of_its_own_asks_for_a_way_out_once() -> void:
	var nova: CapitalShip = CapitalShip.create(&"ea_nova", Factions.EARTH_ALLIANCE, "Nova A", main.world.rest_velocity())
	assert_not_null(nova, "the Nova is generated (scripts/gen_assets.sh)")
	if nova == null:
		return
	main.world.spawn(nova, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 3000.0), main.ship.global_basis)
	assert_false(nova.can_open_jump_point())
	for gate: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		gate.remove_from_group(Jumpgate.GROUP)
	_hurt(nova, 0.25)
	await _fly(30.0)
	assert_eq(_brains().exits, {CapitalWithdraw.VIA_NONE: 1}, "nowhere to go, and no drive to wait for")
	assert_eq(_brains().withdrawing_via(nova), &"")


func test_with_its_drive_empty_it_makes_for_the_gate() -> void:
	var a: CapitalShip = _omega("Omega A", Factions.EARTH_ALLIANCE, 3000.0)
	if a == null:
		return
	assert_false(get_tree().get_nodes_in_group(Jumpgate.GROUP).is_empty(), "free flight has a gate")
	a.jump_drive.fire(SimClock.now())
	_hurt(a, 0.25)
	await _fly(10.0, func() -> bool: return not _brains().withdrawing_via(a).is_empty())
	assert_eq(_brains().withdrawing_via(a), CapitalWithdraw.VIA_GATE)
	assert_eq(_state(a), &"withdraw")
	var gate: Jumpgate = get_tree().get_nodes_in_group(Jumpgate.GROUP)[0] as Jumpgate
	var before: float = a.global_position.distance_to(gate.global_position)
	await _fly(60.0)
	assert_lt(a.global_position.distance_to(gate.global_position), before, "it flies for it")


func test_fighters_run_on_a_raider_omega_and_raiders_leave_an_earth_alliance_one_alone() -> void:
	main.ships.prepare(ShipPool.ALLY_TYPE, 1)
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
	var hostile: CapitalShip = _omega("Raider Omega", Factions.RAIDERS, 5000.0)
	if hostile == null:
		return
	CapitalGuns.of(main.world).hold(hostile, true)
	CapitalBeams.of(main.world).hold(hostile, true)
	var at: UniversePos = main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 1500.0)
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, at, hash("ZETA 9"))
	var ally: Combatant = main.ships.acquire("ZETA 9", at, main.ship.global_basis, main.world.rest_velocity(),
			made["brain"] as PilotBrain, ShipPool.ALLY_TYPE)
	assert_not_null(ally)
	var legs: Dictionary = {}
	# Long enough for a pilot that turns off twice on the way in.
	await _fly(150.0, func() -> bool:
		var state: String = str((ally.driver.brain as AiPilot).describe().get("state", ""))
		if state.begins_with("capital"):
			legs[state] = true
		return legs.has("capital inbound") and legs.has("capital break"))
	assert_true(legs.has("capital setup") or legs.has("capital inbound"), "it set up a run (%s)" % [legs.keys()])
	assert_true(legs.has("capital inbound"), "ran in on a subsystem")
	assert_true(legs.has("capital break"), "and broke off at the run's end")
	main.ships.release(ally)
	# A raider beside an Earth Alliance Omega that does not shoot, and nothing else: it leaves the warship alone.
	var ours: CapitalShip = _omega("Omega A", Factions.EARTH_ALLIANCE, 9000.0, 90.0)
	CapitalGuns.of(main.world).hold(ours, true)
	CapitalBeams.of(main.world).hold(ours, true)
	var raider_at: UniversePos = main.world.to_universe(ours.global_position + ours.global_basis.x * 3000.0)
	var made_raider: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "raider"}, raider_at, hash("RAIDER 9"))
	var raider: Combatant = main.ships.acquire("RAIDER 9", raider_at, Basis.IDENTITY, main.world.rest_velocity(),
			made_raider["brain"] as PilotBrain, ShipPool.DEFAULT_TYPE)
	assert_not_null(raider)
	var attacked: Array[bool] = [false]
	await _fly(20.0, func() -> bool:
		var d: Dictionary = (raider.driver.brain as AiPilot).describe()
		attacked[0] = attacked[0] or str(d.get("state", "")).begins_with("capital")
		return attacked[0])
	assert_false(attacked[0], "raiders leave a warship alone that does not shoot at them")


func test_the_console_shows_and_steers_a_brain() -> void:
	var a: CapitalShip = _omega("Omega A", Factions.EARTH_ALLIANCE, 3000.0)
	if a == null:
		return
	await _fly(1.0)
	var r: ConsoleResult = _run("capbrain")
	assert_true(r.ok, str(r.lines))
	assert_string_contains(" ".join(r.lines), "Omega A")
	assert_true(_run("capbrain hold").ok)
	await _fly(1.0)
	assert_true(bool(_brains().brain_state(a)["held"]), "hold gives it orders")
	assert_true(_run("capbrain free").ok)
	assert_false(bool(_brains().brain_state(a)["held"]))
	assert_eq(int(DebugConsole.registry.read("capital_brain.ships")["value"]), 1)
	for key: String in ["states", "applied", "stale", "withdrawals", "gone", "focus"]:
		assert_true(DebugConsole.registry.read("capital_brain." + key).has("value"), key)
