extends GutTest
## The Frazi in a fight (M10-T38's done-when): `tests/fixtures/scenarios/frazi_fight.json`, four Frazis flown by the
## `narn_fighter` pilot against four allied Starfuries 4 km away, both wings engaging at will, headless: for each seed both
## sides land hits, and over the seeds ships are lost within seven sim minutes. The real main scene, Jolt, the native core
## and the real pilots; sim time sped up as in the dogfight. The fight drifts kilometres from the idle player, so the low-attention tier is
## off: every ship flies full fidelity (the tier's rates count physics ticks, so at this speed-up its pilots never fire).
## Who wins is printed, not judged: like Starfury against Starfury, these fights are close (Q102: on par). Skips, saying
## why, without the asset.

const SCENARIO_PATH: String = "res://tests/fixtures/scenarios/frazi_fight.json"
const FRAZI: StringName = &"narn_frazi"
const STARFURY: StringName = &"starfury_ally"
## `Engine.time_scale`: each 60 Hz tick is 0.1 s of sim time.
const SPEED_UP: float = 6.0
const LIMIT_S: float = 420.0
const SEEDS: Array[int] = [1, 2, 3]
## Ships lost in all the seeds' fights together, at least.
const MIN_LOST: int = 2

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
	if not FileAccess.file_exists(ShipSpec.ASSET_ROOT.path_join("narn_frazi/manifest.json")):
		pending("narn_frazi is not generated (run scripts/gen_assets.sh)")
		return true
	return false


# A fresh game at the sped-up step, its clock from 0 s (as `test_dogfight`: the same seed must fly the same fight).
func _launch(seed_value: int) -> Main:
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SCENARIO_PATH
	main.scenario_seed = seed_value
	Engine.time_scale = SPEED_UP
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


func test_the_wings_are_placed_hostile_and_flown_by_their_pilots() -> void:
	if _skipped():
		return
	var main: Main = await _launch(1)
	Engine.time_scale = 1.0
	assert_eq(_alive(main, FRAZI), 4)
	assert_eq(_alive(main, STARFURY), 4)
	assert_true(Factions.is_hostile(&"narn", &"earth_alliance"), "the scenario makes them enemies")
	for c: Combatant in main.ships.alive(FRAZI):
		assert_eq((c.driver.brain as AiPilot).base_profile.resource_path, AiProfile.PATHS[&"narn_fighter"], c.display_name)
		assert_eq(c.ship.spec.asset_id, "narn_frazi")
	await _close(main)


func test_both_sides_land_hits_every_seed_and_lose_ships_over_the_seeds() -> void:
	if _skipped():
		return
	var lines := PackedStringArray()
	var lost := PackedStringArray()
	var lost_total: int = 0
	for seed_value: int in SEEDS:
		var main: Main = await _launch(seed_value)
		var t0: float = SimClock.now()
		var kills := PackedStringArray()
		var left := Vector2i(4, 4)
		while SimClock.now() - t0 < LIMIT_S and left.x > 0 and left.y > 0:
			await get_tree().physics_frame
			var now := Vector2i(_alive(main, FRAZI), _alive(main, STARFURY))
			if now != left:
				left = now
				kills.append("%.0f s %d-%d" % [SimClock.now() - t0, left.x, left.y])
		Engine.time_scale = 1.0
		var frazi_lost: float = _hull_lost(main, FRAZI, 4)
		var fury_lost: float = _hull_lost(main, STARFURY, 4)
		lines.append("seed %d: Frazis-Starfuries %s; hull lost %.0f and %.0f" % [seed_value, ", ".join(kills) if not kills.is_empty() else "4-4",
				frazi_lost, fury_lost])
		assert_gt(frazi_lost, 0.0, "seed %d: the Starfuries hit the Frazis" % seed_value)
		assert_gt(fury_lost, 0.0, "seed %d: the Frazis hit the Starfuries" % seed_value)
		var seed_lost: int = 8 - left.x - left.y
		lost_total += seed_lost
		lost.append("seed %d: %d" % [seed_value, seed_lost])
		await _close(main)
	gut.p("frazi fight: " + "; ".join(lines))
	# Lethal over the seeds, not each one: about one seed in three loses nobody in seven minutes (3 of 10 seeds on Godot
	# 4.7.2 and 3 of 10 on 4.8). Seeds 1 to 3 all lost ships on 4.7.2; on 4.8 seed 1 loses none.
	assert_gte(lost_total, MIN_LOST,
			"ships are lost within %.0f s over the seeds (%s)" % [LIMIT_S, ", ".join(lost)])
