extends GutTest
## The Brakiri Avioki (1 000 m) in the real main scene, on its generated assets: it spawns from its catalog entry with the
## model's own guns and no interceptors, handles as the Hyperion does for its mass, flies on its mains and turns about to brake
## (no retros), fires its four heavy pulse lasers straight ahead at capitals only, turning the whole ship onto its target
## and, left to its brain, pitching the bow up until those guns' line meets it, spreads its four light pulse lasers over fighters within their swing, leaves by its own jump point and dies by its plan.

const AVIOKI: StringName = &"brakiri_avioki"
const BRAKIRI: StringName = &"brakiri"
const HEAVY: String = "pulse_heavy"
const LIGHT: String = "pulse_light"
## The light guns' swing each way round their leaning axis, deg (the model's gimbal).
const SWING_DEG: float = 15.0
## A helm lets a smaller velocity change than this be, m/s.
const COASTS_BELOW: float = 1.0
## The planned damage a second of its guns together (Q187).
const PLANNED_DPS: float = 89.2
## How far below its middle the heavy guns' lines run, m (the pods hang low).
const POD_DROP_M: float = -123.0
const SPEED_UP: float = 4.0
const FAST: float = 8.0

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
	BlastResolver.set_hit_log(false)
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


# A point `ahead_m` along the player's nose and `side_m` to its right.
func _ahead(ahead_m: float, side_m: float = 0.0, up_m: float = 0.0) -> Vector3:
	return main.ship.global_position - main.ship.global_basis.z * ahead_m + main.ship.global_basis.x * side_m \
			+ main.ship.global_basis.y * up_m


# A capital at `_ahead(ahead_m, side_m, up_m)`, its bow along the player's turned by `yaw_deg`. It holds still there, or is
# left to its brain.
func _spawn(type: StringName, faction: StringName, ahead_m: float, side_m: float = 0.0, yaw_deg: float = 0.0,
		brain: bool = false, up_m: float = 0.0) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var basis: Basis = main.ship.global_basis.rotated(main.ship.global_basis.y, deg_to_rad(yaw_deg))
	main.world.spawn(cap, main.world.to_universe(_ahead(ahead_m, side_m, up_m)), basis)
	if not brain:
		cap.set_course(-basis.z, rest)
	return cap


# A raider fighter that sits still and cannot die, placed at `at`.
func _raider(at: Vector3) -> Combatant:
	var before: Array[Combatant] = main.ships.alive(ShipPool.DEFAULT_TYPE).duplicate()
	assert_true(DebugConsole.registry.execute("spawn raider idle 900")[0].ok)
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		if not before.has(c):
			c.damageable.hull.max_hp = 1.0e6
			c.damageable.hull.hp = 1.0e6
			_place(c, at)
			return c
	return null


func _place(c: Combatant, at: Vector3) -> void:
	c.ship.global_transform = Transform3D(main.ship.global_basis, at)
	c.ship.linear_velocity = main.world.rest_velocity()
	c.ship.angular_velocity = Vector3.ZERO
	SimCore.touch_moved(c.ship)


# `cap`'s mounts by name: their place in the guns' rows.
func _mounts(cap: CapitalShip) -> Dictionary:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var out: Dictionary = {}
	for k: int in guns.mounts_of(cap):
		out[str((guns.state(k)["mount"] as Dictionary)["name"])] = k
	return out


# The rows of `mounts` (name to row) whose names start with `prefix`.
func _guns(mounts: Dictionary, prefix: String) -> Array[int]:
	var out: Array[int] = []
	for mount: String in mounts:
		if mount.begins_with(prefix):
			out.append(int(mounts[mount]))
	return out


# Deg, how far gun `k` of `cap` points off straight ahead (a fixed mount's elevation is measured up to its axis).
func _off_ahead_deg(k: int) -> float:
	return 90.0 - rad_to_deg(float(CapitalGuns.of(main.world).state(k)["elevation"]))


