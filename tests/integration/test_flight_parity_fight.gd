extends GutTest
## The native flight step's seeded fight (M4-T10; `bench furball 25 <s> seed=1` on the combat sandbox, then the `ai`, `combat`
## and `flight` providers) must repeat its recording bit for bit on the threaded step. Each fight runs in its own process (this
## Godot launched again, headless), because a second fight in one process is never the same fight: the absolute sim clock, the
## pooled nodes and the statics differ from the first.
##
## `tests/fixtures/parity/flight_parity_fight.json` (`ParityFixture`) holds the native recordings:
## - `native_10s`, `native_30s`: the batch's console lines on the delayed step (the threaded step's bit-for-bit reference),
##   which the threaded fight must print exactly. In the Windows mode (M9-T05) the delayed fights are flown live instead.
## Q16's GDScript fight (`gdscript_*`, M4-T37) is gone with the GDScript flight path and the single-thread step: its entries
## and the hits, mix and twin-distance comparisons against it were removed on Godot 4.8 (the parity README).

const SHIPS: int = 25
const TWIN_AT_S: int = 10
const FIGHT_S: int = 30
## The bench warms up 5 s before measuring, so a measured window of this many seconds ends 10 s into the fight.
const TWIN_MEASURE_S: int = TWIN_AT_S - 5
const FIGHT_MEASURE_S: int = FIGHT_S - 5
const LABEL_ROOT: String = "test_flight_parity"
const FIXTURE: String = "flight_parity_fight"
## The console lines a fight is held to.
const KEPT: Array[String] = ["flight.positions", "combat.hits", "ai.by_behaviour", "ai.ships", "ram.events"]


# A slow file (M4-T36, Q58): runs with GUT_SLOW=1 (the full run and CI), skipped in focused runs.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


# Runs one seeded fight in a fresh process and returns the console's lines by key (`ai.ships`, `combat.hits`, ...).
func _fight(settings: String, measure_s: int, label: String) -> Dictionary:
	var script: String = "%s; scenario combat_sandbox; wait 30; bench furball %d %d seed=1 label=%s/%s; state ai; state combat; state ram; state flight; quit" % [
			settings, SHIPS, measure_s, LABEL_ROOT, label]
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"), "--", "--console-strict",
			"--console-exec=" + script])
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), args, output, true)
	var text: String = "\n".join(output)
	var lines: Dictionary = {}
	for line: String in text.split("\n"):
		var m: RegExMatch = _LINE.search(line.trim_suffix("\r"))
		if m != null:
			lines[m.get_string(1)] = m.get_string(2)
	assert_eq(code, 0, "%s: the fight's process exits cleanly (%s)" % [label, text.right(600) if code != 0 else "ok"])
	assert_true(lines.has("combat.hits"), "%s: the fight printed its state" % label)
	return lines


static var _LINE: RegEx = RegEx.create_from_string("^\\[console\\] (\\w+\\.\\w+) = (.*)$")


# `flight.positions`: name and World position per ship.
static func _positions(lines: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var text: String = str(lines.get("flight.positions", "[]")).trim_prefix("[").trim_suffix("]")
	for item: String in text.split(", ", false):
		var parts: PackedStringArray = item.rsplit(" ", true, 3)
		if parts.size() == 4:
			out[parts[0]] = Vector3(float(parts[1]), float(parts[2]), float(parts[3]))
	return out


func test_the_seeded_fight_matches_its_native_recordings() -> void:
	var case: String = "furball_%d_seed_1" % SHIPS
	if ParityFixture.recording():  # the delayed step's lines are the threaded fight's reference (M7-T16 re-recorded them)
		ParityFixture.rerecorded(FIXTURE, case, _kept(await _fight_async(_DELAYED, TWIN_MEASURE_S, "delayed_10s")), "native_10s")
		ParityFixture.rerecorded(FIXTURE, case, _kept(await _fight_async(_DELAYED, FIGHT_MEASURE_S, "delayed_30s")), "native_30s")
	var recorded: Variant = ParityFixture.stored(FIXTURE, case)
	assert_not_null(recorded, "the native fights were recorded")
	if recorded == null:
		return
	var on_10: Dictionary = await _fight_async(_THREADED, TWIN_MEASURE_S, "on_10s")
	var on_30: Dictionary = await _fight_async(_THREADED, FIGHT_MEASURE_S, "on_30s")
	assert_eq(on_10.get("flight.path"), "native", "the batch flew the fight")
	assert_eq(on_10.get("flight.stepped"), str(SHIPS), "every ship in the batch")
	if ParityFixture.exact():
		assert_eq(ParityFixture.encode(_kept(on_10)), recorded["native_10s"], "the threaded fight's 10 s are the recorded ones")
		assert_eq(ParityFixture.encode(_kept(on_30)), recorded["native_30s"], "and its 30 s")
	else:
		# Windows mode (M9-T05): Jolt's bits are Linux's only on Linux, so the delayed step's fights are flown here.
		var delayed_10: Dictionary = await _fight_async(_DELAYED, TWIN_MEASURE_S, "delayed_10s")
		var delayed_30: Dictionary = await _fight_async(_DELAYED, FIGHT_MEASURE_S, "delayed_30s")
		assert_eq(_kept(on_10), _kept(delayed_10), "Windows mode: the threaded fight's 10 s are the delayed step's")
		assert_eq(_kept(on_30), _kept(delayed_30), "Windows mode: and its 30 s")
	assert_eq(_positions(on_10).size(), SHIPS, "every ship printed its position")


# Friendly fire off: the recordings were made with it off (M7-T47 made it the default).
const _THREADED: String = "set settings.friendly_fire off; set settings.sim_step threaded"
const _DELAYED: String = "set settings.friendly_fire off; set settings.sim_step delayed"


# The lines a fight is held to, as recorded.
static func _kept(lines: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in KEPT:
		out[key] = str(lines.get(key, ""))
	return out


# `native_*` were taken from the delayed step; M7-T16 re-recorded them for the raider's new hull and Godot 4.8 again (README).


# `OS.execute` blocks this process; one idle frame first keeps the runner's output in order.
func _fight_async(settings: String, measure_s: int, label: String) -> Dictionary:
	await get_tree().process_frame
	return _fight(settings, measure_s, label)
