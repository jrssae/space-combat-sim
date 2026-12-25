extends GutTest
## `FarSwaps`: one step of the lens's scale for every live far mesh, the capitals' and the freighters'.

const LOD: Dictionary = {"file": "x_far.glb", "triangles": 3000, "from_m": 13500.0, "margin_m": 1350.0}

var _camera: Camera3D


func before_each() -> void:
	FarSwaps.set_step(0)
	_camera = autofree(Camera3D.new())
	_camera.fov = 70.0


func after_each() -> void:
	FarSwaps.set_step(0)
	FarSwaps.set_mode(FarMeshRange.Mode.AUTO)


func _far() -> MeshInstance3D:
	var node: MeshInstance3D = autofree(MeshInstance3D.new())
	FarSwaps.add(node, LOD)
	return node


func test_a_step_reaches_every_live_node_and_those_built_later() -> void:
	var before: MeshInstance3D = _far()
	assert_eq(before.visibility_range_begin, 13500.0)
	_camera.fov = 6.0
	FarSwaps.update(_camera)
	assert_eq(FarSwaps.step, 60)
	var after: MeshInstance3D = _far()
	for node: MeshInstance3D in [before, after]:
		assert_almost_eq(node.visibility_range_begin, 13500.0 * FarSwaps.scale, 1.0)
		assert_almost_eq(node.visibility_range_begin_margin, 1350.0 * FarSwaps.scale, 1.0)
	_camera.fov = 70.0
	FarSwaps.update(_camera)
	assert_eq(before.visibility_range_begin, 13500.0, "a cut back")
	assert_eq(after.visibility_range_begin, 13500.0)
	for node: MeshInstance3D in [before, after]:
		FarSwaps.drop(node.get_instance_id())


func test_the_same_step_writes_nothing() -> void:
	var node: MeshInstance3D = _far()
	node.visibility_range_begin = 1.0
	FarSwaps.update(_camera)
	_camera.fov = 90.0
	FarSwaps.update(_camera)
	FarSwaps.update(null)
	assert_eq(node.visibility_range_begin, 1.0)
	FarSwaps.drop(node.get_instance_id())


func test_a_view_with_no_perspective_has_no_zoom() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.fov = 6.0
	FarSwaps.update(_camera)
	assert_eq(FarSwaps.step, 0)


func test_a_freed_piece_leaves_the_list() -> void:
	var before: int = FarSwaps.count()
	var piece := RenderPiece.new()
	var manifest: Dictionary = MeshAssets.read_manifest("ea_omega")
	piece.build(ShipSpec.ASSET_ROOT.path_join("ea_omega"), (manifest["pieces"] as Dictionary)["hull"])
	assert_gt(FarSwaps.count(), before, "run scripts/gen_assets.sh, then import")
	piece.free()
	assert_eq(FarSwaps.count(), before)


func test_the_console_mode_reaches_a_live_freighter_and_leaves_a_hidden_one_hidden() -> void:
	var before: int = FarSwaps.count()
	var ship: Node3D = Node3D.new()
	var hull := MeshInstance3D.new()
	var far := HullFarMesh.new()
	ship.add_child(hull)
	ship.add_child(far)
	add_child(ship)
	far.attach(hull, BoxMesh.new(), LOD)
	assert_eq(FarSwaps.count(), before + 1)
	FarSwaps.set_mode(FarMeshRange.Mode.FAR)
	assert_almost_eq(far.visibility_range_begin, FarMeshRange.ALWAYS_M, 1e-6)
	FarSwaps.set_mode(FarMeshRange.Mode.FULL)
	assert_false(far.visible)
	hull.visible = false
	FarSwaps.set_mode(FarMeshRange.Mode.AUTO)
	FarSwaps.set_step(16)
	assert_false(far.visible, "a far dot's hull and far mesh stay hidden through a zoom")
	hull.visible = true
	assert_true(far.visible)
	assert_eq(far.visibility_range_begin, 27000.0)
	ship.free()
	assert_eq(FarSwaps.count(), before)


func test_it_runs_in_every_scene_after_the_cameras_and_before_the_far_hulls() -> void:
	var node := FramePasses.current().get_node(FarSwaps.NODE_NAME) as FarSwaps
	assert_not_null(node)
	var hulls: FarHulls = autofree(FarHulls.new())
	var dots: FarDots = autofree(FarDots.new())
	assert_gt(node.process_priority, 0)
	assert_lt(node.process_priority, hulls.process_priority)
	assert_lt(node.process_priority, dots.process_priority)
