extends BenchCase
## The benchmark harness on the real main scene: the `perf` provider, a short furball, transit, the paired probe,
## refused requests and the options. That the numbers are there and add up is checked, never what they are.


func test_the_perf_provider_shows_the_last_ticks_stages() -> void:
	for key: StringName in STAGE_KEYS:
		assert_true(DebugConsole.registry.read("perf." + String(key))["ok"], "perf.%s exists" % key)
	assert_false(bool(_read("perf.enabled")), "the probe is off unless asked")
	assert_true(_exec("perf on").ok)
	await _ticks(10)
	assert_true(bool(_read("perf.enabled")))
	assert_gt(int(_read("perf.tick_us")), 0, "a tick took time")
	assert_eq(int(_read("perf.ships")), 1, "free flight: the player alone")
	# The stages split the tick: every part of it is in exactly one stage or the named remainder.
	var parts: int = 0
	for key: String in ["ai_us", "flight_us", "targeting_us", "resolvers_us", "late_us", "physics_us", "other_us"]:
		var v: int = int(_read("perf." + key))
		assert_gte(v, 0, "perf.%s is not negative" % key)
		parts += v
	assert_eq(parts, int(_read("perf.tick_us")), "the stages add up to the tick")
	assert_true(ContactScan.timing, "the scan is timed while the probe is on")
	assert_true(_exec("perf off").ok)
	await _ticks(2)
	assert_false(bool(_read("perf.enabled")))
	assert_false(ContactScan.timing, "and costs nothing when it is off")


func test_a_short_furball_bench_writes_its_report() -> void:
	await _run("bench furball 12 1 warmup=0.5 seed=3 label=furball_test rebase_m=20")
	var s: Dictionary = _summary_of("furball_test")
	assert_eq(String(s.get("layout", "")), "furball")
	assert_eq(int(s.get("n", 0)), 12)
	assert_eq(int(s.get("seed", 0)), 3)
	assert_eq(int(s.get("ticks", 0)), 60, "one second of ticks measured")
	for key: String in ["tick", "physics", "ai", "scan", "targeting", "resolvers", "flight", "late", "other"]:
		var stage: Dictionary = (s.get("stages", {}) as Dictionary).get(key, {})
		assert_true(stage.has("median_us") and stage.has("p99_us"), "stage %s has its median and p99" % key)
	assert_gt(float(((s["stages"] as Dictionary)["tick"] as Dictionary)["median_us"]), 0.0)
	assert_gt(int((s.get("rebase", {}) as Dictionary).get("count", 0)), 0, "the player's cruise rebased the world")
	assert_true((s.get("verdict", {}) as Dictionary).has("pass"), "a budget verdict")
	assert_true((s.get("machine", {}) as Dictionary).has("cpu"), "the machine is recorded")
	assert_true((s.get("machine", {}) as Dictionary).has("godot"))
	assert_true(s.has("load_ms") and s.has("lag"), "load time and real time kept")
	assert_eq(int(s.get("ships_min", 0)), 13, "all twelve and the player stayed in play")
	assert_true(FileAccess.file_exists(ROOT.path_join("furball_test/summary.md")), "summary.md written")
	for key: String in ["hit", "ram"]:
		assert_true(((s["stages"] as Dictionary).get(key, {}) as Dictionary).has("mean_us"), "the resolvers split: %s" % key)
	assert_true(s.has("sync_timed_share"), "how often the body sync was timed")
	assert_true((s.get("rebase", {}) as Dictionary).has("tick_max_us"), "the worst tick that held a rebase")
	assert_true((s.get("machine", {}) as Dictionary).has("godot_binary"), "which Godot binary ran")
	assert_false(bool(s.get("n_includes_player", true)), "N counts the layout's ships, not the player")
	_assert_stages_are_consistent(main.perf_probe.series)
	assert_eq(main.ships.alive().size(), 12)
	for c: Combatant in main.ships.alive():
		assert_false(c.damageable.invulnerable, "%s is mortal once the run is over (M7-T59)" % c.display_name)
		assert_true(c.driver.brain is AiPilot, "%s flies an AiPilot" % c.display_name)
	assert_eq(main.world.auto_rebase_distance_m, 5000.0, "the rebase threshold is back")
	assert_false(bool(_read("perf.enabled")), "the probe is off again")


