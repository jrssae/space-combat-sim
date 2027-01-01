extends TestSteps
## A ship whose reactor is destroyed explodes, whatever she is and however she lies there: every hull of the catalogue that has one, whole, a
## hulk, and without engines, near and far. The few hulls without a reactor are named here, so a new one is not missed.

## Hulls of the capital framework with no reactor: two hollowed rocks, and the warship's parts, whose reactor is in the part that stays.
const NO_REACTOR: Array[StringName] = [&"ea_asteroid_base", &"ea_asteroid_colony", &"varn_exile_corner", &"varn_exile_bridge"]
const WHOLE: String = "whole"
const SHUT_DOWN: String = "reactor shut down"
const NO_BRIDGE: String = "bridge lost"
const NO_ENGINES: String = "no engines"

var main: Main = null
var _died: Array = []
var _stocked: bool = true
var _radius: float = 0.0


func before_each() -> void:
	_stocked = CapitalHangar.stocked_on_spawn
	_radius = float(Settings.get_value(&"tier_radius_m"))
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 0
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	_died = []
	main.director.capital_destroyed.connect(func(cap: CapitalBody, info: HitInfo) -> void: _died.append([cap, info]))
	main.director.ship_destroyed.connect(func(c: Combatant, info: HitInfo) -> void: _died.append([c.ship, info]))


func after_each() -> void:
	CapitalHangar.stocked_on_spawn = _stocked
	Settings.set_value(&"tier_radius_m", _radius)
	DebugConsole.flags.invulnerable = false
	Factions.reset()


func _capital(type: StringName, off: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, StringName(ShipCatalog.entry_text(type, "faction")), "TARGET", main.world.rest_velocity())
	assert_not_null(cap, String(type))
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + off))
	await _ticks(2)
	return cap


# A shot of `damage` that lands in the middle of `section`.
func _shoot(cap: CapitalShip, section: CapitalSection, damage: float) -> void:
	var at: Vector3 = section.box.get_center()
	var info := HitInfo.new(cap.get_instance_id(), 0, &"raiders", damage, cap.global_transform * at, Vector3.ZERO, 0.0, HitInfo.CAUSE_BOLT)
	info.set_meta(CapitalShip.SECTION_META, section.name)
	info.set_meta(CapitalShip.REST_POINT_META, at)
	cap.damageable.apply_hit(info)


func _of_kind(cap: CapitalShip, kind: String) -> Array[CapitalSection]:
	var out: Array[CapitalSection] = []
	for section: CapitalSection in cap.damage.sections.values():
		if section.kind == kind:
			out.append(section)
	return out


func _bring_to(cap: CapitalShip, state: String) -> void:
	match state:
		SHUT_DOWN:
			var reactor: CapitalSection = _of_kind(cap, CapitalSection.REACTOR)[0]
			_shoot(cap, reactor, 0.95 * reactor.max_hp)
		NO_BRIDGE:
			for bridge: CapitalSection in _of_kind(cap, CapitalSection.BRIDGE):
				_shoot(cap, bridge, bridge.hp)
		NO_ENGINES:
			for engine: String in cap.damage.engines:
				cap.damage.hit_part("engine:" + engine, cap.damage.engines[engine].max_hp)


# What becomes of `type`, brought to `state`, as its reactor is shot away.
func _outcome(type: StringName, state: String, off: Vector3) -> String:
	_died.clear()
	var cap: CapitalShip = await _capital(type, off)
	var reactors: Array[CapitalSection] = _of_kind(cap, CapitalSection.REACTOR)
	if reactors.is_empty():
		FleetRelease.free_ship(cap)
		return "no reactor"
	_bring_to(cap, state)
	await _ticks(2)
	if _died.is_empty():
		_shoot(cap, reactors[0], reactors[0].max_hp)
	var out: String = "nothing"
	if _died.size() == 1 and _died[0][0] == cap:
		out = "explodes" if (_died[0][1] as HitInfo).blast_energy_j > 0.0 or await _blows_later() else "goes without a blast"
	elif cap.is_hulk():
		out = "hulk"
	await _ticks(2)
	if out == "explodes" and is_instance_valid(cap) and not JumpCapability.is_destroyed(cap):
		out = "explodes, yet lies there"
	if is_instance_valid(cap) and not cap.is_queued_for_deletion():
		FleetRelease.free_ship(cap)
	(CapitalWrecks.attach(main.world) as CapitalWrecks).clear()
	return out


