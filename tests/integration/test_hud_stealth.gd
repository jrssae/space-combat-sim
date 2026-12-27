extends TestSteps
## The HUD on live stealthy and healing ships, in the main scene: a Nial and the Sharlin from a fighter's seat and from a capital's as the lock
## comes and goes, a friend's lock and the pilot's own, the auto-track that rests and returns with its lamp, the player's own Nial
## hidden and spotted, and a section of the target that heals.

const MINBARI: StringName = &"minbari"
const SHARLIN: StringName = &"minbari_sharlin"
const NIAL: StringName = &"minbari_nial"
const OMEGA: StringName = &"ea_omega"
const SPEED_UP: float = 4.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	_speed(false)
	DebugConsole.flags.invulnerable = false
	Factions.apply_overrides([] as Array[Dictionary])
	ContactScan.invalidate()


func _start(ship: StringName = ShipCatalog.PLAYER_TYPE) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)
	Factions.apply_overrides([{"a": MINBARI, "b": Factions.EARTH_ALLIANCE, "relation": Factions.Relation.HOSTILE}] as Array[Dictionary])
	DebugConsole.flags.invulnerable = true


func _speed(up: bool) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP) if up else _rate_backup
	Engine.time_scale = SPEED_UP if up else _scale_backup
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP)) if up else _steps_backup


# A point `ahead_m` past the player's nose and `up_m` over it, World-local.
func _at(ahead_m: float, up_m: float = 0.0) -> Vector3:
	var nose: Basis = main.ship.global_basis
	return main.ship.global_position - nose.z * ahead_m + nose.y * up_m


