extends GutTest
## The station drawn in sections (M7-T19, D72), on the reference model: one mesh per section with its own levels of detail, the
## drum's sections turning as one body, and the Cobra bays' props instanced under the drum's waist section with their own atlas.

const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh and import first"

var world: WorldFrame
var station: StationStandin


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	station = StationStandin.new()
	if not station.build():
		station.free()
		station = null
		return
	world.spawn(station, world.to_universe(Vector3(0.0, 0.0, -9000.0)))


func _pieces() -> Dictionary:
	return MeshAssets.read_manifest(StationStandin.ASSET_ID).get("pieces", {})


func test_each_piece_draws_one_mesh_per_section_at_its_origin() -> void:
	if station == null:
		fail_test(GEN_ASSETS_HINT)
		return
	for name: String in ["drum", "frame"]:
		var piece: RenderPiece = station.drum_piece if name == "drum" else station.frame_piece
		var listed: Array = (_pieces()[name]["mesh"] as Dictionary).get("sections", [])
		assert_between(listed.size(), 10, 20, "%s: 10 to 20 sections" % name)
		assert_not_null(piece.sections, name)
		assert_null(piece.mesh(), "%s: no whole mesh is drawn" % name)
		var materials: Dictionary = {}
		for item: Dictionary in listed:
			var node: MeshInstance3D = piece.section_node(String(item["name"]))
			assert_not_null(node, String(item["name"]))
			if node == null:
				continue
			var origin: Array = item["origin"]
			assert_eq(node.position, Vector3(origin[0], origin[1], origin[2]))
			assert_not_null(node.mesh, "%s is imported" % item["name"])
			assert_eq(node.layers, 1 | LightRig.SHADOW_CASTER_LAYER)
			_assert_casts_a_lighter_shadow(node, String(item["name"]))
			assert_eq(node.visibility_range_end, 0.0, "the hull is drawn at every distance")
			materials[node.mesh.surface_get_material(0)] = true
		# One material per texel tier (M7-T24): every section of a tier draws with that tier's.
		var tiers: Array = (_pieces()[name]["mesh"] as Dictionary).get("tiers", [])
		assert_eq(materials.size(), maxi(tiers.size(), 1), "%s: every section draws with its tier's one material" % name)


