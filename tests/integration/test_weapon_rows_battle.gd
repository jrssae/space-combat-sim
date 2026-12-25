extends GutTest
## The capitals' weapons in a real battle (Q22): a seeded 30 s `battle` at 100 ships on the real main scene, its 15 capitals' guns,
## launchers, interceptors, beams and mines on the native rows: every hit the resolver lands, those shot by capitals, the gun
## shots, the beam hits, the launches, the shots downed and the mines set off come out within 10 % of the recorded battle
## (`tests/fixtures/parity/`). A battle on the main scene is sensitive to how it is set up (a start one tick apart is another
## sample), so it is held to Q22's tolerance, not to equality.
##
## Every capital is an Omega (`hull=`), the hull with every kind of weapon counted here in reach from the start: in the fleets'
## own battle hardly a beam or an interceptor fires within 30 s.
##
## The tier is off: this file counts the hits the resolver lands, and a tier row's fire is rolled, not resolved
## (`test_tier_outcomes.gd` holds that). Its ships are placed (`arrive=placed`), so the guards see the fight from the first tick,
## not seconds later out of the jump points. Counts within 10 % of the Linux recording hold on any platform, but for the mines:
## they go off in bunches when a ship crosses a field, so a start a few ticks apart gives 6, 12 or 18 of them. Only the platform
## that recorded the battle flies the same one; elsewhere (`ParityFixture.exact`) some mines must go off, not that many.

const ROOT: String = "user://test_weapon_rows_battle"
const SECONDS: float = 30.0
# A seed whose battle sets off a few mines: with some seeds no Omega comes near one within the 30 s.
const BATTLE_SEED: int = 4

var main: Main
var _tier_radius: Variant
var _hits: int = 0
var _capital_hits: int = 0
var _tier_rows: float = 0.0


# A slow file (M4-T36, Q58): runs with GUT_SLOW=1 (the full run and CI), skipped in focused runs.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	_tier_radius = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 0.0)
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	Settings.set_value(&"tier_radius_m", _tier_radius)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()
	Factions.reset()


const FIXTURE: String = "weapon_rows_battle"


# One seeded battle on a fresh main scene: [every hit, capitals' hits, gun shots, beam hits, launches, shots downed, mines set off].
func _battle() -> Array:
	# Every battle starts between two physics ticks. A test file that ran before this one can leave GUT inside a tick (its
	# last `await` was on `physics_frame`), and a scene added there is set up one tick apart: another sample of the battle.
	await get_tree().process_frame
	SimClock.reset()  # every battle from the same sim time: a later start rounds its gates and expiries otherwise
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.waves_auto_start = false
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	add_child(main)
	main.bench.report_root = ROOT
	for i: int in 2:
		await get_tree().physics_frame
	_hits = 0
	_capital_hits = 0
	var resolver := main.get_node("Combat/HitResolver") as HitResolver
	resolver.hit_resolved.connect(_on_hit)
	var label: String = "native"
	var result: ConsoleResult = DebugConsole.registry.execute("bench battle 100 %d warmup=0 seed=%d hull=ea_omega arrive=placed label=%s" % [SECONDS, BATTLE_SEED, label])[0]
	assert_true(result.ok, result.text())
	await wait_for_signal(main.bench.finished, 240.0, "the battle finishes")
	var summary: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROOT.path_join(label).path_join("summary.json")))
	var weapons: Dictionary = summary.get("weapons", {})
	var tier: Dictionary = weapons.get("tier", {})
	_tier_rows = float(tier.get("fighter_rows", 0.0)) + float(tier.get("capital_rows", 0.0))
	var out: Array = [_hits, _capital_hits, int(weapons.get("gun_shots", 0)), int(weapons.get("beam_hits", 0)),
			int(weapons.get("missile_launches", 0)), int(weapons.get("shots_downed", 0)), int(weapons.get("detonations", 0))]
	resolver.hit_resolved.disconnect(_on_hit)
	remove_child(main)
	main.queue_free()
	await get_tree().physics_frame
	return out


func _on_hit(info: HitInfo) -> void:
	_hits += 1
	var shooter := instance_from_id(info.shooter_id) as Node if is_instance_id_valid(info.shooter_id) else null
	if shooter is CapitalShip:
		_capital_hits += 1


func test_a_seeded_battle_lands_the_same_hits_within_ten_percent_of_the_recording() -> void:
	var native: Array = await _battle()
	var recorded: Variant = ParityFixture.rerecorded(FIXTURE, "battle_100_omegas_seed_4", native)
	assert_not_null(recorded, "the battle was recorded")
	if recorded == null:
		return
	var reference: Array = []
	for count: Variant in recorded:
		reference.append(int(count))
	var names: Array[String] = ["hits", "capitals' hits", "gun shots", "beam hits", "launches", "shots downed", "mines set off"]
	gut.p("battle 100, %d s, seed %d: recorded %s, now %s" % [SECONDS, BATTLE_SEED, reference, native])
	for count: int in reference:
		assert_gt(count, 0, "every kind of weapon did something: %s" % [reference])
	assert_gt(int(reference[1]), 20, "the capitals' weapons landed hits: %s" % [reference])
	assert_eq(_tier_rows, 0.0, "no ship flew as a tier row")
	for i: int in names.size():
		var a: int = reference[i]
		var b: int = native[i]
		if i == names.size() - 1 and not ParityFixture.exact():
			assert_gt(b, 0, "mines go off on this platform too: %s" % [native])
			continue
		assert_lte(absi(a - b), maxi(1, ceili(0.1 * maxi(a, b))), "%s within 10 %%: %d against %d" % [names[i], a, b])
