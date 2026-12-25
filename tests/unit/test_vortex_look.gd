extends GutTest
## The jump vortex's data (M7-T23): `data/jump/vortex_look.json` is there, holds every timing and colour the code reads, and the
## code takes its values from it.

const TIMING_KEYS: Array[String] = ["flash_s", "grow_s", "close_s", "end_flash_s", "hold_s"]
const GATE_KEYS: Array[String] = ["lead_s", "chase_s", "lamp_rise_s", "lamp_pulse_s", "lamp_hold_level", "lamp_steady_level",
		"tip_pulses", "tip_pulse_depth", "lamp_glow_m", "tip_glow_m", "flash_peak", "flash_size", "flash_spread",
		"flash_bloom_from", "flash_halo", "flash_ring", "flare_level", "eye_share", "shallow"]
const POINT_KEYS: Array[String] = ["spark_rise_s", "spark_level", "flash_peak", "flash_size", "flash_spread", "flash_bloom_from",
		"flash_halo", "flash_ring", "flare_level", "ring_start", "eye_share", "shallow"]


func test_the_file_is_there_with_every_section() -> void:
	assert_true(FileAccess.file_exists(VortexLook.PATH))
	for name: String in ["timing", "gate", "point", "colours", "ruin", "look"]:
		assert_false(VortexLook.section(name).is_empty(), "section %s" % name)
	for key: String in TIMING_KEYS:
		assert_gt(VortexLook.number("timing", key, -1.0), 0.0, "timing.%s" % key)
	for key: String in GATE_KEYS:
		assert_gt(VortexLook.number("gate", key, -1.0), 0.0, "gate.%s" % key)
	for key: String in POINT_KEYS:
		assert_gt(VortexLook.number("point", key, -1.0), 0.0, "point.%s" % key)
	assert_true(VortexLook.data().has("hyperspace_side"), "the amber side is recorded for hyperspace, not built")


func test_both_directions_have_their_colours() -> void:
	var grey: Array = [Color.GRAY, Color.GRAY]
	for way: String in ["arrival", "departure"]:
		var pair: Array = VortexLook.funnel_colours(way, grey)
		assert_ne(pair[0], Color.GRAY, "%s colour" % way)
		assert_ne(pair[1], Color.GRAY, "%s highlight" % way)
		assert_gt(VortexLook.brightness(way, -1.0), 0.0)
	var arrival: Color = VortexLook.funnel_colours("arrival", grey)[0]
	var departure: Color = VortexLook.funnel_colours("departure", grey)[0]
	assert_gt(arrival.b, arrival.r, "blue coming out of hyperspace")
	assert_gt(departure.r, departure.b, "amber going in")


func test_the_code_takes_its_values_from_the_file() -> void:
	assert_eq(VortexTiming.FLASH_S, VortexLook.number("timing", "flash_s", -1.0))
	assert_eq(VortexTiming.GROW_S, VortexLook.number("timing", "grow_s", -1.0))
	assert_eq(VortexTiming.POINT_LEAD_S, VortexLook.number("point", "lead_s", -1.0))
	assert_eq(GateActivation.DURATION_S, VortexLook.number("gate", "lead_s", -1.0))
	assert_eq(GateActivation.CHASE_S, VortexLook.number("gate", "chase_s", -1.0))
	assert_eq(JumpVortex.DEFAULT_COLOURS[&"arrival"], VortexLook.funnel_colours("arrival", [Color.GRAY, Color.GRAY]))


func test_every_look_value_is_a_uniform_of_the_funnel() -> void:
	var names: Dictionary = {}
	for uniform: Dictionary in JumpVortex.FUNNEL_SHADER.get_shader_uniform_list():
		names[String(uniform["name"])] = true
	for key: String in VortexLook.section("look"):
		assert_true(names.has(key), "look.%s is a uniform of the funnel's shader" % key)


