extends GutTest
## The Vorchan-class warship (304 m) and the Vorchan II (608 m) in the real main scene, on their generated assets: each spawns
## from its catalog entry with its loadout, flies on its mains and turns about to brake (no retros), closes on a hostile and
## hits it, fires both plasma accelerators (the keel one past the beak's tip) in bursts of four without touching itself, swings
## its six wing guns no further than 30 degrees onto targets of their own, drops its mines clear of its tail, leaves by the gate
## (the Vorchan) or its own jump point (the Vorchan II), and dies by its break-up plan.

const SMALL: StringName = &"centauri_vorchan"
const BIG: StringName = &"centauri_vorchan_ii"
const CENTAURI: StringName = &"centauri"
const TYPES: Array[StringName] = [SMALL, BIG]
## The Vorchan II does this many times the Vorchan's damage and takes this many times as much.
const II_TIMES: float = 1.8
## The Vorchan II's handling against the Vorchan's (Q192: about 30 percent less).
const HANDLING_II: float = 0.7
const ACCELERATORS: Array[String] = ["accelerator_top", "accelerator_keel"]
const SWING_DEG: float = 30.0
## Where the six wing guns stand, as a share of the half span.
const WING_GUNS_ACROSS: Array[float] = [-0.81, -0.66, -0.49, 0.49, 0.66, 0.81]
const BURST: int = 4
## A helm lets a smaller velocity change than this be, m/s.
const COASTS_BELOW: float = 1.0
const SPEED_UP: float = 4.0
const FAST: float = 8.0
## A guard against a ship that never gets through the gate, s (not a design bound).
const GATE_GUARD_S: float = 900.0
const GateMeter: GDScript = preload("res://tests/fixtures/gate_crossing_meter.gd")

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
func _ahead(ahead_m: float, side_m: float = 0.0) -> Vector3:
	return main.ship.global_position - main.ship.global_basis.z * ahead_m + main.ship.global_basis.x * side_m


# A capital at `_ahead(ahead_m, side_m)`, its bow along the player's turned by `yaw_deg`. It holds still there, or is left to
# its brain.
func _spawn(type: StringName, faction: StringName, ahead_m: float, side_m: float = 0.0, yaw_deg: float = 0.0,
		brain: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var basis: Basis = main.ship.global_basis.rotated(main.ship.global_basis.y, deg_to_rad(yaw_deg))
	main.world.spawn(cap, main.world.to_universe(_ahead(ahead_m, side_m)), basis)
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


# The wing guns of `mounts` (name to row).
func _wing_guns(mounts: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for mount: String in mounts:
		if mount.begins_with("wing_gun"):
			out.append(int(mounts[mount]))
	return out


# Deg, how far gun `k` of `cap` points off straight ahead (a fixed mount's elevation is measured up to its axis).
func _off_ahead_deg(k: int) -> float:
	return 90.0 - rad_to_deg(float(CapitalGuns.of(main.world).state(k)["elevation"]))


func _blow(cap: CapitalShip, section: String) -> void:
	assert_true(DebugConsole.registry.execute("capital focus %s" % cap.name)[0].ok)
	var hp: float = (cap.damage.sections[section] as CapitalSection).max_hp + 1.0
	assert_true(DebugConsole.registry.execute("capital damage %s %.0f" % [section, hp])[0].ok)


func _hurt(cap: CapitalShip, fraction: float) -> void:
	cap.damageable.hull.hp = fraction * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)


func test_each_spawns_from_its_catalog_entry_with_its_loadout() -> void:
	var damage: Dictionary = {}
	for type: StringName in TYPES:
		var cap: CapitalShip = _spawn(type, CENTAURI, 4000.0, 0.0 if type == SMALL else 2000.0)
		if cap == null:
			return
		await wait_physics_frames(3)
		assert_eq(cap.faction, CENTAURI)
		assert_eq(cap.capital_class, &"cruiser")
		assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(type))["hull"]), "%s: the loadout's hull points" % type)
		assert_eq(cap.damageable.hull.max_hp, cap.spec.hull_max)
		assert_eq(CapitalPropulsion.main_count(cap.layout), 2, "two engines")
		assert_true(cap.surfaces_held())
		assert_eq(cap.damage.sections.size(), 12, "its twelve sections take damage")
		assert_eq(cap.linear_damp_mode, RigidBody3D.DAMP_MODE_REPLACE)
		assert_eq([cap.linear_damp, cap.angular_damp], [0.0, 0.0], "no damping")
		var count: Dictionary = {}
		for m: Dictionary in CapitalGunMounts.of_hardpoints(cap.hardpoints(), type):
			count[m["weapon"]] = int(count.get(m["weapon"], 0)) + 1
			var packed: PackedFloat64Array = m["packed"]
			damage["%s %s" % [type, m["weapon"]]] = packed[2]
			assert_eq(packed[0], 0.0, "%s: a gun, no launcher" % m["name"])
		assert_eq(count, {"centauri_plasma_accelerator": 2, "centauri_light_particle": 6}, "%s: no missiles" % type)
		var mines: Array[Dictionary] = MineLayers.of_hardpoints(cap.hardpoints(), type)
		assert_eq(mines.size(), 1, "one mine drop")
		damage["%s mine" % type] = MineKinds.blast(MineKinds.GUIDED).d0 * float(mines[0]["blast_scale"])
		cap.queue_free()
		await wait_physics_frames(1)
	assert_eq(load("res://assets/ships/centauri_vorchan_ii.tres").hull_max, II_TIMES * load("res://assets/ships/centauri_vorchan.tres").hull_max)
	for weapon: String in ["centauri_plasma_accelerator", "centauri_light_particle", "mine"]:
		assert_almost_eq(float(damage["%s %s" % [BIG, weapon]]), II_TIMES * float(damage["%s %s" % [SMALL, weapon]]), 1e-4, "%s: 1.8 times" % weapon)


