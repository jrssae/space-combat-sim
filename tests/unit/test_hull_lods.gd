extends GutTest
## Every hull's import levels of detail (M10-T135): the importer thins each hull's mesh (Godot's simplifier, or `seamless_lods.gd`
## for a hull of many small charts), and a hull imported without levels draws all its triangles at every distance until it is a
## dot (T131 found the crew shuttle drawing 23.9 k from 5 m to 8 km). A hull above `MIN_TRIANGLES` therefore has at least one
## level, and its coarsest keeps at most `COARSEST_SHARE` of the triangles. A far mesh (`mesh.lods`, `FarMeshRange`) takes over
## from the levels past its swap distance; it does not excuse a hull from having them.

const MIN_TRIANGLES: int = 4000
const COARSEST_SHARE: float = 0.75
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh, then import"


## The triangles of one surface's index data: the full surface, then each stored level (the importer's `lods`, index bytes).
static func surface_levels(data: Dictionary) -> Array[int]:
	var wide: bool = int(data.get("vertex_count", 0)) > 65535
	var out: Array[int] = [int(data.get("index_count", 0)) / 3]
	var lods: Array = data.get("lods", [])
	for k: int in range(1, lods.size(), 2):
		out.append((lods[k] as PackedByteArray).size() / (4 if wide else 2) / 3)
	return out


## `{full, coarsest, levels}` of a mesh: its triangles, the fewest it draws (each surface at its coarsest level) and the most
## levels one surface has besides the full one.
static func lod_counts(mesh: ArrayMesh) -> Dictionary:
	var full: int = 0
	var coarsest: int = 0
	var levels: int = 0
	for data: Dictionary in mesh.get("_surfaces"):
		var counts: Array[int] = surface_levels(data)
		full += counts[0]
		coarsest += counts.min()
		levels = maxi(levels, counts.size() - 1)
	return {"full": full, "coarsest": coarsest, "levels": levels}


## The generated hulls: asset id to its manifest `mesh` entry, for every asset that draws one textured hull mesh.
static func hulls() -> Dictionary:
	var out: Dictionary = {}
	for id: String in DirAccess.get_directories_at(ShipSpec.ASSET_ROOT):
		var entry: Dictionary = MeshAssets.read_manifest(id).get("mesh", {})
		if not String(entry.get("file", "")).is_empty():
			out[id] = entry
	return out


func test_a_hull_without_levels_is_caught() -> void:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 64
	sphere.rings = 32
	var whole := ArrayMesh.new()
	whole.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sphere.get_mesh_arrays())
	var counts: Dictionary = lod_counts(whole)
	assert_eq(counts["levels"], 0, "a mesh built from arrays has no levels")
	assert_eq(counts["coarsest"], counts["full"])


func test_every_hull_has_levels_of_detail() -> void:
	var all: Dictionary = hulls()
	assert_gt(all.size(), 20, GEN_ASSETS_HINT)
	var checked: int = 0
	for id: String in all:
		var mesh := MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join(id), all[id]) as ArrayMesh
		if mesh == null:
			fail_test("%s: not loaded (%s)" % [id, GEN_ASSETS_HINT])
			continue
		var counts: Dictionary = lod_counts(mesh)
		if int(counts["full"]) < MIN_TRIANGLES:
			continue
		checked += 1
		assert_gt(int(counts["levels"]), 0, "%s: %d triangles and no import levels of detail" % [id, counts["full"]])
		assert_lte(float(counts["coarsest"]), COARSEST_SHARE * float(counts["full"]),
				"%s: its coarsest level keeps %d of %d triangles" % [id, counts["coarsest"], counts["full"]])
	assert_gt(checked, 20, "the hulls above %d triangles" % MIN_TRIANGLES)
