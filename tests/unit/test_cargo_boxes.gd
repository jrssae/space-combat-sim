extends GutTest
## The Saturns' cargo as the game loads it: one standard box, the same mesh on the same texels, on the Saturn 3, 4 and 8, and the
## arms (rails and tank braces) in the ship's own parts, so taking a box or a tank off leaves its arm on the ship.

## Each hull's boxes or tanks, and the collision shapes of its arms.
const BOXES: Dictionary = {"saturn_3_freighter": 3, "saturn_4_transport": 4, "saturn_8_transport": 8}
const TANKS: Dictionary = {"saturn_4_tanker": 2, "saturn_8_tanker": 4}
const RAILS: Dictionary = {"saturn_3_freighter": 3, "saturn_4_transport": 4, "saturn_8_transport": 8}
const BRACES: Dictionary = {"saturn_4_tanker": 4, "saturn_8_tanker": 8}
## Two points are the same this near, m, on texels this near (a tenth of one); the texels are looked up in a grid of `CELLS` a side.
const SAME_M: float = 3e-3
const SAME_UV: float = 3e-5
const CELLS: float = 512.0


static func _cargo(hull: String) -> Array[Dictionary]:
	return FreighterCargo.chunk_boxes_of(hull).filter(func(e: Dictionary) -> bool: return FreighterCargo.is_cargo(String(e["name"])))


static func _arrays(entry: Dictionary) -> Array:
	return (entry["mesh"] as Mesh).surface_get_arrays(0)


func test_every_box_is_the_same_mesh_on_the_same_texels() -> void:
	var standard: Array = _arrays(_cargo("saturn_4_transport")[0])
	var points: PackedVector3Array = standard[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = standard[Mesh.ARRAY_TEX_UV]
	assert_gt(points.size(), 0)
	for hull: String in BOXES:
		var boxes: Array[Dictionary] = _cargo(hull)
		assert_eq(boxes.size(), int(BOXES[hull]), hull)
		for box: Dictionary in boxes:
			var own: Array = _arrays(box)
			var label: String = "%s %s" % [hull, box["name"]]
			assert_eq((own[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), points.size(), "%s: as many points" % label)
			assert_true(_same_turned(own[Mesh.ARRAY_VERTEX], own[Mesh.ARRAY_TEX_UV], points, uvs),
					"%s: the same shape on the same texels, only turned" % label)


func test_an_arm_belongs_to_the_ship_and_not_to_its_box_or_tank() -> void:
	for hull: String in BOXES.keys() + TANKS.keys():
		var arms: Array[AABB] = []
		for shape: Dictionary in Hardpoints.load_collision_only(ShipSpec.ASSET_ROOT.path_join(hull).path_join("hardpoints.json")):
			if String(shape["name"]).contains("braces" if TANKS.has(hull) else "pod_rail"):
				arms.append(CargoFerryPlan._shape_box(shape))
		assert_eq(arms.size(), int(RAILS.get(hull, BRACES.get(hull, 0))), "%s: its arms" % hull)
		var ship_points := PackedVector3Array()
		var cargo: Array[AABB] = []
		for entry: Dictionary in FreighterCargo.chunk_boxes_of(hull):
			if FreighterCargo.is_cargo(String(entry["name"])):
				cargo.append(entry["box"])
				continue
			for p: Vector3 in _arrays(entry)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
				ship_points.append(p + (entry["offset"] as Vector3))
		assert_eq(cargo.size(), int(BOXES.get(hull, TANKS.get(hull, 0))), hull)
		for arm: AABB in arms:
			var drawn: AABB = AABB()
			var none: bool = true
			for p: Vector3 in ship_points:
				if arm.grow(0.05).has_point(p):
					drawn = AABB(p, Vector3.ZERO) if none else drawn.expand(p)
					none = false
			assert_gt(drawn.size.length(), arm.size.length() * 0.8, "%s: the arm at %v is drawn with the ship" % [hull, arm.get_center()])


# Whether the points `a` with their texels are those of `b`, once turned by one of the four quarter turns: each has a partner there at
# the same place on the same texel (the importer keeps no order, and rounds a place to under a millimeter).
static func _same_turned(a: PackedVector3Array, a_uvs: PackedVector2Array, b: PackedVector3Array, b_uvs: PackedVector2Array) -> bool:
	for turn: int in 4:
		var basis := Basis(Vector3.UP, PI * 0.5 * turn)
		if _all_in(a, a_uvs, b, b_uvs, basis) and _all_in(b, b_uvs, a, a_uvs, basis.inverse()):
			return true
	return false


static func _all_in(a: PackedVector3Array, a_uvs: PackedVector2Array, b: PackedVector3Array, b_uvs: PackedVector2Array, basis: Basis) -> bool:
	var cells: Dictionary = {}
	for i: int in b.size():
		(cells.get_or_add(Vector2i(b_uvs[i] * CELLS), []) as Array).append(i)
	for i: int in a.size():
		var at: Vector3 = basis * a[i]
		var found: bool = false
		for x: int in [0, -1, 1]:
			for y: int in [0, -1, 1]:
				for j: int in cells.get(Vector2i(a_uvs[i] * CELLS) + Vector2i(x, y), []):
					found = found or (b[j].distance_to(at) < SAME_M and b_uvs[j].distance_to(a_uvs[i]) < SAME_UV)
				if found:
					break
			if found:
				break
		if not found:
			return false
	return true
