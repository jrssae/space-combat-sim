extends GutTest
## F1 tuning sweep: how often one faction fighter beats the allied Starfuries in its fight fixture, for each set of flight,
## hull and damage numbers. Outside res://tests so the GUT suite never runs it; how to run it is in
## docs/howto-faction-fighter.md. The JSON file named by BALANCE_CONFIG picks the fighter, fixture, seeds and sets
## (example_tune.json). Each set's line goes to stdout ("TUNE") and to the results file.

const STARFURY: StringName = &"starfury_ally"

var _cfg: Dictionary = {}
var _foe: StringName = STARFURY  # the config's `foe`: the Starfuries of a fixture that flies others
var _fighter: StringName = &""
var _scenario: String = ""
var _base: Dictionary = {}
var _keep: ShipSpec  # held so the cached resource (and its overrides) is not freed and reloaded


func before_all() -> void:
	var path: String = OS.get_environment("BALANCE_CONFIG")
	_cfg = JSON.parse_string(FileAccess.get_file_as_string(path))
	_fighter = StringName(String(_cfg["fighter"]))
	_scenario = String(_cfg["scenario"])
	_foe = StringName(String(_cfg.get("foe", STARFURY)))
	var s: ShipSpec = ShipCatalog.spec_for(_fighter)
	_keep = s
	_base = {"main": s.pod_main_thrust, "retro": s.pod_retro_thrust, "rcs": s.rcs_force_max, "torque": s.rcs_torque_max, "rate": s.rate_max,
		"hull": s.hull_max, "damage": s.weapon.damage, "cost": s.weapon.capacitor_cost_per_shot,
		"recharge": s.weapon.capacitor_recharge_per_s, "linked": s.weapon.fire_linked}


func before_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = true
	Settings.set_value(&"tier_radius_m", 0.0)
	ContactScan.invalidate()


func _apply(p: Dictionary) -> void:
	var s: ShipSpec = ShipCatalog.spec_for(_fighter)
	var acc: float = float(p.get("accel", 1.0))
	var turn: float = float(p.get("turn", 1.0))
	var rate: float = float(p.get("rate", turn))
	s.pod_main_thrust = _base["main"] * acc
	s.pod_retro_thrust = _base["retro"] * acc * float(p.get("retro", 1.0))
	s.rcs_force_max = _base["rcs"] * acc
	s.rcs_torque_max = _base["torque"] * turn
	s.rate_max = _base["rate"] * rate
	s.hull_max = float(p.get("hull", _base["hull"]))
	s.weapon.damage = float(p.get("damage", _base["damage"]))
	s.weapon.fire_linked = bool(p.get("linked", _base["linked"]))
	# The capacitor scales with the damage so a set changes the gun's punch, not its fire pattern.
	var ratio: float = s.weapon.damage / _base["damage"]
	s.weapon.capacitor_cost_per_shot = _base["cost"] * ratio
	s.weapon.capacitor_recharge_per_s = _base["recharge"] * ratio


func _launch(seed_value: int) -> Main:
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = _scenario
	main.scenario_seed = seed_value
	Engine.time_scale = 1.0
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	SimClock.reset()
	add_child(main)
	while SimClock.now() == 0.0:
		await get_tree().physics_frame
	return main


func _hull_frac(main: Main, type: StringName) -> float:
	var left: float = 0.0
	for c: Combatant in main.ships.alive(type):
		left += c.damageable.hull.hp / c.damageable.hull.max_hp
	return left


func test_sweep() -> void:
	var cfg: Dictionary = _cfg
	var out_path: String = String(cfg.get("results", "res://reports/balance/%s_tune_results.txt" % _fighter))
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var out := FileAccess.open(out_path, FileAccess.READ_WRITE if FileAccess.file_exists(out_path) else FileAccess.WRITE)
	out.seek_end()
	var limit: float = float(cfg.get("limit_s", 300.0))
	for p: Dictionary in cfg["sets"]:
		_apply(p)
		var wins: int = 0
		var line := "%s:" % JSON.stringify(p)
		for seed_value: int in cfg["seeds"]:
			var main: Main = await _launch(seed_value)
			var t0: float = SimClock.now()
			var n: int = 4
			var f: int = 4
			while SimClock.now() - t0 < limit and n > 0 and f > 0:
				await get_tree().physics_frame
				n = main.ships.alive(_fighter).size()
				f = main.ships.alive(_foe).size()
			var nh: float = _hull_frac(main, _fighter)
			var fh: float = _hull_frac(main, _foe)
			var won: bool = n > f or (n == f and nh > fh)
			wins += 1 if won else 0
			print("TUNE fight s%d %d-%d %s" % [seed_value, n, f, "W" if won else "L"])  # a sweep takes long: say how far it is
			line += " s%d %d-%d(%.1f/%.1f,%.0fs)%s" % [seed_value, n, f, nh, fh, SimClock.now() - t0, "W" if won else "L"]
			remove_child(main)
			main.free()
			ContactScan.invalidate()
			await get_tree().physics_frame
		line += " => %d/%d" % [wins, cfg["seeds"].size()]
		print("TUNE " + line)
		out.store_line(line)
		out.flush()
	assert_true(true)
