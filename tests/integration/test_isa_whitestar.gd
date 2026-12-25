extends GutTest
## The White Star (268 m) in the real main scene, on its generated asset: it spawns from its catalog entry with five guns locked ahead and its
## nozzles' idle glow; its one beam is green and leaves the lens on its nose, on a flying and turning ship too, and in the computer's
## hands it holds that beam on a broadside ship until its charge is used up; its four pulse guns
## fire fast; no capital pulls ahead as hard, and it brakes with its bow held; it turns its bow to a warship and fires every gun at it;
## its two Nials leave through the door in its stern, which nobody sees while it is shut, and come home; the crew shuttle docks at
## its belly; it leaves by its own jump point and dies by its plan.

const STAR: StringName = &"isa_whitestar"
const ISA: StringName = &"isa"
## What it is to do ahead, back and sideways, m/s2.
const AHEAD_MPS2: float = 30.0
const ASIDE_MPS2: float = 15.0
const SPEED_UP: float = 4.0
const FAST: float = 8.0


## Looks at each frame once everything in it is in its place.
class AfterDrawing:
	extends Node
	var look: Callable

	func _init() -> void:
		process_priority = 1000

	func _process(_delta: float) -> void:
		look.call()


var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)  # every ship here a real body
	CapitalHangar.stocked_on_spawn = false  # its targets launch nothing
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 6
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true

func after_each() -> void:
	_normal_speed()
	CapitalHangar.stocked_on_spawn = true
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()

func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup

func _fly(seconds: float, done: Callable = Callable(), speed_up: float = SPEED_UP) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * speed_up)
	Engine.time_scale = speed_up
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(speed_up))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_normal_speed()

# A capital `ahead_m` along the player's nose and `side_m` to its right, its bow along the player's turned by `yaw_deg`. It holds
# still there, or is left to its brain.
func _spawn(type: StringName, faction: StringName, ahead_m: float, side_m: float = 0.0, yaw_deg: float = 0.0, brain: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	var basis: Basis = nose.rotated(nose.y, deg_to_rad(yaw_deg))
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m + nose.x * side_m), basis)
	if not brain:
		cap.set_course(-basis.z, rest)
	return cap

# A silent hostile capital that cannot die, to be shot at.
func _target(type: StringName, ahead_m: float, side_m: float = 0.0, yaw_deg: float = 0.0) -> CapitalShip:
	var cap: CapitalShip = _spawn(type, Factions.RAIDERS, ahead_m, side_m, yaw_deg)
	if cap != null:
		cap.damageable.invulnerable = true
		_guns().hold(cap, true)
		_guns().hold_interceptors(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
	return cap

func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


func _beams() -> CapitalBeams:
	return CapitalBeams.of(main.world)



func test_it_spawns_from_its_catalog_entry_with_five_guns_ahead_and_a_glow_in_its_nozzles() -> void:
	var cap: CapitalShip = _spawn(STAR, ISA, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq([cap.faction, cap.capital_class], [ISA, &"cruiser"])
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(STAR))["hull"]), "the loadout's hull points")
	assert_eq(cap.damageable.hull.max_hp, cap.spec.hull_max)
	assert_eq(cap.damage.sections.size(), 11, "its eleven sections take damage")
	assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
	var count: Dictionary = {}
	var mounts: Array[Dictionary] = BeamMounts.of_hardpoints(cap.hardpoints(), STAR)
	mounts.append_array(CapitalGunMounts.of_hardpoints(cap.hardpoints(), STAR))
	for m: Dictionary in mounts:
		count[str(m["weapon"])] = int(count.get(str(m["weapon"]), 0)) + 1
		assert_eq(m.get("axis", m.get("forward")), Vector3.FORWARD, "%s looks ahead" % m["name"])
	assert_eq(count, {"isa_neutron_laser": 1, "isa_neutron_cannon": 2, "isa_fusion_cannon": 2})
	assert_true(CapitalGunMounts.interceptors_of(cap.hardpoints(), STAR).is_empty(), "no interceptors")
	assert_true(MineLayers.of_hardpoints(cap.hardpoints(), STAR).is_empty(), "no mines")
	assert_eq(cap.hangar.stock_from_loadout(), 2, "two Nials")
	assert_eq(cap.bay_doors.keys(), ["bay"])
	assert_false(cap.bay_door_open("bay"), "behind a shut door")
	var plumes: CapitalPlumes = CapitalPlumes.of(cap)
	assert_eq(plumes.glow_count(), 3)
	await wait_physics_frames(60)  # a level moves smoothly
	assert_almost_eq(plumes.glow_level(0), 0.2, 0.01, "a little light at rest")