func test_a_point_and_a_gate_open_in_their_own_way() -> void:
	var point: JumpVortex = autofree(JumpVortex.create({}, true, false))
	var gate: JumpVortex = autofree(JumpVortex.create({}, false, false))
	assert_true(point.own_point)
	assert_false(gate.own_point)
	point.open(JumpVortex.Direction.ARRIVAL)
	assert_true(point.timing.spark, "a ship's own point starts as a star")
	assert_almost_eq(point.timing.lead_s, VortexTiming.POINT_LEAD_S, 1e-4)
	assert_eq(VortexLook.number("point", "lead_s", -1.0), 0.0, "and does not pause (the maintainer)")
	gate.open(JumpVortex.Direction.ARRIVAL, 4.0, GateActivation.DURATION_S)
	assert_false(gate.timing.spark)
	assert_gt(point.eye_share, gate.eye_share, "a point opens as a ring, a gate's as a disc")
	assert_lt(point.shallow, 1.0, "a point opens wide and shallow, then deepens")
	assert_gt(gate.flash_size, point.flash_size, "a gate's flash fills its centre")
	# The GIF's colours: a gate's glows and spark pink-red, a point's star blue-purple. No flash whites out the view (the maintainer).
	assert_gt(gate.centre_colour.r, gate.centre_colour.b)
	assert_gt(gate.centre_colour.b, gate.centre_colour.g)
	assert_gt(point.centre_colour.b, point.centre_colour.r)
	assert_gt(point.centre_colour.r, point.centre_colour.g)
	assert_eq(gate.flash_bloom, 0.0, "a round flash, no white-out")
	assert_eq(point.flash_bloom, 0.0)
	# Round flashes with a lens flare, no star rays (the maintainer).
	assert_eq(gate.flash_rays, 0.0)
	assert_eq(point.flash_rays, 0.0)
	assert_gt(gate.flare_level, 0.0)
	assert_gt(point.flare_level, 0.0)
	# A point's funnel springs out as a visible ring from inside the starburst's ray tips (Q149), and is at its full size, depth
	# and eye once open.
	var from: Vector3 = Vector3(0.0, 0.0, -2000.0)
	point.advance(point.timing.lead_s + VortexTiming.FLASH_S + VortexTiming.GROW_S * 0.2)
	point.update_visuals_for(from, 0.0)
	assert_true(point.funnel.visible)
	var state: Vector4 = point.funnel.get_instance_shader_parameter(&"vortex_state")
	assert_gt(state.x, 0.2, "already a ring a fifth of the mouth across")
	assert_lt(state.w, state.x * 0.75, "with a band of blue round its eye")
	assert_lt(point.funnel.scale.z, point.fit.depth_m * 0.7, "wide and shallow")
	point.advance(point.timing.open_at_s - point.age_s + 0.1)
	point.update_visuals_for(from, 0.0)
	state = point.funnel.get_instance_shader_parameter(&"vortex_state")
	assert_almost_eq(state.x, 1.0, 1e-4)
	assert_almost_eq(point.funnel.scale.z, point.fit.depth_m, 0.01)


func test_every_jump_point_opens_on_the_starburst_and_closes_on_its_round_flash() -> void:
	# Q149: gate and ship-made, arriving and departing alike, a small blue-white starburst with a white and pink centre grows
	# into the vortex: a small star swells at the mouth's centre, then its rays shoot forward and become the funnel's walls,
	# which fill in round them; its core goes back with the funnel's base, holds a moment, then fades into the throat. On screen
	# it only grows. The closing flash stays the opener's.
	var burst: ShaderMaterial = VortexParts.burst_material()
	var rays: Vector3 = burst.get_shader_parameter(&"ray_tint")
	var core: Vector3 = burst.get_shader_parameter(&"core_tint")
	assert_gt(rays.z, rays.x, "blue-violet rays")
	assert_gt(core.x, core.z, "a pink-yellow centre")
	for c: float in [rays.x, rays.y, rays.z, core.x, core.y, core.z]:
		assert_lte(c, 1.0, "under clipping")
	assert_between(float(burst.get_shader_parameter(&"core_size")), 0.15, 0.2, "the centre 15-20% of the burst")
	var heart: float = float(burst.get_shader_parameter(&"core_white"))
	assert_gt(heart, 1.5 * float(burst.get_shader_parameter(&"ray_gain")) * rays.z, "a white centre brighter than its rays")
	assert_gte(float(burst.get_shader_parameter(&"ray_count")) + float(burst.get_shader_parameter(&"thin_count")), 20.0,
			"20 rays or more")
	assert_between(VortexBurst.MAX_SIZE, 0.12, 0.3, "about a fifth of the open vortex")
	for from: Vector3 in [Vector3(0.0, 0.0, -2000.0), Vector3(1400.0, 300.0, -1400.0)]:
		for own_point: bool in [true, false]:
			for way: JumpVortex.Direction in [JumpVortex.Direction.ARRIVAL, JumpVortex.Direction.DEPARTURE]:
				_check_opening(from, own_point, way, burst)


