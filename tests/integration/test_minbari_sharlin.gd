extends GutTest
## The Minbari Sharlin (1 600 m) in the real main scene, on its generated asset: it spawns from its catalog entry with beams alone, 6 big
## ones and 13 small, and shows no light and no thrust; it pushes on a gravitic drive with its bow held; its big beams take capitals and
## its small ones fighters, parted among them; its thin blades and stalks stop a bolt where they show and nowhere else; its fifteen Nials
## leave the four side hangars and come home, and a Minbari Flyer lands there; it leaves by its own jump point, never by a gate it does
## not fit, and dies by its plan.

const SHARLIN: StringName = &"minbari_sharlin"
const MINBARI: StringName = &"minbari"
const MAIN_BEAM: String = "minbari_neutron_cannon"
const SMALL_BEAM: String = "minbari_fusion_cannon"
## What it is to do ahead, back and sideways, m/s2.
const AHEAD_MPS2: float = 7.0
const BACK_MPS2: float = 3.5
const ASIDE_MPS2: float = 2.62
## Spots on its thin parts as a bolt from starboard meets them: the height and the way astern in the hull's frame, how far to starboard
## the skin lies there, and the section. Then spots just past their tips, where the picture shows space.
const ON_THIN: Array[Array] = [[1069.7, 447.7, 5.6, "dorsal"], [639.8, 186.1, 37.1, "dorsal"], [-847.6, 339.0, 272.2, "ventral_r"],
		[-569.1, 90.7, 210.9, "ventral_r"], [-260.7, -147.9, 183.3, "side_vane_r"], [17.1, 779.3, 7.9, "tail"],
		[27.7, -716.4, 8.0, "bow"], [256.8, -393.7, 12.7, "bow"], [-82.6, -570.0, 30.0, "bow"]]
const PAST_TIPS: Array[Array] = [[1117.3, 472.0], [-894.7, 363.1], [17.5, 839.3], [57.5, -820.7], [256.5, -452.6]]
const SKIN_M: float = 15.0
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

# A raider fighter that sits still and cannot die, at `at` in `cap`'s frame.
func _raider(cap: CapitalShip, at: Vector3) -> Combatant:
	var before: Array[Combatant] = main.ships.alive(ShipPool.DEFAULT_TYPE).duplicate()
	assert_true(DebugConsole.registry.execute("spawn raider idle 900")[0].ok)
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		if not before.has(c):
			c.damageable.hull.max_hp = 1.0e6
			c.damageable.hull.hp = 1.0e6
			c.ship.global_transform = Transform3D(main.ship.global_basis, cap.global_transform * at)
			c.ship.linear_velocity = main.world.rest_velocity()
			c.ship.angular_velocity = Vector3.ZERO
			SimCore.touch_moved(c.ship)
			return c
	return null

func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


func _beams() -> CapitalBeams:
	return CapitalBeams.of(main.world)


# What `cap`'s emitters of `weapon` hold: a target's id to how many hold it.
func _held(cap: CapitalShip, weapon: String) -> Dictionary[int, int]:
	var out: Dictionary[int, int] = {}
	for k: int in _beams().beams_of(cap):
		var s: Dictionary = _beams().state(k)
		if (s["mount"] as Dictionary)["weapon"] == weapon:
			out[int(s["target"])] = out.get(int(s["target"]), 0) + 1
	return out


func test_it_spawns_from_its_catalog_entry_with_beams_alone_and_shows_no_light() -> void:
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq(cap.faction, MINBARI)
	assert_eq(cap.capital_class, &"destroyer")
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(SHARLIN))["hull"]), "the loadout's hull points")
	assert_eq(cap.damageable.hull.max_hp, cap.spec.hull_max)
	assert_eq(CapitalPropulsion.main_count(cap.layout), 4)
	assert_eq(cap.damage.sections.size(), 14, "its fourteen sections take damage")
	assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
	var count: Dictionary = {}
	for m: Dictionary in BeamMounts.of_hardpoints(cap.hardpoints(), SHARLIN):
		count[m["weapon"]] = int(count.get(m["weapon"], 0)) + 1
	assert_eq(count, {MAIN_BEAM: 6, SMALL_BEAM: 13})
	assert_true(CapitalGunMounts.of_hardpoints(cap.hardpoints(), SHARLIN).is_empty(), "no guns")
	assert_true(CapitalGunMounts.interceptors_of(cap.hardpoints(), SHARLIN).is_empty(), "no interceptors")
	assert_true(MineLayers.of_hardpoints(cap.hardpoints(), SHARLIN).is_empty(), "no mines")
	assert_eq(cap.hangar.stock_from_loadout(), 15, "fifteen Nials")
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity() - cap.global_basis.z * 200.0)
	await _fly(5.0)
	assert_eq(cap.find_children("*", "Light3D", true, false).size(), 0, "no lamp on it, under thrust either")
	assert_eq(cap.find_children("*", "GPUParticles3D", true, false).size(), 0, "and no exhaust")


