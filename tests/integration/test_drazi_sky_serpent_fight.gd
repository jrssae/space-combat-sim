extends GutTest
## The Sky Serpent in a fight (M10-T39's done-when): `tests/fixtures/scenarios/sky_serpent_fight.json`, four Sky Serpents flown by
## the `drazi_fighter` pilot against four allied Starfuries 4 km away, both wings engaging at will, headless. The real main scene, Jolt, the native
## core and the real pilots. The fight drifts kilometres from the idle player, so the low-attention tier is off: every ship flies
## full fidelity (the tier's rates count physics ticks, so at a speed-up its pilots never fire).
## - A slow test, sped up as the dogfight is: for each seed both sides land hits and ships are lost within seven sim minutes.
## - A balance test (F1, Q103: on par with the Starfury): over ten seeds at `Engine.time_scale` 1 (T38's open point 4: fights lean
##   differently when sped up) the Starfuries win 30 to 70 % of the fights. A fight is won by the side with more ships left when the
##   other is gone or the time is up, or, level on ships, with more hull left.
## Skips, saying why, without the asset.

const SCENARIO_PATH: String = "res://tests/fixtures/scenarios/sky_serpent_fight.json"
const SERPENT: StringName = &"drazi_sky_serpent"
const STARFURY: StringName = &"starfury_ally"
## `Engine.time_scale` for the slow test: each 60 Hz tick is 0.1 s of sim time.
const SPEED_UP: float = 6.0
const LIMIT_S: float = 420.0
const SEEDS: Array[int] = [1, 2, 3]
## F1 (docs/assets-capital.md): the Sky Serpents' fights at time scale 1.
const BALANCE_SEEDS: Array[int] = [11, 12, 13, 14, 15, 16, 17, 18, 19, 20]
const BALANCE_LIMIT_S: float = 300.0
## F1: the Starfuries' share of the fights.
const FURY_SHARE: Vector2 = Vector2(0.3, 0.7)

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


func _skipped() -> bool:
	if not FileAccess.file_exists(ShipSpec.ASSET_ROOT.path_join("drazi_sky_serpent/manifest.json")):
		pending("drazi_sky_serpent is not generated (run scripts/gen_assets.sh)")
		return true
	return false


# A fresh game at `speed_up`, its clock from 0 s (as `test_dogfight`: the same seed must fly the same fight).
func _launch(seed_value: int, speed_up: float) -> Main:
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SCENARIO_PATH
	main.scenario_seed = seed_value
	Engine.time_scale = speed_up
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	SimClock.reset()
	add_child(main)
	while SimClock.now() == 0.0:
		await get_tree().physics_frame
	return main


func _close(main: Main) -> void:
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


# Flies one fight until a side is gone or `limit_s` of sim time; returns the kills as "<t> s <serpents>-<starfuries>".
func _fight(main: Main, limit_s: float) -> PackedStringArray:
	var t0: float = SimClock.now()
	var kills := PackedStringArray()
	var left := Vector2i(4, 4)
	while SimClock.now() - t0 < limit_s and left.x > 0 and left.y > 0:
		await get_tree().physics_frame
		var now := Vector2i(_alive(main, SERPENT), _alive(main, STARFURY))
		if now != left:
			left = now
			kills.append("%.0f s %d-%d" % [SimClock.now() - t0, left.x, left.y])
	return kills


func test_the_wings_are_placed_hostile_and_flown_by_their_pilots() -> void:
	if _skipped():
		return
	var main: Main = await _launch(1, SPEED_UP)
	Engine.time_scale = 1.0
	assert_eq(_alive(main, SERPENT), 4)
	assert_eq(_alive(main, STARFURY), 4)
	assert_true(Factions.is_hostile(&"drazi", &"earth_alliance"), "the scenario makes them enemies")
	for c: Combatant in main.ships.alive(SERPENT):
		assert_eq((c.driver.brain as AiPilot).base_profile.resource_path, AiProfile.PATHS[&"drazi_fighter"], c.display_name)
		assert_eq(c.ship.spec.asset_id, "drazi_sky_serpent")
	await _close(main)


func test_both_sides_land_hits_and_lose_ships_for_every_seed() -> void:
	if _skipped():
		return
	var lines := PackedStringArray()
	for seed_value: int in SEEDS:
		var main: Main = await _launch(seed_value, SPEED_UP)
		var kills: PackedStringArray = await _fight(main, LIMIT_S)
		Engine.time_scale = 1.0
		var serpent_lost: float = _hull_lost(main, SERPENT, 4)
		var fury_lost: float = _hull_lost(main, STARFURY, 4)
		lines.append("seed %d: Serpents-Starfuries %s; hull lost %.0f and %.0f" % [seed_value, ", ".join(kills) if not kills.is_empty() else "4-4",
				serpent_lost, fury_lost])
		assert_gt(serpent_lost, 0.0, "seed %d: the Starfuries hit the Sky Serpents" % seed_value)
		assert_gt(fury_lost, 0.0, "seed %d: the Sky Serpents hit the Starfuries" % seed_value)
		assert_false(kills.is_empty(), "seed %d: ships are lost within %.0f s" % [seed_value, LIMIT_S])
		await _close(main)
	gut.p("sky serpent fight: " + "; ".join(lines))


func test_the_fights_are_even_at_time_scale_one() -> void:
	if BalanceTests.skip(self):  # a balance judgement (GUT_BALANCE=1, scripts/run_tests.sh --balance)
		return
	if _skipped():
		return
	var wins: int = 0
	var lines := PackedStringArray()
	for seed_value: int in BALANCE_SEEDS:
		var main: Main = await _launch(seed_value, 1.0)
		var kills: PackedStringArray = await _fight(main, BALANCE_LIMIT_S)
		var left := Vector2i(_alive(main, SERPENT), _alive(main, STARFURY))
		var serpent_left: float = 4.0 * ShipCatalog.spec_for(SERPENT).hull_max - _hull_lost(main, SERPENT, 4)
		var fury_left: float = 4.0 * ShipCatalog.spec_for(STARFURY).hull_max - _hull_lost(main, STARFURY, 4)
		var won: bool = left.x > left.y or (left.x == left.y and serpent_left / ShipCatalog.spec_for(SERPENT).hull_max > fury_left / ShipCatalog.spec_for(STARFURY).hull_max)
		wins += 1 if won else 0
		lines.append("seed %d: %s %s" % [seed_value, "Sky Serpents" if won else "Starfuries", ", ".join(kills) if not kills.is_empty() else "4-4"])
		await _close(main)
	var fury_share: float = 1.0 - float(wins) / float(BALANCE_SEEDS.size())
	gut.p("sky serpent balance (F1): the Sky Serpents win %d of %d; %s" % [wins, BALANCE_SEEDS.size(), "; ".join(lines)])
	assert_between(fury_share, FURY_SHARE.x, FURY_SHARE.y, "F1 (Q103): the Starfuries win 30 to 70 %% (the Sky Serpents %d of %d)" % [wins,
			BALANCE_SEEDS.size()])
