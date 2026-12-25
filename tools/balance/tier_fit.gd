extends GutTest
## Fits a faction fighter's `tier_hit_scale`: six against six allied Starfuries (1.8 km apart, 60 s at 20 km), full
## fidelity first, then the tier at each term, so the term whose wins and hit share match full fidelity can be picked.
## Outside res://tests so the GUT suite never runs it; how to run it is in docs/howto-faction-fighter.md. The JSON file
## named by BALANCE_CONFIG picks the fighter, faction, pilot, seeds and terms (example_tier.json).

const N: int = 6
const FIGHT_AT := Vector3(0.0, 0.0, -20000.0)
const FIGHT_TICKS: int = 3600

var w: TierWorld
var _saved: Dictionary = {}
var _keep: ShipSpec
var _cfg: Dictionary = {}
var _fighter: StringName = &""
var _foe: StringName = ShipPool.ALLY_TYPE  # the config's `foe`: the Starfuries it meets, the allied ones when left out


func before_all() -> void:
	_cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("BALANCE_CONFIG")))
	_fighter = StringName(String(_cfg["fighter"]))
	_foe = StringName(String(_cfg.get("foe", _foe)))
	_keep = ShipCatalog.spec_for(_fighter)


func before_each() -> void:
	_saved = TierWorld.save_settings()
	Settings.set_value(&"friendly_fire", false)


func after_each() -> void:
	if w != null:
		w.free_world()
	w = null
	TierWorld.restore_settings(_saved)
	Factions.reset()


func _fight(seed_value: int, tier_on: bool) -> Dictionary:
	if w != null:
		w.free_world()
	await get_tree().physics_frame
	Settings.set_value(&"sim_step", &"threaded")
	TierWorld.set_tier(10000.0 if tier_on else 0.0)
	Settings.set_value(&"tier_hz", 20.0)
	Settings.set_value(&"tier_brain_hz", float(SettingsSchema.ENTRIES[&"tier_brain_hz"]["default"]))
	Factions.reset()
	var against: StringName = ShipCatalog.faction_for(_foe)
	Factions.table().set_relation(StringName(String(_cfg["faction"])), against, Factions.Relation.HOSTILE)
	Factions.table().fly_own_colors(against)
	ContactScan.invalidate()
	SimClock.reset()
	w = TierWorld.new()
	w.build(self, 0, N)
	w.pool.prepare(_fighter, N)
	if _foe != ShipPool.ALLY_TYPE:
		w.pool.prepare(_foe, N)
	for c: Combatant in w.pool.all_ships():
		var id: StringName = w.pool.type_of(c)
		if id == _fighter or (id == _foe and _foe != ShipPool.ALLY_TYPE):
			c.damageable.hit_taken.connect(w._on_hit.bind(c))
	await get_tree().physics_frame
	w.tier.seed_value = seed_value
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var furies: Array[Combatant] = []
	var mine: Array[Combatant] = []
	for i: int in N:
		var jitter := Vector3(rng.randf_range(-150.0, 150.0), rng.randf_range(-100.0, 100.0), rng.randf_range(-150.0, 150.0))
		var lane := Vector3(float(i % 3) * 150.0 - 150.0, float(i / 3) * 120.0 - 60.0, 0.0)
		furies.append(w.fighter(_foe, "ALPHA %d" % (i + 2), FIGHT_AT + lane + jitter + Vector3(0.0, 0.0, 900.0),
				seed_value * 100 + i, Basis.IDENTITY, Vector3(0.0, 0.0, -40.0), "ally_starfury"))
		mine.append(w.fighter(_fighter, "FIGHTER %d" % (i + 1), FIGHT_AT + lane - jitter - Vector3(0.0, 0.0, 900.0),
				seed_value * 100 + 50 + i, Basis(Vector3.UP, PI), Vector3(0.0, 0.0, 40.0), String(_cfg["pilot"])))
	var fury_ids: Dictionary = {}
	for c: Combatant in furies:
		fury_ids[c.ship.get_instance_id()] = true
	for t: int in 60:
		await get_tree().physics_frame
	var rows: int = int(w.sim.core.tier_count())
	for t: int in FIGHT_TICKS - 60:
		await get_tree().physics_frame
	var hf: int = 0
	var hn: int = 0
	for h: Array in w.hits:
		if fury_ids.has(int(h[1])):
			hf += 1
		else:
			hn += 1
	var margin: float = TierWorld.hull_left(mine) / N - TierWorld.hull_left(furies) / N
	return {"rows": rows, "own_hits": hn, "fury_hits": hf, "loss_own": snappedf(TierWorld.mean_hull_loss(mine), 0.01),
		"loss_f": snappedf(TierWorld.mean_hull_loss(furies), 0.01), "win": margin > 0.0}


func test_fit() -> void:
	var cfg: Dictionary = _cfg
	var spec: ShipSpec = ShipCatalog.spec_for(_fighter)
	for k: String in cfg.get("spec", {}):
		spec.set(k, cfg["spec"][k])
	var out_path: String = String(cfg.get("results", "res://reports/balance/%s_tier_results.txt" % _fighter))
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var out := FileAccess.open(out_path, FileAccess.READ_WRITE if FileAccess.file_exists(out_path) else FileAccess.WRITE)
	out.seek_end()
	var runs: float = float(cfg["seeds"].size())
	var full_wins: int = 0
	var fh: Array = [0, 0]
	var fl: Array = [0.0, 0.0]
	if bool(cfg.get("full", true)):
		for s: int in cfg["seeds"]:
			var r: Dictionary = await _fight(s, false)
			full_wins += 1 if r["win"] else 0
			fh[0] += r["own_hits"]; fh[1] += r["fury_hits"]; fl[0] += r["loss_own"]; fl[1] += r["loss_f"]
			print("TIER full s%d %s" % [s, r])
		var line := "full: mine win %d/%d hits %d/%d loss %.2f/%.2f" % [full_wins, cfg["seeds"].size(), fh[0], fh[1], fl[0] / runs, fl[1] / runs]
		print("TIER " + line); out.store_line(line); out.flush()
	for term: float in cfg["terms"]:
		spec.tier_hit_scale = term
		var wins: int = 0
		var th: Array = [0, 0]
		var tl: Array = [0.0, 0.0]
		for s: int in cfg["seeds"]:
			var r: Dictionary = await _fight(s, true)
			wins += 1 if r["win"] else 0
			th[0] += r["own_hits"]; th[1] += r["fury_hits"]; tl[0] += r["loss_own"]; tl[1] += r["loss_f"]
			print("TIER %.2f s%d %s" % [term, s, r])
		var line := "tier %.2f: mine win %d/%d hits %d/%d loss %.2f/%.2f" % [term, wins, cfg["seeds"].size(), th[0], th[1], tl[0] / runs, tl[1] / runs]
		print("TIER " + line); out.store_line(line); out.flush()
	assert_true(true)