func test_it_pushes_ahead_back_and_aside_with_its_bow_held() -> void:
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 5000.0)
	if cap == null:
		return
	var rest: Vector3 = main.world.rest_velocity()
	var bow: Vector3 = -cap.global_basis.z
	var aside: Vector3 = cap.global_basis.x
	var least_bow: Array[float] = [1.0]
	for leg: Array in [[bow, AHEAD_MPS2], [-bow, BACK_MPS2], [aside, ASIDE_MPS2]]:
		var way: Vector3 = leg[0]
		cap.linear_velocity = rest
		cap.set_course(bow, rest + way * 400.0)
		var at: Array[Vector2] = []
		var t0: float = SimClock.now()
		await _fly(25.0, func() -> bool:
			at.append(Vector2(SimClock.now() - t0, (cap.linear_velocity - rest).dot(way)))
			least_bow[0] = minf(least_bow[0], (-cap.global_basis.z).dot(bow))
			return false)
		var a: Vector2 = at.filter(func(s: Vector2) -> bool: return s.x <= 5.0).back()  # the drive spun up
		var push: float = (at.back().y - a.y) / (at.back().x - a.x)
		assert_almost_eq(push, float(leg[1]), 0.05 * float(leg[1]), "%.2f m/s2 along %s" % [push, way.round()])
	assert_true(CapitalFlight.of(main.world).flown.has(cap), "the native step flew it")
	assert_gt(least_bow[0], 0.999, "it never turned about: a gravitic drive")


func test_its_big_beams_take_a_capital_and_its_small_ones_part_among_the_fighters() -> void:
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 2000.0)
	var enemy: CapitalShip = _target(&"ea_hyperion", 6000.0, 0.0, 90.0)
	if cap == null or enemy == null:
		return
	var raiders: Array[int] = []
	for i: int in 3:
		raiders.append(_raider(cap, Vector3(-200.0 + 200.0 * i, 0.0, -2300.0)).ship.get_instance_id())
	var struck: Array[int] = [0]
	enemy.damageable.invulnerable = false
	enemy.damageable.hits_landed.connect(func(summary: HitSummary) -> void: struck[0] += roundi(summary.applied))
	await _fly(12.0)
	assert_eq(_held(cap, MAIN_BEAM), {enemy.get_instance_id(): 4, 0: 2} as Dictionary[int, int], "the four ahead on the capital, the two astern idle")
	var small: Dictionary[int, int] = _held(cap, SMALL_BEAM)
	assert_false(small.has(enemy.get_instance_id()), "no small beam spends itself on the capital: %s" % small)
	var each: Array[int] = []
	for raider: int in raiders:
		each.append(small.get(raider, 0))
		assert_gt(small.get(raider, 0), 0, "each fighter is in a small beam's sights: %s" % small)
	assert_lte(int(each.max()) - int(each.min()), 2, "and they part about evenly: %s" % [each])
	assert_gt(struck[0], 300, "the big beams struck it")
	# The capital alone: with nothing better in reach, the small beams that reach it take it.
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE).duplicate():
		if raiders.has(c.ship.get_instance_id()):
			main.ships.release(c)
	await _fly(3.0)
	assert_gt(_held(cap, SMALL_BEAM).get(enemy.get_instance_id(), 0), 0, "and only then the capital")


