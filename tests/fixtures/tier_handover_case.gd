class_name TierHandoverCase
extends TestSteps
## The shared world of the tier handover test: the pooled ships, the player, the tier director on a core, a
## scripted brain, and the helpers that build the world, read what Jolt holds and check the scan stays continuous.

const POOL: int = 14
const DT: float = 1.0 / 60.0
const SETTINGS: Array[StringName] = [&"sim_step",
		&"tier_radius_m", &"tier_hz", &"ai_think_rate", &"perf_threads"]
const SCHEDULES: Array[StringName] = [&"threaded"]  # the inline step is gone, so only the threaded schedule is left
const RADIUS_M: float = 10000.0

var world: WorldFrame
var projectiles: Node3D
var pool: ShipPool
var player: Combatant
var sim: SimCore
var tier: TierDirector
var _saved: Dictionary = {}


## Holds one command, so the ship flies the same way on its body and in the tier.
class ThrustBrain extends PilotBrain:
	var thinks: int = 0

	func think(_p: Perception, _dt: float) -> PilotCommand:
		thinks += 1
		var cmd := PilotCommand.new()
		cmd.flight.main_left = 0.4
		cmd.flight.main_right = 0.4
		cmd.flight.rot = Vector3(0.0, 0.2, 0.0)
		return cmd


func before_each() -> void:
	for key: StringName in SETTINGS:
		_saved[key] = Settings.get_value(key)
	for key: StringName in [&"ai_think_rate"]:
		Settings.set_value(key, true)
	Settings.set_value(&"tier_radius_m", RADIUS_M)
	Settings.set_value(&"tier_hz", 20.0)
	Factions.reset()
	ContactScan.invalidate()
	_build()


func after_each() -> void:
	for key: StringName in SETTINGS:
		Settings.set_value(key, _saved[key])
	Factions.reset()
	ContactScan.invalidate()


# A world with the pool, the player at the origin, the core and the director.
func _build() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	pool = ShipPool.new()
	pool.name = "Ships"
	world.add_child(pool)
	pool.world = world
	pool.projectiles = projectiles
	player = ShipAssembly.build(load("res://assets/ships/starfury_aurora.tres") as ShipSpec, world, projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: "PLAYER",
		ShipAssembly.OPT_CONSOLE_OWNER: true,
	})
	world.spawn(player.ship, world.to_universe(Vector3.ZERO))
	pool.player = player.ship
	pool.prepare(ShipPool.DEFAULT_TYPE, POOL)
	FlightBatch.attach(world)
	sim = SimCore.attach(world)
	tier = TierDirector.attach(world, pool)


# The world torn down and built again (a seeded run from the same start).
func _rebuild() -> void:
	world.get_parent().remove_child(world)
	world.free()
	await get_tree().physics_frame
	ContactScan.invalidate()
	_build()
	await get_tree().physics_frame


# Far ships no director can demote (built outside the pool), 20 km out, first in the tree and so in the core's rows.
func _strays(n: int) -> Array[Combatant]:
	var holder := Node3D.new()
	holder.name = "Strays"
	world.add_child(holder)
	world.move_child(holder, 0)
	var out: Array[Combatant] = []
	for i: int in n:
		var stray: Combatant = ShipAssembly.build(load("res://assets/ships/starfury_aurora.tres") as ShipSpec, world, projectiles, {
			ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
			ShipAssembly.OPT_DISPLAY_NAME: "STRAY %d" % i,
		})
		world.spawn(stray.ship, world.to_universe(Vector3(float(i) * 100.0, 0.0, -20000.0)), Basis.IDENTITY, holder)
		out.append(stray)
	return out


func _raider(display_name: String, at: Vector3, brain: PilotBrain, velocity: Vector3 = Vector3.ZERO) -> Combatant:
	var c: Combatant = pool.acquire(display_name, world.to_universe(at), Basis.IDENTITY, velocity, brain)
	assert_not_null(c, "a raider from the pool")
	return c