func test_each_flies_on_its_mains_and_turns_about_to_brake() -> void:
	var rest: Vector3 = main.world.rest_velocity()
	var caps: Array[CapitalShip] = []
	var ahead: Vector3 = -main.ship.global_basis.z
	for type: StringName in TYPES:
		var cap: CapitalShip = _spawn(type, CENTAURI, 4000.0, 2000.0 * caps.size())
		if cap == null:
			return
		cap.set_course(ahead, rest + ahead * 30.0)
		caps.append(cap)
	await _fly(25.0)
	for cap: CapitalShip in caps:
		assert_true(CapitalFlight.of(main.world).flown.has(cap), "the native step flew it")
		assert_gt((cap.linear_velocity - rest).dot(ahead), 26.0, "%s: its mains brought it up toward 30 m/s" % cap.type_id)
		cap.set_course(ahead, rest)
	var least_bow: Array[float] = [1.0, 1.0]
	await _fly(120.0, func() -> bool:
		var stopped: bool = true
		for i: int in caps.size():
			least_bow[i] = minf(least_bow[i], (-caps[i].global_basis.z).dot(ahead))
			stopped = stopped and not caps[i].helm_flipping() and (caps[i].linear_velocity - rest).length() < COASTS_BELOW
		return stopped)
	for i: int in caps.size():
		assert_lt((caps[i].linear_velocity - rest).length(), COASTS_BELOW, "%s stopped" % caps[i].type_id)
		assert_lt(least_bow[i], -0.9, "%s turned about to burn against its motion: it has no retros" % caps[i].type_id)