# Console hits on `section` until it is lost: a hit next to one of its mounts takes the mount first.
func _blow(cap: CapitalShip, section: String) -> void:
	assert_true(DebugConsole.registry.execute("capital focus %s" % cap.name)[0].ok)
	var s: CapitalSection = cap.damage.sections[section]
	for i: int in 12:
		if s.lost() or cap.damageable.hull.destroyed:
			return
		assert_true(DebugConsole.registry.execute("capital damage %s %.0f" % [section, s.max_hp + 1.0])[0].ok)
	assert_true(s.lost(), "%s is lost" % section)


func _hurt(cap: CapitalShip, fraction: float) -> void:
	cap.damageable.hull.hp = fraction * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)


func test_it_spawns_from_its_catalog_entry_with_the_models_guns_and_no_interceptors() -> void:
	var cap: CapitalShip = _spawn(AVIOKI, BRAKIRI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq(cap.faction, BRAKIRI)
	assert_eq(cap.capital_class, &"destroyer")
	assert_true(ShipCatalog.data().is_also_civilian(AVIOKI), "a warship that doubles as a transport (Q110)")
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(AVIOKI))["hull"]), "the loadout's hull points")
	assert_eq(cap.damageable.hull.max_hp, cap.spec.hull_max)
	assert_eq(CapitalPropulsion.main_count(cap.layout), 2, "an engine in each pod")
	assert_eq(cap.damage.sections.size(), 14, "its fourteen sections take damage")
	assert_eq(cap.linear_damp_mode, RigidBody3D.DAMP_MODE_REPLACE)
	assert_eq([cap.linear_damp, cap.angular_damp], [0.0, 0.0], "no damping")
	var count: Dictionary = {}
	for m: Dictionary in CapitalGunMounts.of_hardpoints(cap.hardpoints(), AVIOKI):
		count[m["weapon"]] = int(count.get(m["weapon"], 0)) + 1
		assert_eq(bool(m["spread"]), m["weapon"] == "brakiri_pulse_laser", "%s: the light guns spread" % m["name"])
		assert_eq(bool(m["capitals_only"]), m["weapon"] == "brakiri_pulse_laser_heavy", "%s: the heavy guns keep to capitals" % m["name"])
	assert_eq(count, {"brakiri_pulse_laser_heavy": 4, "brakiri_pulse_laser": 4}, "the model's eight guns")
	assert_true(CapitalGunMounts.interceptors_of(cap.hardpoints(), AVIOKI).is_empty(), "no interceptors")
	assert_true(MineLayers.of_hardpoints(cap.hardpoints(), AVIOKI).is_empty(), "no mines")
	assert_null(cap.hangar, "no bays, no fighters")
	var dps: float = 0.0
	for weapon: String in count:
		var row: Dictionary = CapitalData.weapon_entry(weapon)
		dps += int(count[weapon]) * float(row["damage"]) * float(row.get("barrels", 1)) * float(row.get("burst", 1)) / float(row["cycle_s"])
	assert_almost_eq(dps, PLANNED_DPS, 1.0, "the planned damage a second, kept")


func test_it_handles_as_the_hyperion_does_for_its_mass_with_side_thrust_for_retros() -> void:
	var like: ShipSpec = load("res://assets/ships/ea_hyperion.tres") as ShipSpec
	var spec: ShipSpec = load("res://assets/ships/%s.tres" % AVIOKI) as ShipSpec
	assert_almost_eq(spec.pod_main_thrust / spec.mass, like.pod_main_thrust / like.mass, 0.01, "ahead")
	for axis: int in 2:
		assert_almost_eq(spec.rcs_force_max[axis] / spec.mass, like.rcs_force_max[axis] / like.mass, 0.01, "sideways %d" % axis)
	for axis: int in 3:
		var turn: float = spec.rcs_torque_max[axis] / spec.inertia[axis]
		assert_almost_eq(turn / (like.rcs_torque_max[axis] / like.inertia[axis]), 1.0, 0.01, "turn build-up on axis %d" % axis)
		assert_eq(spec.rate_max[axis], like.rate_max[axis], "top turn rate on axis %d" % axis)
	assert_almost_eq(spec.pod_retro_thrust / spec.pod_main_thrust, 0.1, 1e-6, "a weak retro push: it still turns about to brake")
	assert_true(spec.can_open_jump_point)