# A real cruiser (a Hyperion, nothing aboard) of the Earth Alliance.
func _cruiser(display_name: String, at: Vector3, velocity: Vector3 = Vector3.ZERO) -> CapitalShip:
	return TierWorld.place_capital(world, &"ea_hyperion", Factions.EARTH_ALLIANCE, display_name, at, velocity)


func _ai_brain(at: Vector3, seed_value: int) -> PilotBrain:
	return BrainFactory.from_behaviour({"type": "ai", "profile": "raider"}, world.to_universe(at), seed_value)["brain"] as PilotBrain


static func _in_jolt(body: RigidBody3D) -> bool:
	return PhysicsServer3D.body_get_space(body.get_rid()).is_valid()


static func _parked(ship: Ship) -> bool:
	return ship.is_tier_parked() and not ship.visible and not ship.can_process()


# Switches the tier's step schedule and proves the live step took it (the batch's cached mode and the core's readout).
func _use_schedule(schedule: StringName) -> void:
	Settings.set_value(&"sim_step", schedule)
	assert_eq(BrainBatch.step_mode(), BrainBatch.step_mode_of(schedule), "the batch steps on %s" % schedule)
	var read: Dictionary = DebugConsole.registry.read("core.step_mode")
	assert_eq(str(read.get("value", "")), String(schedule), "core.step_mode reads %s back" % schedule)


# Proves the native thinks of the last ticks ran where the schedule says: off the main thread only when threaded.
func _assert_step_ran(schedule: StringName) -> void:
	var host: Object = NativeBrains.host(get_tree())
	assert_not_null(host, "%s: a brain host ran" % schedule)
	if host != null:
		assert_eq(bool(host.step_off_main()), schedule == &"threaded", "%s: the last job ran %s the main thread" % [
				schedule, "off" if schedule == &"threaded" else "on"])


# Ticks `n` times, recording each tick the ship's row in the core (its scan position) and its velocity then.
func _scan_ticks(n: int, c: Combatant, scan: Array) -> void:
	var id: int = c.ship.get_instance_id()
	for i: int in n:
		await get_tree().physics_frame
		var row: int = int(sim.core.row_of_id(id))
		var vel: Vector3 = (sim.core.tier_state(id)["velocity"] as Vector3) if c.ship.is_tier_parked() else c.ship.linear_velocity
		scan.append([sim.core.row_position(row) if row >= 0 else Vector3.INF, vel])


# The scan never jumps at a handover: each tick's step is the ship's motion over a tick, give or take one tick's motion
# (a tier row is integrated one tick ahead of the body rows), and never backwards.
func _assert_scan_continuous(scan: Array, why: String) -> void:
	var worst: float = 0.0
	var gaps: int = 0
	var backwards: int = 0
	for i: int in range(1, scan.size()):
		var p0: Vector3 = scan[i - 1][0]
		var p1: Vector3 = scan[i][0]
		if not p0.is_finite() or not p1.is_finite():
			gaps += 1
			continue
		var tick_m: float = maxf((scan[i - 1][1] as Vector3).length(), (scan[i][1] as Vector3).length()) * DT
		var step: Vector3 = p1 - p0
		worst = maxf(worst, absf(step.length() - tick_m) / maxf(tick_m, 1e-6))
		if step.dot(scan[i][1] as Vector3) < -0.001:
			backwards += 1
	assert_eq(gaps, 0, "%s: the ship had a row in the scan every tick" % why)
	assert_lte(worst, 1.02, "%s: no scan step strayed from a tick's motion by more than one tick's motion (worst %.3f ticks)" % [why, worst])
	assert_eq(backwards, 0, "%s: and the scan never stepped backwards" % why)
	gut.p("%s: %d scan steps, worst %.3f ticks off a tick's motion" % [why, scan.size() - 1, worst])
