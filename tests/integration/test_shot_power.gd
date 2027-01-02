extends TestSteps
## What a shot takes of a flown ship's power, for every hull the player may fly and every mode of its guns: each shot costs its own
## share as it is fired, so a full store fires the whole burst, power for two shots fires two, for one fires one, and for none nothing.
## A volley (all barrels of a mount, or a fighter's linked guns) is one shot. Beams take theirs by the time they burn, and launchers fire
## the rounds in their tubes (`test_flown_weapons`, `test_torpedo_tubes`).

## How many shots one press fires with a full store: every capital with guns on the trigger, by the weapons that fire with no target.
const BURST: Dictionary[StringName, Dictionary] = {
	&"ea_omega": {"ea_pulse_medium": 3}, &"ea_nova": {"ea_pulse_cannon_fixed": 3}, &"ea_hyperion": {"ea_plasma_heavy": 3},
	&"centauri_vorchan": {"centauri_plasma_accelerator": 4}, &"centauri_vorchan_ii": {"centauri_plasma_accelerator": 4},
	&"brakiri_avioki": {"brakiri_pulse_laser_heavy": 3}, &"drazi_stormfalcon": {"drazi_heavy_particle": 2, "drazi_plasma_medium": 1},
	&"isa_whitestar": {"isa_neutron_cannon": 1, "isa_fusion_cannon": 1}, &"narn_gquan": {"narn_twin_particle": 1},
	&"drazi_sunhawk": {"drazi_plasma_medium": 1}, &"drazi_warbird": {"drazi_plasma_medium": 1}, &"shadow_scout": {"shadow_scout_bolt": 1},
	&"varn_exile": {"exile_plasma": 1}}
const SPEED_UP: float = 4.0

var main: Main = null
var _fired: Dictionary[int, Dictionary] = {}  # by ship: the shots of each of its weapons


func before_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = false


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = true
	_hurry(1.0)


func _hurry(times: float) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * times)
	Engine.time_scale = times
	Engine.max_physics_steps_per_frame = maxi(8, roundi(times))


# A flown ship of each of `BURST`'s types, far from one another.
func _ships() -> Array[FlownCapital]:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 0
	add_child_autofree(main)
	await _ticks(2)
	var out: Array[FlownCapital] = []
	for type: StringName in BURST:
		var c: Combatant = FlownCapital.build(type, main.world, &"earth_alliance", String(type))
		assert_not_null(c, "%s is generated" % type)
		if c == null:
			continue
		var seat := c.ship as FlownCapital
		var at: Vector3 = main.ship.global_position + Vector3(0.0, 20000.0 * (out.size() + 1), 0.0)
		seat.console_owner = false
		main.world.spawn(seat, main.world.to_universe(at), Basis.IDENTITY)
		out.append(seat)
	CapitalGuns.of(main.world).shot_fired.connect(func(_at: Vector3, weapon: String, ship_id: int) -> void:
		var by: Dictionary = _fired.get_or_add(ship_id, {})
		by[weapon] = by.get(weapon, 0) + 1)
	await _ticks(2)
	return out


func test_every_shot_of_a_flown_capital_takes_its_own_share() -> void:
	for type: StringName in FreeFlightShips.types():
		if ShipCatalog.is_capital(type):
			var cap: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "T", Vector3.ZERO)
			assert_eq(FlownWeapons.new(cap).modes.has(FlownWeapons.Mode.GUNS), BURST.has(type), "%s is in this test's table" % type)
			cap.free()
	var ships: Array[FlownCapital] = await _ships()
	_hurry(SPEED_UP)
	var done: Array[int] = [0]
	for seat: FlownCapital in ships:
		seat.weapons.linked = seat.capital.type_id == &"varn_exile"  # all four as one shot
		_fire_by_power(seat, done)
	while done[0] < ships.size():
		await _ticks(1)


# Each weapon of `seat` in turn: one press with a full store, then from an emptied one with power for two shots and for one, and one more with
# what that one leaves, which is none. A weapon that fires single shots has no power for two.
func _fire_by_power(seat: FlownCapital, done: Array[int]) -> void:
	var type: StringName = seat.capital.type_id
	assert_almost_eq(seat.weapons.readiness(), 1.0, 0.001, "%s starts with a full store" % type)
	await _press(seat, 0.5)
	assert_eq_deep(_sorted(_fired[seat.capital.get_instance_id()]), _sorted(BURST[type]))
	for weapon: String in BURST[type]:
		await _fire_one_by_power(seat, weapon)
	done[0] += 1


