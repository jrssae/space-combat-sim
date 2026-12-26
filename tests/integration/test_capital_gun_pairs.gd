extends GutTest
## A capital's guns that turn (`CapitalGunArcs`, `CapitalGunPair`), on the Nova in the real main scene: fourteen pairs stand at rest as the
## model was drawn; with a hostile hull abeam they turn to it inside their arcs and by the neighbor rule, their shots leave the
## drawn muzzles, and their bodies stand where the rows aim them, so a bolt lands on a turned barrel and flies through the place
## it left; the interceptor pairs shoot down missiles the same way; and a broken-up ship's chunks carry them.

const SPEED_UP: float = 4.0
const TYPE: StringName = &"ea_nova"
## How far a shot may start from a drawn muzzle: the ship and the barrels move for a tick between the two, m.
const MUZZLE_NEAR_M: float = 3.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_normal_speed()
	DebugConsole.flags.invulnerable = false


func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


func _fly(seconds: float, each: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if each.is_valid() and bool(each.call()):
			break
	_normal_speed()


func _spawn(type: StringName, display_name: String, faction: StringName, ahead_m: float, side_m: float = 0.0) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, display_name, rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m + nose.x * side_m), nose)
	cap.set_course(-nose.z, rest)
	cap.damageable.invulnerable = true
	CapitalBeams.of(main.world).hold(cap, true)
	return cap


func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


func _pair(cap: CapitalShip, mount: String) -> CapitalGunPair:
	for pair: CapitalGunPair in cap.gun_pairs:
		if pair.mount == mount:
			return pair
	return null


# The rows' state of `cap`'s mount of `pair`.
func _state(cap: CapitalShip, pair: CapitalGunPair) -> Dictionary:
	for k: int in _guns().mount_count():
		var s: Dictionary = _guns().state(k)
		if str((s["mount"] as Dictionary)["name"]) == pair.mount and (_guns().mounts_of(cap).has(k) or _guns().interceptors_of(cap).has(k)):
			return s
	return {}


# The nearest of `cap`'s turning muzzles to World point `at`, m.
func _to_muzzle(cap: CapitalShip, at: Vector3) -> float:
	var best: float = INF
	for pair: CapitalGunPair in cap.gun_pairs:
		var rig: Dictionary = TurretRig.entry_of(str(_entry(cap, pair.mount)["rig"]))
		for raw: Variant in rig["pitch_muzzles"]:
			best = minf(best, (cap.global_transform * pair.tilted(pair.aimed) * CapitalGunArcs.vec3(raw, Vector3.ZERO)).distance_to(at))
	return best


# The hardpoint of `cap`'s mount `mount`.
func _entry(cap: CapitalShip, mount: String) -> Dictionary:
	for entry: Dictionary in cap.hardpoints()["weapons"]:
		if str(entry["name"]) == mount:
			return entry
	return {}


# How far below level the arc of `cap`'s mount `mount` lets it tilt `round_deg` from dead ahead, deg.
func _lowest(cap: CapitalShip, mount: String, round_deg: float) -> float:
	var arc: Dictionary = _entry(cap, mount)["arc"]
	var points: Array = arc.get("floor_deg", [])
	for k: int in range(1, points.size()):
		if round_deg <= float(points[k][0]):
			return remap(round_deg, float(points[k - 1][0]), float(points[k][0]), float(points[k - 1][1]), float(points[k][1]))
	return float(arc["tilt_deg"][0])


# How far `pair` stands from dead ahead toward the side away from the ship, and how far it tilts from its base, deg.
func _outboard(cap: CapitalShip, pair: CapitalGunPair) -> Vector2:
	var line: Vector3 = -pair.tilted(pair.aimed).basis.z
	var side: float = signf(pair.pivot.x)
	var up: Vector3 = Vector3.UP if pair.pivot.y > 0.0 or pair.mount.contains("hangar") else Vector3.DOWN
	var tilt: float = rad_to_deg(asin(clampf(line.dot(up), -1.0, 1.0)))
	var round_deg: float = rad_to_deg(atan2(line.x * side, -line.z))
	return Vector2(round_deg + 360.0 if round_deg < -90.0 else round_deg, tilt)  # dead astern is 180, never -180


