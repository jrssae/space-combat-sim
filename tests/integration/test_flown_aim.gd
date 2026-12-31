extends TestSteps
## Where the shots of a flown ship really go, bolts in flight and beams drawn: parallel to the bow with nothing selected, and with a
## target selected all through one point, the target's distance ahead on the bow's line. A gun whose own hull stands before that point
## stays parallel. A beam that swings (a battlecrab's, a big Vorlon ship's) turns on the target itself. The lines are measured in the ship's frame.

const SHIPS: Array[StringName] = [&"isa_whitestar", &"ea_nova", &"ea_omega"]
const SWINGERS: Array[StringName] = [&"shadow_battlecrab", &"vorlon_destroyer", &"vorlon_heavy_cruiser"]
const RANGES_M: Array[float] = [0.0, 1000.0, 2000.0, 4000.0]  # 0: nothing selected
## Off parallel by no more than this, and past the point by no more than this.
const PARALLEL_DEG: float = 0.02
const POINT_M: float = 1.5
## The guns whose own hull stands before a near point, by the start of their names, and the range from which it no longer does.
const PARALLEL_NEAR: Dictionary[StringName, Array] = {&"ea_nova": ["pulse_fore", 1500.0]}

var main: Main = null


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	if main != null:
		main.debug_fire = false


func _main(ship: StringName) -> FlownCapital:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(3)
	return main.ship as FlownCapital


func _tap(action: StringName) -> void:
	(main.input_source as FakeInputSource).hold(action)
	await _ticks(2)
	(main.input_source as FakeInputSource).release(action)
	await _ticks(2)


# Every bolt in flight in the ship's frame, by row (a free row: INF).
func _bolts(cap: CapitalShip, looks: Array[int]) -> PackedVector3Array:
	var out := PackedVector3Array()
	var into: Transform3D = cap.global_transform.affine_inverse() * main.world.global_transform
	for look: int in looks:
		var rows: PackedFloat32Array = SimCore.for_tree(get_tree()).core.bolt_transforms(look, 1.0, 1.0, Basis.IDENTITY, 0, 0.0)
		for k: int in rows.size() / 12:
			var at := Vector3(rows[12 * k + 3], rows[12 * k + 7], rows[12 * k + 11])
			out.append(Vector3.INF if at == Vector3.ZERO else into * at)
	return out


# The lines `seat`'s guns really fire down within `ticks`: [a point of it, its way] in the ship's frame, bolt by bolt.
func _shot_lines(seat: FlownCapital, ticks: int) -> Array[PackedVector3Array]:
	var looks: Array[int] = []
	for m: Dictionary in CapitalGunMounts.of_hardpoints(seat.capital.hardpoints(), seat.capital.type_id):
		if FlownWeapons.mode_of_gun(m) == FlownWeapons.Mode.GUNS and not looks.has(BoltMesh.look_for(m["spec"])):
			looks.append(BoltMesh.look_for(m["spec"]))
	await _ticks(170)  # the last ones are gone and every gun is ready
	main.debug_fire = true
	await _ticks(ticks)
	main.debug_fire = false
	await _ticks(2)
	var first: PackedVector3Array = _bolts(seat.capital, looks)
	await _ticks(6)
	var then: PackedVector3Array = _bolts(seat.capital, looks)
	assert_eq(then.size(), first.size())
	var out: Array[PackedVector3Array] = []
	for k: int in first.size():
		if first[k].is_finite() and then[k].is_finite():
			out.append(PackedVector3Array([first[k], (then[k] - first[k]).normalized()]))
	return out


func _beam_lines(seat: FlownCapital, target: Node3D) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	var into: Transform3D = seat.capital.global_transform.affine_inverse()
	var lines: PackedVector3Array = CapitalBeams.of(main.world).crossing_lines(seat.capital, target)
	for k: int in range(0, lines.size(), 2):
		out.append(PackedVector3Array([into * lines[k], into.basis * lines[k + 1]]))
	return out


static func _at(line: PackedVector3Array, ahead_m: float) -> Vector3:
	return line[0] + line[1] * ((-ahead_m - line[0].z) / line[1].z)


# The mount a line came from: the nearest where it left.
func _mount(cap: CapitalShip, line: PackedVector3Array, kind: String) -> String:
	var best: String = ""
	var best_m: float = INF
	for raw: Dictionary in cap.hardpoints()["weapons"]:
		if not raw.get("crosses_ahead", false) or raw["kind"] != kind:
			continue
		var at := Vector3(raw["position"][0], raw["position"][1], raw["position"][2])
		var off: float = _at(line, -at.z + float(raw.get("barrel_m", 0.0))).distance_to(at + Vector3.FORWARD * float(raw.get("barrel_m", 0.0)))
		if off < best_m:
			best_m = off
			best = raw["name"]
	return best