# Per tick, every stage timed inside another is no larger than it, and the stages split the tick.
func _assert_stages_are_consistent(series: Array[PackedInt64Array]) -> void:
	var ticks: int = series[PerfProbe.Field.TICK].size()
	assert_gt(ticks, 0, "ticks were recorded")
	var broken := PackedStringArray()
	for i: int in ticks:
		var v: Callable = func(field: int) -> int: return series[field][i]
		if v.call(PerfProbe.Field.STAGES_ON) != 1:
			continue
		if v.call(PerfProbe.Field.SCAN) > v.call(PerfProbe.Field.AI):
			broken.append("tick %d: scan %d over ai %d" % [i, v.call(PerfProbe.Field.SCAN), v.call(PerfProbe.Field.AI)])
		if v.call(PerfProbe.Field.THINK) > v.call(PerfProbe.Field.AI):
			broken.append("tick %d: think %d over ai %d" % [i, v.call(PerfProbe.Field.THINK), v.call(PerfProbe.Field.AI)])
		if v.call(PerfProbe.Field.SCAN) > v.call(PerfProbe.Field.THINK):
			broken.append("tick %d: scan %d over think %d" % [i, v.call(PerfProbe.Field.SCAN), v.call(PerfProbe.Field.THINK)])
		if v.call(PerfProbe.Field.HIT) + v.call(PerfProbe.Field.RAM) > v.call(PerfProbe.Field.RESOLVERS):
			broken.append("tick %d: hit %d + ram %d over resolvers %d" % [i, v.call(PerfProbe.Field.HIT), v.call(PerfProbe.Field.RAM),
					v.call(PerfProbe.Field.RESOLVERS)])
		if v.call(PerfProbe.Field.SYNC) > v.call(PerfProbe.Field.PHYSICS):
			broken.append("tick %d: sync over physics" % i)
		if v.call(PerfProbe.Field.REBASE) > v.call(PerfProbe.Field.FLIGHT) + v.call(PerfProbe.Field.LATE):
			broken.append("tick %d: rebase %d over flight + late" % [i, v.call(PerfProbe.Field.REBASE)])
		var parts: int = 0
		for f: int in [PerfProbe.Field.AI, PerfProbe.Field.FLIGHT, PerfProbe.Field.TARGETING, PerfProbe.Field.RESOLVERS,
				PerfProbe.Field.LATE, PerfProbe.Field.PHYSICS, PerfProbe.Field.OTHER]:
			parts += v.call(f)
		if parts != v.call(PerfProbe.Field.TICK):
			broken.append("tick %d: stages %d, tick %d" % [i, parts, v.call(PerfProbe.Field.TICK)])
	assert_eq(broken.size(), 0, "stages nest inside the stage that contains them: %s" % "; ".join(broken.slice(0, 6)))
	# Every driver hosted in the native brain host (M4-T35): its perception runs inside the native think, counted in
	# `think`, and no GDScript contact scan is built in the measured ticks, so `scan` reads 0.
	assert_gt(PerfStats.max_value(_floats(series[PerfProbe.Field.THINK])), 0.0, "the hosted drivers' think was timed")
	assert_gt(PerfStats.max_value(_floats(series[PerfProbe.Field.THINK])), 0.0, "the drivers were timed")


