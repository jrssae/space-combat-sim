class_name PastHullCase
extends GutTest
## Pilots on patrol whose straight way leads through the middle of a big hull, or a little beside it, in a world of their own: for the tests
## that they fly round it.

const SPEED_UP: int = 6
const START_M: float = 1200.0  # how far before the hull's end they start
const PAST_M: float = 700.0  # and how far beyond it they count as past
const EA: StringName = Factions.EARTH_ALLIANCE
## Who flies: the ship, its cruise speed, its way and how far off the middle it is aimed (the hull's frame), and how much farther back it starts.
const PASSERS: Array[Array] = [
	["starfury_aurora", 120.0, Vector3.RIGHT, Vector3.ZERO, 0.0],
	["starfury_aurora", 120.0, Vector3.BACK, Vector3(25.0, -20.0, 0.0), 0.0],
	["ea_thunderbolt", 120.0, Vector3.DOWN, Vector3.ZERO, 300.0],
	["saturn_4_transport", 60.0, Vector3(1.0, 0.3, 0.8), Vector3(0.0, 10.0, 0.0), 0.0],
]

var world: WorldFrame = null
var _backup: Dictionary = {}


func before_each() -> void:
	for key: StringName in [&"perf_threads", &"sim_step"]:
		_backup[key] = Settings.get_value(key)
	add_child_autofree(JoltPace.new())  # many Jolt steps a frame: let the worker pool keep up
	CapitalHangar.stocked_on_spawn = false


func after_each() -> void:
	_pace(1)
	CapitalHangar.stocked_on_spawn = true
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])


func _pace(times: int) -> void:
	Engine.time_scale = float(times)
	Engine.physics_ticks_per_second = 60 * times
	Engine.max_physics_steps_per_frame = 8 * times


func _start_world() -> void:
	Factions.reset()
	ContactScan.invalidate()
	await get_tree().process_frame
	await get_tree().physics_frame
	SimClock.reset()  # each flight starts at the same time
	world = WorldFrame.new()
	world.name = "World"
	add_child(world)
	var projectiles := Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)


func _end_world() -> void:
	_pace(1)
	world.queue_free()
	await wait_physics_frames(3)


func _hull(type: StringName, moves: Vector3 = Vector3.ZERO) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, EA, String(type), moves)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	world.spawn(cap, world.to_universe(Vector3.ZERO), Basis.IDENTITY)
	cap.set_course(Vector3.FORWARD, moves)
	return cap


# A pilot on patrol past the middle of a hull that reaches `reach` m from it to each side, as a row of PASSERS says.
func _passer(row: Array, middle: Vector3, reach: Vector3) -> Dictionary:
	var way: Vector3 = (row[2] as Vector3).normalized()
	var aim: Vector3 = middle + (row[3] as Vector3)
	var half: float = absf(way.x) * reach.x + absf(way.y) * reach.y + absf(way.z) * reach.z
	var at: Vector3 = aim - way * (half + START_M + float(row[4]))
	var c: Combatant = ShipAssembly.build(load("res://assets/ships/%s.tres" % row[0]) as ShipSpec, world, world.get_node("Projectiles") as Node3D, {
		ShipAssembly.OPT_FACTION: EA, ShipAssembly.OPT_FORCE_ASSIST: true, ShipAssembly.OPT_AI: true})
	world.spawn(c.ship, world.to_universe(at), Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.8 else Vector3.RIGHT))
	c.ship.linear_velocity = way * float(row[1])
	var on: Vector3 = aim + way * (half + 4000.0) - at
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury",
			"patrol": {"cruise_mps": row[1], "waypoints": [[on.x, on.y, on.z], [2.0 * on.x, 2.0 * on.y, 2.0 * on.z]]}}, world.to_universe(at), 7)
	assert_true(made["ok"], made["error"])
	c.driver.brain = made["brain"]
	var met: Array[String] = []
	c.ship.contact_monitor = true
	c.ship.max_contacts_reported = 4
	c.ship.body_entered.connect(func(body: Node) -> void: met.append(String(body.name)))
	return {"ship": c.ship, "name": "%s along %s" % [row[0], way], "way": way, "cruise": float(row[1]), "met": met, "slow_s": 0.0, "stood_s": 0.0, "past": false,
			"until": aim.dot(way) + half + PAST_M, "straight_s": (2.0 * half + START_M + float(row[4]) + PAST_M) / float(row[1])}


# Flies them until all are past, or for a quarter longer than the straight way takes and 10 s more: every ship's place each tick.
func _fly(passers: Array[Dictionary]) -> Array[int]:
	var places: Array[int] = []
	var limit_s: float = 0.0
	for p: Dictionary in passers:
		limit_s = maxf(limit_s, 1.25 * float(p["straight_s"]) + 10.0)
	_pace(SPEED_UP)
	var left: int = passers.size()
	while left > 0 and places.size() < int(limit_s * 60.0):
		await get_tree().physics_frame
		left = 0
		var text: String = ""
		for p: Dictionary in passers:
			var ship: Ship = p["ship"]
			text += str(ship.global_position)
			p["past"] = bool(p["past"]) or ship.global_position.dot(p["way"]) > float(p["until"])
			left += 0 if p["past"] else 1
			p["slow_s"] = float(p["slow_s"]) + 1.0 / 60.0 if not p["past"] and ship.linear_velocity.length() < 0.25 * float(p["cruise"]) else 0.0
			p["stood_s"] = maxf(p["stood_s"], p["slow_s"])
		places.append(text.hash())
	_pace(1)
	return places


func _went_round(passers: Array[Dictionary], what: String) -> void:
	for p: Dictionary in passers:
		assert_true(p["past"], "%s, %s: it is past in time" % [what, p["name"]])
		assert_lt(float(p["stood_s"]), 2.0, "%s, %s: it does not stop" % [what, p["name"]])
		assert_eq(p["met"], [] as Array[String], "%s, %s: it touches nothing" % [what, p["name"]])


func _all_past(cap: CapitalShip) -> Array[Dictionary]:
	var passers: Array[Dictionary] = []
	for row: Array in PASSERS:
		passers.append(_passer(row, cap.global_position, cap.half_extents()))
	return passers
