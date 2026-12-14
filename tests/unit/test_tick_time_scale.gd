extends GutTest
## One tick's sim time at any time scale: a fast sim raises the tick rate and the time scale together, so a tick stays
## 1/60 s of sim time, and every path that needs a tick's time or a second's ticks reads `SimClock`, never
## `1 / physics_ticks_per_second` (a real second's share). Each path gives the same at 1x and at 8x and more; a guard keeps
## new uses of the engine's rate and scale out of gameplay code.

## The files that may read `Engine.physics_ticks_per_second` or `Engine.time_scale`, and why.
const ALLOWED: Dictionary = {
	"res://src/autoload/sim_clock.gd": "the one place a tick's sim time and a sim second's ticks are worked out",
	"res://src/console/console_core_commands.gd": "the timescale command sets the scale",
	"res://src/autoload/debug_console.gd": "a readout of the scale",
	"res://src/game/hud_feed.gd": "a readout of the scale",
	"res://src/hud/focus_pull_view.gd": "a camera's focus pull in real time, slow motion or not",
	"res://src/perf/bench_runner.gd": "a wall-clock budget: real seconds the ticks take at full speed",
}
const NEEDLES: Array[String] = ["Engine.physics_ticks_per_second", "Engine.time_scale"]

var _rate: int = 60
var _scale: float = 1.0


func before_each() -> void:
	_rate = Engine.physics_ticks_per_second
	_scale = Engine.time_scale


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate
	Engine.time_scale = _scale


func _at(speed: float) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * speed)
	Engine.time_scale = speed


func test_a_tick_is_a_sixtieth_of_a_sim_second_at_any_fast_sim() -> void:
	for speed: float in [1.0, 8.0, 16.0, 32.0]:
		_at(speed)
		assert_almost_eq(SimClock.tick_s(), 1.0 / 60.0, 1e-9, "%dx" % roundi(speed))
		assert_eq(SimClock.ticks_per_second(), 60, "%dx" % roundi(speed))
	Engine.physics_ticks_per_second = 60
	Engine.time_scale = 0.25
	assert_almost_eq(SimClock.tick_s(), 1.0 / 240.0, 1e-9, "slow motion: a tick is a quarter of a sixtieth")
	assert_eq(SimClock.ticks_per_second(), 240)


func test_the_native_weapons_beats_keep_to_sim_time() -> void:
	_at(1.0)
	var at_1x: PackedInt32Array = StandinDirector.tick_intervals()
	assert_eq(at_1x[2], 60)
	for speed: float in [8.0, 16.0]:
		_at(speed)
		assert_eq(StandinDirector.tick_intervals(), at_1x, "%dx: the interceptors', beams' and far fire's beats" % roundi(speed))


func test_an_explosion_is_drawn_behind_by_a_ticks_sim_time() -> void:
	_at(1.0)
	var at_1x: float = ExplosionPool.drawn_behind_s(0.25)
	assert_almost_eq(at_1x, 0.75 / 60.0, 1e-9)
	_at(8.0)
	assert_almost_eq(ExplosionPool.drawn_behind_s(0.25), at_1x, 1e-9, "8x")


func test_the_drum_and_a_rotor_are_drawn_a_ticks_turn_behind_at_any_fast_sim() -> void:
	var station := Station.new()
	station.spinning = true
	station.spin = StationSpin.new(0.148)
	station.drum_angle = 1.0
	var rotor := CapitalRotor.new()
	rotor.spin_rad_s = 0.5
	rotor.angle = 2.0
	var at_1x: Array[float] = []
	for speed: float in [1.0, 8.0, 32.0]:
		_at(speed)
		var drawn: Array[float] = [station.visual_angle(0.0), station.visual_angle(0.5), rotor.visual_angle(0.0), rotor.visual_angle(0.5)]
		if at_1x.is_empty():
			at_1x = drawn
			assert_almost_eq(drawn[0], 1.0 - 0.148 / 60.0, 1e-6, "the drum at the last tick's angle")
			assert_almost_eq(drawn[2], 2.0 - 0.5 / 60.0, 1e-6, "the rotor at the last tick's angle")
		for i: int in drawn.size():
			assert_almost_eq(drawn[i], at_1x[i], 1e-6, "%dx: angle %d as at 1x" % [roundi(speed), i])
	station.free()
	rotor.free()


func test_no_new_gameplay_code_reads_the_engines_tick_rate_or_time_scale() -> void:
	var found: PackedStringArray = PackedStringArray()
	for path: String in _scripts_under("res://src"):
		if ALLOWED.has(path):
			continue
		var lines: PackedStringArray = FileAccess.get_file_as_string(path).split("\n")
		for i: int in lines.size():
			var code: String = lines[i].strip_edges()
			if code.begins_with("#"):
				continue
			for needle: String in NEEDLES:
				if code.contains(needle):
					found.append("%s:%d %s" % [path, i + 1, needle])
	assert_eq(found, PackedStringArray(), "a tick's sim time is SimClock.tick_s(), a sim second's ticks SimClock.ticks_per_second()")


func test_the_allowed_files_still_need_their_place() -> void:
	for path: String in ALLOWED:
		var text: String = FileAccess.get_file_as_string(path)
		assert_true(text.contains(NEEDLES[0]) or text.contains(NEEDLES[1]), "%s (%s) still reads the engine" % [path, ALLOWED[path]])


static func _scripts_under(dir: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for file: String in DirAccess.get_files_at(dir):
		if file.ends_with(".gd"):
			out.append(dir.path_join(file))
	for sub: String in DirAccess.get_directories_at(dir):
		out.append_array(_scripts_under(dir.path_join(sub)))
	return out
