extends GutTest
## The jump vortices' walls in the core: ships' ways and the walls as plain numbers in, who crossed one out.

const SimCoreTest = preload("res://tests/unit/test_sim_core.gd")
const KERNEL_FILE: String = "res://native/src/vortex_walls.rs"
const KERNEL_USE_ALLOWED: Array[String] = ["use std::", "use godot::builtin::{Basis, Vector3};", "use crate::rows::", "use crate::v3::"]


func test_the_vortex_wall_kernel_holds_no_engine_type() -> void:
	var violations: PackedStringArray = SimCoreTest._engine_free_violations(KERNEL_FILE, SimCoreTest.KERNEL_FORBIDDEN, KERNEL_USE_ALLOWED)
	assert_eq(violations.size(), 0, "no engine type, call, crate path or stray import in the vortex walls: %s" % violations)
	assert_true(FileAccess.get_file_as_string("res://native/src/vortex_wall_rows.rs").contains("use crate::vortex_walls::"), "its shell reads it")