# A station casts the key star's shadow (M7), from a twin drawn into the shadow maps alone with an importer level of the
# section's own: the shadow pass was most of the station's triangles up close.
func _assert_casts_a_lighter_shadow(node: MeshInstance3D, name: String) -> void:
	assert_eq(node.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s: its twin casts its shadow" % name)
	var twin := node.get_node_or_null(ShadowLod.NODE_NAME) as MeshInstance3D
	assert_not_null(twin, "%s: its shadow's twin" % name)
	if twin == null:
		return
	assert_eq(twin.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, name)
	assert_eq(twin.layers, node.layers, "%s: the key star's shadow layer" % name)
	assert_eq(twin.transform, Transform3D.IDENTITY, name)
	assert_eq((twin.mesh as ArrayMesh).custom_aabb, node.mesh.get_aabb(), "%s: culled as the section is" % name)
	assert_lte(ShadowLod.triangles(twin.mesh), ShadowLod.triangles(node.mesh), "%s: never heavier than the section" % name)


func test_the_big_sections_cast_their_shadows_from_a_lighter_mesh() -> void:
	if station == null:
		fail_test(GEN_ASSETS_HINT)
		return
	var full: int = 0
	var cast: int = 0
	for piece: RenderPiece in [station.drum_piece, station.frame_piece]:
		for s: Dictionary in piece.sections.sections:
			var node: MeshInstance3D = piece.section_node(String(s["name"]))
			full += ShadowLod.triangles(node.mesh)
			cast += ShadowLod.triangles((node.get_node(ShadowLod.NODE_NAME) as MeshInstance3D).mesh)
	assert_lt(cast, full / 2, "the shadows are cast from under half of the hull's triangles (%d of %d)" % [cast, full])


func test_the_big_sections_have_levels_of_detail_of_their_own() -> void:
	if station == null:
		fail_test(GEN_ASSETS_HINT)
		return
	var with_lods: int = 0
	var big: int = 0
	for piece: RenderPiece in [station.drum_piece, station.frame_piece]:
		for s: Dictionary in piece.sections.sections:
			if int(s["triangles"]) < 1500:
				continue
			big += 1
			var mesh: Mesh = piece.section_node(String(s["name"])).mesh
			var lods: Array = RenderingServer.mesh_get_surface(mesh.get_rid(), 0).get("lods", [])
			if lods.size() > 0:
				with_lods += 1
	assert_gt(big, 10)
	assert_gt(with_lods, big / 2, "the importer gave most big sections a chain of their own (%d of %d)" % [with_lods, big])


func test_the_far_level_is_drawn_as_the_sections_are_and_the_wireframe_has_its_own_mesh() -> void:
	if station == null:
		fail_test(GEN_ASSETS_HINT)
		return
	for piece: RenderPiece in [station.drum_piece, station.frame_piece]:
		var name: String = String(piece.name)
		assert_not_null(piece.far_node, name)
		if piece.far_node == null:
			continue
		assert_eq(piece.far_node.visibility_range_begin, float(piece.far_lod["from_m"]), name)
		assert_between(piece.far_node.visibility_range_begin, 15000.0, 25000.0, "%s: swapped about 20 km out" % name)
		var far := piece.far_node.mesh.surface_get_material(0) as ShaderMaterial
		var near := piece.section_node(String(piece.sections.sections[0]["name"])).mesh.surface_get_material(0) as ShaderMaterial
		assert_not_null(far, "%s: the far level wears the hull's shader" % name)
		if far != null and near != null:
			assert_eq(far.shader, near.shader, "%s: lit as the sections are, its floods included" % name)
		var wire: Mesh = piece.wire_mesh()
		assert_not_null(wire, name)
		assert_ne(wire, piece.far_node.mesh, "%s: the wireframe is drawn from a coarse mesh of its own" % name)
		assert_lt(ShadowLod.triangles(wire), ShadowLod.triangles(piece.far_node.mesh), name)


func test_the_drums_sections_turn_as_one_body() -> void:
	if station == null:
		fail_test(GEN_ASSETS_HINT)
		return
	station.set_process(false)
	station.drum_pivot.basis = Basis(Vector3.BACK, 1.1)
	var pivot: Transform3D = station.drum_pivot.global_transform
	for s: Dictionary in station.drum_piece.sections.sections:
		var node: MeshInstance3D = station.drum_piece.section_node(String(s["name"]))
		var expected: Transform3D = pivot * station.drum_piece.transform * Transform3D(Basis.IDENTITY, s["origin"])
		assert_true(node.global_transform.is_equal_approx(expected), "%s rides the drum" % s["name"])
	# A joint between two sections: the same point seen from either side lands at one place however the drum is turned.
	var sections: Array[Dictionary] = station.drum_piece.sections.sections
	for k: int in range(1, sections.size()):
		var joint := Vector3(300.0, 0.0, float(sections[k]["z0"]))
		var a: MeshInstance3D = station.drum_piece.section_node(String(sections[k - 1]["name"]))
		var b: MeshInstance3D = station.drum_piece.section_node(String(sections[k]["name"]))
		var from_a: Vector3 = a.global_transform * (joint - (sections[k - 1]["origin"] as Vector3))
		var from_b: Vector3 = b.global_transform * (joint - (sections[k]["origin"] as Vector3))
		assert_almost_eq(from_a, from_b, Vector3.ONE * 1e-3, "no seam opens at %s" % sections[k]["name"])


func test_the_cobra_doors_props_are_instanced_under_the_waist() -> void:
	if station == null:
		fail_test(GEN_ASSETS_HINT)
		return
	var props: Dictionary = _pieces()["drum"].get("props", {})
	assert_false(props.is_empty(), GEN_ASSETS_HINT)
	var nodes: Array[MultiMeshInstance3D] = []
	for node: MultiMeshInstance3D in station.drum_piece.prop_nodes():
		if not String(node.name).begins_with("Props_AirlockLeaf"):  # the docking bay's inner doors (M7-T25) sit in their own section
			nodes.append(node)
	assert_eq(nodes.size(), 19, "twelve door leaves (six doors, two leaves each), the launch carriages, arms and jaws, the halls")
	var counts: Dictionary = {}
	for node: MultiMeshInstance3D in nodes:
		assert_eq(node.get_parent(), station.drum_piece.section_node("waist"))
		if String(node.name).begins_with("Props_DoorLeaf"):  # the leaves are the doors: drawn as far as the hull
			assert_gt(node.visibility_range_end, 10_000.0)
		else:
			assert_eq(node.visibility_range_end, float(props["near_m"]))
			assert_between(node.visibility_range_end, 3000.0, 5000.0, "about 4 km")
		assert_eq(node.visibility_range_end_margin, float(props["margin_m"]))
		assert_eq(node.visibility_range_fade_mode, GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF)
		assert_eq(node.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		assert_not_null(node.multimesh.mesh)
		var material := node.multimesh.mesh.surface_get_material(0) as StandardMaterial3D
		assert_not_null(material.albedo_texture if material != null else null, "the props' own atlas")
		assert_eq(material.albedo_texture.get_height(), 1024, "the props' atlas, not the hull's")
		counts[String(node.name)] = node.multimesh.instance_count
	assert_eq(counts.get("Props_LaunchCarriage"), 48, "a carriage for each launch place, both waves")
	assert_eq(counts.get("Props_LaunchArm"), 48)
	assert_eq(counts.get("Props_DoorLeaf3R"), 4, "one of each leaf on every arm")


func test_what_stands_inside_is_drawn_out_of_the_suns_light() -> void:
	# M7: the sun lit the halls and glinted off the doors down their wells (a shadow map cannot tell a hall from the hull at this
	# size). Their faces and props are on the interior layer, which the key star's light leaves out.
	if station == null:
		fail_test(GEN_ASSETS_HINT)
		return
	var inside: int = 0
	for piece: RenderPiece in [station.drum_piece, station.frame_piece]:
		for s: Dictionary in piece.sections.sections:
			var node: MeshInstance3D = piece.interior_node(String(s["name"]))
			if String(s["interior_file"]).is_empty():
				assert_null(node, String(s["name"]))
				continue
			inside += 1
			assert_not_null(node, "%s: its interior faces are drawn" % s["name"])
			if node == null:
				continue
			assert_eq(node.layers, LightRig.INTERIOR_LAYER | LightRig.SHADOW_CASTER_LAYER)
			assert_eq(node.get_parent(), piece.section_node(String(s["name"])), "it turns with its section")
			assert_not_null(node.mesh, "%s is imported" % s["interior_file"])
			assert_eq(node.mesh.surface_get_material(0), piece.section_node(String(s["name"])).mesh.surface_get_material(0),
					"the hull's own material")
			assert_eq(piece.section_node(String(s["name"])).layers & LightRig.INTERIOR_LAYER, 0, "the hull outside stays in the sun")
	assert_gt(inside, 2, "the launch halls, the main docking bay and the cargo bay")
	var halls: Array = station.drum_piece.prop_nodes().filter(func(n: Node) -> bool: return String(n.name) == "Props_CobraHall")
	assert_eq(halls.size(), 1, "the launch halls, drawn as props under the waist")
	for node: MultiMeshInstance3D in station.drum_piece.prop_nodes():
		# The door leaves are the hull's outer face; what stands in the halls and the docking bay's inner doors are inside.
		var outside: bool = String(node.name).begins_with("Props_DoorLeaf")
		assert_eq(node.layers, (1 if outside else LightRig.INTERIOR_LAYER) | LightRig.SHADOW_CASTER_LAYER, String(node.name))
	for node: MultiMeshInstance3D in station.frame_piece.prop_nodes():
		assert_eq(node.layers, LightRig.INTERIOR_LAYER | LightRig.SHADOW_CASTER_LAYER, "the cargo bay's doors stand in its mouth")


func test_a_door_leaf_lies_on_its_door() -> void:
	if station == null:
		fail_test(GEN_ASSETS_HINT)
		return
	var waist: MeshInstance3D = station.drum_piece.section_node("waist")
	var leaves: Array[Transform3D] = []
	for group: Dictionary in station.drum_piece.sections.groups_in("waist"):
		if group["kind"] == "door_leaf_1_r":
			leaves = group["transforms"]
	# (The instance transforms are read from the manifest's data: a headless run's rendering server keeps none.)
	assert_eq(leaves.size(), 4, "one per arm")
	# The top arm's door 1: on the arm's top face (x 0), on the doors' plane (r 657), at drum z -3 791 (station z -7 414, the
	# drum's frame about its pivot at station z -3 623).
	var hits: int = 0
	for t: Transform3D in leaves:
		if (waist.transform * t.origin).distance_to(Vector3(0.0, 657.0, -3791.0)) < 0.05:
			hits += 1
	assert_eq(hits, 1, "one on the top arm")