func _capital(type: StringName, faction: StringName, label: String, at: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, label, main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	main.world.spawn(cap, main.world.to_universe(at), main.ship.global_basis)
	CapitalBrains.of(main.world).leave(cap)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	return cap


func _craft(type: StringName, label: String, at: Vector3) -> Combatant:
	main.ships.prepare(type, 1)
	var c: Combatant = main.ships.acquire(label, main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity(), IdleBrain.new(), type)
	c.damageable.invulnerable = true
	return c


# The HUD's frame once what moved has been seen: ticks for the lock the side shares, and past the moment a lost one stays shown.
func _hud(ticks: int = 24) -> HudFrame:
	await _ticks(ticks)
	await get_tree().process_frame
	await get_tree().process_frame
	return main.hud.frame


func test_a_nial_from_a_starfury_and_the_auto_track_with_it() -> void:
	await _start()
	var nial: Combatant = _craft(NIAL, "NIAL 1", _at(1400.0))
	await _ticks(3)
	assert_true(main.ship.targeting.select_id(nial.targetable.get_instance_id()))
	main.adapter.autotrack_on = true
	for step: Array in [[1300.0, false], [1100.0, true], [1300.0, false], [1100.0, true]]:
		nial.ship.global_position = _at(step[0])
		nial.ship.linear_velocity = main.ship.linear_velocity
		var frame: HudFrame = await _hud()
		var note: String = "%.0f m off" % step[0]
		assert_true(frame.target_present, note)
		assert_eq([frame.target_locked, frame.lead_visible, frame.tracking, frame.lamps[&"track"]], [step[1], step[1], step[1], step[1]], note)
		assert_eq(frame.target_lock_note, "", "a small ship's lock is each pilot's own, " + note)
		assert_eq(DebugConsole.registry.read("targeting.closing_mps")["value"] == null, not step[1], "the console, " + note)
	assert_push_error_count(0)


func test_a_sharlin_a_friend_has_the_lock_on() -> void:
	await _start()
	main.ship.global_position += main.ship.global_basis.y * 40000.0  # clear of the station, which gives a lock as any friend does
	await _ticks(3)
	var sharlin: CapitalShip = _capital(SHARLIN, MINBARI, "SHARLIN", _at(4500.0))
	await _ticks(3)
	main.ship.targeting.select_id(sharlin.targetable.get_instance_id())
	assert_false((await _hud()).target_locked, "too far for the Starfury")
	var scout: Combatant = _craft(ShipPool.ALLY_TYPE, "ALPHA 2", _at(4500.0, 2000.0))
	var frame: HudFrame = await _hud()
	assert_eq([frame.target_locked, frame.target_lock_note], [true, "LOCK: ALPHA 2"])
	main.ships.release(scout)
	sharlin.global_position = _at(2500.0)
	frame = await _hud()
	assert_eq([frame.target_locked, frame.target_lock_note], [true, ""], "it is the pilot's now, who flies alone")
	scout = _craft(ShipPool.ALLY_TYPE, "ALPHA 2", _at(-1500.0))
	scout.ship.tier_exempt = true
	assert_eq((await _hud()).target_lock_note, HudLockNote.I_GIVE_IT, "its wingman has it through the pilot")
	scout.ship.global_position = _at(1500.0)
	scout.ship.linear_velocity = main.ship.linear_velocity
	assert_eq((await _hud()).target_lock_note, "", "near enough for a lock of its own")
	scout.ship.global_position = _at(-25000.0)
	assert_eq((await _hud()).target_lock_note, "", "too far off to use it")
	scout.ship.global_position = _at(-1500.0)
	assert_eq((await _hud()).target_lock_note, HudLockNote.I_GIVE_IT)
	main.ships.release(scout)
	assert_eq((await _hud()).target_lock_note, "", "aboard its carrier")
	assert_push_error_count(0)


func test_a_nial_from_an_omega_and_what_its_turrets_say() -> void:
	await _start(OMEGA)
	var seat := main.ship as FlownCapital
	var nial: Combatant = _craft(NIAL, "NIAL 1", _at(4000.0))
	await _ticks(3)
	main.ship.targeting.select_id(nial.targetable.get_instance_id())
	main.own_ship.turrets.give(seat.capital, TurretOrders.Order.MY_TARGET, main.own_ship.target())
	for step: Array in [[3200.0, false], [2800.0, true]]:
		nial.ship.global_position = _at(step[0])
		nial.ship.linear_velocity = seat.capital.linear_velocity
		var frame: HudFrame = await _hud(40)
		var note: String = "%.0f m off" % step[0]
		assert_eq(frame.target_locked, step[1], note)
		assert_eq(frame.roster_rows[0].state.ends_with(HudLockNote.NO_LOCK), not step[1], "%s: %s" % [note, frame.roster_rows[0].state])
	assert_push_error_count(0)


func test_the_players_own_nial_is_hidden_until_a_hostile_comes_close() -> void:
	await _start(NIAL)
	Factions.apply_overrides([{"a": main.combatant.faction, "b": Factions.RAIDERS, "relation": Factions.Relation.HOSTILE}] as Array[Dictionary])
	assert_eq((await _hud()).own_stealth, "HIDDEN")
	var raider: Combatant = _craft(ShipPool.DEFAULT_TYPE, "RAIDER 1", _at(1000.0))
	assert_eq((await _hud()).own_stealth, "SPOTTED")
	raider.ship.global_position = _at(1500.0)
	assert_eq((await _hud()).own_stealth, "HIDDEN")
	assert_push_error_count(0)


func test_a_target_that_heals_pulses_and_shows_how_far_it_comes_back() -> void:
	await _start()
	var omega: CapitalShip = _capital(OMEGA, Factions.EARTH_ALLIANCE, "EAS TEST", _at(4000.0))
	CapitalRecovery.of(main.world).join(omega, CapitalData.healing_rule(&"shadow_battlecrab"))
	await _ticks(2)
	main.ship.targeting.select_id(omega.targetable.get_instance_id())
	_wound(omega)
	var frame: HudFrame = await _hud()
	var lost_at: float = omega.damage.lost_at("")  # the bar is empty where the ship is lost
	var bar_hp: float = omega.damage.hull_max * (1.0 - lost_at)
	assert_almost_eq(frame.target_hull, (omega.damage.hull_hp - omega.damage.hull_max * lost_at) / bar_hp, 1e-6)
	assert_lt(frame.target_hull, 1.0)
	assert_almost_eq(frame.target_healable, omega.damage.healable() / bar_hp, 1e-6)
	assert_gt(frame.target_healable, 0.0)
	assert_eq(HudWires.healing_of(omega), PackedInt32Array(), "its wound is fresh")
	_speed(true)
	await _ticks(60 * 12)
	_speed(false)
	assert_eq(HudWires.healing_of(omega), PackedInt32Array([0]))
	await _pulses(main.hud.wires.target)
	assert_eq(DebugConsole.registry.read("hud_wires.target_healing")["value"], 1)
	assert_eq(DebugConsole.registry.read("hud_wires.own_healing")["value"], 0)
	assert_push_error_count(0)


func test_the_players_own_ship_pulses_as_it_heals() -> void:
	await _start(OMEGA)
	var omega: CapitalShip = (main.ship as FlownCapital).capital
	CapitalRecovery.of(main.world).join(omega, CapitalData.healing_rule(&"shadow_battlecrab"))
	await _ticks(2)
	_wound(omega)
	await _hud()
	assert_eq(DebugConsole.registry.read("hud_wires.own_healing")["value"], 0, "its wound is fresh")
	_speed(true)
	await _ticks(60 * 12)
	_speed(false)
	await _pulses(main.hud.wires.own)
	assert_eq(DebugConsole.registry.read("hud_wires.own_healing")["value"], 1)
	assert_push_error_count(0)


# Takes half of its first section from `cap`.
func _wound(cap: CapitalShip) -> void:
	var part: String = cap.damage.sections.keys()[0]
	var info := HitInfo.new(cap.get_instance_id(), 0, &"", cap.damage.sections[part].max_hp * 0.5, cap.global_position)
	info.set_meta(CapitalShip.SECTION_META, part)
	info.set_meta(CapitalShip.REST_POINT_META, cap.damage.sections[part].box.get_center())
	DebugConsole.flags.invulnerable = false
	cap.damageable.apply_hit(info)


# The first section on `wire` swings through its colors, the next stands still.
func _pulses(wire: WirePreview) -> void:
	var seen: Dictionary[Color, bool] = {}
	var until: float = SimClock.now() + WireDamage.PULSE_S
	while SimClock.now() < until:
		await get_tree().process_frame
		if wire.has_hull():
			seen[wire.zone_color(0)] = true
	assert_between(seen.size(), 2, WireDamage.PULSE_STEPS, "its section's color swings in steps")
	assert_eq(wire.zone_color(1), Factions.HUD_LINE_COLOR, "the others are still")
