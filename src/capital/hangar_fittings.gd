class_name HangarFittings
extends Node3D
## What a capital's bay is lined with, for a hull whose own maps are too coarse to pass at a few meters (the Victory's): a second model in
## the hull's frame, named in the bay's `fittings` in `hardpoints.json` (`mesh`, its maps, and `parts`: a `file` each, and whether it is
## `sunlit`). The other parts are drawn on the layer the star's light leaves out, as every hall is. Its lamps glow, and most of their light is
## painted on; the ones that light craft are the bay's own (`CapitalBayLamps`).

## Farther off than this it is not drawn, m: its lamps are under a pixel wide.
const SEEN_M: float = 6000.0

## The drawn parts, by the name each has in `parts`.
var parts: Dictionary[String, MeshInstance3D] = {}


## The lining of the bays in `hardpoints`, its meshes under `dir`; null for a hull whose bays have none.
static func make(hardpoints: Dictionary, dir: String) -> HangarFittings:
	var made := HangarFittings.new()
	made.name = "Fittings"
	for raw: Variant in hardpoints.get("bays", []) if hardpoints.get("bays") is Array else []:
		var fittings: Variant = (raw as Dictionary).get("fittings") if raw is Dictionary else null
		if fittings is Dictionary:
			for part: Dictionary in fittings["parts"]:
				made._add(dir, fittings["mesh"], part)
	if made.parts.is_empty():
		made.free()
		return null
	return made


func _add(dir: String, mesh_entry: Dictionary, part: Dictionary) -> void:
	var node := MeshInstance3D.new()
	node.name = str(part["part"]).to_pascal_case()
	node.mesh = MeshAssets.section_mesh(dir, mesh_entry, str(part["file"]))
	node.layers = InteriorLight.OUTSIDE_LAYER if bool(part["sunlit"]) else LightRig.INTERIOR_LAYER
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.visibility_range_end = SEEN_M
	add_child(node)
	parts[str(part["part"])] = node


## The parts behind a door, which stay lit with the ship's outside lights switched off: nobody sees in while it is shut.
func inner_nodes() -> Array[Node]:
	var out: Array[Node] = []
	if parts.has("hall"):
		out.append(parts["hall"])
	return out
