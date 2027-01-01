extends GutTest
## Every missile and torpedo that speeds up comes straight out of its own tube, a captain's and a pilot's alike, whichever way the tube points
## and wherever the target lies; it stays clear of the hull it left, rises out where it can be seen, and turns onto its target after that.

const MISSILES: int = FlownWeapons.Mode.MISSILES
## How long the first stretch is that must follow the tube, in ticks, and how far off its line it may be.
const FIRST_TICKS: int = 20
const MOST_OFF_DEG: float = 2.0
## The target's distance abeam, where no tube of these ships points.
const ABEAM_M: float = 1600.0
const HULLS: Array[StringName] = [&"ea_hyperion", &"ea_warlock", &"ea_omega", &"narn_defense_platform", &"drazi_sunhawk", &"drazi_warbird"]

var main: Main
var _launches: Array = []


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 7
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	DebugConsole.flags.invulnerable = false


func _bring(type: StringName, faction: StringName, place: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, "Ship", main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + nose * (Vector3(0.0, 0.0, -6000.0) + place)), nose)
	return cap


# Where every guided round in flight is (World).
func _rounds(weapon: StringName) -> PackedVector3Array:
	var out := PackedVector3Array()
	var look: int = BoltMesh.look_for(WeaponSpec.of_weapon(weapon))
	var rows: PackedFloat32Array = SimCore.for_tree(get_tree()).core.bolt_transforms(look, 1.0, 1.0, Basis.IDENTITY, 0, 0.0)
	for k: int in rows.size() / 12:
		out.append(Vector3(rows[12 * k + 3], rows[12 * k + 7], rows[12 * k + 11]))
	return out


# The round nearest to where `at` would be, of `weapon`; INF when none is within `within` m.
func _nearest(weapon: StringName, at: Vector3, within: float) -> Vector3:
	var best: Vector3 = Vector3.INF
	for p: Vector3 in _rounds(weapon):
		if p.distance_to(at) < minf(within, best.distance_to(at)):
			best = p
	return best


# The launcher mounts of `ship` whose rounds speed up.
func _tubes_of(guns: CapitalGuns, ship: CapitalShip) -> Array[int]:
	var out: Array[int] = []
	for k: int in guns.mounts_of(ship):
		var entry: Dictionary = guns.mount_entry(k)
		if str(entry["kind"]) == "missile" and (entry["spec"] as WeaponSpec).speed_up_s > 0.0:
			out.append(k)
	return out


