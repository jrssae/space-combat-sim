extends GutTest
## What is seen of a jump point from a hit to its burst (`VortexRuin`, `VortexTiming.ruin`): the walls tear until the collapse, at a round
## point and a gate's oval, the funnel at its full size; then it bursts in place of the closing flash. It changes no rule of the opening, and leaves
## nothing behind.

const TICK: float = 1.0 / 60.0
const FUSE_S: float = 2.0


func _open(own_point: bool = true, fit: VortexFit = VortexFit.new(150.0, 400.0)) -> JumpVortex:
	var vortex: JumpVortex = JumpVortex.create({}, own_point, false)
	add_child_autofree(vortex)
	vortex.set_physics_process(false)
	vortex.open_at(Transform3D.IDENTITY, fit, JumpVortex.Direction.DEPARTURE, 30.0)
	vortex.set_physics_process(false)
	vortex.advance(5.0)
	return vortex


func _hit(vortex: JumpVortex) -> void:
	vortex.timing.doom(vortex.age_s, FUSE_S)
	vortex.ruin.strike(BallPath.new(vortex.fit, Vector3(3000.0, 900.0, -2000.0)))


func _on(vortex: JumpVortex, seconds: float) -> void:
	vortex.advance(seconds)
	vortex.update_visuals_for(Vector3(0.0, 0.0, -900.0), 0.0)


func _wound(vortex: JumpVortex) -> Vector4:
	var raw: Variant = vortex.funnel.get_instance_shader_parameter(VortexRuin.WOUND)
	return raw if raw is Vector4 else Vector4.ZERO


func test_the_ruin_runs_from_the_hit_to_the_collapse_and_through_the_burst() -> void:
	var timing := VortexTiming.new(30.0)
	assert_eq(timing.ruin(6.0), 0.0, "nothing hit it")
	timing.doom(6.0, FUSE_S)
	assert_eq(timing.ruin(5.0), 0.0)
	assert_eq(timing.ruin(6.0), 0.0)
	assert_almost_eq(timing.ruin(6.2), 0.1, 1.0e-4, "seen at once")
	assert_almost_eq(timing.ruin(7.0), 0.5, 1.0e-4)
	assert_lt(timing.ruin(8.0), 1.0, "not over before the collapse itself")
	timing.collapse_now(8.0)
	assert_almost_eq(timing.ruin(8.0), 1.0, 1.0e-4)
	assert_almost_eq(timing.ruin(8.0 + 0.5 * VortexTiming.BURST_S), 1.5, 1.0e-3)
	assert_eq(timing.ruin(8.0 + VortexTiming.BURST_S + 0.01), 0.0)
	assert_between(VortexTiming.BURST_S, 0.8, VortexTiming.END_FLASH_S, "it is over with the opening")
	timing.reset(4.0)
	assert_eq(timing.ruin(7.0), 0.0, "a new opening is whole")


func test_an_opening_that_collapses_or_closes_unhit_shows_none_of_it() -> void:
	for collapses: bool in [true, false]:
		var vortex: JumpVortex = _open()
		if collapses:
			vortex.collapse(JumpCapability.DESTROYED)
		else:
			vortex.close()
		while vortex.is_active():
			_on(vortex, 0.1)
			assert_eq(_wound(vortex), Vector4.ZERO)
			assert_null(vortex.ruin.blast)
			assert_eq(vortex.flash_quad.visible, vortex.timing.flash(vortex.age_s) > 0.0, "its own closing flash")


func test_the_walls_tear_at_full_size_then_burst_and_leave_nothing() -> void:
	for own_point: bool in [true, false]:
		var fit := VortexFit.new(150.0, 400.0) if own_point else VortexFit.new(754.0, 1200.0, 0.0, 1198.0)
		var vortex: JumpVortex = _open(own_point, fit)
		_on(vortex, TICK)
		var children: int = vortex.get_child_count()
		_hit(vortex)
		_on(vortex, TICK)
		var blast: MeshInstance3D = vortex.ruin.blast
		assert_not_null(blast, "from the first tick after the hit")
		if blast == null:
			return
		var full := Vector3(fit.mouth_half_width_m, fit.mouth_radius_m, fit.depth_m)
		assert_eq(blast.scale, full, "an oval at a gate")
		var size: Vector3 = vortex.funnel.scale
		var last: float = 0.0
		for k: int in 19:
			_on(vortex, 0.1)
			var wound: Vector4 = _wound(vortex)
			assert_gt(wound.x, last, "it goes on the whole time")
			last = wound.x
			assert_eq(blast.get_instance_shader_parameter(VortexRuin.WOUND), wound, "blast and walls agree")
			assert_eq(vortex.funnel.scale, size, "it does not draw in")
			assert_true(blast.visible and vortex.funnel.visible)
			assert_gt(vortex.emitter.energy, 0.0)
		assert_gt(last, 0.9)
		var hit := Vector2(_wound(vortex).y, _wound(vortex).z)
		assert_almost_eq(hit.length(), BallPath.OFF_AXIS, 1.0e-3, "from where the ball came in")
		vortex.collapse(JumpCapability.SHOT)
		_on(vortex, TICK)
		var peak: float = vortex.emitter.energy
		assert_gt(peak, 15.0, "the light peaks at the burst")
		last = 1.0
		for k: int in 9:
			assert_gt(_wound(vortex).x, last, "it flies on")
			last = _wound(vortex).x
			assert_true(blast.visible and vortex.funnel.visible)
			assert_eq(vortex.funnel.scale, full, "outward from its full size")
			assert_false(vortex.flash_quad.visible, "in place of the closing flash")
			assert_gt(vortex.funnel.sorting_offset, 0.0, "drawn over the burst's flash")
			_on(vortex, 0.1 * VortexTiming.BURST_S)
			assert_lt(vortex.emitter.energy, peak)
		_on(vortex, 0.2 * VortexTiming.BURST_S)
		assert_eq(_wound(vortex), Vector4.ZERO)
		assert_eq(vortex.funnel.sorting_offset, 0.0)
		assert_false(vortex.funnel.visible)
		await get_tree().process_frame
		assert_false(is_instance_valid(blast))
		assert_eq(vortex.get_child_count(), children, "nothing is left in the scene")


