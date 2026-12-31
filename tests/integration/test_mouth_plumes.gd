extends GutTest
## Every ship whose hardpoints describe its openings draws its main plumes there in their outline, one a mouth, as the player and as an AI ship:
## where they are, how big, and at the level of the nozzles that feed them. The mouths change no force, and the nozzles keep their lights. That
## the mouths are the model's own openings is `tools/procgen/tests/test_nozzle_outlines.py`'s.

const DT: float = 1.0 / 60.0
const STEPS: int = 90
## Ships whose openings are not a round nozzle a pod.
const SHAPED: Array[StringName] = [&"ea_shuttle", &"ea_survey_shuttle", &"ea_atmo_shuttle", &"centauri_shuttle", &"narn_frazi", &"drazi_sky_serpent", &"skylark_transport",
		&"saturn_3_freighter", &"saturn_4_transport", &"saturn_4_tanker", &"saturn_8_transport", &"saturn_8_tanker", &"raider_fighter", &"brakiri_bokmai"]

var output: FlightOutput = null


func _source() -> FlightOutput:
	return output


func _document(asset: StringName) -> Dictionary:
	return JsonFile.object_if_any("res://assets/generated/%s/hardpoints.json" % asset)


func _layout(asset: StringName, mouths: bool = true) -> ThrusterLayout:
	var points: Dictionary = _document(asset)
	if not mouths:
		points.erase("mouths")
	var layout: ThrusterLayout = ThrusterLayout.from_dict(points, JsonFile.vec3(points["center_of_mass"]))
	assert_true(layout.valid, "%s: %s" % [asset, layout.error])
	return layout


func _visuals(layout: ThrusterLayout, instanced: bool) -> ThrusterVisuals:
	var made := ThrusterVisuals.new()
	made.instanced = instanced
	add_child_autofree(made)
	made.setup(layout, _source)
	return made


# Flies the pods' mains at `levels` until the plumes settle.
func _burn(visuals: ThrusterVisuals, levels: PackedFloat64Array) -> void:
	output = FlightOutput.new()
	output.main_levels = levels
	output.retro_levels.resize(levels.size())
	for step: int in STEPS:
		visuals.advance(DT)


func _full(layout: ThrusterLayout, level: float = 1.0) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(layout.pod_count())
	out.fill(level)
	return out


# The points of a mesh where its plume leaves the nozzle, as a set of rounded (x, z).
func _root_outline(mesh: ArrayMesh) -> Dictionary:
	var arrays: Array = mesh.surface_get_arrays(0)
	var out: Dictionary = {}
	for i: int in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		var at: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
		if at.y == 0.0:
			out[Vector2(at.x, at.z).snappedf(0.002)] = true
	return out


func test_each_mouth_has_a_plume_of_its_outline() -> void:
	for asset: StringName in SHAPED:
		var layout: ThrusterLayout = _layout(asset)
		assert_eq(layout.mouths.size(), (_document(asset)["mouths"] as Array).size(), "%s: every mouth is read" % asset)
		for instanced: bool in [false, true]:
			var visuals: ThrusterVisuals = _visuals(layout, instanced)
			_burn(visuals, _full(layout))
			var share: float = visuals.main_radius_m / ThrusterVisuals.REFERENCE_MAIN_NOZZLE_M
			var drawn: int = 0
			assert_eq(visuals.mouth_plumes().size(), 1, "%s: one draw call for them all" % asset)
			for plumes: MouthPlumes in visuals.mouth_plumes():
				assert_true(plumes.visible)
				for k: int in plumes.mouths.size():
					drawn += 1
					var mouth: NozzleMouth = plumes.mouths[k]
					var label: String = "%s %s" % [asset, mouth.name]
					var pose: Transform3D = plumes.pose(k)
					assert_almost_eq(pose.origin, mouth.position, Vector3.ONE * 1e-4, "%s: at its mouth" % label)
					assert_gt(pose.basis.y.normalized().dot(mouth.exhaust), 0.9999, "%s: along its exhaust" % label)
					assert_almost_eq(plumes.level(k), 1.0, 1e-3, label)
					assert_almost_eq(pose.basis.x.length(), mouth.half_m.x * share, 0.01 * mouth.half_m.x, "%s: as wide" % label)
					assert_almost_eq(pose.basis.z.length(), mouth.half_m.y * share, 0.01 * mouth.half_m.y, "%s: and as tall" % label)
					assert_gt(pose.basis.y.length(), 3.0 * mouth.radius_m(), "%s: well out of it" % label)
					var points: Dictionary = _root_outline(plumes.multimesh.mesh as ArrayMesh)
					for point: Vector2 in mouth.outline():
						assert_true(points.has(Vector2(point.x, -point.y).snappedf(0.001).snappedf(0.002)) or mouth.is_oval(), "%s: its corner %s" % [label, point])
			assert_eq(drawn, layout.mouths.size(), "%s: one plume a mouth" % asset)


