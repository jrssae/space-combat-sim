class_name RaidCase
extends GutTest
## Raiders at work on civilian ships in a small world (`TierWorld`), near the player or far out in the low-attention tier. What the
## raid tests share.

const RAIDER: StringName = &"raider_fighter"
const CAPITALS: Array[StringName] = [&"ea_asimov", &"ea_mining_transport"]
const FAR_M: float = 45000.0
## Ticks per real tick: the physics rate and the time scale rise together, so each step is still 1/60 s of sim time.
const SPEED_UP: float = 8.0

var tw: TierWorld = null
var _saved: Dictionary = {}
var _speed: Array = []


func before_each() -> void:
	_saved = TierWorld.save_settings()
	_speed = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	add_child_autofree(JoltPace.new())  # many Jolt steps a frame: let the worker pool keep up


func after_each() -> void:
	_close()
	Engine.physics_ticks_per_second = _speed[0]
	Engine.time_scale = _speed[1]
	Engine.max_physics_steps_per_frame = _speed[2]
	TierWorld.restore_settings(_saved)


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(int(_speed[2]), roundi(2.0 * SPEED_UP))


# A fresh world with `raiders` raiders and `allies` Starfuries in its pool.
func _open(raiders: int, allies: int = 0, far: bool = false) -> void:
	_close()
	SimClock.reset()
	Factions.reset()
	ContactScan.invalidate()
	TierWorld.set_tier(15000.0 if far else 0.0)
	tw = TierWorld.new()
	tw.build(self, raiders, allies)


func _close() -> void:
	if tw != null:
		tw.free_capitals()
		tw.free_world()
	tw = null


# A civilian of catalogue type `type` under way at `at`: a small craft from the pool, or a big ship.
func _prey(type: StringName, at: Vector3, seed_value: int = 1) -> RigidBody3D:
	if CAPITALS.has(type):
		return tw.cruiser(Factions.EARTH_ALLIANCE, "PREY", at, Vector3(0.0, 0.0, -60.0), type)
	tw.pool.prepare(type, 1)
	var brain := BrainFactory.from_behaviour(ShipCatalog.civilian_behaviour(type), tw.world.to_universe(at), seed_value)["brain"] as PilotBrain
	return tw.pool.acquire("PREY", tw.world.to_universe(at), Basis.IDENTITY, Vector3(0.0, 0.0, -80.0), brain, type).ship


# `count` raiders ahead of and above a ship at `at`, coming at it.
func _wing(count: int, at: Vector3, seed_value: int = 1) -> Array[Combatant]:
	var out: Array[Combatant] = []
	for i: int in count:
		var off := Vector3(-400.0 + 260.0 * i, 400.0, -2600.0 - 150.0 * i)
		out.append(tw.fighter(RAIDER, "RAIDER %d" % (i + 1), at + off, seed_value * 100 + i, Basis.looking_at(-off.normalized(), Vector3.UP)))
	return out


# Runs until `done` says so or `cap_s` have gone; the seconds it took, or -1.
func _until(done: Callable, cap_s: float) -> float:
	var from: float = SimClock.now()
	while SimClock.now() - from < cap_s:
		await get_tree().physics_frame
		if done.call():
			return SimClock.now() - from
	return -1.0


func _seconds(s: float) -> void:
	await _until(func() -> bool: return false, s)


static func _hull(body: Node) -> HullHealth:
	return Damageable.of(body).hull


# The name of what `c`'s pilot attacks, "" for nothing.
static func _target_of(c: Combatant) -> String:
	return String(c.driver.brain.describe().get("target", ""))
