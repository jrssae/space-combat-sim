extends GutTest
## The braking jets that leave a small nozzle of their own: where along its line a jet leaves the hull changes no force, the nozzles stand on
## the lines the jets had before they were modeled, and no braking plume is wider than its nozzle. That each jet has a nozzle on the model is
## `tools/procgen/tests/test_nozzle_outlines.py`'s.

## Each jet's line past the center of mass, m: how far to the side (a ship's jets, starboard) and how far above. The handling was tuned on these.
const LINES: Dictionary[StringName, Array] = {
	&"ea_shuttle": [Vector2(3.06, 0.0)],
	&"ea_survey_shuttle": [Vector2(1.89153, -0.04614)],
	&"ea_atmo_shuttle": [Vector2(2.27, 0.285)],
	&"ea_panama": [Vector2(2.7, 0.0)],
	&"saturn_3_freighter": [Vector2(9.26, -10.55)],
	&"saturn_4_bait": [Vector2(9.26, -10.55)],
	&"saturn_4_tanker": [Vector2(9.26, -10.55)],
	&"saturn_4_transport": [Vector2(9.26, -10.55)],
	&"saturn_8_tanker": [Vector2(9.26, -10.55)],
	&"saturn_8_transport": [Vector2(9.26, -10.55)],
	&"narn_transport": [Vector2(15.0, 0.0)],
	&"centauri_brezebel": [Vector2(14.6, 0.0)],
	&"centauri_shuttle": [Vector2(1.21525, -0.16646)],
	&"centauri_sentri": [Vector2(0.726, 0.0), Vector2(2.052, 0.0)],
	&"raider_fighter": [Vector2(2.32171, 0.0)],
}
## Ships whose nozzles are smaller than the Starfury's.
const SMALL: Array[StringName] = [&"drazi_sky_serpent", &"brakiri_falkosi", &"raider_fighter", &"centauri_sentri"]
const NEAR_M: float = 2e-5


# The flight spec of the ship that has this model.
func _spec(asset: StringName) -> ShipSpec:
	return load("res://assets/ships/%s.tres" % (&"raider_delta_v" if asset == &"raider_fighter" else asset)) as ShipSpec


func _points(asset: StringName) -> Dictionary:
	return JsonFile.object_if_any("res://assets/generated/%s/hardpoints.json" % asset)


func _layout(points: Dictionary) -> ThrusterLayout:
	return ThrusterLayout.from_dict(points, JsonFile.vec3(points["center_of_mass"]))


func test_the_nozzles_stand_on_the_lines_the_jets_had() -> void:
	for asset: StringName in LINES:
		var points: Dictionary = _points(asset)
		if points.is_empty():
			pending("%s is not built" % asset)
			continue
		var com: Vector3 = JsonFile.vec3(points["center_of_mass"])
		var sides: Array = LINES[asset]
		for pod: Dictionary in points["pods"]:
			var at: Vector3 = JsonFile.vec3(pod["retro"]["position"]) - com
			var said: String = "%s %s" % [asset, pod["name"]]
			assert_true(sides.any(func(line: Vector2) -> bool: return absf(absf(at.x) - line.x) < NEAR_M and absf(at.y - line.y) < NEAR_M), "%s at %s" % [said, at])
			assert_eq(at.x > 0.0, pod["side"] == "right", said)
			assert_eq(JsonFile.vec3(pod["retro"]["exhaust"]), Vector3.FORWARD, "%s: straight ahead" % said)


func test_a_jet_further_along_its_line_pushes_and_turns_the_same() -> void:
	for asset: StringName in LINES:
		var points: Dictionary = _points(asset)
		if points.is_empty():
			pending("%s is not built" % asset)
			continue
		var moved: Dictionary = points.duplicate(true)
		for pod: Dictionary in moved["pods"]:
			pod["retro"]["position"][2] += 5.0
			pod["retro"]["radius"] = 1.0
		var spec: ShipSpec = _spec(asset)
		var models: Array[FlightModel] = [FlightModel.new(spec, _layout(points)), FlightModel.new(spec, _layout(moved))]
		for trial: int in 12:
			var cmd := FlightCommand.new()
			cmd.retro_left = float(trial % 5) * 0.25
			cmd.retro_right = float(trial % 4) / 3.0
			cmd.main_left = float(trial % 3) * 0.5
			cmd.rot = Vector3(sin(trial), cos(2.0 * trial), sin(3.0 * trial))
			var seen: Array[Vector3] = []
			for model: FlightModel in models:
				var out: FlightOutput = model.compute(cmd, Vector3(3.0 * trial, -trial, -40.0), Vector3(0.1, -0.02 * trial, 0.05), Vector3.ZERO, trial % 2 == 0, 1.0 / 60.0)
				seen.append(out.force_b)
				seen.append(out.torque_b)
			assert_eq(seen[0], seen[2], "%s: force, trial %d" % [asset, trial])
			assert_eq(seen[1], seen[3], "%s: torque, trial %d" % [asset, trial])


func test_a_jet_without_a_size_keeps_the_starfurys_width_and_a_small_one_takes_its_nozzles() -> void:
	var reference: float = ThrusterVisuals.REFERENCE_RETRO_NOZZLE_M
	assert_eq(ThrusterVisuals.plume_scale(0.0, reference, 0.0), 1.0)
	assert_almost_eq(ThrusterVisuals.plume_scale(0.1, reference, 0.0), 0.1 / reference, 1e-9)
	assert_eq(ThrusterVisuals.plume_scale(0.1, reference), 1.0, "its length is the Starfury's at least")


func test_no_braking_plume_is_wider_than_its_nozzle() -> void:
	var assets: Array[StringName] = SMALL.duplicate()
	assets.append_array(LINES.keys().filter(func(asset: StringName) -> bool: return not assets.has(asset)))
	for asset: StringName in assets:
		var points: Dictionary = _points(asset)
		if points.is_empty():
			pending("%s is not built" % asset)
			continue
		var layout: ThrusterLayout = _layout(points)
		for instanced: bool in [false, true]:
			var made := ThrusterVisuals.new()
			made.instanced = instanced
			add_child_autofree(made)
			made.take_spec(_spec(asset))
			made.setup(layout, func() -> FlightOutput: return null)
			for i: int in layout.nozzle_count():
				if not ThrusterLayout.is_main_group(layout.nozzle_groups[i]):
					var share: float = made.plume_radius(i) / layout.nozzle_radii[i]
					assert_between(share, 0.9, 1.1, "%s %s" % [asset, layout.nozzle_names[i]])