func test_a_beam_turns_only_as_far_as_its_arc() -> void:
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 5000.0)
	if cap == null:
		return
	# Straight abeam: no emitter looks there.
	var abeam: Combatant = _raider(cap, Vector3(2000.0, 0.0, 0.0))
	await _fly(5.0)
	assert_false(_held(cap, SMALL_BEAM).has(abeam.ship.get_instance_id()), "none bears abeam")
	assert_eq(_held(cap, MAIN_BEAM), {0: 6} as Dictionary[int, int])
	abeam.ship.global_position = cap.global_transform * Vector3(0.0, 0.0, 2600.0)
	SimCore.touch_moved(abeam.ship)
	await _fly(5.0)
	assert_eq(_held(cap, MAIN_BEAM).get(abeam.ship.get_instance_id(), 0), 2, "astern: the two that look there")


func test_a_stern_pair_lands_one_shot_and_shows_a_thin_beam_from_each_bulb() -> void:
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 2000.0, -9000.0)
	var enemy: CapitalShip = _target(&"ea_hyperion", -2500.0, -9000.0)
	if cap == null or enemy == null:
		return
	enemy.damageable.invulnerable = false
	var pairs: Array[Dictionary] = BeamMounts.of_hardpoints(cap.hardpoints(), SHARLIN).filter(func(m: Dictionary) -> bool: return m.has("twin"))
	assert_eq(pairs.map(func(m: Dictionary) -> String: return m["name"]), ["main_stern_r", "main_stern_l"])
	var draw: BeamDraw = BeamDraw.of(main.world)
	_beams().set_hit_log(true)
	# Two pulses shown for each shot that landed, whichever of the two pairs fires first.
	await _fly(12.0, func() -> bool: return _beams().hit_log_size() > 0, 1.0)
	var shown: Array[BeamDraw.Line] = draw.lines_shown()
	var spec: WeaponSpec = pairs[0]["spec"]
	assert_gt(_beams().hit_log_size(), 0, "it fired astern")
	assert_eq(shown.size(), 2 * _beams().hit_log_size())
	for hit: Array in _beams().hit_log():
		assert_almost_eq(float(hit[3]), 150.0 * float(CapitalData.hull_entry(String(SHARLIN))["damage_scale"]), 0.01, "the whole shot in one hit")
	var starts: Array[Vector3] = []
	for m: Dictionary in pairs:
		starts.append_array([m["position"], (m["position"] as Vector3) + (m["twin"] as Vector3)])
	for k: int in shown.size():
		var from: Vector3 = cap.global_transform.affine_inverse() * (main.world.global_transform * shown[k].from)
		assert_true(starts.any(func(tip: Vector3) -> bool: return tip.distance_to(from) < 5.0), "from a bulb: %s" % from)
		assert_eq(shown[k].width_m, 0.5 * spec.beam_width_m)
		if k % 2 == 1:
			assert_eq(shown[k].to, shown[k - 1].to, "both to where the shot landed")
			assert_almost_eq(shown[k].from.distance_to(shown[k - 1].from), 47.5, 1.0)


func test_its_thin_blades_and_stalks_stop_a_bolt_where_they_show_and_nowhere_else() -> void:
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 5000.0)
	if cap == null:
		return
	cap.damageable.invulnerable = true
	await wait_physics_frames(3)
	var hits: Array[Array] = []
	cap.section_hit.connect(func(section: String, info: HitInfo) -> void:
		hits.append([section, cap.global_transform.affine_inverse() * info.point]))
	var bolt: WeaponSpec = WeaponSpec.of_weapon(&"ea_pulse_medium")
	var shoot: Callable = func(y: float, z: float) -> void:
		hits.clear()
		SimCore.current().add_bolt(cap.global_transform * Vector3(500.0, y, z), cap.linear_velocity - cap.global_basis.x * 1500.0,
				Factions.RAIDERS, 0, bolt, SimClock.now())
		await _fly(0.7, func() -> bool: return not hits.is_empty())
	for spot: Array in ON_THIN:
		await shoot.call(spot[0], spot[1])
		assert_eq(hits.size(), 1, "a bolt at %s meets it" % [spot])
		if hits.is_empty():
			continue
		assert_eq(hits[0][0], spot[3], "at %s" % [spot])
		assert_almost_eq((hits[0][1] as Vector3).x, float(spot[2]), SKIN_M, "on the skin there: %s" % [spot])
	for spot: Array in PAST_TIPS:
		await shoot.call(spot[0], spot[1])
		assert_eq(hits, [] as Array[Array], "past the tip at %s a bolt flies on" % [spot])


