extends GutTest
## Every hull the gate flies through its line-up (`Jumpgate._fly_in`: a `Ship` with an AI pilot; capitals are flown by their
## own helm) goes through the mouth from a start beside it and never crosses the plane unswallowed. Each crosses toward the lane
## at the traffic's cruise speed, or slower when its hull could not stop on the lane from there (a Saturn 8 needs over a minute
## to turn round): `crossing_mps`. The fighter bounds of `test_gate_civilian_departure` (25 s) were set for Starfuries; a heavy
## freighter with a fraction of their mains gets a generous ceiling here. A slow file (one hull after another).

## The side-on start: 600 m beside the axis lane, 600 m out, crossing toward it.
const START := Vector3(600.0, 0.0, -600.0)
const CRUISE_MPS: float = 120.0
const CEILING_S: float = 180.0
## Every pooled hull that is not a capital (the player's own Starfury aside).
const HULLS: Array[StringName] = [&"starfury_ally", &"raider_fighter", &"starfury_renegade", &"ea_thunderbolt", &"narn_frazi",
		&"centauri_sentri", &"minbari_nial", &"drazi_sky_serpent", &"saturn_3_freighter", &"saturn_4_transport", &"saturn_4_tanker",
		&"saturn_8_transport", &"saturn_8_tanker", &"skylark_transport", &"narn_transport", &"centauri_brezebel",
		&"brakiri_bokmai", &"ea_shuttle", &"ea_atmo_shuttle", &"ea_panama", &"ea_construction_tender", &"centauri_shuttle",
		&"minbari_flyer"]

var main: Main


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func test_every_hull_goes_through_from_beside_the_mouth() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.encounters = false
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var gate: Jumpgate = main.gates.gate()
	if gate == null:
		pending("the gate is not built here")
		return
	main.combatant.damageable.invulnerable = true
	for type: StringName in HULLS:
		var at: UniversePos = main.world.to_universe(gate.global_transform * START)
		var made: Dictionary = BrainFactory.from_behaviour(ShipCatalog.civilian_behaviour(type), at, hash([type, 0]))
		if main.ships.free_count(type) < 1:
			main.ships.prepare(type, 1)  # a hitch, for the test only
		var c: Combatant = main.ships.acquire(String(type), at, Basis.IDENTITY, Vector3.ZERO, made["brain"] as PilotBrain, type)
		assert_not_null(c, "a %s from the pool" % type)
		if c == null:
			continue
		c.damageable.invulnerable = true
		var ship: Ship = c.ship
		var capability: ShipCapability = ShipCapability.from_spec(ship.spec, ship.get_layout())
		var start_velocity := Vector3(-crossing_mps(capability), 0.0, 0.0)
		var heading: Vector3 = gate.global_basis * start_velocity.normalized()
		ship.reset_to(Transform3D(Basis.looking_at(heading, gate.global_basis.y), gate.global_transform * START))
		ship.linear_velocity = main.world.rest_velocity() + gate.global_basis * start_velocity
		ship.angular_velocity = Vector3.ZERO
		var missed: int = gate.missed
		var through: Array[bool] = [false]
		gate.send_departure(ship, func(_body: Node3D) -> void: through[0] = true, GateJump.SWALLOW_S)
		var t: float = 0.0
		while t < CEILING_S and not through[0]:
			await get_tree().physics_frame
			t += 1.0 / 60.0
		gut.p("%s (mains %.1f, RCS %.1f m/s^2, turns %.2f rad/s, crossing at %.0f m/s): through in %.1f s" % [type,
				capability.a_main, minf(capability.a_rcs.x, capability.a_rcs.y), minf(capability.rate_max_rad.x,
				capability.rate_max_rad.y), -start_velocity.x, t])
		assert_true(through[0], "%s through within %.0f s (now at %s)" % [type, CEILING_S, gate.local_of(ship.global_position)])
		assert_eq(gate.missed, missed, "%s never across the plane without being swallowed" % type)
		if not through[0]:
			gate.cancel_departure(ship)
		main.ships.release(c)  # out of play, so the next hull flies alone
		var wait: int = 0
		while gate.vortex.is_active() and wait < 60 * 30:  # each hull starts with the vortex shut, as in play
			await get_tree().physics_frame
			wait += 1


## The speed it crosses toward the lane at: the cruise speed, or the fastest it could still stop from within the 600 m to the
## lane (`GateLineUp.stop_speed_mps`).
static func crossing_mps(capability: ShipCapability) -> float:
	return minf(CRUISE_MPS, GateLineUp.stop_speed_mps(absf(START.x), capability))
