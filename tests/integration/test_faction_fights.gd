extends GutTest
## The faction fighters in a fight (M10-T38's and T39's done-whens): for each row of `FIGHTS`, its scenario in
## `tests/fixtures/scenarios/`, four of the faction's fighters flown by its pilot against four allied Starfuries 4 km away, both
## wings engaging at will, headless. The real main scene, Jolt, the native core and the real pilots. The idle player is 40 km off,
## so the low-attention tier is off: every ship flies full fidelity (the tier's rates count physics ticks,
## so at a speed-up its pilots never fire).
## - The gate (a slow file): the wings are placed hostile and flown by their pilots, and one seed per fighter, sped up as the
##   dogfight is, until both sides have landed hits and a ship is lost (at most seven sim minutes).
## - Balance tests (GUT_BALANCE=1, `scripts/run_tests.sh --balance`): every seed of the row to the end, sped up, with the same
##   claims (the Frazi's ship losses counted over its seeds); and F1 at `Engine.time_scale` 1 for the Sky Serpent (Q106: the
##   Starfuries win 30 to 70 %) and the Nial (Q107: the Nials win at least 9 of 10). A fight is won by the side with more ships
##   left when the other is gone or the time is up, or, level on ships, with more hull left.
## Who wins a sped-up fight is printed, not judged. A row skips, saying why, without its asset.

const STARFURY: StringName = &"starfury_ally"
## `Engine.time_scale` for the sped-up fights: each 60 Hz tick is 0.1 s of sim time.
const SPEED_UP: float = 6.0
const LIMIT_S: float = 420.0
## F1 (docs/assets-capital.md): the balance fights at time scale 1.
const BALANCE_SEEDS: Array[int] = [11, 12, 13, 14, 15, 16, 17, 18, 19, 20]
const BALANCE_LIMIT_S: float = 300.0
## The idle player sits this far off the fight, m, or the pilots would shoot at it.
const OUT_OF_THE_WAY_M: float = 40000.0
## Flies one row of `FIGHTS` only, by its name: the balance tests split so that they run side by side.
const ONLY_ENV: String = "FACTION_FIGHTS_ONLY"

