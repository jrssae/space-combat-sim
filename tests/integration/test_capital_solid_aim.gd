extends GutTest
## Where capitals aim on another's hull, on the generated assets: every point their brains can name lies inside the collision
## (`CapitalAimPoints`), so a ship whose guns only its helm aims hits an open hull from abeam as it does from an angle, and guns
## and beams told to aim at the end of a hull lying broadside keep firing there.

const AVIOKI: StringName = &"brakiri_avioki"
const HYPERION: StringName = &"ea_hyperion"
const OMEGA: StringName = &"ea_omega"
const BRAKIRI: StringName = &"brakiri"
const HEAVY_DAMAGE: float = 15.0
const PART_ENGINES: int = 3
const SPEED_UP: float = 4.0

var main: Main
var _backup: Array = []
var _tier_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_backup = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)  # every ship here a real body
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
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
	Engine.physics_ticks_per_second = _backup[0]
	Engine.time_scale = _backup[1]
	Engine.max_physics_steps_per_frame = _backup[2]


func _fly(seconds: float) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_backup[2], roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
	_normal_speed()


# A capital `ahead_m` along the player's nose, its bow turned by `yaw_deg` from the player's; it holds still, or its brain has it.
func _spawn(type: StringName, faction: StringName, ahead_m: float, yaw_deg: float, brain: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	var basis: Basis = main.ship.global_basis.rotated(main.ship.global_basis.y, deg_to_rad(yaw_deg))
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * ahead_m), basis)
	if not brain:
		cap.set_course(-basis.z, rest)
	return cap


# A hostile Hyperion `ahead_m` off with its bow turned by `yaw_deg`: it takes no harm and holds its fire.
func _hyperion(ahead_m: float, yaw_deg: float) -> CapitalShip:
	var target: CapitalShip = _spawn(HYPERION, Factions.RAIDERS, ahead_m, yaw_deg)
	target.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(target, true)
	CapitalGuns.of(main.world).hold_interceptors(target, true)
	CapitalBeams.of(main.world).hold(target, true)
	return target


# `cap`'s heavy bolts landing on `target`, by section, filled in as they land.
func _heavy_hits(cap: CapitalShip, target: CapitalShip) -> Dictionary[String, int]:
	var hits: Dictionary[String, int] = {}
	var shooter: int = cap.get_instance_id()
	target.section_hit.connect(func(section: String, info: HitInfo) -> void:
		if info.shooter_id == shooter and info.damage > HEAVY_DAMAGE:
			hits[section] = int(hits.get(section, 0)) + 1)
	return hits


func _sum(hits: Dictionary[String, int]) -> int:
	var all: int = 0
	for section: String in hits:
		all += hits[section]
	return all


# `ship`'s collision by section as bodies of their own at `at`, the rotating pieces at rest: what the physics engine calls solid.
func _solid_copy(ship: CapitalShip, at: Vector3) -> void:
	var pivots: Dictionary[String, Vector3] = {}
	for rotor: CapitalRotor in ship.rotors:
		pivots[rotor.piece_name] = rotor.pivot
	for entry: Dictionary in ship.sections.pieces:
		var body := StaticBody3D.new()
		body.set_meta(&"section", entry["name"])
		for shape: Dictionary in entry["shapes"]:
			var node := CollisionShape3D.new()
			node.shape = shape["shape"]
			node.transform = shape["transform"]
			body.add_child(node)
		add_child_autofree(body)
		body.global_position = at + pivots.get(entry["piece"], Vector3.ZERO)
	for pair: CapitalGunPair in ship.gun_pairs:  # the turrets that turn as bodies of their own
		var body := StaticBody3D.new()
		body.set_meta(&"section", pair.piece_name)
		for shape: Dictionary in pair.remains()["shapes"]:
			var node := CollisionShape3D.new()
			node.shape = shape["shape"]
			node.transform = shape["transform"]
			body.add_child(node)
		add_child_autofree(body)
		body.global_position = at