func test_both_accelerators_fire_in_bursts_of_four_hit_ahead_and_never_touch_their_own_ship() -> void:
	for type: StringName in TYPES:
		var cap: CapitalShip = _spawn(type, CENTAURI, 3000.0)
		var target: CapitalShip = _spawn(&"ea_omega", Factions.RAIDERS, 6000.0, 0.0, 90.0)  # lying across its bow
		if cap == null or target == null:
			return
		target.damageable.invulnerable = true
		CapitalGuns.of(main.world).hold(target, true)
		CapitalGuns.of(main.world).hold_interceptors(target, true)
		CapitalBeams.of(main.world).hold(target, true)
		CapitalGuns.of(main.world).hold(cap, true)  # until its shots are watched
		var bolt: float = WeaponSpec.of_weapon(&"centauri_plasma_accelerator").damage * CapitalData.weapon_damage_ratio(String(type), "centauri_plasma_accelerator")
		var landed: Dictionary = {"accelerator_top": 0, "accelerator_keel": 0}
		target.section_hit.connect(func(_section: String, info: HitInfo) -> void:
			if info.shooter_id == cap.get_instance_id() and is_equal_approx(info.damage, bolt):
				landed["accelerator_top" if cap.to_local(info.point).y > 0.0 else "accelerator_keel"] += 1)
		var own_hits: Array[String] = []
		cap.section_hit.connect(func(section: String, _info: HitInfo) -> void: own_hits.append(section))
		await wait_physics_frames(2)
		var mounts: Dictionary = _mounts(cap)
		assert_eq(mounts.size(), 8, "two accelerators and six wing guns are on the rows")
		var times: Dictionary = {"accelerator_top": [], "accelerator_keel": []}
		CapitalGuns.of(main.world).hold(cap, false)
		await _fly(20.0, func() -> bool:
			for gun: String in ACCELERATORS:
				var shots: int = int(CapitalGuns.of(main.world).state(int(mounts[gun]))["shots"])
				while (times[gun] as Array).size() < shots:
					(times[gun] as Array).append(SimClock.now())
			return false)
		var spec: WeaponSpec = WeaponSpec.of_weapon(&"centauri_plasma_accelerator")
		for gun: String in ACCELERATORS:
			var at: Array = times[gun]
			assert_gte(at.size(), 2 * BURST, "%s %s fires burst after burst" % [type, gun])
			for i: int in range(1, at.size()):
				var gap: float = float(at[i]) - float(at[i - 1])
				var wanted: float = spec.burst_spacing_s if i % BURST != 0 else spec.shot_interval_s - (BURST - 1) * spec.burst_spacing_s
				assert_almost_eq(gap, wanted, 0.05, "%s %s: four shots, then the cooldown (shot %d)" % [type, gun, i])
			assert_gte(int(landed[gun]), 2 * BURST, "%s: the %s's bolts hit 3 km ahead" % [type, gun])
		assert_eq(own_hits, [] as Array[String], "%s: nothing it fires hits itself" % type)
		assert_eq(cap.damageable.hull.hp, cap.damageable.hull.max_hp)
		gut.p("%s: shots %d and %d, bolts landed %s" % [type, (times["accelerator_top"] as Array).size(), (times["accelerator_keel"] as Array).size(), landed])
		cap.free()
		target.free()
		await wait_physics_frames(2)


func test_the_wing_guns_take_targets_of_their_own_inside_thirty_degrees() -> void:
	var side: Vector3 = main.ship.global_basis.x
	var forward: Vector3 = -main.ship.global_basis.z
	var raiders: Array[Combatant] = []
	for i: int in 6:
		raiders.append(_raider(_ahead(2000.0, 4000.0 + 200.0 * i)))
	for type: StringName in TYPES:
		var cap: CapitalShip = _spawn(type, CENTAURI, 500.0)
		if cap == null:
			return
		# One ahead of each gun, 1.5 km out: each gun takes the fighter nearest to itself.
		for i: int in raiders.size():
			_place(raiders[i], cap.global_position + forward * 1500.0 + side * cap.half_extents().x * WING_GUNS_ACROSS[i])
		await wait_physics_frames(2)
		var guns: Array[int] = _wing_guns(_mounts(cap))
		assert_eq(guns.size(), 6)
		var widest: Array[float] = [0.0]
		var watch: Callable = func() -> bool:
			for k: int in guns:
				widest[0] = maxf(widest[0], _off_ahead_deg(k))
			return false
		await _fly(8.0, watch)
		var taken: Dictionary = {}
		var fired: int = 0
		for k: int in guns:
			var s: Dictionary = CapitalGuns.of(main.world).state(k)
			taken[int(s["target"])] = true
			fired += 1 if int(s["shots"]) > 0 else 0
		assert_eq(taken.size(), 6, "%s: six guns on six targets" % type)
		assert_eq(fired, 6, "%s: every gun fires" % type)
		# Round to 45 degrees off the bow: held for the helm, out of every gun's swing.
		for i: int in raiders.size():
			_place(raiders[i], cap.global_position + forward.rotated(main.ship.global_basis.y, deg_to_rad(-45.0)) * (2000.0 + 40.0 * i))
		await _fly(3.0, watch)
		var before: Array[int] = []
		for k: int in guns:
			before.append(int(CapitalGuns.of(main.world).state(k)["shots"]))
		await _fly(6.0, watch)
		for i: int in guns.size():
			assert_eq(int(CapitalGuns.of(main.world).state(guns[i])["shots"]), before[i], "%s: 45 degrees off, gun %d holds its fire" % [type, i])
		assert_lte(widest[0], SWING_DEG + 0.1, "%s: no gun swings past 30 degrees" % type)
		gut.p("%s: the widest swing %.1f deg" % [type, widest[0]])
		cap.free()
		await wait_physics_frames(2)


