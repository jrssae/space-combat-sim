extends GutTest
## Every native source file is either held to the kernels' engine-free rules by a guard or declared an engine shell here,
## with the reason it holds engine types. A new `.rs` file that is neither fails, so a kernel cannot be added outside the
## guard by forgetting to list it. The guard's own file lists are read from `test_sim_core`, so they live in one place.
## Rust test modules (`tests.rs`, and a `tests/` folder its parent declares with `#[cfg(test)]`; see `NativeSources`) are exempt: they may check against std.

const SimCoreTest = preload("res://tests/unit/test_sim_core.gd")
const NATIVE_DIR: String = "res://native/src"
## Kernels guarded by their own test file, not `test_sim_core`: the path and the test that reads it.
const GUARDED_ELSEWHERE: Dictionary[String, String] = {
	"res://native/src/sweep_cells.rs": "res://tests/unit/test_sweep_cells.gd",
	"res://native/src/ram_sweep.rs": "res://tests/unit/test_ram_sweep_native.gd",
	"res://native/src/stealth.rs": "res://tests/unit/test_stealth_rows.gd",
	"res://native/src/radar_outline.rs": "res://tests/unit/test_radar_plot.gd",
	"res://native/src/rotors.rs": "res://tests/unit/test_rotor_core.gd",
	"res://native/src/vortex_walls.rs": "res://tests/unit/test_vortex_wall_core.gd",
}
## The engine shells: files that hold engine types by design, each with the reason.
const SHELLS: Dictionary[String, String] = {
	"res://native/src/beam_rows.rs": "the ScsBeamRows class",
	"res://native/src/blast_batch.rs": "the ScsBlastBatch class",
	"res://native/src/bolt_sync.rs": "the ScsBoltSync class",
	"res://native/src/cannons.rs": "the ScsCannons class",
	"res://native/src/capital_far_rows.rs": "the far rounds' part of the ScsCapitalGuns class",
	"res://native/src/capital_gun_rows.rs": "the ScsCapitalGuns class",
	"res://native/src/capital_gun_uneven_rows.rs": "the uneven fire's and the turns' part of the ScsCapitalGuns class",
	"res://native/src/capital_tube_rows.rs": "the launchers' tubes' and magazines' part of the ScsCapitalGuns class",
	"res://native/src/contact_field.rs": "the ScsContactField class",
	"res://native/src/damage_rows.rs": "the ScsDamageStore class",
	"res://native/src/dock_rows.rs": "the ScsDockRows class",
	"res://native/src/dock_watch.rs": "what the ScsDockRows class sees round it",
	"res://native/src/ephemeris_binding.rs": "the ScsEphemeris class",
	"res://native/src/flight_step.rs": "the ScsFlightStep class: applies forces through the physics server",
	"res://native/src/hit_sweep.rs": "the ScsHitSweep class",
	"res://native/src/landing_batch.rs": "the batches' answers to GDScript: packed columns and calls into the damage store",
	"res://native/src/lane_run_rows.rs": "the ScsLaneRun class",
	"res://native/src/missile_racks.rs": "the fighters' missile racks' part of the ScsCapitalGuns class",
	"res://native/src/mine_rows.rs": "the ScsMineRows class",
	"res://native/src/native_probe.rs": "the ScsNativeProbe class",
	"res://native/src/source_hash.rs": "no engine type, but reads files: the hash of the sources, shared with build.rs",
	"res://native/src/metal_shaders.rs": "macOS only: calls the Objective-C runtime before the renderer starts",
	"res://native/src/pilot_kernels.rs": "the ScsPilotKernels class",
	"res://native/src/prey_rows.rs": "ScsSimCore methods",
	"res://native/src/process_exit.rs": "the ScsProcessExit class",
	"res://native/src/radar_plot.rs": "the ScsRadarPlot class",
	"res://native/src/radar_hull.rs": "the ScsRadarHull class",
	"res://native/src/ram_contacts.rs": "the ScsRamTracker class: reads Jolt's contacts",
	"res://native/src/ram_phase.rs": "the ScsRamPhase class",
	"res://native/src/ram_sweep_rows.rs": "the ScsRamSweep class",
	"res://native/src/rock_stream.rs": "the ScsRockStream class",
	"res://native/src/static_rows.rs": "the ScsStaticRows class",
	"res://native/src/gun_house_rows.rs": "the turning housings' part of the ScsCapitalGuns class",
	"res://native/src/turret_fold_rows.rs": "the folding turrets' part of the ScsCapitalGuns class",
	"res://native/src/weapon_maths.rs": "the ScsWeaponMaths class",
	"res://native/src/sim_core.rs": "the ScsSimCore class: the row store, filled from the engine at the sync points",
	"res://native/src/sim_core/events.rs": "ScsSimCore methods",
	"res://native/src/sim_core/fights.rs": "ScsSimCore methods",
	"res://native/src/sim_core/hits.rs": "ScsSimCore methods",
	"res://native/src/sim_core/members.rs": "ScsSimCore methods",
	"res://native/src/sim_core/names.rs": "ScsSimCore methods",
	"res://native/src/sim_core/reads.rs": "ScsSimCore methods",
	"res://native/src/sim_core/stealth.rs": "ScsSimCore methods",
	"res://native/src/sim_core/sync_points.rs": "ScsSimCore methods",
	"res://native/src/sim_core/views.rs": "ScsSimCore methods",
	"res://native/src/blast_rows.rs": "ScsSimCore methods",
	"res://native/src/bolt_rows.rs": "ScsSimCore methods",
	"res://native/src/capital_brain_rows.rs": "ScsSimCore methods",
	"res://native/src/frame_rows.rs": "ScsSimCore methods",
	"res://native/src/row_commands.rs": "ScsSimCore methods",
	"res://native/src/surface_rows.rs": "ScsSimCore methods",
	"res://native/src/tier_draw_rows.rs": "ScsSimCore methods",
	"res://native/src/rotor_rows.rs": "ScsSimCore methods",
	"res://native/src/tier_rows.rs": "ScsSimCore methods",
	"res://native/src/vortex_wall_rows.rs": "the ScsVortexWalls class",
	"res://native/src/voice_rows.rs": "ScsSimCore methods",
	"res://native/src/turret_rows.rs": "ScsSimCore methods",
	"res://native/src/turret_rows/digest.rs": "ScsSimCore methods",
	"res://native/src/turret_rows/friends.rs": "ScsSimCore methods",
	"res://native/src/turret_rows/interceptors.rs": "ScsSimCore methods",
	"res://native/src/turret_rows/rig_api.rs": "ScsSimCore methods",
	"res://native/src/turret_rows/ship_orders.rs": "ScsSimCore methods",
	"res://native/src/brain.rs": "the ScsBrains class: the brain host",
	"res://native/src/brain/describe.rs": "ScsBrains methods",
	"res://native/src/brain/hosted.rs": "ScsBrains methods",
	"res://native/src/brain/job.rs": "ScsBrains methods",
	"res://native/src/brain/parity.rs": "ScsBrains methods",
	"res://native/src/brain/slots.rs": "ScsBrains methods",
	"res://native/src/wreckage.rs": "ScsBrains methods: reads where the wrecks' bodies are",
	"res://native/src/gate_rows.rs": "ScsSimCore methods: reads where the jumpgates' bodies are",
	"res://native/src/lib.rs": "the gdextension entry: registers the classes",
	"res://native/src/constants.rs": "the GDScript twin table ScsSimCore.constants() hands out; names every module",
	"res://native/src/maths_golden.rs": "test build only (#[cfg(test)] in lib.rs): the maths' recorded bits",
}