func test_its_fifteen_nials_leave_the_four_side_hangars_and_come_home() -> void:
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 3000.0)
	if cap == null:
		return
	_beams().hold(cap, true)
	var h: CapitalHangar = cap.hangar
	h.auto = false
	assert_eq(h.stock_from_loadout(), 15)
	h.prepare_pool()
	var lowest: Array[float] = [1.0]
	var bays: Dictionary[String, int] = {}
	var past_mouth: Array[bool] = [true]
	h.launched.connect(func(craft: Ship) -> void:
		var at: Vector3 = cap.global_transform.affine_inverse() * craft.global_position
		var bay: String = "%s_%s" % ["fore" if at.z < 60.0 else "aft", "r" if at.x > 0.0 else "l"]
		bays[bay] = bays.get(bay, 0) + 1
		past_mouth[0] = past_mouth[0] and absf(at.x) > 145.0)
	var health: Callable = func() -> void:
		for entry: Dictionary in h.craft_out():
			lowest[0] = minf(lowest[0], (entry["combatant"] as Combatant).damageable.hull.fraction())
	var t0: float = SimClock.now()
	for wing: int in 3:
		assert_eq(h.launch_wing(), 5, "wing %d of five" % wing)
		await _fly(90.0, func() -> bool:
			health.call()
			return h.queued_count() == 0 and h.out_count() == 5 * (wing + 1) and not h.is_launching())
	gut.p("fifteen out in %.0f s, by bay %s" % [SimClock.now() - t0, bays])
	assert_eq(h.out_count(), 15, "all out")
	assert_eq(bays.size(), 4, "by all four hangars")
	assert_true(past_mouth[0], "each let go past the mouth")
	for entry: Dictionary in h.craft_out():
		assert_eq((entry["combatant"] as Combatant).faction, MINBARI)
	await _fly(10.0, func() -> bool:
		health.call()
		return false)
	assert_eq(h.recall_all(), 15)
	t0 = SimClock.now()
	await _fly(400.0, func() -> bool:
		health.call()
		return h.out_count() == 0, FAST)
	gut.p("home again after %.0f s" % (SimClock.now() - t0))
	assert_eq([h.out_count(), h.recoveries, int(h.stock[&"minbari_nial"])], [0, 15, 15], "all aboard again")
	assert_eq(lowest[0], 1.0, "without a scratch")


func test_a_minbari_flyer_lands_in_a_side_hangar_and_leaves_again() -> void:
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var dock: ShipDock = cap.dock
	assert_not_null(dock, "it has a dock")
	if dock == null:
		return
	assert_eq([dock.ports.collar_count(), dock.free_berths()], [0, 4], "a berth in each hangar, no collars")
	var why: Array[String] = []
	var flyer: Combatant = main.ship_docks.send_craft(dock, &"minbari_flyer", -1, why)
	assert_not_null(flyer, "the Flyer is sent in: %s" % [why])
	if flyer == null:
		return
	await _fly(300.0, func() -> bool: return dock.docked_count() == 1)
	assert_eq(dock.docked_count(), 1, "it lies in the hangar: %s" % [dock.describe_visits()])
	var out: Vector3 = dock.ports.outs[maxi(dock.port_of(flyer.ship), 0)]
	assert_almost_eq(absf(out.x), 1.0, 1e-3, "the berth's lane runs abeam")
	assert_gt((cap.global_basis.inverse() * -flyer.ship.global_basis.z).dot(out), 0.999, "nose out")
	assert_eq(main.ship_docks.undock_ship(flyer.display_name), "")
	await _fly(200.0, func() -> bool: return dock.undockings == 1)
	assert_eq([dock.dockings, dock.undockings, dock.given_up], [1, 1, 0], "in and out again")
	assert_eq(flyer.damageable.hull.fraction(), 1.0, "without a scratch")
	assert_gt(absf((cap.global_transform.affine_inverse() * flyer.ship.global_position).x), 280.0, "let go clear of the lobes and the blades")