func test_it_flies_on_its_mains_and_turns_about_to_brake() -> void:
	var rest: Vector3 = main.world.rest_velocity()
	var ahead: Vector3 = -main.ship.global_basis.z
	var cap: CapitalShip = _spawn(AVIOKI, BRAKIRI, 5000.0)
	if cap == null:
		return
	cap.set_course(ahead, rest + ahead * 10.0)
	await _fly(40.0)
	assert_true(CapitalFlight.of(main.world).flown.has(cap), "the native step flew it")
	assert_gt((cap.linear_velocity - rest).dot(ahead), 9.0, "its mains brought it up toward 10 m/s")
	cap.set_course(ahead, rest)
	var least_bow: Array[float] = [1.0]
	await _fly(400.0, func() -> bool:
		least_bow[0] = minf(least_bow[0], (-cap.global_basis.z).dot(ahead))
		return not cap.helm_flipping() and (cap.linear_velocity - rest).length() < COASTS_BELOW, FAST)
	assert_lt((cap.linear_velocity - rest).length(), COASTS_BELOW, "stopped")
	assert_lt(least_bow[0], -0.9, "it turned about to burn against its motion")


func test_its_heavy_guns_fire_straight_ahead_at_a_capital_never_at_fighters_and_never_hit_itself() -> void:
	CapitalHangar.stocked_on_spawn = false  # the Omega launches nothing
	var cap: CapitalShip = _spawn(AVIOKI, BRAKIRI, 1000.0)
	if cap == null:
		return
	var forward: Vector3 = -main.ship.global_basis.z
	var raiders: Array[Combatant] = []
	# A fighter on each side's heavy line, below the ship's middle as the pods are.
	for i: int in 2:
		raiders.append(_raider(cap.global_position + forward * (2500.0 + 300.0 * i) + main.ship.global_basis.x * (324.0 * (2 * i - 1))
				+ main.ship.global_basis.y * POD_DROP_M))
	var own_hits: Array[String] = []
	cap.section_hit.connect(func(section: String, _info: HitInfo) -> void: own_hits.append(section))
	await wait_physics_frames(2)
	var mounts: Dictionary = _mounts(cap)
	assert_eq(mounts.size(), 8, "eight guns on the rows")
	await _fly(12.0)
	for k: int in _guns(mounts, HEAVY):
		assert_eq(int(CapitalGuns.of(main.world).state(k)["shots"]), 0, "heavy gun %d: no shot at the fighters ahead" % k)
	for r: Combatant in raiders:
		main.ships.release(r)
	# A capital across its bow 4 km out, on the heavy lines: every heavy gun fires and lands.
	var target: CapitalShip = _spawn(&"ea_omega", Factions.RAIDERS, 5000.0, 0.0, 90.0, false, POD_DROP_M)
	if target == null:
		return
	target.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(target, true)
	CapitalGuns.of(main.world).hold_interceptors(target, true)
	CapitalBeams.of(main.world).hold(target, true)
	var bolt: float = WeaponSpec.of_weapon(&"brakiri_pulse_laser_heavy").damage
	var landed: Array[int] = [0]
	target.section_hit.connect(func(_section: String, info: HitInfo) -> void:
		landed[0] += 1 if info.shooter_id == cap.get_instance_id() and is_equal_approx(info.damage, bolt) else 0)
	var before: Dictionary = {}
	for k: int in _guns(mounts, HEAVY):
		before[k] = int(CapitalGuns.of(main.world).state(k)["shots"])
	await _fly(25.0)
	for k: int in _guns(mounts, HEAVY):
		assert_gt(int(CapitalGuns.of(main.world).state(k)["shots"]), int(before[k]), "heavy gun %d fires at the capital" % k)
	assert_gte(landed[0], 8, "its heavy bolts land 4 km ahead")
	assert_eq(own_hits, [] as Array[String], "nothing it fires hits itself")
	gut.p("heavy bolts landed: %d" % landed[0])