# A hull that burns first has its blast some seconds after the kill.
func _blows_later() -> bool:
	var wrecks: CapitalWrecks = CapitalWrecks.attach(main.world)
	var before: int = wrecks.blasts
	for i: int in 900:
		await _ticks(1)
		if wrecks.blasts > before:
			return true
	return false


func test_every_hull_explodes_as_its_reactor_goes() -> void:
	var off := Vector3(0.0, 9000.0, 0.0)
	var all: Array[StringName] = []
	for role: String in ["capital", "station", "platform"]:
		all.append_array(ShipCatalog.types_where("role", role))
	assert_gt(all.size(), 40)
	for type: StringName in all:
		var line := PackedStringArray()
		for state: String in [WHOLE, SHUT_DOWN, NO_BRIDGE, NO_ENGINES]:
			var out: String = await _outcome(type, state, off)
			line.append("%s: %s" % [state, out])
			assert_eq(out, "no reactor" if NO_REACTOR.has(type) else "explodes", "%s, %s" % [type, state])
			if out == "no reactor":
				break
		gut.p("%s | %s" % [type, " | ".join(line)])


# A small ship is one hull with no reactor of its own: she goes as the hull does, with her engines or without.
func test_every_small_ship_explodes_as_her_hull_goes() -> void:
	var all: Array[StringName] = ShipCatalog.types_where("role", "fighter") + ShipCatalog.types_where("role", "civilian")
	assert_gt(all.size(), 25)
	for type: StringName in all:
		main.ships.prepare(type, 1)
		for drifts: bool in [false, true]:
			var c: Combatant = main.ships.acquire("TARGET", main.world.to_universe(main.ship.global_position + Vector3(0.0, 5000.0, 0.0)), Basis.IDENTITY,
					main.world.rest_velocity(), null, type)
			if drifts:
				if c.parts == null:
					main.ships.release(c)
					continue
				c.parts.engine_hp = 0.0
				c.parts.tell()
			_died.clear()
			c.damageable.apply_hit(HitInfo.new(c.ship.get_instance_id(), 0, &"raiders", 2.0 * c.damageable.hull.max_hp, c.ship.global_position, Vector3.ZERO,
					0.0, HitInfo.CAUSE_BOLT))
			assert_eq(_died.size(), 1, "%s, drifting %s" % [type, drifts])
			assert_gt((_died[0][1] as HitInfo).blast_energy_j, 0.0, "%s goes with a blast" % type)
			assert_false(main.ships.alive().has(c), "%s is gone" % type)


func test_far_off_too() -> void:
	Settings.set_value(&"tier_radius_m", 10000.0)
	for type: StringName in [&"ea_asimov", &"ea_mining_transport", &"ea_omega"]:
		for state: String in [WHOLE, SHUT_DOWN, NO_ENGINES]:
			_died.clear()
			var cap: CapitalShip = await _capital(type, Vector3(0.0, 20000.0, 0.0))
			await _ticks(90)
			assert_true(cap.is_tier_parked(), "%s is far" % type)
			_bring_to(cap, state)
			await _ticks(2)
			_shoot(cap, _of_kind(cap, CapitalSection.REACTOR)[0], 1.0e7)
			assert_eq(_died.size(), 1, "%s, %s" % [type, state])
			await _ticks(2)
			assert_true(not is_instance_valid(cap) or JumpCapability.is_destroyed(cap), "%s is gone" % type)
