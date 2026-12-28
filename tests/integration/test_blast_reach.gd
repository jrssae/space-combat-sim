extends TestSteps
## No explosion in play hurts where it is not seen: for the deaths of fighters, shuttles, freighters, capitals and the station,
## for mines and for warheads, the reach of the blast that lands is held against the fireball that is drawn for it, and it is
## the fireball's edge or at most a fifth farther. A ship's last fireball is half its longest side,
## and none is larger than the station's.

const MOST_PAST: float = 1.2
const CAPITALS: Array[StringName] = [&"ea_omega", &"minbari_sharlin", &"narn_gquan", &"raider_strike_carrier", &"shadow_battlecrab",
		&"drakh_carrier"]

var main: Main
var _tier_backup: float = 10000.0


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = true
	_tier_backup = float(Settings.get_value(&"tier_radius_m"))
	Settings.set_value(&"tier_radius_m", 40000.0)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.waves_auto_start = false
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	add_child_autofree(main)
	await _ticks(2)


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	Settings.set_value(&"tier_radius_m", _tier_backup)


# The largest radius the newest explosion is drawn with, or the one at `at` (a wreck's own fires burn beside its blasts).
func _newest_fireball_m(at: Vector3 = Vector3.INF) -> float:
	var pool: ExplosionPool = ExplosionPool.of(main.effects)
	var slot: int = pool.newest()
	for i: int in pool.live_slots():
		if pool.position_of(i).is_equal_approx(at):
			slot = i
	return ExplosionPool.fireball_radius(pool.radius_of(slot), ExplosionPool.FIREBALL_S)


func _hold(reach_m: float, what: String, at: Vector3 = Vector3.INF) -> void:
	var drawn_m: float = _newest_fireball_m(at)
	assert_between(reach_m / drawn_m, 0.999, MOST_PAST + 0.001, "%s: hurts to %.0f m, drawn %.0f m" % [what, reach_m, drawn_m])


func test_a_pooled_hulls_death_hurts_no_farther_than_it_is_drawn() -> void:
	var deaths: Array[HitInfo] = []
	main.director.ship_destroyed.connect(func(_c: Combatant, info: HitInfo) -> void: deaths.append(info))
	for type: StringName in [&"raider_fighter", &"starfury_ally", &"ea_shuttle", &"saturn_4_tanker", &"saturn_8_transport"]:
		main.ships.prepare(type, 1)
		var at: Vector3 = main.ship.global_position + Vector3(0.0, 0.0, -400.0)
		var c: Combatant = main.ships.acquire("DOOMED", main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity(), null, type)
		assert_not_null(c, "%s in play" % type)
		if c == null:
			continue
		await _ticks(1)
		deaths.clear()
		main.director.explosions().clear()
		assert_true(c.damageable.kill())
		assert_eq(deaths.size(), 1)
		_hold(deaths[0].blast_radius_m, String(type))
		if c.ship.spec.asset_id in ["raider_fighter", "starfury_aurora"]:
			assert_almost_eq(deaths[0].blast_radius_m, 30.0, 0.01, "a fighter's hurts to 30 m")
			assert_almost_eq(_newest_fireball_m(), 25.0, 0.01, "under a fireball of 25 m")
		else:
			var size: Vector3 = ChaseCameraMath.outline(MeshAssets.read_manifest(c.ship.spec.asset_id)).size
			assert_almost_eq(_newest_fireball_m(), 0.5 * size[size.max_axis_index()], 0.01, "%s: half its longest side" % type)


func test_every_blast_of_a_capitals_break_up_hurts_no_farther_than_it_is_drawn() -> void:
	for type: StringName in CAPITALS:
		var cap: CapitalShip = TierWorld.place_capital(main.world, type, Factions.RAIDERS, "DOOMED", Vector3(0.0, 0.0, -2500.0))
		if cap == null:
			pending("%s has no generated asset" % type)
			continue
		await _ticks(2)
		main.director.watch_capital(cap)
		var size: Vector3 = 2.0 * cap.half_extents()
		var wrecks: CapitalWrecks = CapitalWrecks.attach(main.world)
		var seen: Array[BlastSpec] = []
		var on_blast := func(at: Vector3, spec: BlastSpec, _b: CapitalBreakup) -> void:
			_hold(spec.radius_m, "%s, %s" % [type, spec.source], at)
			ExplosionPool.of(main.effects).clear()
			seen.append(spec)
		wrecks.blast_set_off.connect(on_blast)
		assert_true(cap.damageable.kill())
		for b: CapitalBreakup in wrecks.playing().duplicate():
			for i: int in 40:
				wrecks.play(b, 1.0)
		wrecks.blast_set_off.disconnect(on_blast)
		var largest: float = 0.0
		for spec: BlastSpec in seen:
			largest = maxf(largest, spec.fireball_m)
		assert_almost_eq(largest, minf(0.5 * size[size.max_axis_index()], 1050.0), 0.1, "%s: its reactor's is half the ship's length, at most the station's" % type)
		wrecks.clear()
		ExplosionPool.of(main.effects).clear()


func test_a_mines_and_a_warheads_blast_hurt_as_far_as_they_are_drawn() -> void:
	var at: Vector3 = main.ship.global_position + Vector3(0.0, 0.0, -300.0)
	for k: int in MineKinds.NAMES.size():
		main.director.explosions().clear()
		main.director.draw_mine_blast(at, k, Vector3.ZERO)
		assert_almost_eq(MineKinds.numbers(k)[5], _newest_fireball_m(), 0.01, "%s: what the mines' rows take is its fireball" % MineKinds.NAMES[k])
	for name: StringName in [&"missile", &"torpedo"]:
		var spec: BlastSpec = BlastTable.spec(name)
		main.director.explosions().clear()
		main.director.draw_blast(spec, at)
		assert_almost_eq(spec.radius_m, _newest_fireball_m(), 0.01, String(name))


func test_the_stations_blast_hurts_no_farther_than_it_is_drawn() -> void:
	var station: Station = main.far_props.station
	if station == null:
		pending("no station (scripts/gen_assets.sh)")
		return
	main.director.explosions().clear()
	station.station_destroyed.emit("")
	_hold((station.death_blast()[0] as BlastSpec).radius_m, "the station")