# What breaks an arc or the neighbor rule now, or "".
func _broken_rule(cap: CapitalShip) -> String:
	for pair: CapitalGunPair in cap.gun_pairs:
		var at: Vector2 = _outboard(cap, pair)
		var tilt_max: float = 0.0 if pair.mount.contains("hangar") else 45.0
		if at.x < -0.1 or at.y < _lowest(cap, pair.mount, clampf(at.x, 0.0, 180.0)) - 0.1 or at.y > tilt_max + 0.1:
			return "%s stands %.2f deg round and %.2f up" % [pair.mount, at.x, at.y]
	for end: String in ["top_r", "top_l", "low_r", "low_l"]:
		var mid: Vector2 = _outboard(cap, _pair(cap, "interceptor_mid_%s" % end))
		var aft: Vector2 = _outboard(cap, _pair(cap, "pulse_aft_%s" % end))
		# The aft pair stands dead astern of the mid one: past abeam toward it is past 90 for the mid, short of 90 for the aft.
		if mid.x > 90.1 and aft.x < 99.9 or aft.x < 89.9 and mid.x > 80.1:
			return "%s: the mid pair at %.1f, the aft at %.1f" % [end, mid.x, aft.x]
		if mid.x > 140.1 and mid.y < 29.9 or aft.x < 39.9 and aft.y < 29.9:
			return "%s: low over its neighbor (mid %s, aft %s)" % [end, mid, aft]
	return ""


func test_fourteen_pairs_stand_at_rest_as_the_model_was_drawn() -> void:
	var nova: CapitalShip = _spawn(TYPE, "EAS Nova", Factions.EARTH_ALLIANCE, 4000.0)
	if nova == null:
		return
	await wait_physics_frames(3)
	assert_eq(nova.gun_pairs.size(), 14, "4 fore and 4 aft swivels, 4 mid interceptors and the 2 hangar pairs")
	for pair: CapitalGunPair in nova.gun_pairs:
		assert_true(pair.held(pair.aimed).is_equal_approx(Transform3D(Basis.IDENTITY, pair.pivot)), "%s's frame has the ship's axes at rest" % pair.mount)
		assert_almost_eq(_outboard(nova, pair).x, 180.0 if pair.mount.contains("_aft_") else 0.0, 0.01, "%s at its rest" % pair.mount)
		assert_gt(pair.shape_count, 1)
		assert_eq(nova.surfaces.volume_sections[pair.piece_name].size(), pair.shape_count, "a hit volume for each shape")
		assert_eq(nova.surfaces.volume_sections[pair.piece_name][0], pair.section)
		assert_gt(pair.visual_pivot.find_children("*", "MeshInstance3D", true, false).size(), 1, "drawn: what turns and what tilts")
		assert_almost_eq(pair.global_position.distance_to(nova.global_transform * pair.pivot), 0.0, 0.5, "its body on the hull")
	assert_eq(_broken_rule(nova), "")


