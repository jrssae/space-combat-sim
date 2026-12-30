extends GutTest
## The Earthforce fighters' small thrusters: each side plume leaves a bell of its own, one a side of each pod, and none of it reaches the
## flight model.

const SHIPS: Array[StringName] = [&"starfury_aurora", &"ea_thunderbolt"]
## How deep a bell is at its middle at least, m: a plume over bare plating has none.
const DEEP_M: float = 0.1
const AROUND: int = 8


func _dir(asset: StringName) -> String:
	return "%s/%s" % [ShipSpec.ASSET_ROOT, asset]


# The layout of a built ship, or null when it is not built here.
func _layout(asset: StringName) -> ThrusterLayout:
	if not FileAccess.file_exists(_dir(asset).path_join("hardpoints.json")):
		return null
	return ThrusterLayout.load_file(_dir(asset).path_join("hardpoints.json"))


# The ports that blow sideways; the Starfury's turning burns are in the big bells themselves.
func _side_ports(layout: ThrusterLayout) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for port: Dictionary in layout.rcs_nozzles:
		if absf((port["exhaust"] as Vector3).z) < 0.5:
			out.append(port)
	return out


func test_each_small_plume_leaves_one_bell_of_its_own() -> void:
	for asset: StringName in SHIPS:
		var layout: ThrusterLayout = _layout(asset)
		if layout == null:
			pending("%s is not built" % asset)
			continue
		var hull: TriangleMesh = MeshAssets.for_asset(asset).generate_triangle_mesh()
		var ports: Array[Dictionary] = _side_ports(layout)
		var sides: Dictionary = {}
		for port: Dictionary in ports:
			var what: String = "%s %s" % [asset, port["name"]]
			var at: Vector3 = port["position"]
			var way: Vector3 = port["exhaust"]
			var radius: float = port["radius"]
			sides[[port["pod"], way.round()]] = true
			assert_gt(radius, 0.0, "%s: the plume is as wide as its bell" % what)
			assert_true(hull.intersect_segment(at + way * 0.01, at + way * 0.5).is_empty(), "%s: nothing ahead of its mouth" % what)
			var floor_hit: Dictionary = hull.intersect_segment(at + way * 0.01, at - way * 1.0)
			assert_false(floor_hit.is_empty(), what)
			if not floor_hit.is_empty():
				assert_gt((at - (floor_hit["position"] as Vector3)).dot(way), DEEP_M, "%s: hollow at its middle" % what)
			var inside: Vector3 = at - way * 0.02
			for k: int in AROUND:
				var across: Vector3 = way.cross(Vector3(0.0, 0.0, 1.0)).rotated(way, TAU * k / AROUND)
				var wall: Dictionary = hull.intersect_segment(inside, inside + across * 1.0)
				assert_false(wall.is_empty(), "%s: a wall all round" % what)
				if not wall.is_empty():
					assert_between(inside.distance_to(wall["position"]), 0.75 * radius, 1.1 * radius, "%s: the wall of its bell" % what)
		assert_eq(sides.size(), ports.size(), "%s: one plume a side of each pod" % asset)
		assert_eq(ports.size(), 8 if asset == &"starfury_aurora" else 12, asset)


func test_every_turn_and_slide_still_shows_a_plume() -> void:
	for asset: StringName in SHIPS:
		var layout: ThrusterLayout = _layout(asset)
		if layout == null:
			pending("%s is not built" % asset)
			continue
		for axis: int in 6:
			for way: float in [1.0, -1.0]:
				if axis == 2:
					continue  # fore and aft is the engines' own
				var force := Vector3.ZERO
				var torque := Vector3.ZERO
				if axis < 3:
					force[axis] = way
				else:
					torque[axis - 3] = way
				var burning: int = 0
				for port: Dictionary in layout.rcs_nozzles:
					burning += 1 if ThrusterGlowLevels.rcs_level(port["tags"], force, torque) > 0.5 else 0
				assert_gte(burning, 2, "%s: axis %d, %+d" % [asset, axis, int(way)])


func test_the_small_nozzles_change_no_force() -> void:
	for asset: StringName in SHIPS:
		if _layout(asset) == null:
			pending("%s is not built" % asset)
			continue
		var spec: ShipSpec = load("res://assets/ships/%s.tres" % asset) as ShipSpec
		var points: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_dir(asset).path_join("hardpoints.json")))
		var without: Dictionary = points.duplicate(true)
		without["rcs"] = []
		var com: Vector3 = _layout(asset).center_of_mass
		var models: Array[FlightModel] = [FlightModel.new(spec, ThrusterLayout.from_dict(points, com)),
				FlightModel.new(spec, ThrusterLayout.from_dict(without, com))]
		for trial: int in 24:
			var cmd := FlightCommand.new()
			cmd.main_left = float(trial % 3) * 0.5
			cmd.main_right = float(trial % 4) / 3.0
			cmd.retro_left = float(trial % 5) * 0.25
			cmd.rot = Vector3(sin(trial), cos(2.0 * trial), sin(3.0 * trial))
			cmd.strafe = Vector2(cos(trial), sin(2.0 * trial))
			var v_b := Vector3(3.0 * trial, -trial, -40.0)
			var w_b := Vector3(0.1, -0.02 * trial, 0.05)
			var a: FlightOutput = models[0].compute(cmd, v_b, w_b, Vector3.ZERO, trial % 2 == 0, 1.0 / 60.0)
			var force: Vector3 = a.force_b
			var torque: Vector3 = a.torque_b
			var b: FlightOutput = models[1].compute(cmd, v_b, w_b, Vector3.ZERO, trial % 2 == 0, 1.0 / 60.0)
			assert_eq(force, b.force_b, "%s: force, trial %d" % [asset, trial])
			assert_eq(torque, b.torque_b, "%s: torque, trial %d" % [asset, trial])
