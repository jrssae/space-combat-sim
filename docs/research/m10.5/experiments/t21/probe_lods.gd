extends SceneTree
# T21 probe: Godot's own LOD generator on the Shuttle's hull with the UV seams (and tangents) taken out.
func _initialize() -> void:
	var scene: Node = (load("res://ea_shuttle.glb") as PackedScene).instantiate()
	var mi: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	var mesh: ArrayMesh = mi.mesh
	var arrays: Array = mesh.surface_get_arrays(0)
	print("imported lods: ", mesh.get("_surfaces")[0].get("lods", []).size() / 2)
	for drop: Array in [[], [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TANGENT], [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR]]:
		var a: Array = arrays.duplicate()
		for k: int in drop:
			a[k] = null
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a)
		im.generate_lods(20.0, 0.0, [])
		var tris: Array[int] = [a[Mesh.ARRAY_INDEX].size() / 3]
		for l: int in im.get_surface_lod_count(0):
			tris.append(im.get_surface_lod_indices(0, l).size() / 3)
		print("drop ", drop, ": ", tris)
	quit()