func test_it_opens_its_own_point_and_leaves_by_it() -> void:
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 5000.0, 0.0, 0.0, true)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(cap.can_open_jump_point())
	assert_almost_eq(cap.jump_drive.recharge_s, CapitalData.jump_recharge_s(&"destroyer"), 1e-6)
	assert_almost_eq(cap.jump_drive.recharge_s, 90.0, 1e-6)
	var bow: float = float((MeshAssets.read_manifest(String(SHARLIN))["aabb_min"] as Array)[2])
	assert_almost_eq(bow - (cap.jump_anchor["position"] as Vector3).z, 1500.0, 1.0, "its point stands 1.5 km ahead of the foremost stalk")
	_hurt(cap)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(90.0, func() -> bool: return not brains.withdrawing_via(cap).is_empty())
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "it opened its own point")
	for node: Node in main.find_children("*", "JumpVortex", true, false):
		var point := node as JumpVortex
		if point.opener == cap:
			assert_almost_eq(point.fit.mouth_radius_m, 2.0 * cap.widest_m(), 0.1, "four times as wide as it is high")
	await _fly(600.0, func() -> bool: return gone[0], FAST)
	assert_true(gone[0], "it went through and left play")


# Its own hull hurt enough to want out.
func _hurt(cap: CapitalShip) -> void:
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)


func test_with_its_drive_empty_it_keeps_off_the_gate_it_does_not_fit_and_leaves_by_its_own_point_later() -> void:
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 5000.0, 0.0, 0.0, true)
	if cap == null:
		return
	var gate := get_tree().get_first_node_in_group(Jumpgate.GROUP) as Jumpgate
	assert_not_null(gate, "free flight has a gate")
	cap.global_position = gate.global_position + gate.global_basis.x * 6000.0
	SimCore.touch_moved(cap)
	await wait_physics_frames(3)
	assert_eq(GateFit.of_capital(cap).refusal(gate.vortex.fit), GateFit.TOO_LARGE)
	cap.jump_drive.fire(SimClock.now())
	_hurt(cap)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	await _fly(20.0, func() -> bool: return int(brains.exits.get(CapitalWithdraw.VIA_NONE, 0)) > 0)
	assert_eq(brains.exits, {CapitalWithdraw.VIA_NONE: 1}, "it wanted out and found no way")
	await _fly(cap.jump_drive.left_s(SimClock.now()) - 5.0)
	assert_eq(brains.withdrawing_via(cap), &"", "it stays while its drive charges")
	assert_eq(brains.exits, {CapitalWithdraw.VIA_NONE: 1}, "and asks once only")
	await _fly(90.0, func() -> bool: return not brains.withdrawing_via(cap).is_empty())
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_OWN_POINT, "then it opens its own point")
	assert_false(brains.exits.has(CapitalWithdraw.VIA_GATE), "it never booked the gate")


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
	var cap: CapitalShip = _spawn(SHARLIN, MINBARI, 5000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var destroyed: Array[CapitalBody] = []
	main.director.capital_destroyed.connect(func(c: CapitalBody, _info: HitInfo) -> void: destroyed.append(c))
	for section: String in cap.damage.sections:
		assert_not_null(cap.chunk_mesh(section), "a break-up chunk for %s" % section)
	_blow(cap, "bay_r")
	_blow(cap, "tail")
	await wait_physics_frames(2)
	assert_false(cap.damageable.hull.destroyed, "it lives on without a hangar and its tail")
	assert_almost_eq(cap.damage.engine_share(), 0.5, 1e-6, "with half its drive")
	assert_false(cap.damage.bay_works("bay_fore_r"))
	assert_true(cap.damage.bay_works("bay_fore_l"))
	_blow(cap, "reactor")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed, "its reactor lost, it blows up")
	assert_eq(destroyed, [cap] as Array[CapitalBody], "the destruction director took its death")
	assert_false(cap.visible, "it left play")
	assert_false(CapitalFlight.of(main.world).flown.has(cap), "out of the flight step")
	assert_gt(main.world.find_children("*", "CapitalChunk", true, false).size(), 0, "its pieces drift apart")