## One row per faction fighter. `gate_seed` is the seed the gate flies; `seeds` the balance tier's sped-up seeds; `min_lost`,
## when above 0, counts the ships lost over those seeds instead of asking each seed for one (the Frazi: about one seed in three
## loses nobody in seven minutes, 3 of 10 seeds on Godot 4.7.2 and on 4.8; seed 1 loses none on 4.8). `f1` is the share of the
## time-scale-1 fights the fighter wins, as [low, high], or empty for none. `foe`: the Starfuries it meets, the allied ones when left out.
## `speed_up`: in place of `SPEED_UP`, for a row whose sped-up fight does not go as the real one.
const FIGHTS: Array[Dictionary] = [
	{"name": "Sentri", "type": &"centauri_sentri", "pilot": &"centauri_fighter", "faction": &"centauri",
		"scenario": "res://tests/fixtures/scenarios/sentri_fight.json", "gate_seed": 1, "seeds": [1, 2, 3], "min_lost": 0, "f1": []},
	{"name": "Frazi", "type": &"narn_frazi", "pilot": &"narn_fighter", "faction": &"narn",
		"scenario": "res://tests/fixtures/scenarios/frazi_fight.json", "gate_seed": 3, "seeds": [1, 2, 3], "min_lost": 2, "f1": []},
	# Seeds 2, 5 and 6 end 4-4 at the limit (both sides hit, nobody dies).
	{"name": "Sky Serpent", "type": &"drazi_sky_serpent", "pilot": &"drazi_fighter", "faction": &"drazi",
		"scenario": "res://tests/fixtures/scenarios/sky_serpent_fight.json", "gate_seed": 1, "seeds": [1, 2, 3], "min_lost": 2,
		"f1": [0.3, 0.7]},
	# The Starfuries need a lock on a stealthy Nial before they fire: in seeds 1 to 6 they are gone before they land a hit.
	{"name": "Nial", "type": &"minbari_nial", "pilot": &"minbari_fighter", "faction": &"minbari",
		"scenario": "res://tests/fixtures/scenarios/nial_fight.json", "gate_seed": 8, "seeds": [7, 8, 9], "min_lost": 0,
		"f1": [0.9, 1.0]},
	{"name": "Falkosi", "type": &"brakiri_falkosi", "pilot": &"brakiri_fighter", "faction": &"brakiri",
		"scenario": "res://tests/fixtures/scenarios/falkosi_fight.json", "gate_seed": 1, "seeds": [1, 2, 3], "min_lost": 0,
		"f1": [0.1, 0.5]},
	# Against renegade Starfuries, the same ship and pilot as the allied ones: what decides it is the ship. `f1` is empty until its
	# share is decided: with its nine guns in one volley it won 5 fights of 5.
	{"name": "Thunderbolt", "type": &"ea_thunderbolt", "pilot": &"ally_starfury", "faction": &"earth_alliance", "foe": &"starfury_renegade",
		"scenario": "res://tests/fixtures/scenarios/thunderbolt_fight.json", "gate_seed": 1, "seeds": [1, 2, 4], "min_lost": 0,
		"f1": []},
	{"name": "Vorlon fighter", "type": &"vorlon_fighter", "pilot": &"vorlon_fighter", "faction": &"vorlons",
		"scenario": "res://tests/fixtures/scenarios/vorlon_fight.json", "gate_seed": 1, "seeds": [1, 2, 3], "min_lost": 0, "f1": []},
	# With ticks of 0.1 s a Shadow fighter and its foe end up flying side by side, nose to nose, and no shot lands.
	{"name": "Shadow fighter", "type": &"shadow_fighter", "pilot": &"shadow_fighter", "faction": &"shadows",
		"scenario": "res://tests/fixtures/scenarios/shadow_fight.json", "gate_seed": 1, "seeds": [1, 2, 3], "min_lost": 0, "f1": [],
		"speed_up": 2.0},
]

var _scale_backup: float = 1.0
var _tier_backup: Variant


# A slow file (M4-T36, Q58): runs with GUT_SLOW=1 (the full run and CI), skipped in focused runs.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	_scale_backup = Engine.time_scale
	get_tree().paused = false
	DebugConsole.flags.invulnerable = true  # god on: the player is a bystander
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 0.0)
	ContactScan.invalidate()


func after_each() -> void:
	Engine.time_scale = _scale_backup
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


# The rows whose asset is generated; one missing is named in `missing`.
func _rows(missing: PackedStringArray) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var only: String = OS.get_environment(ONLY_ENV)
	for row: Dictionary in FIGHTS:
		if not only.is_empty() and only != String(row["name"]):
			continue
		if FileAccess.file_exists(ShipSpec.ASSET_ROOT.path_join("%s/manifest.json" % row["type"])):
			out.append(row)
		else:
			missing.append(String(row["type"]))
	return out


func _note_missing(missing: PackedStringArray) -> void:
	if not missing.is_empty():
		gut.p("not generated, left out (run scripts/gen_assets.sh): %s" % ", ".join(missing))


# A fresh game of `row`'s scenario at `speed_up`, its clock from 0 s (as `test_dogfight`: the same seed must fly the same fight).
func _launch(row: Dictionary, seed_value: int, speed_up: float) -> Main:
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = String(row["scenario"])
	main.scenario_seed = seed_value
	Engine.time_scale = speed_up
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	SimClock.reset()
	add_child(main)
	while SimClock.now() == 0.0:
		await get_tree().physics_frame
	main.ship.reset_to(Transform3D(Basis.IDENTITY, main.ship.global_position + Vector3.UP * OUT_OF_THE_WAY_M))
	return main