func test_its_one_green_beam_stays_on_the_lens_of_a_ship_that_flies_on_and_turns() -> void:
	var cap: CapitalShip = _spawn(STAR, ISA, 2000.0)
	var enemy: CapitalShip = _target(&"ea_hyperion", 5000.0)  # end on, in the line of every gun
	if cap == null or enemy == null:
		return
	await wait_physics_frames(3)
	assert_eq(_beams().beams_of(cap).size(), 1, "no beam but the nose's")
	var mount: Dictionary = _beams().state(_beams().beams_of(cap)[0])["mount"]
	var lens: Vector3 = mount["position"]
	assert_eq([mount["name"], lens.x], ["neutron_laser", 0.0], "on the middle line")
	var fore_z: float = (cap.hardpoints()["weapons"] as Array).map(func(w: Dictionary) -> float: return w["position"][2]).min()
	assert_almost_eq(lens.z, fore_z, 1e-3, "ahead of every gun")
	var color: Color = (mount["spec"] as WeaponSpec).bolt_color
	assert_gt(color.g, 2.0 * maxf(color.r, color.b), "green")
	var draw: BeamDraw = BeamDraw.of(main.world)
	await _fly(20.0, func() -> bool: return not draw.lines_shown().is_empty())
	assert_eq(draw.lines_shown().size(), 1, "it fired")
	if draw.lines_shown().is_empty():
		return
	assert_gt(draw.lines_shown()[0].flash_m, draw.lines_shown()[0].width_m, "a flash round the lens")
	var at: Vector3 = cap.global_position
	cap.linear_velocity += cap.global_basis.x * 400.0
	cap.angular_velocity = cap.global_basis.y * 0.5
	var off: Array[float] = []
	var flashes: Array[int] = []
	var watch := AfterDrawing.new()
	watch.look = func() -> void:
		for line: BeamDraw.Line in draw.lines_shown():
			var drawn: Vector3 = cap.get_global_transform_interpolated().affine_inverse() * (draw.global_transform * line.from)
			off.append(drawn.distance_to(lens))
			flashes.append(draw.flashes_shown)
	add_child_autofree(watch)
	var t0: float = SimClock.now()
	while not draw.lines_shown().is_empty() and SimClock.now() - t0 < 6.0:
		await get_tree().process_frame
	assert_lt(SimClock.now() - t0, 2.0, "its target gone from the line, it goes off")
	assert_gt(off.size(), 5, "watched until then")
	assert_eq([flashes.min(), flashes.max()], [1, 1], "the flash burns as long as the beam")
	assert_lt(off.max() if not off.is_empty() else INF, 0.05, "its start is on the lens")
	assert_gt(cap.global_position.distance_to(at), 50.0, "while the ship flew on")


func test_its_four_pulse_guns_fire_fast_barrel_after_barrel() -> void:
	var cap: CapitalShip = _spawn(STAR, ISA, 2000.0)
	var enemy: CapitalShip = _target(&"ea_hyperion", 5000.0)  # end on, in the line of every gun
	if cap == null or enemy == null:
		return
	await wait_physics_frames(3)
	var shots: Callable = func() -> Dictionary:
		var out: Dictionary = {}
		for k: int in _guns().mounts_of(cap):
			out[str(_guns().state(k)["mount"]["name"])] = int(_guns().state(k)["shots"])
		return out
	await _fly(30.0, func() -> bool: return (shots.call() as Dictionary).values().all(func(n: int) -> bool: return n > 0))
	var before: Dictionary = shots.call()
	var t0: float = SimClock.now()
	await _fly(5.0)
	var spent: float = SimClock.now() - t0
	var after: Dictionary = shots.call()
	assert_eq(after.size(), 4)
	for gun: String in after:
		var pace: float = float(after[gun] - before[gun]) / spent
		assert_almost_eq(pace, 4.0 if gun.begins_with("fusion") else 2.0, 0.5, "%s: %.1f shots a second" % [gun, pace])