func test_its_light_guns_spread_over_fighters_inside_their_swing() -> void:
	var cap: CapitalShip = _spawn(AVIOKI, BRAKIRI, 1000.0)
	if cap == null:
		return
	await wait_physics_frames(2)
	var mounts: Dictionary = _mounts(cap)
	var lights: Array[int] = _guns(mounts, LIGHT)
	assert_eq(lights.size(), 4)
	# A fighter 1.5 km out along each light gun's own leaning line.
	var raiders: Array[Combatant] = []
	for m: Dictionary in CapitalGunMounts.of_hardpoints(cap.hardpoints(), AVIOKI):
		if m["weapon"] == "brakiri_pulse_laser":
			var at: Vector3 = cap.global_transform * (Vector3(m["position"]) + Vector3(m["axis"]) * 1500.0)
			raiders.append(_raider(at))
	var widest: Array[float] = [0.0]
	var watch: Callable = func() -> bool:
		for k: int in lights:
			widest[0] = maxf(widest[0], _off_ahead_deg(k))
		return false
	await _fly(6.0, watch)
	var held: Dictionary = {}
	var fired: int = 0
	for k: int in lights:
		var s: Dictionary = CapitalGuns.of(main.world).state(k)
		held[int(s["target"])] = int(held.get(int(s["target"]), 0)) + 1
		fired += 1 if int(s["shots"]) > 0 else 0
	assert_eq(held.size(), 4, "four guns, four fighters: one each (%s)" % held)
	assert_eq(fired, 4, "every light gun fires")
	# Two of them gone: the four guns share the two left evenly.
	for i: int in 2:
		main.ships.release(raiders[i])
	await _fly(4.0, watch)
	held.clear()
	for k: int in lights:
		var target: int = int(CapitalGuns.of(main.world).state(k)["target"])
		held[target] = int(held.get(target, 0)) + 1
	for i: int in range(2, 4):
		assert_eq(int(held.get(raiders[i].ship.get_instance_id(), 0)), 2, "two guns on each fighter left (%s)" % held)
	assert_lte(widest[0], SWING_DEG + 0.1, "no light gun swings past its gimbal")
	gut.p("the widest swing %.1f deg" % widest[0])


func test_left_to_its_brain_it_turns_the_whole_ship_to_bring_a_capital_onto_its_heavy_guns() -> void:
	CapitalHangar.stocked_on_spawn = false  # the carrier launches nothing
	var cap: CapitalShip = _spawn(AVIOKI, BRAKIRI, 3000.0, 0.0, 0.0, true)
	# Abeam, held silent: a hull longer than the 650 m between the pods, so the parallel heavy lines can cross it.
	var target: CapitalShip = _spawn(&"ea_hyperion", Factions.RAIDERS, 3000.0, 4000.0)
	if cap == null or target == null:
		return
	target.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(target, true)
	CapitalGuns.of(main.world).hold_interceptors(target, true)
	CapitalBeams.of(main.world).hold(target, true)
	var off_bow: Callable = func() -> float:
		return rad_to_deg((-cap.global_basis.z).angle_to(target.global_position - cap.global_position))
	var at_start: float = off_bow.call()
	var bolt: float = WeaponSpec.of_weapon(&"brakiri_pulse_laser_heavy").damage
	var first_hit_off: Array[float] = [-1.0]
	target.section_hit.connect(func(_section: String, info: HitInfo) -> void:
		if first_hit_off[0] < 0.0 and info.shooter_id == cap.get_instance_id() and is_equal_approx(info.damage, bolt):
			first_hit_off[0] = off_bow.call())
	var t0: float = SimClock.now()
	await _fly(300.0, func() -> bool: return first_hit_off[0] >= 0.0, FAST)
	assert_almost_eq(at_start, 90.0, 2.0, "the target starts abeam")
	assert_true(first_hit_off[0] >= 0.0, "its heavy guns hit")
	assert_lt(first_hit_off[0], 10.0, "once the whole ship had turned its bow onto the target")
	gut.p("first heavy hit %.0f s after the target came abeam, %.1f deg off the bow" % [SimClock.now() - t0, first_hit_off[0]])


