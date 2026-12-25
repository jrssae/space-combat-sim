class_name HullFarMesh
extends MeshInstance3D
## A ship's far mesh (M10-T135): what a hull whose asset lists a far level draws past `FarMeshRange`'s swap distance. A sibling of the
## ship's `Hull` node (Godot refuses a visibility parent that is the hull's own child): the hull is its visibility dependent, so
## the hull stops drawing once this is opaque and comes back as it starts to fade, with no script per frame. It follows the hull's
## `visible` (a far dot, cargo work hiding the hull), which is the only thing it reads from it.

const NODE_NAME: String = "HullFar"

var _hull: MeshInstance3D = null


## Draws `p_mesh` for `p_hull`, swapped in as `lod` says (`FarSwaps`).
func attach(p_hull: MeshInstance3D, p_mesh: Mesh, lod: Dictionary) -> void:
	name = NODE_NAME
	_hull = p_hull
	mesh = p_mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_hull.visibility_parent = _hull.get_path_to(self)
	_hull.visibility_changed.connect(follow_hull)
	FarSwaps.add(self, lod)


## Stops being the hull's visibility parent (this node is about to go, or the ship is built as another hull).
func detach() -> void:
	if is_instance_valid(_hull):
		_hull.visibility_parent = NodePath()
		_hull.visibility_changed.disconnect(follow_hull)
	_hull = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		FarSwaps.drop(get_instance_id())


## Drawn only while the hull is, and never in the console's `full` mode (the hull at every range).
func follow_hull() -> void:
	visible = _hull != null and _hull.visible and FarMeshRange.mode != FarMeshRange.Mode.FULL