func test_a_round_follows_the_line_of_its_tube(p: Array = use_parameters([[false], [true]])) -> void:
	var table: PackedStringArray = []
	for type: StringName in HULLS:
		_launches = []
		var ship: CapitalShip = _bring(type, Factions.EARTH_ALLIANCE, Vector3.ZERO)
		var mark: CapitalShip = _bring(&"ea_omega", Factions.RAIDERS, Vector3(ABEAM_M, 0.0, 0.0))
		if ship == null or mark == null:
			return
		await wait_physics_frames(1)
		var guns: CapitalGuns = CapitalGuns.of(main.world)
		guns.hold(mark, true)
		guns.hold_interceptors(mark, true)
		CapitalBeams.of(main.world).hold(ship, true)
		for cap: CapitalShip in [ship, mark]:
			if cap.hangar != null:
				cap.hangar.empty()
		var tubes: Array[int] = _tubes_of(guns, ship)
		assert_gt(tubes.size(), 0, "%s has tubes" % type)
		if p[0]:
			for k: int in tubes:
				guns._rows.set_mount_trigger(k, MISSILES)
			guns.pull_trigger(ship, MISSILES, mark)
		var heard: Callable = func(at: Vector3, weapon: String, id: int) -> void:
			if id == ship.get_instance_id():
				_launches.append([at, weapon])
		guns.missile_launched.connect(heard)
		for t: int in 900:
			await get_tree().physics_frame
			if not _launches.is_empty():
				break
		assert_gt(_launches.size(), 0, "%s launches, on a trigger: %s" % [type, p[0]])
		if _launches.is_empty():
			return
		var from: Vector3 = _launches[0][0]
		var weapon := StringName(str(_launches[0][1]))
		var drift: Vector3 = ship.linear_velocity
		var body: Transform3D = ship.global_transform
		var start: Vector3 = _nearest(weapon, from, 40.0)
		var t0: float = SimClock.now()
		for t: int in FIRST_TICKS:
			await get_tree().physics_frame
		var went: float = SimClock.now() - t0
		var now: Vector3 = _nearest(weapon, start + drift * went, 60.0)
		var way: Vector3 = body.basis.inverse() * (now - start - drift * went).normalized()
		# Its tube: the one it came out of.
		var tube: Dictionary = {}
		for k: int in tubes:
			var entry: Dictionary = guns.mount_entry(k)
			if str(entry["weapon"]) == str(weapon) and (tube.is_empty()
					or (body * (entry["position"] as Vector3)).distance_to(from) < (body * (tube["position"] as Vector3)).distance_to(from)):
				tube = entry
		var axis: Vector3 = tube["axis"]
		if tube.has("rides"):
			axis = axis.rotated(Vector3.UP, atan2(way.x, way.z))  # its housing had turned toward the target by then, and tilted a little
			assert_gt(absf(way.x), 0.1, "%s's housing turned" % type)
		var off: float = rad_to_deg(way.angle_to(axis))
		table.append("%s %s: tube %v, round %v, %.1f deg off" % [type, weapon, axis.snappedf(0.01), way.snappedf(0.01), off])
		assert_lt(off, 6.0 if tube.has("rides") else MOST_OFF_DEG, table[-1])
		guns.missile_launched.disconnect(heard)
		ship.queue_free()
		mark.queue_free()
		await wait_physics_frames(3)
	gut.p("%s\n%s" % ["a pilot's" if p[0] else "a captain's", "\n".join(table)])


func test_a_hyperions_torpedo_rises_clear_of_her_and_curves_over() -> void:
	var ship: CapitalShip = _bring(&"ea_hyperion", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	var mark: CapitalShip = _bring(&"ea_omega", Factions.RAIDERS, Vector3(0.0, 0.0, -1700.0))
	if ship == null or mark == null:
		return
	await wait_physics_frames(1)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	guns.hold(mark, true)
	guns.hold_interceptors(mark, true)
	CapitalBeams.of(main.world).hold(ship, true)
	var track := PackedVector3Array()
	var at: Vector3 = Vector3.INF
	var from := Transform3D.IDENTITY
	var rest := Vector3.ZERO
	var since: float = 0.0
	for t: int in 1500:
		await get_tree().physics_frame
		var found: Vector3 = _nearest(&"ea_torpedo", at if at != Vector3.INF else ship.global_position, 60.0 if at != Vector3.INF else 400.0)
		if found == Vector3.INF:
			if at != Vector3.INF:
				break
			continue
		if at == Vector3.INF:
			from = ship.global_transform
			rest = ship.linear_velocity
			since = SimClock.now()
		at = found
		track.append(from.affine_inverse() * (at - rest * (SimClock.now() - since)))  # where she was going as it left
	assert_gt(track.size(), 120, "it flew")
	var top: float = 0.0
	var level_at: float = 0.0
	for k: int in track.size():
		if track[k].y > top:
			top = track[k].y
			level_at = Vector2(track[k].x, track[k].z).distance_to(Vector2(track[0].x, track[0].z))
	var straight: int = 0
	while straight < track.size() and Vector2(track[straight].x - track[0].x, track[straight].z - track[0].z).length() < 5.0:
		straight += 1
	gut.p("out at %.0f m, straight up to %.0f m, top %.0f m after %.0f m along, %.1f s in all" % [track[0].y, track[mini(straight, track.size() - 1)].y, top, level_at, track.size() / 60.0])
	assert_gt(track[mini(straight, track.size() - 1)].y - track[0].y, 100.0, "straight up first")
	assert_gt(top - track[0].y, 200.0, "high over her")
	assert_lt(track[-1].y, 0.5 * top, "and down onto the target")
