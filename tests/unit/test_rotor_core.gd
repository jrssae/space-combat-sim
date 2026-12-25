extends GutTest
## The guard on the capitals' turning pieces: the kernel holds no way to the engine, and no script works out a piece's tick.

const SimCoreTest = preload("res://tests/unit/test_sim_core.gd")

## The capitals' turning pieces: one turn a drum, near the player and in the tier.
const ROTORS_FILE: String = "res://native/src/rotors.rs"
const ROTORS_SHELL_FILE: String = "res://native/src/rotor_rows.rs"
const ROTORS_USE_ALLOWED: Array[String] = ["use std::", "use godot::builtin::{Basis, Vector3};", "use crate::row_commands::IdMap;",
		"use crate::rows::FarPart;", "use crate::v3::"]
## What would work out a turning piece's tick in GDScript, in the files that place or drive one.
const ROTOR_SCRIPTS: Array[String] = ["res://src/capital/capital_rotor.gd", "res://src/capital/capital_gun_pair.gd",
		"res://src/capital/capital_posed_part.gd",
		"res://src/capital/capital_rotor_rows.gd", "res://src/capital/capital_ship.gd", "res://src/capital/capital_flight.gd",
		"res://src/ai/tier_parking.gd", "res://src/rendering/far_hull_look.gd"]
const ROTOR_TICK_PATTERNS: Array[String] = ["spin_rad_s\\s*\\*\\s*_?delta", "\\bangle\\s*(\\+=|=\\s*(fposmod|wrapf|angle\\b))",
		"\\bstep_rotors\\b", "\\b(rotor|pair|housing)\\.step\\(", "\\bfunc step\\(", "\\bfunc _?(near_player|hull_ahead)\\b"]


func test_the_turning_pieces_are_turned_by_the_core_alone() -> void:
	var violations: PackedStringArray = SimCoreTest._engine_free_violations(ROTORS_FILE, SimCoreTest.KERNEL_FORBIDDEN, ROTORS_USE_ALLOWED)
	assert_eq(violations.size(), 0, "no engine type, call, crate path or stray import in the rotors: %s" % violations)
	assert_true(FileAccess.get_file_as_string(ROTORS_SHELL_FILE).contains("use crate::rotors::"), "the shell reads the rotors")
	var patterns: Array[RegEx] = []
	for text: String in ROTOR_TICK_PATTERNS:
		patterns.append(RegEx.create_from_string(text))
	# The guard must catch what it guards against: the lines the turn was worked out in before the core had it.
	for bad: String in ["angle = fposmod(angle + spin_rad_s * delta, TAU)", "rotor.angle += 0.1", "ship.step_rotors(delta)",
			"rotor.step(delta)", "func step(delta: float) -> void:", "func _hull_ahead(delta: float) -> Transform3D:"]:
		assert_true(_first_match(bad, patterns), "the guard catches %s" % bad)
	for good: String in ["angle = turn", "rotors[i].angle = turns[i]", "return fposmod(angle + spin_rad_s * seconds, TAU)"]:
		assert_false(_first_match(good, patterns), "the guard lets %s pass" % good)
	var found := PackedStringArray()
	for path: String in ROTOR_SCRIPTS:
		var lines: PackedStringArray = FileAccess.get_file_as_string(path).split("\n")
		assert_gt(lines.size(), 20, "%s is there" % path)
		for i: int in lines.size():
			if not lines[i].strip_edges().begins_with("#") and _first_match(lines[i], patterns):
				found.append("%s:%d: %s" % [path.get_file(), i + 1, lines[i].strip_edges()])
	assert_eq(found.size(), 0, "a turning piece's tick worked out in GDScript: %s" % found)


static func _first_match(line: String, patterns: Array[RegEx]) -> bool:
	return patterns.any(func(pattern: RegEx) -> bool: return pattern.search(line) != null)