func test_the_wing_guns_spread_over_the_fighters_share_when_too_few_and_take_a_capital_only_with_none_in_reach() -> void:
	var side: Vector3 = main.ship.global_basis.x
	var forward: Vector3 = -main.ship.global_basis.z
	CapitalHangar.stocked_on_spawn = false  # the carrier launches nothing: these three are the only fighters
	var raiders: Array[Combatant] = []
	for i: int in 3:
		raiders.append(_raider(_ahead(2000.0, 4000.0 + 200.0 * i)))
	for type: StringName in TYPES:
		var cap: CapitalShip = _spawn(type, CENTAURI, 500.0)
		var carrier: CapitalShip = _spawn(&"raider_strike_carrier", Factions.RAIDERS, 2500.0)  # unarmed, 2 km off the bow
		if cap == null or carrier == null:
			return
		carrier.damageable.invulnerable = true
		# Three fighters for six guns, spread over the wings 1.5 km ahead, between the guns and the carrier.
		for i: int in raiders.size():
			_place(raiders[i], cap.global_position + forward * 1500.0 + side * cap.half_extents().x * (0.7 * float(i - 1)))
		await wait_physics_frames(2)
		var mounts: Dictionary = _mounts(cap)
		var guns: Array[int] = _wing_guns(mounts)
		var ids: Array[int] = []
		for r: Combatant in raiders:
			ids.append(r.ship.get_instance_id())
		var on_fighters: Array[int] = [0]
		var watch: Callable = func() -> bool:
			for gun: String in ACCELERATORS:
				on_fighters[0] += 1 if ids.has(int(CapitalGuns.of(main.world).state(int(mounts[gun]))["target"])) else 0
			return false
		await _fly(4.0, watch)
		var held: Dictionary = {}
		for k: int in guns:
			var target: int = int(CapitalGuns.of(main.world).state(k)["target"])
			held[target] = int(held.get(target, 0)) + 1
		var on_a_fighter: int = 0
		for id: int in ids:
			assert_eq(int(held.get(id, 0)), 2, "%s: the guns that share spread evenly, two on each fighter (%s)" % [type, held])
			on_a_fighter += int(held.get(id, 0))
		assert_eq(on_a_fighter, 6, "%s: three fighters for six guns: they share, every gun on a fighter (%s)" % [type, held])
		assert_false(held.has(carrier.get_instance_id()), "%s: no wing gun on the capital while fighters are in reach" % type)
		# The fighters gone out of reach (behind it): every wing gun takes the capital.
		for i: int in raiders.size():
			_place(raiders[i], cap.global_position - forward * (6000.0 + 200.0 * i))
		await _fly(4.0, watch)
		for k: int in guns:
			assert_eq(int(CapitalGuns.of(main.world).state(k)["target"]), carrier.get_instance_id(), "%s: no fighter in reach, the capital" % type)
		assert_eq(on_fighters[0], 0, "%s: its accelerators never held a fighter" % type)
		cap.free()
		carrier.free()
		await wait_physics_frames(2)


func test_its_accelerators_never_fire_at_fighters_on_their_line() -> void:
	var forward: Vector3 = -main.ship.global_basis.z
	for type: StringName in TYPES:
		var cap: CapitalShip = _spawn(type, CENTAURI, 500.0)
		if cap == null:
			return
		var raiders: Array[Combatant] = []
		for i: int in 2:
			raiders.append(_raider(cap.global_position + forward * (1500.0 + 300.0 * i)))
		var mounts: Dictionary = _mounts(cap)
		await _fly(8.0)
		for gun: String in ACCELERATORS:
			var state: Dictionary = CapitalGuns.of(main.world).state(int(mounts[gun]))
			assert_eq(int(state["shots"]), 0, "%s %s: no shot at the fighters dead ahead" % [type, gun])
			assert_eq(int(state["target"]), 0)
		var wing_shots: int = 0
		for k: int in _wing_guns(mounts):
			wing_shots += int(CapitalGuns.of(main.world).state(k)["shots"])
		assert_gt(wing_shots, 0, "%s: its wing guns take them" % type)
		cap.free()
		for r: Combatant in raiders:
			main.ships.release(r)
		await wait_physics_frames(2)