func test_they_turn_to_a_hull_abeam_and_fire_from_their_drawn_muzzles() -> void:
	var nova: CapitalShip = _spawn(TYPE, "EAS Nova", Factions.EARTH_ALLIANCE, 4000.0)
	var raider: CapitalShip = _spawn(&"ea_omega", "Raider Omega", Factions.RAIDERS, 4000.0, 2500.0)
	if nova == null or raider == null:
		return
	_guns().hold(raider, true)
	_guns().hold_interceptors(raider, true)
	var id: int = nova.get_instance_id()
	var off: Array[float] = []
	var ends: Dictionary[String, int] = {}
	_guns().shot_fired.connect(func(at: Vector3, weapon: String, ship_id: int) -> void:
		if ship_id == id and weapon == "ea_pulse_cannon_swivel":
			off.append(_to_muzzle(nova, at)))
	var broken: Array[String] = []
	var body_off: Array[float] = [0.0]
	await _fly(16.0, func() -> bool:
		var rule: String = _broken_rule(nova)
		if not rule.is_empty() and broken.is_empty():
			broken.append(rule)
		for pair: CapitalGunPair in nova.gun_pairs:
			var tip := Vector3(0.0, 0.0, -100.0)
			var stands: Vector3 = nova.global_transform * pair.tilted(pair.aimed) * tip
			var body: Vector3 = pair.global_transform * pair.held(pair.aimed).affine_inverse() * pair.tilted(pair.aimed) * tip
			body_off[0] = maxf(body_off[0], stands.distance_to(body))
		return false)
	assert_eq(broken, [] as Array[String], "inside the arcs, and one of two neighbors past abeam at a time")
	assert_gt(off.size(), 6, "the starboard pairs fire (%d shots)" % off.size())
	assert_lt(off.max() if not off.is_empty() else INF, MUZZLE_NEAR_M, "each shot from a drawn muzzle")
	assert_lt(body_off[0], 8.0, "the bodies keep up with the guns: %.2f m at most at the muzzles" % body_off[0])
	for mount: String in ["pulse_fore_top_r", "pulse_fore_low_r", "pulse_aft_top_r", "pulse_aft_low_r", "pulse_hangar_r"]:
		var pair: CapitalGunPair = _pair(nova, mount)
		assert_between(_outboard(nova, pair).x, 60.0, 120.0, "%s has turned abeam" % mount)
		assert_gt(int(_state(nova, pair)["shots"]), 0, "%s fired" % mount)
	for mount: String in ["pulse_fore_top_l", "pulse_aft_top_l", "pulse_hangar_l"]:
		assert_eq(int(_state(nova, _pair(nova, mount))["shots"]), 0, "%s is on the far side" % mount)
	gut.p("shots %d, at most %.2f m from a muzzle; bodies at most %.2f m behind" % [off.size(), off.max() if not off.is_empty() else INF, body_off[0]])


func test_a_bolt_lands_on_a_turned_barrel_and_not_where_it_stood() -> void:
	var nova: CapitalShip = _spawn(TYPE, "EAS Nova", Factions.EARTH_ALLIANCE, 4000.0)
	var raider: CapitalShip = _spawn(&"ea_omega", "Raider Omega", Factions.RAIDERS, 4000.0, 2500.0)
	if nova == null or raider == null:
		return
	_guns().hold(raider, true)
	_guns().hold_interceptors(raider, true)
	var pair: CapitalGunPair = _pair(nova, "pulse_hangar_r")
	var at_rest: Vector3 = pair.tilted(pair.aimed) * Vector3(0.0, 9.3, -80.0)
	await _fly(14.0, func() -> bool: return _outboard(nova, pair).x > 60.0)
	_guns().hold(nova, true)
	await wait_physics_frames(2)
	var turned: Vector3 = pair.tilted(pair.aimed) * Vector3(0.0, 9.3, -80.0)
	assert_gt(turned.distance_to(at_rest), 60.0, "it has turned away from its rest")
	var hits: Array[String] = []
	nova.section_hit.connect(func(section: String, _info: HitInfo) -> void: hits.append(section))
	var shoot: Callable = func(point: Vector3) -> void:
		var from: Vector3 = nova.global_transform * (point + Vector3(0.0, 300.0, 0.0))
		SimCore.current().add_bolt(from, nova.linear_velocity - nova.global_basis.y * 1800.0, Factions.RAIDERS, 0,
				WeaponSpec.of_weapon(&"ea_pulse_medium"), SimClock.now())
	shoot.call(turned)
	await _fly(0.6, func() -> bool: return not hits.is_empty())
	assert_eq(hits, ["hangar"] as Array[String], "the turned barrel stops it, for its mount's section")
	hits.clear()
	shoot.call(at_rest)
	await _fly(0.6)
	assert_eq(hits, [] as Array[String], "where it stood is empty space")


