extends GutTest
## Balance fight B6 (docs/assets-capital/shared.md, "Balance fights"): the Victory against a Sharlin 8 km apart, each fought by its own
## brain and each seed starting them on other headings. The real main scene, Jolt and the native core at the game's 60 Hz step,
## sped up; the player is a bystander. The bar: the Victory wins at least 4 of 5. How long each fight takes is reported with the
## bar's 240 to 480 s, not asserted: the big gun destroys a Sharlin with one shot, so a fight ends when it first gets to fire.

const DUEL_PATH: String = "res://tests/fixtures/scenarios/capital_duel.json"
const SPEED_UP: float = 8.0
const SEEDS: Array[int] = [1, 2, 3, 4, 5]
const WINS: int = 4
const AHEAD_M: float = 9000.0
const GAP_M: float = 8000.0
## The headings of a seed: the Victory's turns by the first from seed to seed, the Sharlin's by the second, degrees.
const TURNS_DEG: Vector2 = Vector2(72.0, 144.0)
const LIMIT_S: float = 900.0
const LASTS_S: Vector2 = Vector2(240.0, 480.0)

var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return BalanceTests.skip_reason()


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false  # the two ships alone, no wings


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)  # both are real bodies from the start
	DebugConsole.flags.invulnerable = true
	ContactScan.invalidate()


func after_each() -> void:
	_normal_speed()
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


func _spawn(main: Main, type_id: StringName, faction: StringName, ahead_m: float, heading_deg: float) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type_id, faction, String(type_id), main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type_id)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), nose.rotated(nose.y, deg_to_rad(heading_deg)))
	return cap


# Whether `cap` is still in the fight: there, not destroyed and not a hulk.
func _fighting(cap: CapitalShip) -> bool:
	return is_instance_valid(cap) and cap.damageable.hull.hp > 0.0 and not cap.is_hulk()


# One fight: [seconds until one was out, the Victory's hull share, the Sharlin's, seconds until the big gun's first shot or -1].
func _duel(seed_value: int) -> PackedFloat64Array:
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = DUEL_PATH
	main.scenario_seed = seed_value
	add_child(main)
	await wait_physics_frames(2)
	var victory: CapitalShip = _spawn(main, &"isa_victory", Factions.EARTH_ALLIANCE, AHEAD_M, 90.0 + TURNS_DEG.x * (seed_value - 1))
	var sharlin: CapitalShip = _spawn(main, &"minbari_sharlin", Factions.RAIDERS, AHEAD_M + GAP_M, 90.0 + TURNS_DEG.y * (seed_value - 1))
	var result := PackedFloat64Array()
	if victory != null and sharlin != null:
		Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
		Engine.time_scale = SPEED_UP
		Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
		var t0: float = SimClock.now()
		var shot_s: float = -1.0
		while SimClock.now() - t0 < LIMIT_S and _fighting(victory) and _fighting(sharlin):
			await get_tree().physics_frame
			if shot_s < 0.0 and _fighting(victory) and MainGun.of(victory) != null and MainGun.of(victory).out:
				shot_s = SimClock.now() - t0
		result = PackedFloat64Array([SimClock.now() - t0, victory.damageable.hull.fraction() if _fighting(victory) else 0.0,
				sharlin.damageable.hull.fraction() if _fighting(sharlin) else 0.0, shot_s])
	_normal_speed()
	remove_child(main)
	main.free()
	ContactScan.invalidate()
	await get_tree().physics_frame
	return result


func test_the_victory_beats_a_sharlin_in_four_of_five() -> void:
	var lines := PackedStringArray()
	var won: int = 0
	var in_time: int = 0
	for seed_value: int in SEEDS:
		var r: PackedFloat64Array = await _duel(seed_value)
		if r.is_empty():
			return
		won += 1 if r[1] > 0.0 and r[2] <= 0.0 else 0
		in_time += 1 if r[0] >= LASTS_S.x and r[0] <= LASTS_S.y else 0
		lines.append("seed %d: %.0f s, Victory at %.0f %%, Sharlin at %.0f %%, big gun fired at %.0f s" % [seed_value, r[0], 100.0 * r[1],
				100.0 * r[2], r[3]])
		gut.p(lines[-1])
	assert_gte(won, WINS, "the Victory wins %d of %d (%d lasted %d to %d s): %s" % [WINS, SEEDS.size(), in_time, int(LASTS_S.x),
			int(LASTS_S.y), "; ".join(lines)])
