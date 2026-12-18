class_name StrikeCarrierCase
extends GutTest
## The shared setup of the strike carrier's tests: the real main scene, flown with the physics rate and the time scale
## raised together, and the steps that bring a carrier in with its fighters docked, hurt it or kill a hull.

const SEED: int = 5
## Ticks per real tick: the physics rate and the time scale raised together, so each step is still 1/60 s of sim time.
const SPEED_UP: float = 4.0

var main: Main
var carriers: CarrierJumps
var _rate_backup: int = 60
var _scale_backup: float = 1.0


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = SEED
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 8)
	carriers = CarrierJumps.attach(main.world)


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute_tokens(line.split(" ", false))


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup


# The carrier comes in with six fighters docked; returns its run once it stands off with them launched and, `settled`, its
# arrival's braking turn is behind it (it has no retros: it turns round to shed its arrival's speed).
func _bring_in_docked(settled: bool = true) -> CarrierRun:
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	await _fly(60.0, func() -> bool: return run.state == CarrierRun.State.STANDOFF)
	if settled:
		await _settle(run.carrier)
	return run


# Flies until `cap`'s helm has met its course: no braking turn under way, its velocity the one it holds.
func _settle(cap: CapitalBody) -> void:
	var ship := cap as CapitalShip
	if ship == null:
		return
	await _fly(60.0, func() -> bool:
		return not ship.helm_flipping() and (ship.linear_velocity - ship.cruise_velocity).length() < 2.0)


func _kill(body: RigidBody3D) -> void:
	Damageable.of(body).kill()


# Brings the carrier's hull down to `share` of its points.
func _hull_to(cap: CapitalBody, share: float) -> void:
	var hull: HullHealth = cap.damageable.hull
	CarrierJumpsConsole.hurt(cap, hull.hp - share * hull.max_hp)
