extends SceneTree
## Rewrites `StationDeathPlaces.PATH`: places spread over the hull of Babylon 5, where the fire and the scraps of its death are born. Read from
## the station's own meshes ahead of time, as reading them back in flight would stop the graphics card. Run it after the station's mesh
## has changed (`test_station_death_births` says so):
## `SCS_LOCK_LABEL=<task> scripts/godot_lock.sh read -- .tools/godot/godot --headless --path . -s scripts/gen_station_death_places.gd`

## How often a place that looks at other hull close by is kept: most of the fire should be seen.
const HIDDEN_SHARE: float = 0.15
const LOOK_M: float = 400.0


func _init() -> void:
	var dir: String = "res://assets/generated/%s" % StationDeathPlaces.ASSET_ID
	var manifest: Dictionary = JsonFile.object_if_any(dir.path_join("manifest.json"))
	var out := PackedFloat32Array()
	for piece: String in StationDeathPlaces.PIECES:
		for section: Dictionary in PieceSections.from_entry(manifest["pieces"][piece]["mesh"]).sections:
			var scene: Node = (load(dir.path_join(String(section["file"]))) as PackedScene).instantiate()
			var node: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
			out.append_array(_spread(node.mesh, section["origin"], hash([piece, section["name"]])))
			scene.free()
	var file := FileAccess.open(StationDeathPlaces.PATH, FileAccess.WRITE)
	file.store_buffer(out.to_byte_array())
	file.close()
	print("gen_station_death_places: %d places" % (out.size() / StationDeathPlaces.STRIDE))
	quit(0)


# `StationDeathPlaces.A_SECTION` places on `mesh`, each as likely as its triangle is large: the place (the piece's frame), the way out.
func _spread(mesh: Mesh, origin: Vector3, seed_value: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var faces: PackedVector3Array = mesh.get_faces()
	var hull: TriangleMesh = mesh.generate_triangle_mesh()
	var up_to := PackedFloat64Array()
	var area: float = 0.0
	for k: int in range(0, faces.size(), 3):
		area += (faces[k + 1] - faces[k]).cross(faces[k + 2] - faces[k]).length()
		up_to.append(area)
	var out := PackedFloat32Array()
	while out.size() < StationDeathPlaces.A_SECTION * StationDeathPlaces.STRIDE:
		var k: int = mini(up_to.bsearch(rng.randf() * area), up_to.size() - 1) * 3
		var u: float = rng.randf()
		var v: float = rng.randf()
		if u + v > 1.0:
			u = 1.0 - u
			v = 1.0 - v
		var at: Vector3 = faces[k] + (faces[k + 1] - faces[k]) * u + (faces[k + 2] - faces[k]) * v
		var way: Vector3 = (faces[k + 2] - faces[k]).cross(faces[k + 1] - faces[k]).normalized()  # the engine's front faces go clockwise
		if not hull.intersect_segment(at + way * 2.0, at + way * LOOK_M).is_empty() and rng.randf() > HIDDEN_SHARE:
			continue
		at += origin
		out.append_array(PackedFloat32Array([at.x, at.y, at.z, way.x, way.y, way.z]))
	return out