func test_left_to_its_brain_it_turns_the_whole_ship_to_bring_a_capital_onto_its_accelerators() -> void:
	for type: StringName in TYPES:
		# The hostile capital abeam, 4 km to starboard: in the accelerators' range, 90 degrees off their line.
		var cap: CapitalShip = _spawn(type, CENTAURI, 3000.0, 0.0, 0.0, true)
		var target: CapitalShip = _spawn(&"raider_strike_carrier", Factions.RAIDERS, 3000.0, 4000.0)  # unarmed
		if cap == null or target == null:
			return
		target.damageable.invulnerable = true
		var off_bow: Callable = func() -> float:
			return rad_to_deg((-cap.global_basis.z).angle_to(target.global_position - cap.global_position))
		var at_start: float = off_bow.call()
		var bolt: float = WeaponSpec.of_weapon(&"centauri_plasma_accelerator").damage * CapitalData.weapon_damage_ratio(String(type), "centauri_plasma_accelerator")
		var first_hit_off: Array[float] = [-1.0]
		target.section_hit.connect(func(_section: String, info: HitInfo) -> void:
			if first_hit_off[0] < 0.0 and info.shooter_id == cap.get_instance_id() and is_equal_approx(info.damage, bolt):
				first_hit_off[0] = off_bow.call())
		var t0: float = SimClock.now()
		await _fly(120.0, func() -> bool: return first_hit_off[0] >= 0.0, FAST)
		assert_almost_eq(at_start, 90.0, 2.0, "%s starts with the target abeam" % type)
		assert_true(first_hit_off[0] >= 0.0, "%s: its accelerators hit" % type)
		assert_lt(first_hit_off[0], 10.0, "%s: once the whole ship had turned its bow onto the target" % type)
		gut.p("%s: first accelerator hit %.0f s after the target came abeam, %.1f deg off the bow" % [type, SimClock.now() - t0, first_hit_off[0]])
		cap.free()
		target.free()
		await wait_physics_frames(2)


func test_the_vorchan_handles_like_the_strike_carrier_and_the_ii_seven_tenths_as_well() -> void:
	var carrier: ShipSpec = load("res://assets/ships/raider_strike_carrier.tres") as ShipSpec
	for type: StringName in TYPES:
		var spec: ShipSpec = load("res://assets/ships/%s.tres" % type) as ShipSpec
		var k: float = 1.0 if type == SMALL else HANDLING_II
		assert_almost_eq(spec.pod_main_thrust / spec.mass, k * carrier.pod_main_thrust / carrier.mass, 0.01, "%s: ahead" % type)
		for axis: int in 2:
			assert_almost_eq(spec.rcs_force_max[axis] / spec.mass, k * carrier.rcs_force_max[axis] / carrier.mass, 0.01, "%s: sideways %d" % [type, axis])
		for axis: int in 3:
			var turn: float = spec.rcs_torque_max[axis] / spec.inertia[axis]
			var wanted: float = k * carrier.rcs_torque_max[axis] / carrier.inertia[axis]
			assert_almost_eq(turn / wanted, 1.0, 0.01, "%s: turn rate build-up on axis %d" % [type, axis])
			assert_almost_eq(spec.rate_max[axis], k * carrier.rate_max[axis], 0.01, "%s: top turn rate on axis %d" % [type, axis])
		assert_almost_eq(spec.pod_retro_thrust / spec.pod_main_thrust, 0.1, 1e-6, "%s: a weak retro push, as the carrier" % type)
		assert_true(CapitalPropulsion.has_weak_retros(spec), "%s: it still turns about to brake" % type)