func _sorted(by: Dictionary) -> Array:
	var names: Array = by.keys()
	names.sort()
	return names


func _fire_one_by_power(seat: FlownCapital, weapon: String) -> void:
	var who: String = "%s's %s" % [seat.capital.type_id, weapon]
	var burst: int = BURST[seat.capital.type_id][weapon]
	var spec: WeaponSpec = _spec(seat, weapon)
	var share_s: float = spec.shot_spacing_s() / burst
	var whole_s: float = spec.burst_spacing_s * burst
	var alone: bool = BURST[seat.capital.type_id].size() == 1
	await _until_full(seat)
	var full: int = (await _press(seat, whole_s)).get(weapon, 0)
	assert_gt(full, 0, "%s fires" % who)
	assert_eq(full % burst, 0, "%s: %d shots in a full burst" % [who, full])
	for power: int in ([2, 1] if burst > 1 else [1]):
		if burst > 1:
			await _until_full(seat)
			var emptied_at: float = SimClock.now()
			assert_eq((await _press(seat, 0.0)).get(weapon, 0), full / burst, "%s: the first shot leaves at once" % who)
			while SimClock.now() < emptied_at + (power + 0.3) * share_s:
				await _ticks(1)
			if alone:
				assert_almost_eq(seat.weapons.readiness(), (power + 0.3) / burst if power < burst else 1.0, 0.03, "%s: its bar with power for %d" % [who, power])
		else:
			await _until_full(seat)
		if alone:
			assert_true(seat.weapons.has_a_shot(), "%s: has a shot with power for %d" % [who, power])
		if power == 2:
			assert_eq((await _press(seat, whole_s)).get(weapon, 0), full / burst * power, "%s with power for two" % who)
			continue
		assert_eq((await _press(seat, spec.burst_spacing_s)).get(weapon, 0), full / burst, "%s with power for one" % who)
		if alone:
			assert_false(seat.weapons.has_a_shot(), "%s: nothing left after the one" % who)
		assert_eq((await _press(seat, 0.0)).get(weapon, 0), 0, "%s with no power" % who)


func _spec(seat: FlownCapital, weapon: String) -> WeaponSpec:
	for m: Dictionary in CapitalGunMounts.of_hardpoints(seat.capital.hardpoints(), seat.capital.type_id):
		if str(m["weapon"]) == weapon:
			return m["spec"]
	return null


func _until_full(seat: FlownCapital) -> void:
	while seat.weapons.readiness() < 1.0:
		await _ticks(1)


# A click of the trigger; how many shots of each weapon left within `seconds` of it.
func _press(seat: FlownCapital, seconds: float) -> Dictionary:
	var id: int = seat.capital.get_instance_id()
	_fired[id] = {}
	var click := CombatCommand.new()
	click.fire = true
	click.fire_pressed = true
	seat.set_combat_command(click)
	await _ticks(1)
	seat.set_combat_command(CombatCommand.new())
	await _ticks(1 + roundi(60.0 * seconds))
	return _fired[id]


func test_every_bolt_of_a_fighter_takes_its_own_share() -> void:
	var seen: int = 0
	for type: StringName in FreeFlightShips.types():
		if ShipCatalog.is_capital(type):
			continue
		var ship: ShipSpec = ShipCatalog.spec_for(type)
		var spec: WeaponSpec = ship.weapon if ship != null else null
		if spec == null or spec.make_capacitor() == null:
			continue
		seen += 1
		for linked: bool in [false, true]:
			for power: int in [1000, 2, 1, 0]:
				var gate := PulseCannonGate.new(2, spec.shot_interval_s)
				gate.capacitor = spec.make_capacitor()
				gate.mode = PulseCannonGate.Mode.LINKED if linked else PulseCannonGate.Mode.ALTERNATING
				var store: float = gate.capacitor.capacity / gate.capacitor.cost_per_shot
				gate.capacitor.set_fraction(minf((power + 0.01) / store, 1.0), 0.0)
				var before: float = gate.capacitor.charge_at(0.0)
				var bolts: int = gate.update(0.0, true).size()
				var wanted: int = (2 if power >= 2 else 0) if linked else mini(power, 1)
				assert_eq(bolts, wanted, "%s %s with power for %d" % [type, "linked" if linked else "alternating", power])
				assert_almost_eq(before - gate.capacitor.charge_at(0.0), bolts * gate.capacitor.cost_per_shot, 1e-4, "%s: what its bolts cost" % type)
	assert_gt(seen, 5, "fighters with guns")