static func _floats(values: PackedInt64Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for x: int in values:
		out.append(float(x))
	return out


func test_transit_flies_wings_of_four_with_the_sides_neutral() -> void:
	assert_true(_exec("bench transit 8 1 warmup=0.2 label=transit_test").ok)
	await _ticks(2)
	assert_eq(Factions.relation(Factions.EARTH_ALLIANCE, Factions.RAIDERS), Factions.Relation.NEUTRAL, "no fight in transit")
	for wing_name: String in ["TRANSIT 1", "TRANSIT 2"]:
		var wing: Wing = main.wings.wing_named(wing_name)
		assert_not_null(wing, "%s formed" % wing_name)
		if wing != null:
			assert_not_null(wing.leader)
			assert_eq(wing.members().size(), 3, "%s: a leader and three wingmen" % wing_name)
	await wait_for_signal(main.bench.finished, 60.0, "the bench finishes")
	assert_eq(Factions.relation(Factions.EARTH_ALLIANCE, Factions.RAIDERS), Factions.Relation.HOSTILE, "the sides are restored")
	assert_eq(int(_summary_of("transit_test").get("n", 0)), 8)


func test_paired_probe_blocks_report_the_probes_own_cost() -> void:
	await _run("bench spread 12 2 warmup=0.2 label=paired_test probe=paired")
	var probe: Dictionary = _summary_of("paired_test").get("probe_cost", {})
	assert_true(probe.has("paired_us"), "the stage timers' cost against the same ticks without them")
	assert_gt(int(probe.get("on_blocks", 0)), 1)
	assert_eq(int(probe.get("on_blocks", 0)), int(probe.get("off_blocks", 0)) + 1, "on, off, ..., on")


func test_bad_requests_are_refused() -> void:
	assert_false(_exec("bench parade 10").ok, "an unknown layout")
	assert_false(_exec("bench furball 10 1 colour=red").ok, "an unknown option")
	assert_true(_exec("bench furball 4 1 warmup=0 label=twice_test").ok)
	assert_false(_exec("bench furball 4 1").ok, "one bench at a time")
	await wait_for_signal(main.bench.finished, 60.0, "the bench finishes")


func test_options_are_read_from_key_value_words() -> void:
	var o: Dictionary = BenchRunner.parse_options(PackedStringArray(["12", "warmup=2", "seed=4", "label=a/b", "probe=paired",
			"rebase_m=90", "sleep=keep"]))
	assert_true(o["ok"], String(o.get("error", "")))
	assert_eq(float(o["seconds"]), 12.0)
	assert_eq(float(o["warmup"]), 2.0)
	assert_eq(int(o["seed"]), 4)
	assert_eq(String(o["label"]), "a/b")
	assert_true(bool(o["paired"]))
	assert_eq(float(o["rebase_m"]), 90.0)
	assert_true(bool(o["keep_sleep"]), "sleep=keep leaves the engine's frame sleep alone")
	assert_false(bool(BenchRunner.parse_options(PackedStringArray())["keep_sleep"]))
	assert_false(bool(BenchRunner.parse_options(PackedStringArray(["sleep=forever"]))["ok"]))
	var defaults: Dictionary = BenchRunner.parse_options(PackedStringArray())
	assert_eq(float(defaults["seconds"]), BenchRunner.DEFAULT_SECONDS)
	assert_eq(float(defaults["warmup"]), BenchRunner.DEFAULT_WARMUP_S)
	assert_eq(float(defaults["rebase_m"]), BenchRunner.REBASE_THRESHOLD_M)
	assert_false(bool(BenchRunner.parse_options(PackedStringArray(["seed=x"]))["ok"]))
	assert_false(bool(BenchRunner.parse_options(PackedStringArray(["0"]))["ok"]), "no zero-length window")


func test_the_capital_share_is_an_option_from_0_to_1() -> void:
	assert_eq(float(BenchRunner.parse_options(PackedStringArray())["capitals"]), -1.0, "the mix's share by default")
	var o: Dictionary = BenchRunner.parse_options(PackedStringArray(["capitals=0.2"]))
	assert_true(o["ok"], String(o.get("error", "")))
	assert_eq(float(o["capitals"]), 0.2)
	assert_false(bool(BenchRunner.parse_options(PackedStringArray(["capitals=1.5"]))["ok"]))
	assert_false(bool(BenchRunner.parse_options(PackedStringArray(["capitals=x"]))["ok"]))


func test_the_frame_boost_is_an_option_in_m_per_s() -> void:
	assert_eq(float(BenchRunner.parse_options(PackedStringArray())["boost"]), 0.0, "riding the anchor by default")
	var o: Dictionary = BenchRunner.parse_options(PackedStringArray(["boost=50"]))
	assert_true(o["ok"], String(o.get("error", "")))
	assert_eq(float(o["boost"]), 50.0)
	assert_false(bool(BenchRunner.parse_options(PackedStringArray(["boost=-1"]))["ok"]))
	assert_false(bool(BenchRunner.parse_options(PackedStringArray(["boost=x"]))["ok"]))