func test_the_torn_funnel_keeps_its_colors_and_gives_its_own_material_back() -> void:
	var vortex: JumpVortex = _open()
	var whole := vortex.funnel.material_override as ShaderMaterial
	_hit(vortex)
	_on(vortex, TICK)
	var passes: int = 0
	var torn := vortex.funnel.material_override as ShaderMaterial
	while torn != null:
		passes += 1
		for name: StringName in [&"colour", &"highlight", &"flow", &"turn", &"brightness", &"well"]:
			assert_not_null(torn.get_shader_parameter(name), str(name))
			assert_eq(torn.get_shader_parameter(name), whole.get_shader_parameter(name), str(name))
		torn = torn.next_pass as ShaderMaterial
	assert_eq(passes, VortexParts.TORN_SHADERS.size(), "its far side, then its near one, each beside and over a gate's hull")
	vortex.stop()
	assert_eq(vortex.funnel.material_override, whole)
	vortex.open_at(Transform3D.IDENTITY, VortexFit.new(60.0, 100.0), JumpVortex.Direction.ARRIVAL, 30.0)
	_on(vortex, 5.0)
	assert_eq(vortex.funnel.material_override, VortexParts.funnel_material(vortex._colours, JumpVortex.Direction.ARRIVAL))


func test_a_point_stopped_in_its_ruin_is_whole_the_next_time() -> void:
	var vortex: JumpVortex = _open()
	_hit(vortex)
	_on(vortex, 1.0)
	assert_not_null(vortex.ruin.blast)
	vortex.stop()
	assert_null(vortex.ruin.blast)
	assert_eq(_wound(vortex), Vector4.ZERO)
	vortex.open_at(Transform3D.IDENTITY, VortexFit.new(60.0, 100.0), JumpVortex.Direction.ARRIVAL, 30.0)
	_on(vortex, 5.0)
	assert_eq(_wound(vortex), Vector4.ZERO)


func test_it_changes_nothing_that_the_rules_ask() -> void:
	var hit: JumpVortex = _open()
	var whole: JumpVortex = _open()
	_hit(hit)
	for k: int in 19:
		_on(hit, 0.1)
		_on(whole, 0.1)
		assert_eq(hit.is_passable_for(JumpVortex.Direction.DEPARTURE), whole.is_passable_for(JumpVortex.Direction.DEPARTURE))
		assert_eq(hit.shape().shown, whole.shape().shown)
		assert_eq(hit.shape().depth_m, whole.shape().depth_m)
		assert_eq(hit.phase_name(), whole.phase_name())


func test_a_far_point_draws_no_blast() -> void:
	var vortex: JumpVortex = _open()
	_hit(vortex)
	vortex.advance(0.5)
	vortex.update_visuals_for(Vector3(0.0, 0.0, -200000.0), VortexLod.px_per_unit(60.0, 1080.0))
	assert_false(vortex.ruin.blast.visible, "%.1f px" % vortex.radius_px)
	vortex.update_visuals_for(Vector3(0.0, 0.0, -3000.0), VortexLod.px_per_unit(60.0, 1080.0))
	assert_true(vortex.ruin.blast.visible)


func test_the_light_flickers_and_is_the_same_every_time() -> void:
	var seen: Dictionary = {}
	for k: int in 30:
		var level: float = VortexRuin.flicker(k / 15.0 + 0.01)
		assert_between(level, 0.6, 1.0)
		assert_eq(level, VortexRuin.flicker(k / 15.0 + 0.01))
		seen[snappedf(level, 0.05)] = true
	assert_gt(seen.size(), 5)


func test_the_mesh_numbers_its_pieces_for_the_shader() -> void:
	var node: MeshInstance3D = VortexRuin.make_blast()
	var numbers: PackedVector2Array = node.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
	var counts: Array[int] = [0, 0, 0]
	for number: Vector2 in numbers:
		counts[int(number.y)] += 1
	assert_eq(counts, [4, (VortexRuin.RING_AROUND + 1) * (VortexRuin.RING_DOWN + 1), VortexRuin.SHREDS * (VortexRuin.SHRED_PARTS + 1) * 2] as Array[int])
	node.free()