func test_no_round_plume_is_left_at_a_nozzle_a_mouth_draws_and_its_light_stays() -> void:
	for asset: StringName in SHAPED:
		var layout: ThrusterLayout = _layout(asset)
		var visuals: ThrusterVisuals = _visuals(layout, false)
		_burn(visuals, _full(layout))
		for i: int in layout.nozzle_count():
			var is_main: bool = ThrusterLayout.is_main_group(layout.nozzle_groups[i])
			assert_eq(layout.drawn_by_mouths(i), is_main, "%s: its mouths cover every main nozzle" % layout.nozzle_names[i])
			if is_main:
				assert_false(visuals.cone(i).visible or visuals.core(i).visible, "%s %s: no second plume" % [asset, layout.nozzle_names[i]])
				assert_true(visuals.glow_shown(i), "it still counts as burning")
				assert_gt(visuals.nozzle_light(i).energy, 0.0, "and lights the hull")


func test_a_shared_mouth_burns_at_the_mean_and_none_shows_at_rest() -> void:
	var layout: ThrusterLayout = _layout(&"skylark_transport")
	var visuals: ThrusterVisuals = _visuals(layout, true)
	var plumes: MouthPlumes = visuals.mouth_plumes()[0]
	assert_false(plumes.visible, "nothing before it burns")
	var right_only := PackedFloat64Array([0.0, 1.0])
	_burn(visuals, right_only)
	for k: int in plumes.mouths.size():
		var expected: float = {"l": 0.0, "r": 1.0, "middle": 0.5}[plumes.mouths[k].name]
		assert_almost_eq(plumes.level(k), expected, 1e-3, plumes.mouths[k].name)
	_burn(visuals, _full(layout, 0.0))
	assert_false(plumes.visible, "out with the drive")


func test_a_reset_puts_them_out_at_once_and_a_new_layout_replaces_them() -> void:
	var visuals: ThrusterVisuals = _visuals(_layout(&"ea_shuttle"), false)
	_burn(visuals, PackedFloat64Array([1.0, 1.0]))
	visuals.reset()
	assert_false(visuals.mouth_plumes()[0].visible)
	visuals.setup(_layout(&"ea_shuttle", false), _source)
	assert_eq(visuals.mouth_plumes().size(), 0)
	_burn(visuals, PackedFloat64Array([1.0, 1.0]))
	assert_true(visuals.cone(0).visible, "without mouths its nozzles are round again")


func test_a_ship_that_draws_no_main_plume_draws_none_at_its_mouths() -> void:
	for dark: bool in [false, true]:
		var made := ThrusterVisuals.new()
		made.main_plumes = dark
		made.dark = dark
		add_child_autofree(made)
		made.setup(_layout(&"ea_shuttle"), _source)
		assert_eq(made.mouth_plumes().size(), 0)


func test_the_mouths_change_no_force() -> void:
	for asset: StringName in SHAPED:
		var with_them: ThrusterLayout = _layout(asset)
		var without: ThrusterLayout = _layout(asset, false)
		assert_eq(with_them.nozzle_names, without.nozzle_names)
		assert_eq(with_them.nozzle_arms, without.nozzle_arms, asset)
		for group: int in ThrusterLayout.GROUP_COUNT:
			assert_eq(with_them.thrust_axis(group), without.thrust_axis(group), "%s: push of group %d" % [asset, group])
			assert_eq(with_them.torque_axis(group), without.torque_axis(group), "%s: turn of group %d" % [asset, group])
