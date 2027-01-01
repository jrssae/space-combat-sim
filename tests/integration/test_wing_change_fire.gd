extends TestSteps
## A wing the player left by a change of livery or ship and took back fights as a freshly launched one: under FORM ON ME it
## shoots at a hostile in its guns' reach, also on its way back to its slots, and it takes every other order.

const STARFURY: StringName = &"starfury_aurora"
const THUNDERBOLT: StringName = &"ea_thunderbolt"
const SPEED_UP: int = 8

var main: Main = null
var _saved: Variant = null
var _saved_liveries: Variant = null
var _shots: Dictionary[String, int] = {}


func before_each() -> void:
	get_tree().paused = false
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	_saved_liveries = Settings.get_value(FreeFlightLivery.SETTING)


func after_each() -> void:
	Engine.physics_ticks_per_second = 60
	Engine.time_scale = 1.0
	get_tree().paused = false
	Settings.set_value(FreeFlightShips.SETTING, _saved)
	Settings.set_value(FreeFlightLivery.SETTING, _saved_liveries)


func _main(hull: StringName) -> void:
	Settings.set_value(FreeFlightShips.SETTING, String(hull))
	Settings.set_value(FreeFlightLivery.SETTING, "")
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.ally_pool_size = 12
	main.player_ship = hull
	add_child_autofree(main)
	await _ticks(2)
	main.combatant.damageable.invulnerable = true


func _fast() -> void:
	Engine.physics_ticks_per_second = 60 * SPEED_UP
	Engine.time_scale = SPEED_UP


func _swap(type: StringName, livery: String = "") -> void:
	_pick_ship(main, type, livery)
	main.combatant.damageable.invulnerable = true
	await _ticks(2)


# `count` of Alpha launched by Babylon 5 as the player orders it, and all of them away.
func _launch(count: int) -> void:
	assert_true(main.station_commands.run_payload("station:launch:alpha:%d" % count)["ok"])
	for i: int in 100:
		if main.launches.launches.is_empty():
			break
		await _ticks(60)
	assert_eq(main.wings.player_wing().members().size(), count, "all away")


# The player and its wing, each `off` from where it was: clear of Babylon 5 and its guns.
func _move_out(off: Vector3) -> void:
	for c: Combatant in ([main.combatant] as Array[Combatant]) + main.wings.player_wing().members():
		FleetWings.stay_real(c.ship)  # a parked body is not where its ship flies
		c.ship.global_position += off
		c.ship.reset_physics_interpolation()
	await _ticks(2)


# A raider held still `side_m` off the player's right.
func _raider(side_m: float) -> Combatant:
	var at: UniversePos = main.world.to_universe(main.ship.global_position + main.ship.global_basis.x * side_m)
	var brain := BrainFactory.from_behaviour({"type": "idle"}, at, 3)["brain"] as PilotBrain
	var raider: Combatant = main.ships.acquire("BANDIT", at, main.ship.global_basis, main.ship.linear_velocity, brain, &"raider_fighter")
	raider.driver.in_passage = true  # a target, not a fight
	raider.damageable.invulnerable = true
	raider.ship.tier_exempt = true
	return raider


func _count_shots() -> void:
	_shots = {}
	for c: Combatant in main.wings.player_wing().members():
		var callsign: String = c.display_name
		_shots[callsign] = 0
		c.cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: _shots[callsign] += 1)


func _slot_error(c: Combatant) -> float:
	var wing: Wing = main.wings.player_wing()
	return c.ship.global_position.distance_to(main.ship.global_transform * wing.slot_offset(wing.slot_of(c)))


# Every wingman's brief is a freshly launched one's: the player leads it, nothing of a patrol or a flight is left.
func _assert_briefed(why: String, order: AiContext.Order = AiContext.Order.FORM_ON_ME) -> void:
	var wing: Wing = main.wings.player_wing()
	var rules: FlightRules = FlightRules.shared()
	assert_false(wing.jumping or wing.leader_away, why)
	for c: Combatant in wing.members():
		var ctx: AiContext = (c.driver.brain as AiPilot).context
		assert_eq([ctx.order, ctx.leader_id, ctx.has_slot, ctx.route, ctx.cover, ctx.cohesion_m, ctx.objective_name, ctx.guard_name],
				[order, main.combatant.targetable.get_instance_id(), true, null, false, 0.0, "", ""], "%s, %s" % [c.display_name, why])
		assert_eq(ctx.form_engage_m, rules.form_engage_m if order == AiContext.Order.FORM_ON_ME else 0.0, why)
		assert_eq(c.faction, main.combatant.faction, why)