func test_the_interceptor_pairs_bring_missiles_down_from_their_muzzles() -> void:
	var nova: CapitalShip = _spawn(TYPE, "EAS Nova", Factions.EARTH_ALLIANCE, 4000.0)
	var raider: CapitalShip = _spawn(&"ea_omega", "Raider Omega", Factions.RAIDERS, 4000.0, 3500.0)
	if nova == null or raider == null:
		return
	_guns().hold(nova, true)
	var off: Array[float] = []
	var id: int = nova.get_instance_id()
	_guns().pulse_fired.connect(func(at: Vector3, _weapon: String, ship_id: int) -> void:
		if ship_id == id:
			off.append(_to_muzzle(nova, at)))
	var broken: Array[String] = []
	await _fly(20.0, func() -> bool:
		var rule: String = _broken_rule(nova)
		if not rule.is_empty() and broken.is_empty():
			broken.append(rule)
		return false)
	assert_eq(broken, [] as Array[String], "inside their arcs and by the neighbor rule")
	assert_gt(off.size(), 0, "they fire at the raider's shots")
	assert_lt(off.max() if not off.is_empty() else INF, 12.0, "from their muzzles (they turn fast: a tick is a long way)")
	var share: PackedInt64Array = _guns().intercept_share(nova)
	assert_gt(share[1], 0, "and bring some down: %s" % [share])
	gut.p("pulses %d, at most %.2f m from a muzzle, share %s" % [off.size(), off.max() if not off.is_empty() else INF, share])


func test_the_interceptor_pairs_dip_to_meet_a_level_ships_fire_clear_of_their_own_hull() -> void:
	var nova: CapitalShip = _spawn(TYPE, "EAS Nova", Factions.EARTH_ALLIANCE, 4000.0)
	var raider: CapitalShip = _spawn(TYPE, "Raider Nova", Factions.RAIDERS, 4000.0, 1400.0)
	if nova == null or raider == null:
		return
	_guns().hold(nova, true)
	var id: int = nova.get_instance_id()
	var off: Array[float] = []
	var own: Array[String] = []
	_guns().pulse_fired.connect(func(at: Vector3, weapon: String, ship_id: int) -> void:
		if ship_id != id:
			return
		off.append(_to_muzzle(nova, at))
		for pair: CapitalGunPair in nova.gun_pairs:
			var line: Vector3 = -(nova.global_transform * pair.tilted(pair.aimed)).basis.z
			if pair.mount.begins_with("interceptor") and _to_pair(nova, pair, at) < 12.0 and _own_hull(nova, pair, at, at + line * _meets_at(at, line, weapon)):
				own.append(pair.mount))
	var broken: Array[String] = []
	var lowest: Array[float] = [0.0]
	await _fly(30.0, func() -> bool:
		var rule: String = _broken_rule(nova)
		if not rule.is_empty() and broken.is_empty():
			broken.append(rule)
		for pair: CapitalGunPair in nova.gun_pairs:
			lowest[0] = minf(lowest[0], _outboard(nova, pair).y)
		return false)
	assert_eq(broken, [] as Array[String], "no pair under its floor, and by the neighbor rule")
	assert_gt(off.size(), 0, "they fire at a level ship's bolts")
	assert_lt(off.max() if not off.is_empty() else INF, 12.0, "from their muzzles (they turn fast: a tick is a long way)")
	assert_lt(lowest[0], -3.0, "the drawn pairs dip below level")
	assert_eq(own, [] as Array[String], "no pulse's line crosses their own ship on its way to the shot")
	var share: PackedInt64Array = _guns().intercept_share(nova)
	assert_gt(share[1], 0, "and bring some down: %s" % [share])
	gut.p("level: pulses %d, share %s, dipped to %.1f deg" % [off.size(), share, lowest[0]])