func test_its_mines_leave_the_tail_clear_of_the_hull_and_the_iis_hit_harder() -> void:
	var worst: Dictionary = {}
	for type: StringName in TYPES:
		var cap: CapitalShip = _spawn(type, CENTAURI, 1000.0)
		if cap == null:
			return
		CapitalGuns.of(main.world).hold(cap, true)
		var own_hits: Array[String] = []
		cap.section_hit.connect(func(section: String, _info: HitInfo) -> void: own_hits.append(section))
		cap.damageable.hits_landed.connect(func(_summary: HitSummary) -> void: own_hits.append("blast"))
		var aft: Vector3 = cap.global_basis.z
		var raider: Combatant = _raider(cap.global_position + aft * 2000.0)  # on its tail
		var field: MineField = MineField.battle(main.world)
		var stern: float = INF
		var tail: float = float((MeshAssets.read_manifest(String(type))["aabb_max"] as Array)[2])
		var laid: int = field.mines_laid
		await _fly(5.0, func() -> bool: return field.mines_laid > laid)
		assert_eq(field.mines_laid - laid, 4, "%s: four in a drop" % type)
		var slots: Array[int] = []
		for slot: int in field.capacity:
			if field.is_alive(slot) and int((field.rows.info(slot) as Array)[3]) == cap.get_instance_id():
				slots.append(slot)
				stern = minf(stern, cap.to_local(field.to_global((field.rows.info(slot) as Array)[4])).z)
		assert_eq(slots.size(), 4, "%s: each is its own" % type)
		assert_gt(stern, tail + 10.0, "%s: well aft of the tail" % type)
		gut.p("%s: the tail ends %.0f m aft, its mines start %.0f m aft" % [type, tail, stern])
		await _fly(10.0)
		for slot: int in slots:
			assert_true(field.is_alive(slot), "%s: none touched its hull" % type)
			assert_gt(cap.to_local(field.to_global((field.rows.info(slot) as Array)[4])).z, stern + 100.0, "they drift off astern")
		BlastResolver.set_hit_log(true)
		_place(raider, field.to_global((field.rows.info(slots[0]) as Array)[4]))  # flown into the first
		await wait_physics_frames(4)
		for hit: HitInfo in BlastResolver.hit_log():
			if hit.target_id == raider.ship.get_instance_id():
				worst[type] = maxf(float(worst.get(type, 0.0)), hit.damage)
		BlastResolver.set_hit_log(false)
		assert_eq(own_hits, [] as Array[String], "%s: they do it no harm" % type)
		main.ships.release(raider)
		field.clear()
		cap.free()
		await wait_physics_frames(2)
	var mine: float = MineKinds.blast(MineKinds.GUIDED).d0
	assert_almost_eq(float(worst.get(SMALL, 0.0)), mine, 0.02 * mine, "the Vorchan's mine does its kind's damage")
	assert_almost_eq(float(worst.get(BIG, 0.0)), II_TIMES * mine, 0.02 * II_TIMES * mine, "the Vorchan II's 1.8 times that")


func test_left_to_its_brain_each_brings_its_bow_on_a_hostile_and_hits_it() -> void:
	for type: StringName in TYPES:
		var cap: CapitalShip = _spawn(type, CENTAURI, 3000.0, 0.0, 60.0, true)
		var target: CapitalShip = _spawn(&"raider_strike_carrier", Factions.RAIDERS, 11000.0)  # unarmed
		if cap == null or target == null:
			return
		var by_accelerators: Array[int] = [0]
		var bolt: float = WeaponSpec.of_weapon(&"centauri_plasma_accelerator").damage * CapitalData.weapon_damage_ratio(String(type), "centauri_plasma_accelerator")
		target.section_hit.connect(func(_section: String, info: HitInfo) -> void:
			by_accelerators[0] += 1 if info.shooter_id == cap.get_instance_id() and is_equal_approx(info.damage, bolt) else 0)
		var t0: float = SimClock.now()
		await _fly(400.0, func() -> bool: return by_accelerators[0] >= 8, FAST)
		assert_gte(by_accelerators[0], 8, "%s: it closed, turned its bow on and hit (state %s)" % [type, CapitalBrains.of(main.world).brain_state(cap).get("state", "")])
		assert_lt(target.damageable.hull.hp, target.damageable.hull.max_hp)
		gut.p("%s: its eighth accelerator hit after %.0f s, from %.0f m" % [type, SimClock.now() - t0, cap.global_position.distance_to(target.global_position)])
		cap.free()
		target.free()
		await wait_physics_frames(2)