func test_wingmen_back_from_another_livery_shoot_on_their_way_to_their_slots() -> void:
	await _main(THUNDERBOLT)
	_fast()
	await _launch(3)
	await _swap(THUNDERBOLT, "beta")
	await _ticks(60 * 20)
	await _swap(THUNDERBOLT, "alpha")
	_assert_briefed("back")
	await _ticks(60 * 20)
	assert_true(main.wings.give_order(AiContext.Order.FORM_ON_ME)["ok"])
	await _move_out(Vector3(0.0, 25000.0, 0.0))
	# The wing is still forming up, nearly a kilometer off, as the player comes upon a raider.
	for c: Combatant in main.wings.player_wing().members():
		var wing: Wing = main.wings.player_wing()
		c.ship.global_transform = Transform3D(main.ship.global_basis, main.ship.global_transform * (wing.slot_offset(wing.slot_of(c)) + Vector3(300.0, 60.0, 900.0)))
		c.ship.linear_velocity = main.ship.linear_velocity
		c.ship.reset_physics_interpolation()
	_raider(700.0)
	_count_shots()
	await _ticks(60 * 12)
	for c: Combatant in main.wings.player_wing().members():
		assert_gt(_shots[c.display_name], 0, "%s shoots" % c.display_name)
		assert_gt(_slot_error(c), 25.0, "before it is in its slot")
	await _ticks(60 * 40)
	for c: Combatant in main.wings.player_wing().members():
		assert_lt(_slot_error(c), 60.0, "%s came to its slot all the same" % c.display_name)
	gut.p("on the way back: %s" % _shots)


func test_whatever_was_picked_in_between_the_wing_is_briefed_as_a_new_one() -> void:
	for hull: StringName in [STARFURY, THUNDERBOLT]:
		await _main(hull)
		var wing: Wing = main.wings.player_wing()
		for count: int in [2, 11]:  # a part of the wing, then the whole
			wing.resize(count)
			main.wings.replenish()
			wing.resize(11)
			for c: Combatant in wing.members():
				c.ship.global_position = main.ship.global_transform * (wing.slot_offset(wing.slot_of(c)) + Vector3(0.0, 0.0, 3000.0))
			main.wings.give_order(AiContext.Order.FORM_ON_ME)
			for pick: Array in [[hull, "beta"], [hull, "zeta"], [&"ea_shuttle", ""], [hull, "unaffiliated"], [STARFURY, "delta"], [THUNDERBOLT, "beta"]]:
				await _swap(pick[0], pick[1])
				await _ticks(5)
				await _swap(hull, "alpha")
				var why: String = "%s, %d out, after %s %s" % [hull, count, pick[0], pick[1]]
				assert_eq(main.wings.player_wing().members().size(), count, why)
				_assert_briefed(why)
		for c: Combatant in wing.members():
			c.ship.global_position = main.ship.global_transform * wing.slot_offset(wing.slot_of(c))
		var raider: Combatant = _raider(700.0)
		await _ticks(5)
		assert_true(main.ship.targeting.select_id(raider.targetable.get_instance_id()))
		for order: AiContext.Order in [AiContext.Order.ATTACK_MY_TARGET, AiContext.Order.COVER_ME]:
			assert_true(main.wings.give_order(order)["ok"])
			_assert_briefed("ordered", order)
			await _ticks(30)
			var fighting: int = main.wings.player_wing().members().filter(func(c: Combatant) -> bool:
				return (c.driver.brain as AiPilot).current.id == &"attack").size()
			assert_gt(fighting, 0, "%s: they go for it on order %d" % [hull, order])
		main.free()
		await _ticks(2)