func _foe(row: Dictionary) -> StringName:
	return row.get("foe", STARFURY)


func _close(main: Main) -> void:
	Engine.time_scale = 1.0
	remove_child(main)
	main.free()
	ContactScan.invalidate()
	await get_tree().physics_frame


func _alive(main: Main, type: StringName) -> int:
	return main.ships.alive(type).size()


func _hull_lost(main: Main, type: StringName, count: int) -> float:
	var lost: float = 0.0
	for c: Combatant in main.ships.alive(type):
		lost += c.damageable.hull.max_hp - c.damageable.hull.hp
	return lost + (count - _alive(main, type)) * ShipCatalog.spec_for(type).hull_max


# Flies one fight until a side is gone, `limit_s` of sim time, or (`until_blooded`) both sides have hit and a ship is lost.
# Returns {kills: "<t> s <faction>-<starfuries>" each, left: Vector2i, lost: Vector2 (hull lost, the row's then the Starfuries')}.
func _fight(main: Main, row: Dictionary, limit_s: float, until_blooded: bool) -> Dictionary:
	var type: StringName = row["type"]
	var t0: float = SimClock.now()
	var kills := PackedStringArray()
	var left := Vector2i(4, 4)
	while SimClock.now() - t0 < limit_s and left.x > 0 and left.y > 0:
		await get_tree().physics_frame
		var now := Vector2i(_alive(main, type), _alive(main, _foe(row)))
		if now != left:
			left = now
			kills.append("%.0f s %d-%d" % [SimClock.now() - t0, left.x, left.y])
		if until_blooded and not kills.is_empty() and _hull_lost(main, type, 4) > 0.0 and _hull_lost(main, _foe(row), 4) > 0.0:
			break
	return {"kills": kills, "left": left, "lost": Vector2(_hull_lost(main, type, 4), _hull_lost(main, _foe(row), 4))}


func _line(row: Dictionary, seed_value: int, fight: Dictionary) -> String:
	var kills: PackedStringArray = fight["kills"]
	var lost: Vector2 = fight["lost"]
	return "%s seed %d: %s %s; hull lost %.0f and %.0f" % [row["name"], seed_value, row["name"],
			", ".join(kills) if not kills.is_empty() else "4-4", lost.x, lost.y]


# The sped-up fight's claims for one seed: both sides land hits, and (`ship_lost`) a ship is lost.
func _assert_fight(row: Dictionary, seed_value: int, fight: Dictionary, ship_lost: bool) -> void:
	var lost: Vector2 = fight["lost"]
	assert_gt(lost.x, 0.0, "%s seed %d: the Starfuries hit the %s" % [row["name"], seed_value, row["name"]])
	assert_gt(lost.y, 0.0, "%s seed %d: the %s hit the Starfuries" % [row["name"], seed_value, row["name"]])
	if ship_lost:
		assert_false((fight["kills"] as PackedStringArray).is_empty(),
				"%s seed %d: ships are lost within %.0f s" % [row["name"], seed_value, LIMIT_S])


func test_the_wings_are_placed_hostile_and_flown_by_their_pilots() -> void:
	var missing := PackedStringArray()
	for row: Dictionary in _rows(missing):
		var type: StringName = row["type"]
		var main: Main = await _launch(row, 1, SPEED_UP)
		Engine.time_scale = 1.0
		assert_eq(_alive(main, type), 4, row["name"])
		assert_eq(_alive(main, _foe(row)), 4, row["name"])
		assert_true(Factions.is_hostile(row["faction"], ShipCatalog.faction_for(_foe(row))), "%s: the scenario makes them enemies" % row["name"])
		for c: Combatant in main.ships.alive(type):
			assert_eq((c.driver.brain as AiPilot).base_profile.resource_path, AiProfile.PATHS[row["pilot"]], c.display_name)
			assert_eq(c.ship.spec.asset_id, String(type))
		await _close(main)
	_note_missing(missing)