func test_the_vorchan_opens_no_point_and_withdraws_through_the_gate() -> void:
	var gates: Array[Node] = get_tree().get_nodes_in_group(Jumpgate.GROUP)
	if gates.is_empty():
		pending("the gate is not built here")
		return
	var gate := gates[0] as Jumpgate
	assert_true(DebugConsole.registry.execute("goto jumpgate")[0].ok)
	await wait_physics_frames(2)
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(SMALL, CENTAURI, "VORCHAN", rest)
	assert_not_null(cap)
	if cap == null:
		return
	assert_false(cap.can_open_jump_point(), "it has no jump engine")
	assert_false(cap.hardpoints().has("jump_point"))
	var at: Vector3 = gate.global_transform * Vector3(1500.0, 0.0, -4000.0)
	main.world.spawn(cap, main.world.to_universe(at), Basis.looking_at((gate.global_position - at).normalized(), gate.global_basis.y))
	await wait_physics_frames(2)
	var pool := JumpPointPool.new()
	pool.world = main.world
	main.world.add_child(pool)
	pool.prepare(1)
	assert_null(cap.open_own_point(pool), "asked for a point, it opens none")
	_hurt(cap, 0.25)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(20.0, func() -> bool: return not brains.withdrawing_via(cap).is_empty())
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_GATE, "it makes for the gate")
	var meter: Node = GateMeter.call("attach", self, gate)
	meter.call("watch", cap)
	await _fly(GATE_GUARD_S, func() -> bool: return gone[0], FAST)
	assert_true(gone[0], "through the gate and out of play")
	assert_eq((meter.get("crossings") as Array).size(), 1, "into the open mouth once")
	assert_lte(float(meter.call("worst_deg")), GateFacing.JUMP_FACING_DEG, "its bow on the gate's axis")
	assert_eq(gate.missed, 0)
	meter.queue_free()


func test_the_vorchan_ii_opens_its_own_point_seven_hundred_meters_ahead_and_leaves_by_it() -> void:
	var cap: CapitalShip = _spawn(BIG, CENTAURI, 4000.0, 0.0, 0.0, true)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(cap.can_open_jump_point())
	assert_almost_eq(cap.jump_drive.recharge_s, CapitalData.jump_recharge_s(&"cruiser"), 1e-6, "a cruiser's recharge")
	var bow: float = float((MeshAssets.read_manifest(String(BIG))["aabb_min"] as Array)[2])
	var anchor: Vector3 = cap.jump_anchor["position"]
	assert_almost_eq(bow - anchor.z, 700.0, 1.0, "its point stands 700 m ahead of the beak")
	_hurt(cap, 0.25)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(20.0, func() -> bool: return not brains.withdrawing_via(cap).is_empty())
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	await _fly(300.0, func() -> bool: return gone[0], FAST)
	assert_true(gone[0], "it went through and left play")


func test_each_dies_by_its_plan_its_reactor_lost() -> void:
	for type: StringName in TYPES:
		var cap: CapitalShip = _spawn(type, CENTAURI, 4000.0)
		if cap == null:
			return
		await wait_physics_frames(3)
		var destroyed: Array[CapitalBody] = []
		var told: Callable = func(c: CapitalBody, _info: HitInfo) -> void: destroyed.append(c)
		main.director.capital_destroyed.connect(told)
		var names: Array[String] = []
		for raw: Variant in MeshAssets.read_manifest(String(type)).get("sections", []):
			names.append(str((raw as Dictionary)["name"]))
		assert_eq(names.size(), 12)
		for section: String in names:
			assert_not_null(cap.chunk_mesh(section), "%s: a break-up chunk for %s" % [type, section])
		_blow(cap, "wing_r")
		await wait_physics_frames(2)
		assert_false(cap.damageable.hull.destroyed, "%s lives on without a wing" % type)
		for mount: String in ["wing_gun_1_r", "wing_gun_2_r", "wing_gun_3_r"]:
			assert_false(cap.mount_works(mount), "%s: the wing took its %s" % [type, mount])
		assert_true(cap.mount_works("wing_gun_1_l"))
		_blow(cap, "reactor")
		await wait_physics_frames(3)
		assert_true(cap.damageable.hull.destroyed, "%s: its reactor lost, it blows up" % type)
		assert_eq(destroyed, [cap] as Array[CapitalBody], "the destruction director took its death")
		assert_false(cap.visible, "it left play")
		assert_false(cap.surfaces_held(), "its sections are gone from the core")
		assert_false(CapitalFlight.of(main.world).flown.has(cap), "and from the flight step")
		main.director.capital_destroyed.disconnect(told)