# One opening's starburst, sampled every 0.05 s from a camera at `from`.
func _check_opening(from: Vector3, own_point: bool, way: JumpVortex.Direction, burst: ShaderMaterial) -> void:
	var vortex: JumpVortex = autofree(JumpVortex.create({}, own_point, false))
	var what: String = "%s %s from %s" % ["point" if own_point else "gate", JumpVortex.DIRECTION_NAMES[way], from]
	vortex.open(way, 4.0, 0.0 if own_point else GateActivation.DURATION_S)
	var grow_from: float = vortex.timing.lead_s + VortexTiming.FLASH_S
	var drawn: int = 0
	var size_at_unfold: float = -1.0
	var seen: float = 0.0  # its size as the camera sees it
	var level_was: float = 0.0
	var on_walls := false  # its rays have passed onto the funnel's walls
	var back: float = -1.0  # how far back its core has gone
	var at: float = vortex.timing.lead_s + 0.05
	vortex.advance(at)
	while at < vortex.timing.burst_out_at():
		vortex.update_visuals_for(from, 0.0)
		assert_same(vortex.flash_quad.material_override, burst, "%s opens on the starburst at %.2f s" % [what, at])
		var state: Vector4 = vortex.flash_quad.get_instance_shader_parameter(&"burst_state")
		var shown: float = (vortex.funnel.get_instance_shader_parameter(&"vortex_state") as Vector4).x
		if vortex.flash_quad.visible:
			drawn += 1
			assert_lte(vortex.burst.share, VortexBurst.MAX_SIZE + 1e-4, "%s: never more than its size" % what)
			# On the funnel's axis always, its core going back from the mouth's centre with the funnel's base, never forward.
			assert_almost_eq(Vector2(vortex.flash_quad.position.x, vortex.flash_quad.position.y), Vector2.ZERO, Vector2.ONE * 1e-3)
			assert_almost_eq(vortex.flash_quad.position.z, vortex.funnel.scale.z, 0.01, "%s: on the base at %.2f s" % [what, at])
			assert_gte(vortex.flash_quad.position.z, back - 1e-3, "%s: its core only goes back (%.2f s)" % [what, at])
			if back < 0.0:
				assert_lt(vortex.flash_quad.position.z, 0.01 * vortex.fit.depth_m, "%s: it starts at the mouth's centre" % what)
			back = vortex.flash_quad.position.z
			var walls: Vector4 = vortex.funnel.get_instance_shader_parameter(&"vortex_rays")
			if vortex.funnel.visible and size_at_unfold < 0.0:
				size_at_unfold = vortex.burst.share / VortexBurst.MAX_SIZE
				assert_almost_eq(shown, vortex.burst.share, 0.02, "%s: the funnel starts at the star's size" % what)
			# Its rays shoot forward and become the funnel's walls: the same rays, passing from the star onto the walls, never
			# both out at once.
			assert_almost_eq(Vector2(walls.z, walls.w), Vector2(state.z, state.w), Vector2.ONE * 1e-4, "%s: the same rays" % what)
			var handed: float = vortex.burst.handed(vortex.timing, vortex.age_s)
			assert_almost_eq(walls.x, vortex.burst.on_walls(vortex.timing, vortex.age_s), 1e-4, what)
			if walls.y <= 0.5:
				assert_almost_eq(walls.x, handed, 1e-4, "%s: they fade only as the walls fill in" % what)
			assert_almost_eq(state.x, vortex.timing.flash(at) * (1.0 - handed), 1e-4, "%s: handed over, not faded (%.2f s)" % [what, at])
			if not vortex.funnel.visible:
				assert_eq(walls.x, 0.0, "%s: no walls before the funnel" % what)
			if handed > 0.99 and walls.y < 0.5:
				on_walls = true
			var seen_now: float = vortex.flash_quad.scale.x / from.distance_to(vortex.flash_quad.position)
			if state.x >= vortex.timing.flash(at) - 1e-4:
				assert_gte(seen_now, seen - 1e-6, "%s: it never shrinks on screen before the rim takes over (%.2f s)" % [what, at])
			if not vortex.funnel.visible:
				assert_gte(vortex.timing.flash(at), level_was - 1e-4, "%s: nor dims before the funnel (%.2f s)" % [what, at])
			level_was = vortex.timing.flash(at)
			seen = seen_now
			if at >= grow_from and at < grow_from + VortexTiming.BURST_CORE_HOLD_S:
				assert_gt(state.y, 0.99, "%s: its core holds inside the widening ring (%.2f s)" % [what, at])
		vortex.advance(0.05)
		at += 0.05
	assert_gt(drawn, 10, what)
	assert_between(size_at_unfold, 0.3, 0.6, "%s: the funnel starts while the star is still growing" % what)
	assert_true(on_walls, "%s: its rays become the funnel's walls" % what)
	vortex.advance(vortex.timing.burst_out_at() - vortex.age_s + 0.01)
	vortex.update_visuals_for(from, 0.0)
	var formed: Vector4 = vortex.funnel.get_instance_shader_parameter(&"vortex_rays")
	assert_almost_eq(formed.y, 1.0, 1e-3, "%s: the walls filled in round them" % what)
	assert_almost_eq(formed.x, 0.0, 1e-3, "%s: once the tunnel forms its rays are out" % what)
	assert_gt(back, 0.9 * vortex.fit.depth_m, "%s: its core ends on the funnel's base" % what)
	var state_now: Vector4 = vortex.flash_quad.get_instance_shader_parameter(&"burst_state")
	assert_lt(state_now.y, 0.05, "%s: the centre has faded into the throat" % what)
	vortex.close()
	vortex.advance(vortex.timing.close_from_s + VortexTiming.CLOSE_S - vortex.age_s)
	vortex.update_visuals_for(from, 0.0)
	assert_true(vortex.flash_quad.visible, "%s: its closing flash" % what)
	assert_ne(vortex.flash_quad.material_override, burst, "%s closes on its opener's round flash" % what)
	assert_eq(vortex.funnel.get_instance_shader_parameter(&"vortex_rays"), Vector4(0.0, 1.0, 0.0, 0.0), "%s: closing, no rays" % what)