# How far World point `at` is from the nearer muzzle of `cap`'s `pair`, m.
func _to_pair(cap: CapitalShip, pair: CapitalGunPair, at: Vector3) -> float:
	var best: float = INF
	for raw: Variant in TurretRig.entry_of(str(_entry(cap, pair.mount)["rig"]))["pitch_muzzles"]:
		best = minf(best, (cap.global_transform * pair.tilted(pair.aimed) * CapitalGunArcs.vec3(raw, Vector3.ZERO)).distance_to(at))
	return best


# How far along `line` from `from` (World) a pulse of `weapon` meets the raider's bolt it was fired at, m: the game wants its line
# clear that far. The bolts have a tick to fly before the pulse moves. 1500 when it meets none, so that its whole line counts.
func _meets_at(from: Vector3, line: Vector3, weapon: String) -> float:
	var pulse: Vector3 = line * WeaponSpec.of_weapon(StringName(weapon)).muzzle_speed_mps
	var raider: WeaponSpec = WeaponSpec.of_weapon(&"ea_pulse_medium")
	var bolts: PackedFloat32Array = SimCore.for_tree(get_tree()).core.bolt_transforms(BoltMesh.look_for(raider), 1.0, 1.0, Basis.IDENTITY, 0, 0.0)
	var best: float = 1500.0
	for k: int in range(0, bolts.size(), 12):  # an instance's transform, row by row
		var speed: Vector3 = -Vector3(bolts[k + 2], bolts[k + 6], bolts[k + 10]).normalized() * raider.muzzle_speed_mps
		var away: Vector3 = Vector3(bolts[k + 3], bolts[k + 7], bolts[k + 11]) - from + speed * Engine.time_scale / Engine.physics_ticks_per_second
		var closing: Vector3 = speed - pulse
		var t: float = -away.dot(closing) / closing.length_squared()
		if t > 0.0 and (away + closing * t).length() < 5.0:
			best = minf(best, pulse.length() * t)
	return best


# Whether the line from `from` to `to` (World) meets one of `cap`'s own bodies, `pair`, which it leaves, apart.
func _own_hull(cap: CapitalShip, pair: CapitalGunPair, from: Vector3, to: Vector3) -> bool:
	var skip: Array[RID] = [pair.get_rid()]
	while true:
		var ray := PhysicsRayQueryParameters3D.create(from, to, cap.collision_layer, skip)
		var hit: Dictionary = cap.get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty():
			return false
		if hit["collider"] == cap or cap.is_ancestor_of(hit["collider"] as Node):
			return true
		skip.append(hit["rid"])
	return false


func test_a_broken_up_novas_chunks_carry_its_pairs() -> void:
	var nova: CapitalShip = _spawn(TYPE, "EAS Nova", Factions.EARTH_ALLIANCE, 4000.0)
	if nova == null:
		return
	await wait_physics_frames(3)
	var remains: Dictionary = _pair(nova, "pulse_aft_top_r").remains()
	assert_eq((remains["meshes"] as Array).size(), 2)
	nova.damageable.invulnerable = false
	assert_true(nova.damageable.kill(), "killed")
	await wait_physics_frames(3)
	var pictures: Dictionary[String, int] = {}
	for chunk: CapitalChunk in main.world.find_children("*", "CapitalChunk", true, false):
		pictures[chunk.section] = chunk.find_children("*", "MeshInstance3D", true, false).size()
	assert_eq(pictures.get("spine_aft", 0), 1 + 4 * 2, "the chunk and its four pairs, each what turns and what tilts: %s" % [pictures])
	assert_eq(pictures.get("spine_mid", 0), 1 + 4 * 2)
	assert_eq(pictures.get("hangar", 0), 1 + 2 * 2)