func test_no_capital_pulls_ahead_as_hard_and_it_brakes_with_its_bow_held() -> void:
	var cap: CapitalShip = _spawn(STAR, ISA, 5000.0)
	if cap == null:
		return
	for type: StringName in ShipCatalog.data().ids():
		if ShipCatalog.is_capital(type) and type != STAR:
			assert_lt(_ahead_mps2(type), 0.75 * _ahead_mps2(STAR), "%s is well behind it" % type)
	var rest: Vector3 = main.world.rest_velocity()
	var bow: Vector3 = -cap.global_basis.z
	var least_bow: Array[float] = [1.0]
	for leg: Array in [[bow, AHEAD_MPS2], [-bow, ASIDE_MPS2], [cap.global_basis.x, ASIDE_MPS2]]:
		var way: Vector3 = leg[0]
		cap.linear_velocity = rest
		cap.set_course(bow, rest + way * 900.0)
		var at: Array[Vector2] = []
		var t0: float = SimClock.now()
		await _fly(12.0, func() -> bool:
			at.append(Vector2(SimClock.now() - t0, (cap.linear_velocity - rest).dot(way)))
			least_bow[0] = minf(least_bow[0], (-cap.global_basis.z).dot(bow))
			return false)
		var a: Vector2 = at.filter(func(s: Vector2) -> bool: return s.x <= 4.0).back()  # the drive spun up
		var push: float = (at.back().y - a.y) / (at.back().x - a.x)
		assert_almost_eq(push, float(leg[1]), 0.05 * float(leg[1]), "%.2f m/s2 along %s" % [push, way.round()])
	assert_gt(least_bow[0], 0.999, "it never turned about: a gravitic drive")


# How hard a capital's mains push it ahead, m/s2.
func _ahead_mps2(type: StringName) -> float:
	var spec: ShipSpec = ShipCatalog.hull_spec(type)
	var mains: ThrusterLayout = CapitalPropulsion.layout(JSON.parse_string(FileAccess.get_file_as_string(spec.hardpoints_path())))
	return CapitalPropulsion.main_count(mains) * spec.pod_main_thrust / spec.mass


func test_it_turns_its_bow_to_a_warship_and_lands_all_five_guns_on_it() -> void:
	var cap: CapitalShip = _spawn(STAR, ISA, 2000.0, 0.0, 90.0, true)
	var enemy: CapitalShip = _target(&"ea_hyperion", 7000.0, 0.0, 90.0)
	if cap == null or enemy == null:
		return
	enemy.damageable.invulnerable = false
	var fired: Dictionary = {}
	var landed: Dictionary = {}
	enemy.section_hit.connect(func(_section: String, info: HitInfo) -> void: landed[info.cause] = int(landed.get(info.cause, 0)) + 1)
	enemy.damageable.hits_landed.connect(func(summary: HitSummary) -> void: landed[summary.cause] = int(landed.get(summary.cause, 0)) + summary.hits)
	var own_hits: Array[String] = []
	cap.section_hit.connect(func(section: String, _info: HitInfo) -> void: own_hits.append(section))
	var t0: float = SimClock.now()
	await _fly(60.0, func() -> bool:
		for k: int in _beams().beams_of(cap):
			if int(_beams().state(k)["phase"]) in [1, 2]:
				fired[str(_beams().state(k)["mount"]["name"])] = true
		for k: int in _guns().mounts_of(cap):
			if int(_guns().state(k)["shots"]) > 0:
				fired[str(_guns().state(k)["mount"]["name"])] = true
		return fired.size() == 5 and landed.size() == 2 and SimClock.now() - t0 > 30.0)
	var names: Array = fired.keys()
	names.sort()
	gut.p("%.0f m off, after %.0f s it had fired %s and landed %s" % [cap.global_position.distance_to(enemy.global_position), SimClock.now() - t0, names, landed])
	assert_eq(names, ["fusion_l", "fusion_r", "neutron_l", "neutron_laser", "neutron_r"])
	assert_true(landed.has(HitInfo.CAUSE_BEAM) and landed.has(HitInfo.CAUSE_BOLT), "beams and bolts land")
	assert_eq(own_hits, [] as Array[String], "and none on itself")
	assert_gt((-cap.global_basis.z).dot(cap.global_position.direction_to(enemy.global_position)), 0.99, "its bow is on it")