func test_its_brain_aims_the_bow_high_so_the_heavy_guns_hit_a_hull_at_its_own_height() -> void:
	CapitalHangar.stocked_on_spawn = false  # no fighters left behind where the next target is spawned
	# How it lies, and how high over its middle the solid hull is that the bow goes for (the Hyperion's middle is an open truss).
	for sight: Array in [[&"raider_strike_carrier", 180.0, 5.0], [&"raider_strike_carrier", 90.0, 5.0], [&"ea_nova", 90.0, 0.0],
			[&"ea_hyperion", 90.0, -20.0]]:
		var target: CapitalShip = _spawn(sight[0], Factions.RAIDERS, 7200.0, 0.0, sight[1])
		var cap: CapitalShip = _spawn(AVIOKI, BRAKIRI, 3000.0, 0.0, 0.0, true)  # at the range it holds: no flip to open it
		if cap == null or target == null:
			return
		target.damageable.invulnerable = true
		CapitalGuns.of(main.world).hold(target, true)
		CapitalGuns.of(main.world).hold_interceptors(target, true)
		CapitalBeams.of(main.world).hold(target, true)
		var hits: Array[int] = [0]
		target.section_hit.connect(func(_section: String, info: HitInfo) -> void:
			hits[0] += 1 if info.shooter_id == cap.get_instance_id() and info.damage > 30.0 else 0)
		await _fly(40.0, func() -> bool: return hits[0] >= 12)
		assert_gte(hits[0], 12, "%s lying at %.0f deg: its heavy guns hit it" % [sight[0], sight[1]])
		var way: Vector3 = target.global_position - cap.global_position
		var over_deg: float = rad_to_deg(asin((-cap.global_basis.z).dot(main.ship.global_basis.y)))
		assert_almost_eq(over_deg, rad_to_deg(asin((123.4 + float(sight[2])) / way.length())), 0.1,
				"its bow points over it, so the guns' line meets it")
		cap.queue_free()
		target.queue_free()
		await wait_physics_frames(3)


func test_it_opens_its_own_point_fifteen_hundred_meters_ahead_and_leaves_by_it() -> void:
	var cap: CapitalShip = _spawn(AVIOKI, BRAKIRI, 5000.0, 0.0, 0.0, true)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(cap.can_open_jump_point())
	assert_almost_eq(cap.jump_drive.recharge_s, CapitalData.jump_recharge_s(&"destroyer"), 1e-6, "a destroyer's recharge")
	var bow: float = float((MeshAssets.read_manifest(String(AVIOKI))["aabb_min"] as Array)[2])
	var anchor: Vector3 = cap.jump_anchor["position"]
	assert_almost_eq(bow - anchor.z, 1500.0, 1.0, "its point stands 1 500 m ahead of the bow")
	_hurt(cap, 0.25)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(20.0, func() -> bool: return not brains.withdrawing_via(cap).is_empty())
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	await _fly(600.0, func() -> bool: return gone[0], FAST)
	assert_true(gone[0], "it went through and left play")


func test_it_dies_by_its_plan_its_reactor_lost() -> void:
	var cap: CapitalShip = _spawn(AVIOKI, BRAKIRI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var destroyed: Array[CapitalBody] = []
	main.director.capital_destroyed.connect(func(c: CapitalBody, _info: HitInfo) -> void: destroyed.append(c))
	var names: Array[String] = []
	for raw: Variant in MeshAssets.read_manifest(String(AVIOKI)).get("sections", []):
		names.append(str((raw as Dictionary)["name"]))
	assert_eq(names.size(), 14)
	for section: String in names:
		assert_not_null(cap.chunk_mesh(section), "a break-up chunk for %s" % section)
	_blow(cap, "pod_r")
	await wait_physics_frames(2)
	assert_false(cap.damageable.hull.destroyed, "it lives on without a pod")
	for mount: String in ["pulse_heavy_upper_r", "pulse_heavy_lower_r", "pulse_light_upper_r", "pulse_light_lower_r"]:
		assert_false(cap.mount_works(mount), "the pod took its %s" % mount)
	assert_true(cap.mount_works("pulse_heavy_upper_l"))
	_blow(cap, "reactor")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed, "its reactor lost, it blows up")
	assert_eq(destroyed, [cap] as Array[CapitalBody], "the destruction director took its death")
	assert_false(cap.visible, "it left play")
	assert_false(cap.surfaces_held(), "its sections are gone from the core")
	assert_false(CapitalFlight.of(main.world).flown.has(cap), "and from the flight step")