func test_both_sides_land_hits_and_a_ship_is_lost_on_each_fighters_gate_seed() -> void:
	var missing := PackedStringArray()
	var lines := PackedStringArray()
	for row: Dictionary in _rows(missing):
		var seed_value: int = row["gate_seed"]
		var main: Main = await _launch(row, seed_value, row.get("speed_up", SPEED_UP))
		var fight: Dictionary = await _fight(main, row, LIMIT_S, true)
		lines.append(_line(row, seed_value, fight))
		await _close(main)
		_assert_fight(row, seed_value, fight, true)
	gut.p("faction fights (gate): " + "; ".join(lines))
	_note_missing(missing)


func test_every_seed_lands_hits_and_loses_ships() -> void:
	if BalanceTests.skip(self):  # every seed to the end (GUT_BALANCE=1, scripts/run_tests.sh --balance)
		return
	var missing := PackedStringArray()
	var lines := PackedStringArray()
	for row: Dictionary in _rows(missing):
		var lost_total: int = 0
		var lost := PackedStringArray()
		for seed_value: int in row["seeds"]:
			var main: Main = await _launch(row, seed_value, row.get("speed_up", SPEED_UP))
			var fight: Dictionary = await _fight(main, row, LIMIT_S, false)
			lines.append(_line(row, seed_value, fight))
			await _close(main)
			_assert_fight(row, seed_value, fight, int(row["min_lost"]) == 0)
			var left: Vector2i = fight["left"]
			lost_total += 8 - left.x - left.y
			lost.append("seed %d: %d" % [seed_value, 8 - left.x - left.y])
		if int(row["min_lost"]) > 0:
			assert_gte(lost_total, int(row["min_lost"]),
					"%s: ships are lost within %.0f s over the seeds (%s)" % [row["name"], LIMIT_S, ", ".join(lost)])
	gut.p("faction fights (every seed): " + "; ".join(lines))
	_note_missing(missing)


func test_f1_the_fights_at_time_scale_one_go_as_each_fighter_should() -> void:
	if BalanceTests.skip(self):  # a balance judgement (GUT_BALANCE=1, scripts/run_tests.sh --balance)
		return
	var missing := PackedStringArray()
	for row: Dictionary in _rows(missing):
		var share_range: Array = row["f1"]
		if share_range.is_empty():
			continue
		var type: StringName = row["type"]
		var hull_max: float = ShipCatalog.spec_for(type).hull_max
		var fury_max: float = ShipCatalog.spec_for(_foe(row)).hull_max
		var wins: int = 0
		var lines := PackedStringArray()
		for seed_value: int in BALANCE_SEEDS:
			var main: Main = await _launch(row, seed_value, 1.0)
			var fight: Dictionary = await _fight(main, row, BALANCE_LIMIT_S, false)
			var left: Vector2i = fight["left"]
			var lost: Vector2 = fight["lost"]
			var own_left: float = 4.0 * hull_max - lost.x
			var fury_left: float = 4.0 * fury_max - lost.y
			var won: bool = left.x > left.y or (left.x == left.y and own_left / hull_max > fury_left / fury_max)
			wins += 1 if won else 0
			var kills: PackedStringArray = fight["kills"]
			lines.append("seed %d: %s %s" % [seed_value, row["name"] if won else "Starfuries", ", ".join(kills) if not kills.is_empty() else "4-4"])
			await _close(main)
		var share: float = float(wins) / float(BALANCE_SEEDS.size())
		gut.p("%s balance (F1): the %ss win %d of %d; %s" % [row["name"], row["name"], wins, BALANCE_SEEDS.size(), "; ".join(lines)])
		assert_between(share, float(share_range[0]), float(share_range[1]), "F1: the %ss win %.0f to %.0f %% of the fights (%d of %d)" % [
				row["name"], 100.0 * float(share_range[0]), 100.0 * float(share_range[1]), wins, BALANCE_SEEDS.size()])
	_note_missing(missing)