# Every native source file but the Rust tests.
static func _walked() -> PackedStringArray:
	return NativeSources.code_files(NATIVE_DIR)


# Every file a kernel guard holds to the engine-free rules.
static func _guarded() -> PackedStringArray:
	var found := PackedStringArray([SimCoreTest.KERNEL_FILE, SimCoreTest.ROWS_FILE, SimCoreTest.BOLT_KERNEL_FILE,
			SimCoreTest.THREADS_FILE, SimCoreTest.GRID_KERNEL_FILE, SimCoreTest.INTERCEPT_KERNEL_FILE,
			SimCoreTest.CAPITAL_INTERCEPT_FILE, SimCoreTest.BLAST_KERNEL_FILE,
			SimCoreTest.CAPITAL_GUN_KERNEL_FILE,
			SimCoreTest.CAPITAL_FAR_FIRE_FILE, SimCoreTest.CAPITAL_FAR_PULSES_FILE, SimCoreTest.CROSSING_KERNEL_FILE, SimCoreTest.LOCKED_AHEAD_FILE, SimCoreTest.PILOTED_FILE, SimCoreTest.RAIN_FILE,
			SimCoreTest.ON_TRIGGER_FILE, SimCoreTest.FIGHTS_FILE, SimCoreTest.FRIEND_LANE_FILE, SimCoreTest.GUN_FRIENDS_FILE,
			SimCoreTest.ROUND_PACE_FILE, SimCoreTest.GUN_SPEC_FILE,
			SimCoreTest.VOICE_KERNEL_FILE, SimCoreTest.RAM_TRACKER_FILE, SimCoreTest.SURFACE_KERNEL_FILE,
			SimCoreTest.SOLID_POINT_FILE,
			SimCoreTest.WEAPON_KERNEL_FILE, SimCoreTest.BRAIN_STEP_FILE, SimCoreTest.TIER_FILE, SimCoreTest.TIER_FIRE_FILE, SimCoreTest.TIER_DRAW_FILE,
			SimCoreTest.EPHEMERIS_FILE, SimCoreTest.GRAVITY_FILE, SimCoreTest.FRAME_FILE, SimCoreTest.RADAR_KERNEL_FILE,
			SimCoreTest.LANE_RUN_FILE, SimCoreTest.STATION_TARGET_FILE, SimCoreTest.RELATIONS_FILE, SimCoreTest.CAPITAL_TARGETS_FILE])
	for list: Array[String] in [SimCoreTest.KERNEL_CHILD_FILES, SimCoreTest.BRAIN_FILES, SimCoreTest.TURRET_KERNEL_FILES,
			SimCoreTest.DAMAGE_KERNEL_FILES, SimCoreTest.MINE_KERNEL_FILES, SimCoreTest.SURFACE_PART_FILES, SimCoreTest.CAPITAL_BRAIN_FILES, SimCoreTest.BEAM_KERNEL_FILES,
			SimCoreTest.CAPITAL_GUN_ARC_FILES, SimCoreTest.LAUNCHER_FILES, SimCoreTest.DOCK_KERNEL_FILES]:
		found.append_array(PackedStringArray(list))
	found.append_array(PackedStringArray(GUARDED_ELSEWHERE.keys()))
	return found