func test_left_to_its_brain_it_holds_its_beam_on_a_broadside_ship_until_its_charge_is_used_up() -> void:
	var cap: CapitalShip = _spawn(STAR, ISA, 2000.0, 0.0, 0.0, true)
	var enemy: CapitalShip = _target(&"ea_hyperion", 5500.0, 0.0, 90.0)  # its middle an open truss
	if cap == null or enemy == null:
		return
	await wait_physics_frames(3)
	var beam: int = _beams().beams_of(cap)[0]
	var lit: Array[float] = []  # how long each time it was on, s
	var was: Array[bool] = [false]
	_beams().set_hit_log(true)
	await _fly(39.0, func() -> bool:
		var on: bool = int(_beams().state(beam)["phase"]) == CapitalBeams.PHASE_FIRING
		if on and not was[0]:
			lit.append(0.0)
		if on:
			lit[-1] += get_physics_process_delta_time()
		was[0] = on
		return false)
	var landed: float = 0.0
	for hit: Array in _beams().hit_log():
		landed += float(hit[3]) if int(hit[2]) == cap.get_instance_id() else 0.0
	_beams().set_hit_log(false)
	var charge: float = (_beams().state(beam)["mount"]["packed"] as PackedFloat64Array)[1]
	gut.p("lit for %s s, landing %.2f full charges in 39 s" % [lit, landed / charge])
	assert_eq(lit.size(), 6, "a charge every 6.5 s")
	for s: float in lit:
		assert_almost_eq(s, 5.0, 0.05, "until its charge was used up")
	assert_almost_eq(landed, 6.0 * charge, 0.02 * charge, "what its pulses did: one cycle's damage a charge")


func test_its_two_nials_leave_through_the_door_and_come_home() -> void:
	var cap: CapitalShip = _spawn(STAR, ISA, 3000.0)
	if cap == null:
		return
	_beams().hold(cap, true)
	_guns().hold(cap, true)
	var h: CapitalHangar = cap.hangar
	h.auto = false
	assert_eq(h.stock_from_loadout(), 2)
	h.prepare_pool()
	var let_go: Array[Vector3] = []
	var shut_at: Array[bool] = []
	h.launched.connect(func(craft: Ship) -> void:
		let_go.append(cap.global_transform.affine_inverse() * craft.global_position)
		shut_at.append(not cap.bay_door_open("bay")))
	var lowest: Array[float] = [1.0]
	var health: Callable = func() -> void:
		for entry: Dictionary in h.craft_out():
			lowest[0] = minf(lowest[0], (entry["combatant"] as Combatant).damageable.hull.fraction())
	assert_eq(h.launch_wing(), 2)
	await _fly(60.0, func() -> bool:
		health.call()
		return h.out_count() == 2 and h.queued_count() == 0 and not h.is_launching())
	assert_eq(h.out_count(), 2, "both out")
	assert_eq(shut_at, [false, false] as Array[bool], "through an open door")
	for at: Vector3 in let_go:
		assert_gt(at.z, 150.0, "let go past the fins' tips: %s" % at)
		assert_lt(Vector2(at.x, at.y).length(), 5.0, "on the bay's line")
	await _fly(15.0, func() -> bool:
		health.call()
		return not cap.bay_door_open("bay") and not (cap.bay_doors["bay"] as BayDoorNode).is_rolling())
	assert_eq((cap.bay_doors["bay"] as BayDoorNode).amount, 0.0, "and the door shut behind them")
	for entry: Dictionary in h.craft_out():
		assert_eq((entry["combatant"] as Combatant).faction, ISA)
	assert_eq(h.recall_all(), 2)
	var t0: float = SimClock.now()
	await _fly(300.0, func() -> bool:
		health.call()
		return h.out_count() == 0, SPEED_UP)
	gut.p("home again after %.0f s" % (SimClock.now() - t0))
	assert_eq([h.out_count(), h.recoveries, int(h.stock[&"minbari_nial"])], [0, 2, 2], "both aboard again")
	assert_eq(lowest[0], 1.0, "without a scratch")