func test_every_capitals_aim_points_lie_inside_its_collision() -> void:
	var place: Vector3 = main.ship.global_position + Vector3(0.0, 0.0, 60000.0)
	var asked: Array[Array] = []
	var types: int = 0
	var loadouts: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CapitalData.LOADOUTS_PATH))
	for id: String in loadouts["hulls"]:
		if not FileAccess.file_exists("res://assets/generated/%s/hardpoints.json" % id):
			continue
		var ship: CapitalShip = CapitalShip.create(StringName(id), Factions.RAIDERS, id, Vector3.ZERO)
		if ship == null:
			continue
		types += 1
		place.y += 6000.0
		_solid_copy(ship, place)
		var mounts: Dictionary = CapitalBrainSpec.mounts(ship)
		var points: Dictionary = CapitalBrainSpec.points(ship)
		assert_eq((mounts["aims"] as PackedVector3Array).size(), (mounts["names"] as PackedStringArray).size())
		for list: Array in [[mounts["names"], mounts["aims"]], [points["keys"], points["aims"]]]:
			for k: int in (list[0] as PackedStringArray).size():
				asked.append([id, list[0][k], place + (list[1] as PackedVector3Array)[k]])
		ship.free()
	await wait_physics_frames(2)
	var query := PhysicsPointQueryParameters3D.new()
	query.collision_mask = 1
	var outside := PackedStringArray()
	for one: Array in asked:
		query.position = one[2]
		var sections := PackedStringArray()
		for found: Dictionary in main.ship.get_world_3d().direct_space_state.intersect_point(query):
			sections.append(str((found["collider"] as Node).get_meta(&"section", "")))
		var key: String = one[1]
		if sections.is_empty() or key.begins_with("section:") and not sections.has(key.trim_prefix("section:")):
			outside.append("%s %s (in %s)" % [one[0], key, sections])
	assert_gt(types, 8, "the built capitals")
	assert_eq(outside, PackedStringArray(), "of %d points on %d hulls" % [asked.size(), types])
	gut.p("%d aim points on %d hulls" % [asked.size(), types])


func test_fixed_guns_hit_an_open_hull_from_abeam_as_from_an_angle() -> void:
	var landed: Array[int] = []
	for yaw_deg: float in [90.0, 60.0]:
		var target: CapitalShip = _hyperion(7200.0, yaw_deg)
		var cap: CapitalShip = _spawn(AVIOKI, BRAKIRI, 3000.0, 0.0, true)
		var hits: Dictionary[String, int] = _heavy_hits(cap, target)
		await _fly(40.0)
		landed.append(_sum(hits))
		gut.p("an Avioki on a Hyperion at %.0f deg: %d heavy hits in 40 s, %s" % [yaw_deg, landed[-1], hits])
		cap.queue_free()
		target.queue_free()
		await wait_physics_frames(3)
	assert_gt(landed[1], 30, "from an angle")
	assert_gt(landed[0], roundi(0.8 * landed[1]), "straight from the side about as often")


func test_fixed_guns_ordered_onto_the_engines_of_a_broadside_hull_hit_that_end() -> void:
	var target: CapitalShip = _hyperion(7500.0, 90.0)
	var cap: CapitalShip = _spawn(AVIOKI, BRAKIRI, 3000.0, 0.0, true)
	SimCore.for_tree(get_tree()).core.capital_set_orders(cap.get_instance_id(), target.get_instance_id(), PART_ENGINES, true, false)
	var hits: Dictionary[String, int] = _heavy_hits(cap, target)
	await _fly(40.0)
	assert_gt(_sum(hits), 20, "it keeps firing (%s)" % hits)
	assert_gt(int(hits.get("engines", 0)), roundi(0.7 * _sum(hits)), "most land on the engines, 460 m from the hull's middle (%s)" % hits)


func test_beams_told_to_aim_at_either_end_of_a_broadside_hull_keep_firing() -> void:
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var target: CapitalShip = _hyperion(7500.0, 90.0)
	var cap: CapitalShip = _spawn(OMEGA, BRAKIRI, 3000.0, 180.0)  # its stern beams turn, and bear on it
	CapitalBrains.of(main.world).leave(cap)  # the order below stands
	CapitalGuns.of(main.world).hold(cap, true)
	var aims: Dictionary = {}
	var solid: Dictionary[String, Vector3] = CapitalAimPoints.sections(target)
	for section: String in ["engines", "bow"]:
		aims[section] = solid[section]
	for section: String in aims:
		beams.set_order_id(cap, target.get_instance_id(), aims[section], true)
		var lit: Dictionary[int, int] = {}
		var was: Dictionary[int, int] = {}
		var off_deg: float = 0.0
		for step: int in 240:
			await _fly(0.2)
			for k: int in beams.beams_of(cap):
				var s: Dictionary = beams.state(k)
				if int(s["target"]) == 0:
					continue
				if int(s["phase"]) == CapitalBeams.PHASE_FIRING and was.get(k, 0) != CapitalBeams.PHASE_FIRING:
					lit[k] = int(lit.get(k, 0)) + 1
				if int(s["phase"]) == CapitalBeams.PHASE_FIRING:
					var from: Vector3 = cap.global_transform * (s["mount"]["position"] as Vector3)
					var way: Vector3 = target.global_transform * (aims[section] as Vector3) - from
					off_deg = maxf(off_deg, rad_to_deg((cap.global_basis * (s["aim"] as Vector3)).angle_to(way)))
				was[k] = int(s["phase"])
		assert_eq(lit.size(), 4, "%s: its four stern beams" % section)
		for k: int in lit:
			assert_gt(lit[k], 2, "%s: emitter %d lit %d times in 48 s" % [section, k, lit[k]])
		assert_lt(off_deg, 0.6, "%s: on the point whenever one is on" % section)