func test_every_native_file_is_a_guarded_kernel_or_a_declared_shell() -> void:
	var walked: PackedStringArray = _walked()
	assert_gt(walked.size(), 100, "the walk found the native sources (%d)" % walked.size())
	var guarded: PackedStringArray = _guarded()
	for path: String in walked:
		var listed: bool = guarded.has(path) or SHELLS.has(path)
		assert_true(listed, "%s is in neither a kernel guard nor SHELLS: add it to a kernel guard or to SHELLS" % path)
		assert_false(guarded.has(path) and SHELLS.has(path), "%s is both a guarded kernel and a shell" % path)


func test_no_list_names_a_missing_file() -> void:
	var walked: PackedStringArray = _walked()
	for path: String in _guarded():
		assert_true(walked.has(path), "the kernel guard lists %s, which is not a native source (renamed or removed?)" % path)
	for path: String in SHELLS:
		assert_true(walked.has(path), "SHELLS lists %s, which is not a native source (renamed or removed?)" % path)
		assert_ne(SHELLS[path].strip_edges(), "", "%s has a reason" % path)


func test_the_kernels_guarded_elsewhere_are_checked_there() -> void:
	for path: String in GUARDED_ELSEWHERE:
		var source: String = FileAccess.get_file_as_string(GUARDED_ELSEWHERE[path])
		assert_true(source.contains(path), "%s names %s" % [GUARDED_ELSEWHERE[path].get_file(), path])
		assert_true(source.contains("_engine_free_violations"), "%s runs the engine-free check" % GUARDED_ELSEWHERE[path].get_file())


func test_only_declared_test_modules_are_exempt() -> void:
	assert_true(NativeSources.is_test_only("res://native/src/kernels/tests.rs"), "tests.rs is a test module")
	assert_true(NativeSources.is_test_only("res://native/src/brain_behaviours/tests/wing.rs"), "a tests/ folder its parent declares under cfg(test)")
	assert_false(NativeSources.is_test_only("res://native/src/brain_behaviours.rs"), "the behaviours' code is code")
	assert_false(NativeSources.is_test_only("res://native/src/brain_behaviours/retreat.rs"), "a sibling of tests/ is code")