func test_the_crew_shuttle_docks_at_its_belly_and_leaves_again() -> void:
	var cap: CapitalShip = _spawn(STAR, ISA, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var dock: ShipDock = cap.dock
	assert_not_null(dock, "it has a dock")
	if dock == null:
		return
	assert_eq([dock.ports.collar_count(), dock.free_berths()], [1, 0], "one collar; its bay is its Nials' alone")
	var why: Array[String] = []
	var shuttle: Combatant = main.ship_docks.send_craft(dock, &"ea_shuttle", -1, why)
	assert_not_null(shuttle, "the shuttle is sent: %s" % [why])
	if shuttle == null:
		return
	await _fly(300.0, func() -> bool: return dock.docked_count() == 1)
	assert_eq(dock.docked_count(), 1, "it hangs on the collar: %s" % [dock.describe_visits()])
	assert_gt((cap.global_basis.inverse() * -shuttle.ship.global_basis.z).dot(Vector3.DOWN), 0.999, "nose down")
	assert_eq(main.ship_docks.undock_ship(shuttle.display_name), "")
	await _fly(200.0, func() -> bool: return dock.undockings == 1)
	assert_eq([dock.dockings, dock.undockings, dock.given_up], [1, 1, 0], "on and off again")
	assert_eq(shuttle.damageable.hull.fraction(), 1.0, "without a scratch")


func test_it_opens_its_own_point_and_leaves_by_it() -> void:
	var cap: CapitalShip = _spawn(STAR, ISA, 5000.0, 0.0, 0.0, true)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(cap.can_open_jump_point())
	assert_almost_eq(cap.jump_drive.recharge_s, 60.0, 1e-6, "a cruiser's drive")
	_hurt(cap)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(90.0, func() -> bool: return not brains.withdrawing_via(cap).is_empty())
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	await _fly(300.0, func() -> bool: return gone[0], FAST)
	assert_true(gone[0], "it went through and left play")


# Its own hull hurt enough to want out.
func _hurt(cap: CapitalShip) -> void:
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)


# Console hits on `section` until it is lost: a hit next to one of its mounts takes the mount first.
func _blow(cap: CapitalShip, section: String) -> void:
	assert_true(DebugConsole.registry.execute("capital focus %s" % cap.name)[0].ok)
	var s: CapitalSection = cap.damage.sections[section]
	for i: int in 12:
		if s.lost() or cap.damageable.hull.destroyed:
			return
		assert_true(DebugConsole.registry.execute("capital damage %s %.0f" % [section, s.max_hp + 1.0])[0].ok)
	assert_true(s.lost(), "%s is lost" % section)


func test_it_dies_by_its_plan_when_its_reactor_is_lost() -> void:
	var cap: CapitalShip = _spawn(STAR, ISA, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var destroyed: Array[CapitalBody] = []
	main.director.capital_destroyed.connect(func(c: CapitalBody, _info: HitInfo) -> void: destroyed.append(c))
	for section: String in cap.damage.sections:
		assert_not_null(cap.chunk_mesh(section), "a break-up chunk for %s" % section)
	_blow(cap, "bay")
	_blow(cap, "pod_r")
	await wait_physics_frames(2)
	assert_false(cap.damageable.hull.destroyed, "it lives on without its bay and a pod")
	assert_almost_eq(cap.damage.engine_share(), 0.6, 1e-6, "with the other pod and the belly's drive")
	assert_false(cap.damage.bay_works("bay"))
	_blow(cap, "reactor")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed, "its reactor lost, it blows up")
	assert_eq(destroyed, [cap] as Array[CapitalBody], "the destruction director took its death")
	assert_false(cap.visible, "it left play")
	assert_false(CapitalFlight.of(main.world).flown.has(cap), "out of the flight step")
	assert_gt(main.world.find_children("*", "CapitalChunk", true, false).size(), 0, "its pieces drift apart")
