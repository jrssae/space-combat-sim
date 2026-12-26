extends GutTest
## The Vree Xill (500 m) in the real main scene, on its generated assets: it spawns from its catalog entry with the belly battery and no
## other weapon, its firing hub and its drive ring turn opposite ways, the fifteen cannons rain unevenly straight down onto a capital
## below and never fire at one level with it or above, its captain rolls the belly onto its target by itself, and it dies by its plan.

const XILL: StringName = &"vree_xill"
const VREE: StringName = &"vree"
const CANNONS: int = 15
const SECTIONS: int = 9
## The planned damage a second of its cannons together.
const PLANNED_DPS: float = 112.5
## The cannons' swing each way round straight down, deg.
const SWING_DEG: float = 10.0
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


# `cap`'s mounts by name: their place in the guns' rows.
func _mounts(cap: CapitalShip) -> Dictionary:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var out: Dictionary = {}
	for k: int in guns.mounts_of(cap):
		out[str((guns.state(k)["mount"] as Dictionary)["name"])] = k
	return out


# Console hits on `section` until it is lost: a hit next to one of its mounts takes the mount first.
func _blow(cap: CapitalShip, section: String) -> void:
	assert_true(DebugConsole.registry.execute("capital focus %s" % cap.name)[0].ok)
	var s: CapitalSection = cap.damage.sections[section]
	for i: int in 12:
		if s.lost() or cap.damageable.hull.destroyed:
			return
		assert_true(DebugConsole.registry.execute("capital damage %s %.0f" % [section, s.max_hp + 1.0])[0].ok)
	assert_true(s.lost(), "%s is lost" % section)


# A silent capital that cannot die, `ahead_m` ahead of the player and `up_m` over its height, broadside on.
func _target(ahead_m: float, up_m: float) -> CapitalShip:
	var target: CapitalShip = _spawn(&"ea_hyperion", Factions.RAIDERS, ahead_m, 0.0, 90.0, false, up_m)
	if target == null:
		return null
	target.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(target, true)
	CapitalGuns.of(main.world).hold_interceptors(target, true)
	CapitalBeams.of(main.world).hold(target, true)
	return target


func _shots(cap: CapitalShip) -> Array[int]:
	var out: Array[int] = []
	for k: int in _mounts(cap).values():
		out.append(int(CapitalGuns.of(main.world).state(k)["shots"]))
	return out


# How far the belly points off `target`, deg.
func _off_belly_deg(cap: CapitalShip, target: Node3D) -> float:
	return rad_to_deg((-cap.global_basis.y).angle_to(target.global_position - cap.global_position))


func test_it_spawns_from_its_catalog_entry_with_its_battery_and_nothing_else() -> void:
	var cap: CapitalShip = _spawn(XILL, VREE, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq([cap.faction, cap.capital_class], [VREE, &"cruiser"])
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(XILL))["hull"]), "the loadout's hull points")
	assert_eq(cap.damageable.hull.max_hp, cap.spec.hull_max)
	assert_eq(cap.damage.sections.size(), SECTIONS, "its sections take damage")
	assert_eq(cap.linear_damp_mode, RigidBody3D.DAMP_MODE_REPLACE)
	assert_eq([cap.linear_damp, cap.angular_damp], [0.0, 0.0], "no damping")
	assert_true(CapitalPropulsion.is_gravitic(cap.spec), "a gravity drive")
	assert_false(cap.can_open_jump_point(), "it leaves by a gate")
	assert_null(cap.hangar, "no bays, no fighters")
	assert_true(CapitalGunMounts.interceptors_of(cap.hardpoints(), XILL).is_empty(), "no interceptors")
	assert_true(MineLayers.of_hardpoints(cap.hardpoints(), XILL).is_empty(), "no mines")
	var mounts: Array[Dictionary] = CapitalGunMounts.of_hardpoints(cap.hardpoints(), XILL)
	assert_eq(mounts.size(), CANNONS)
	for m: Dictionary in mounts:
		assert_eq([m["weapon"], m["section"], m["on_axis"], m["half_deg"]], ["vree_antimatter", "battery", true, SWING_DEG], m["name"])
		assert_almost_eq((m["axis"] as Vector3).dot(Vector3.DOWN), 1.0, 1e-5, "%s looks straight down" % m["name"])
	var spec: WeaponSpec = WeaponSpec.of_weapon(&"vree_antimatter")
	assert_almost_eq(CANNONS * spec.damage / spec.shot_interval_s, PLANNED_DPS, 0.1, "the planned damage a second")


