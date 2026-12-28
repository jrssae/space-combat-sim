extends GutTest
## A ship loses its speed out of a jump vortex because it passes into normal space: whatever its pilot or its helm asks for meanwhile,
## no drive, no retro and no thruster works on it, nothing of its engines shows more than on a ship that coasts, and it costs no fuel.

const RAIDER_SPEC: String = "res://assets/ships/raider_delta_v.tres"

var world: WorldFrame
var projectiles: Node3D
var transits: VortexTransits


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	Settings.set_value(&"fuel_unlimited", false)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	transits = VortexTransits.attach(world)
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	Engine.max_physics_steps_per_frame = 32


func after_each() -> void:
	Settings.reset(&"fuel_unlimited")
	Engine.physics_ticks_per_second = 60
	Engine.time_scale = 1.0
	Engine.max_physics_steps_per_frame = 8


func _open(fit: VortexFit) -> JumpVortex:
	var vortex: JumpVortex = JumpVortex.create({}, true, false)
	world.add_child(vortex)
	vortex.open_at(Transform3D(Basis.IDENTITY, Vector3.ZERO), fit, JumpVortex.Direction.ARRIVAL, 60.0)
	return vortex


# The strongest thrust, main or braking, sideways or turning, `body` shows this tick.
func _thrust(body: RigidBody3D) -> float:
	if body is Ship:
		var out: FlightOutput = (body as Ship).get_flight_output()
		var most: float = maxf(out.rcs_force_level.length(), out.rcs_torque_level.length())
		for level: float in out.main_levels + out.retro_levels:
			most = maxf(most, level)
		return most
	var flight: CapitalFlight = CapitalFlight.of(world)
	var row: int = flight.row_of(body as CapitalShip)
	assert_gte(row, 0, "it is flown")
	var most: float = maxf(flight.out_vectors[row * FlightBatch.OUT_VECTORS + FlightBatch.Out.RCS_FORCE_LEVEL].length(),
			flight.out_vectors[row * FlightBatch.OUT_VECTORS + FlightBatch.Out.RCS_TORQUE_LEVEL].length())
	for k: int in FlightBatch.CMD_SCALARS:
		most = maxf(most, flight.out_scalars[row * FlightBatch.OUT_SCALARS + k])
	return most


# Brings `body` out of `vortex`, `each_tick` doing what its pilot would: the most thrust on the way, the speed it ends with and the spin.
func _come_out(body: RigidBody3D, vortex: JumpVortex, each_tick: Callable = Callable()) -> Dictionary:
	assert_true(transits.begin_arrival(body, vortex, Vector3.ZERO, Vector3(0.0, 0.0, -60.0), true))
	var began: float = SimClock.now()
	var most: float = 0.0
	var spin: float = 0.0
	var slowed_s: float = 0.0
	var fuel_kg: float = -1.0  # what a fighter had as it came out of the ring
	while transits.is_passing(body) and SimClock.now() - began < 40.0:
		await get_tree().physics_frame
		if each_tick.is_valid():
			each_tick.call()
		if transits.has_emerged(body):
			most = maxf(most, _thrust(body))
			spin = maxf(spin, body.angular_velocity.length())
			if body is Ship and fuel_kg < 0.0:
				fuel_kg = (body as Ship).get_fuel_tank().mass_kg()
			slowed_s = maxf(slowed_s, (transits._by_body[body] as VortexPassage).clear_s)
	assert_gt(slowed_s, 0.8 * JumpPassageRules.SLOW_S, "it was watched all the way down")
	vortex.stop()
	vortex.queue_free()
	return {"thrust": most, "spin": spin, "mps": body.linear_velocity.length(),
			"burned_kg": fuel_kg - (body as Ship).get_fuel_tank().mass_kg() if body is Ship else 0.0}


func test_no_warship_flies_its_helms_order_while_the_passage_carries_it() -> void:
	for type: StringName in [&"ea_nova", &"centauri_vorchan_ii"]:
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), Vector3.ZERO)
		world.spawn(cap, world.to_universe(Vector3(0.0, 0.0, 9000.0)), Basis.IDENTITY)
		var idle: float = cap.spec.engine_idle_glow
		var plumes: CapitalPlumes = CapitalPlumes.of(cap)
		cap.set_course(Vector3.RIGHT, Vector3(200.0, 0.0, 200.0))  # about, and back the way it came
		var glow: Array[float] = [0.0]
		var seen: Dictionary = await _come_out(cap, _open(VortexFit.for_ship(cap.widest_m(), cap.length_m())), func() -> void:
			plumes.advance(1.0 / 60.0)
			if transits.has_emerged(cap):
				for k: int in plumes._levels.size():
					glow[0] = maxf(glow[0], plumes.glow_level(k)))
		assert_eq(seen["thrust"], 0.0, "%s: no engine, retro or thruster" % type)
		assert_almost_eq(float(seen["spin"]), 0.0, 1e-3, "%s: it does not turn" % type)
		assert_lte(glow[0], idle + 0.001, "%s: its engines show what a coasting ship's do" % type)
		assert_almost_eq(float(seen["mps"]), JumpPassageRules.SETTLE_MPS, 2.0, "%s: it slowed down all the same" % type)
		for k: int in 30:
			await get_tree().physics_frame
		assert_gt(_thrust(cap), 0.0, "%s: then its helm has it back" % type)
		cap.queue_free()
		await get_tree().physics_frame


func test_no_fighter_burns_what_its_pilot_last_asked_for() -> void:
	var made: Combatant = ShipAssembly.build(load(RAIDER_SPEC) as ShipSpec, world, projectiles, {
			ShipAssembly.OPT_FACTION: Factions.RAIDERS, ShipAssembly.OPT_DISPLAY_NAME: "RAIDER 1", ShipAssembly.OPT_AI: true})
	var ship: Ship = made.ship
	world.spawn(ship, world.to_universe(Vector3(0.0, 0.0, 9000.0)))
	var burning := FlightCommand.new()
	burning.main_left = 1.0
	burning.main_right = 1.0
	ship.set_flight_command(burning)
	for k: int in 5:
		await get_tree().physics_frame
	assert_gt(_thrust(ship), 0.0, "it burned before")
	var braking := FlightCommand.new()  # at 300 m/s this alone would light its retros
	braking.brake = true
	ship.set_flight_command(braking)
	var seen: Dictionary = await _come_out(ship, _open(VortexFit.new(400.0, 900.0)))
	assert_eq(seen["thrust"], 0.0, "no engine, retro or thruster")
	assert_almost_eq(float(seen["burned_kg"]), 0.0, 1e-3, "and no reaction mass")
