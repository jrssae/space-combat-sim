extends GutTest
## Every flyable small craft's nozzles stand on its drawn hull: a plume starts at its nozzle's place in the hardpoints, so one that is off
## the hull burns in the open, and one inside it is not seen.

## A port's place may be this far from the plating, m.
const OFF_M: float = 0.06
## A nozzle with a size stands in its own bell: the wall is about its radius away, a little more along the few ways looked.
const OFF_PER_RADIUS: float = 1.65
const REACH_M: float = 5.0

var _ways: PackedVector3Array = PackedVector3Array()


func before_all() -> void:
	for x: int in range(-2, 3):
		for y: int in range(-2, 3):
			for z: int in range(-2, 3):
				if x != 0 or y != 0 or z != 0:
					_ways.append(Vector3(x, y, z).normalized())


# How far the hull's skin is from `at`, over the ways looked, m.
func _skin_m(hull: TriangleMesh, at: Vector3, exhaust: Vector3) -> float:
	var nearest: float = INF
	var ways: PackedVector3Array = _ways.duplicate()
	ways.append_array(PackedVector3Array([exhaust, -exhaust]))
	for way: Vector3 in ways:
		var hit: Dictionary = hull.intersect_segment(at - way * 0.001, at + way * REACH_M)
		if not hit.is_empty():
			nearest = minf(nearest, (hit["position"] as Vector3).distance_to(at))
	return nearest


func test_every_nozzle_of_every_small_craft_is_on_its_hull() -> void:
	var checked: int = 0
	for type: StringName in FreeFlightShips.types():
		if ShipCatalog.is_capital(type):
			continue
		var spec: ShipSpec = ShipCatalog.spec_for(type)
		var layout: ThrusterLayout = ThrusterLayout.load_file("%s/%s/hardpoints.json" % [ShipSpec.ASSET_ROOT, spec.asset_id])
		var mesh: Mesh = MeshAssets.for_asset(spec.asset_id)
		if not layout.valid or mesh == null:
			fail_test("%s: no hardpoints or hull" % type)
			continue
		var hull: TriangleMesh = mesh.generate_triangle_mesh()
		for i: int in layout.nozzle_count():
			if not ThrusterLayout.is_main_group(layout.nozzle_groups[i]) and layout.retro_drawn_by_ports(layout.nozzle_pods[i]):
				continue
			checked += 1
			var off: float = _skin_m(hull, layout.nozzle_positions[i], layout.nozzle_exhausts[i])
			assert_lt(off, maxf(OFF_M, OFF_PER_RADIUS * layout.nozzle_radii[i]), "%s %s" % [type, layout.nozzle_names[i]])
		for port: Dictionary in layout.rcs_nozzles:
			checked += 1
			var off: float = _skin_m(hull, port["position"], port["exhaust"])
			assert_lt(off, maxf(OFF_M, OFF_PER_RADIUS * float(port["radius"])), "%s rcs %s" % [type, port["name"]])
	assert_gt(checked, 200, "the nozzles of every craft")