func test_every_shot_runs_parallel_or_through_one_point(type: StringName = use_parameters(SHIPS)) -> void:
	var seat: FlownCapital = await _main(type)
	var cap: CapitalShip = seat.capital
	assert_true(_exec("spawn raider").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.damageable.invulnerable = true
	_exec("shipcmd turrets cease")  # only what is on the trigger flies
	for range_m: float in RANGES_M:
		# Off the bow: the shots meet as far ahead as it is away, and fly past it.
		var at_m := Vector3(0.0, 0.0, -range_m if range_m > 0.0 else 9000.0).rotated(Vector3.UP, 0.35)
		raider.ship.reset_to(cap.global_transform * Transform3D(Basis.IDENTITY, at_m))
		if range_m > 0.0:
			assert_true(seat.targeting.select_id(raider.targetable.get_instance_id()))
		else:
			seat.targeting.clear_selection()
		var kinds: Dictionary = {"turret": await _shot_lines(seat, 40), "beam": _beam_lines(seat, raider.ship if range_m > 0.0 else null)}
		assert_gt(kinds["turret"].size(), 0, "%s at %.0f m: its guns fired" % [type, range_m])
		for kind: String in kinds:
			for line: PackedVector3Array in kinds[kind]:
				var off_deg: float = rad_to_deg(line[1].angle_to(Vector3.FORWARD))
				var at: Vector3 = _at(line, range_m if range_m > 0.0 else 2000.0)
				var said: String = "%s, %s, %s: %.2f degrees off the bow, (%.1f, %.1f) there" % [type,
						"%.0f m" % range_m if range_m > 0.0 else "none", _mount(cap, line, kind), off_deg, at.x, at.y]
				gut.p("LINE " + said)
				if range_m <= 0.0:
					assert_lt(off_deg, PARALLEL_DEG, said)
				elif PARALLEL_NEAR.has(type) and _mount(cap, line, kind).begins_with(PARALLEL_NEAR[type][0]) and range_m < PARALLEL_NEAR[type][1]:
					assert_true(off_deg < PARALLEL_DEG or Vector2(at.x, at.y).length() < POINT_M, said)
				else:
					assert_lt(Vector2(at.x, at.y).length(), POINT_M, said)
		if range_m > 0.0 and seat.weapons.mode == FlownWeapons.Mode.GUNS:
			var sight: Vector3 = cap.global_transform.affine_inverse() * seat.weapons.sight_point()
			gut.p("LINE %s, %.0f m, sight: %s" % [type, range_m, sight])
			assert_almost_eq(sight, Vector3(0.0, 0.0, -range_m), Vector3.ONE * POINT_M, "%s: the HUD's sight stands there" % type)


# Holds `raider` at `at_m` in `cap`'s frame for `ticks`.
func _keep(raider: Combatant, cap: CapitalShip, at_m: Vector3, ticks: int) -> void:
	for _k: int in ticks:
		raider.ship.reset_to(cap.global_transform * Transform3D(Basis.IDENTITY, at_m))
		await _ticks(1)


# How far point `at` (the ship's frame) lies off the line of `cap`'s first beam on the trigger, and how far off the bow that line runs, degrees.
func _beam_off(cap: CapitalShip, at: Vector3) -> Vector2:
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	for k: int in beams.beams_of(cap):
		var s: Dictionary = beams.state(k)
		if FlownWeapons.mode_of_beam(s["mount"]) == FlownWeapons.Mode.BEAMS:
			var way: Vector3 = s["aim"]
			var rel: Vector3 = at - (s["mount"]["position"] as Vector3)
			return Vector2((rel - way * rel.dot(way)).length(), rad_to_deg(way.angle_to(Vector3.FORWARD)))
	return Vector2(INF, INF)


# Whether the beam on `seat`'s trigger strikes `raider` at `at_m`, by a tap of the fire button, and by another goes off again.
func _strikes(seat: FlownCapital, raider: Combatant, at_m: Vector3) -> bool:
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	beams.set_hit_log(true)
	await _tap(InputAdapter.FIRE)
	await _keep(raider, seat.capital, at_m, 30)
	await _tap(InputAdapter.FIRE)
	var struck: Array = beams.hit_log().map(func(hit: Array) -> int: return hit[0])
	beams.set_hit_log(false)
	return struck.has(raider.damageable.get_instance_id())


func test_a_beam_that_swings_goes_to_the_selected_target_and_the_sight_with_it(type: StringName = use_parameters(SWINGERS)) -> void:
	var seat: FlownCapital = await _main(type)
	var cap: CapitalShip = seat.capital
	assert_true(_exec("spawn raider").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.damageable.invulnerable = true
	_exec("shipcmd turrets cease")
	assert_eq(seat.weapons.mode, FlownWeapons.Mode.BEAMS)
	var spot := Vector3(600.0, -300.0, -2500.0)  # 15 degrees off the bow
	assert_true(seat.targeting.select_id(raider.targetable.get_instance_id()))
	await _keep(raider, cap, spot, 420)
	assert_lt(_beam_off(cap, spot).x, 3.0, "its line runs through the target itself")
	var into: Transform3D = cap.global_transform.affine_inverse()
	assert_lt((into * seat.weapons.sight_point()).distance_to(spot), 15.0, "and the sight stands on it: %s" % (into * seat.weapons.sight_point()))
	assert_true(seat.weapons.has_sight(), "the HUD draws it there")
	assert_true(await _strikes(seat, raider, spot), "it strikes the target")
	if type != &"shadow_battlecrab":  # its arc ends abeam
		var aside := Vector3(1800.0, 1200.0, 2400.0)  # 138 degrees off the bow, clear of the ship itself
		await _keep(raider, cap, aside, 1200)
		assert_lt(_beam_off(cap, aside).x, 3.0, "astern as well")
		assert_lt((into * seat.weapons.sight_point()).distance_to(aside), 15.0, "and the sight")
		assert_true(await _strikes(seat, raider, aside), "it strikes there too")
	for away: Array in [[null, "nothing selected"], [Vector3(0.0, 0.0, 3000.0), "behind its own hull"]]:
		if away[0] == null:
			seat.targeting.clear_selection()
		else:
			assert_true(seat.targeting.select_id(raider.targetable.get_instance_id()))
		await _keep(raider, cap, spot if away[0] == null else away[0], 1200)
		assert_lt(_beam_off(cap, Vector3.ZERO).y, PARALLEL_DEG, "%s: parallel to the bow" % away[1])
		var sight: Vector3 = cap.global_transform.affine_inverse() * seat.weapons.sight_point()
		assert_lt(_beam_off(cap, sight).x, 1.0, "%s: the sight on its line, at %s" % [away[1], sight])


## The G'Quan's cannons and lasers turn to the selected target inside their cone (30 degrees), the sight and the HUD's word with them, and
## run straight ahead outside it.
func test_guns_and_beams_with_a_cone_turn_to_the_selected_target_inside_it_only() -> void:
	var seat: FlownCapital = await _main(&"narn_gquan")
	var cap: CapitalShip = seat.capital
	assert_true(_exec("spawn raider").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.damageable.invulnerable = true
	assert_true(seat.targeting.select_id(raider.targetable.get_instance_id()))
	for inside: bool in [true, false]:
		var off: float = deg_to_rad(22.0 if inside else 50.0)
		var spot := Vector3(0.0, sin(off), -cos(off)) * 3000.0
		await _keep(raider, cap, spot, 700)
		assert_eq(seat.weapons.mode, FlownWeapons.Mode.GUNS)
		assert_eq(seat.weapons.bears(), 1 if inside else 0, "IN ARC, or OUT OF ARC")
		main.debug_fire = true
		await _keep(raider, cap, spot, 40)
		main.debug_fire = false
		var ways: Array[float] = []
		var flying: PackedVector3Array = _bolts(cap, [BoltMesh.look_for(WeaponSpec.of_weapon(&"narn_twin_particle"))])
		for at: Vector3 in flying:
			if at.is_finite():
				ways.append(rad_to_deg(atan2(at.y + 3.6, -at.z - 63.0)))
		assert_gt(ways.size(), 0, "bolts fly")
		for way: float in ways:
			assert_almost_eq(way, 22.4 if inside else 0.0, 1.0, "a bolt on its way to the target, or straight ahead")
		if inside:
			assert_lt(_beam_off(cap, spot).x, 3.0, "a laser's line runs through the target")
		else:
			assert_lt(_beam_off(cap, spot).y, PARALLEL_DEG, "a laser runs parallel to the bow")
		seat.weapons.mode = FlownWeapons.Mode.BEAMS
		var sight: Vector3 = cap.to_local(seat.weapons.sight_point())
		assert_lt(_beam_off(cap, sight).x, 1.0, "the sight stands on the laser's line: %s" % sight)
		seat.weapons.mode = FlownWeapons.Mode.GUNS