func test_the_hub_and_the_drive_ring_turn_opposite_ways() -> void:
	var cap: CapitalShip = _spawn(XILL, VREE, 3000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var spins: Dictionary = {}
	for rotor: CapitalRotor in cap.rotors:
		assert_almost_eq(rotor.axis.dot(Vector3.UP), 1.0, 1e-5, "%s turns about the ship's upright" % rotor.piece_name)
		spins[rotor.piece_name] = rotor.spin_rad_s
	assert_eq(spins.size(), 2)
	# Clockwise as seen from below is a positive turn about up.
	assert_gt(float(spins.get("hub", 0.0)), 0.0, "the firing hub, clockwise from below")
	assert_lt(float(spins.get("drive", 0.0)), 0.0, "the drive ring, counterclockwise")
	var before: Array = cap.rotors.map(func(r: CapitalRotor) -> float: return r.angle)
	await _fly(2.0)
	for i: int in cap.rotors.size():
		var turned: float = wrapf(cap.rotors[i].angle - float(before[i]), -PI, PI)
		assert_eq(signf(turned), signf(cap.rotors[i].spin_rad_s), "%s turns its way" % cap.rotors[i].piece_name)


func test_its_battery_rains_on_a_capital_below_and_never_on_one_level_or_above() -> void:
	CapitalHangar.stocked_on_spawn = false
	var cap: CapitalShip = _spawn(XILL, VREE, 3000.0)
	if cap == null:
		return
	var own_hits: Array[String] = []
	cap.section_hit.connect(func(section: String, _info: HitInfo) -> void: own_hits.append(section))
	for place: Array in [[4800.0, 0.0], [3000.0, 1800.0]]:  # level, dead ahead; straight above
		var other: CapitalShip = _target(place[0], place[1])
		await _fly(8.0)
		assert_eq(_shots(cap).max(), 0, "nothing at a capital %.0f m up" % place[1])
		other.queue_free()
		await wait_physics_frames(3)
	var target: CapitalShip = _target(3000.0, -1800.0)
	if target == null:
		return
	var landed: Array[int] = [0]
	target.section_hit.connect(func(_section: String, info: HitInfo) -> void:
		landed[0] += 1 if info.shooter_id == cap.get_instance_id() else 0)
	var flare: BatteryFlare = BatteryFlare.of(cap)
	assert_false(flare.visible, "no light under the hub while it holds its fire")
	var brightest: Array[float] = [0.0]
	await _fly(12.0, func() -> bool:
		brightest[0] = maxf(brightest[0], flare.level)
		return false)
	var shots: Array[int] = _shots(cap)
	assert_gte(int(shots.min()), 36, "every cannon fires at its rate (%s)" % [shots])
	assert_lte(int(shots.max()), 62, "and none faster (%s)" % [shots])
	assert_gte(landed[0], 440, "its bolts land")
	assert_gt(brightest[0], 0.5, "its shots raise the ball of light under the hub")
	CapitalGuns.of(main.world).hold(cap, true)
	await _fly(3.0)
	assert_false(flare.visible, "and it is out when they stop")
	assert_eq(own_hits, [] as Array[String], "nothing it fires hits itself")
	gut.p("bolts landed %d of %d" % [landed[0], shots.reduce(func(a: int, b: int) -> int: return a + b, 0)])


func test_left_to_its_captain_it_brings_the_belly_onto_a_capital_at_its_own_height() -> void:
	CapitalHangar.stocked_on_spawn = false
	var target: CapitalShip = _target(7000.0, 0.0)
	var cap: CapitalShip = _spawn(XILL, VREE, 3000.0, 0.0, 0.0, true)
	if cap == null or target == null:
		return
	var landed: Array[int] = [0]
	target.section_hit.connect(func(_section: String, info: HitInfo) -> void:
		landed[0] += 1 if info.shooter_id == cap.get_instance_id() else 0)
	assert_almost_eq(_off_belly_deg(cap, target), 90.0, 2.0, "the target starts off its bow, out of the battery's reach")
	var t0: float = SimClock.now()
	await _fly(150.0, func() -> bool: return landed[0] >= 20, FAST)
	assert_gte(landed[0], 20, "its battery hits")
	assert_lt(_off_belly_deg(cap, target), SWING_DEG + 5.0, "with the belly on the target")
	gut.p("20 hits %.0f s after they met, %.1f deg off the belly, %.0f m away" % [SimClock.now() - t0, _off_belly_deg(cap, target),
			cap.global_position.distance_to(target.global_position)])


func test_it_dies_by_its_plan_its_battery_first_and_then_its_reactor() -> void:
	var cap: CapitalShip = _spawn(XILL, VREE, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var destroyed: Array[CapitalBody] = []
	main.director.capital_destroyed.connect(func(c: CapitalBody, _info: HitInfo) -> void: destroyed.append(c))
	for raw: Variant in MeshAssets.read_manifest(String(XILL)).get("sections", []):
		var section: String = str((raw as Dictionary)["name"])
		assert_not_null(cap.chunk_mesh(section), "a break-up chunk for %s" % section)
	_blow(cap, "battery")
	await wait_physics_frames(2)
	assert_false(cap.damageable.hull.destroyed, "it lives on without its battery")
	for k: int in range(1, CANNONS + 1):
		assert_false(cap.mount_works("cannon_%d" % k), "cannon %d went with the battery" % k)
	_blow(cap, "reactor")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed, "its reactor lost, it blows up")
	assert_eq(destroyed, [cap] as Array[CapitalBody], "the destruction director took its death")
	assert_false(CapitalFlight.of(main.world).flown.has(cap), "it is gone from the flight step")
