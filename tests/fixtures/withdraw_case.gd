class_name WithdrawCase
extends TestSteps
## The shared steps of the tests of an AI carrier that withdraws with its fighters: the real main scene in free flight with nobody else
## about, a capital with its guns held, a hostile near it that does nothing, and its way out, watching who comes along.

const SPEED_UP: float = 8.0
const OMEGA: StringName = &"ea_omega"
const STRIKE: StringName = &"raider_strike_carrier"
## Repairs that begin at once, for a carrier that is to come back.
const QUICK: Dictionary = {"rate": 0.05, "quiet_s": 1.0, "limit_share": 0.3}

var main: Main
var brains: CapitalBrains


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	main.combatant.damageable.invulnerable = true
	main.ship.global_position += main.ship.global_basis.y * 40000.0  # clear of the station: a carrier comes out where it went
	await _ticks(3)
	brains = CapitalBrains.attach(main.world)


# Flies at `SPEED_UP` for `seconds` of the sim's time, or until `done`.
func _fly(seconds: float, done: Callable = Callable()) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


func _capital(type: StringName, label: String, ahead_m: float, up_m: float) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, label, main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	cap.tier_exempt = true
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m + nose.y * up_m), nose)
	cap.set_course(Vector3.ZERO, main.world.rest_velocity())
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	return cap


# A raider that holds still beside `cap` and cannot be killed.
func _bandit(cap: CapitalShip) -> Combatant:
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
	var at: UniversePos = main.world.to_universe(cap.global_transform * Vector3(5000.0, 1000.0, 0.0))
	var c: Combatant = main.ships.acquire("Bandit", at, Basis.IDENTITY, main.world.rest_velocity(), IdleBrain.new(), ShipPool.DEFAULT_TYPE)
	c.damageable.invulnerable = true
	return c


# `cap`, hurt, withdraws and is gone, and those that follow it too; `stray` (null: none) is far off as the others close up behind it. Returns how
# many of its fighters went `through` and were `left`.
func _send_out(cap: CapitalShip, stray: Combatant) -> Dictionary:
	var fate: Dictionary = {"through": 0, "left": 0}
	CapitalRecovery.of(main.world).join(cap, QUICK)
	cap.damage.hull_hp = 0.25 * cap.damage.hull_max
	cap.damageable.hull.hp = cap.damage.hull_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	cap.release_helm()
	var seen: Array[CarrierLeave] = [null]
	var gone: int = brains.gone  # not whether it is seen: a far ship's body is hidden while its row flies
	await _fly(240.0, func() -> bool:
		var leave: CarrierLeave = brains.leave_of(cap)
		if leave != null and leave.stage == CarrierLeave.Stage.GOING and seen[0] == null:
			seen[0] = leave
			leave.crossed.connect(func(_craft: Ship, went: bool) -> void: fate["through" if went else "left"] += 1)
			if stray != null:
				stray.ship.reset_to(Transform3D(stray.ship.global_basis, stray.ship.global_position + Vector3(0.0, 60000.0, 0.0)))
		return brains.gone > gone)
	assert_false(cap.visible, "it is gone")
	await _fly(GateJump.FOLLOW_WINDOW_S)
	return fate


func _out(cap: CapitalShip) -> int:
	return cap.hangar.out_count() if cap.type_id == OMEGA else CarrierComplement.of(cap).out_count()


func _in_play(type: StringName) -> int:
	return main.ships.alive(type).filter(func(c: Combatant) -> bool:
		return c != main.combatant and not JumpCapability.is_destroyed(c.ship)).size()
