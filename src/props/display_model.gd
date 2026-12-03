class_name DisplayModel
extends Node3D
## A craft shown standing still for a look at it (M10-T97, the maintainer 2026-12-03): the ship line-up's cargo pod and maintenance
## bot. Display only: the model and a named `Targetable` (a prop, so the target menu names it and draws its wireframe), nothing
## else. No body, no hull, no pilot, no catalogue entry, no traffic: the station's working pods and bots stay `CargoPodCraft` and
## `MaintenanceBot`, which nothing can target. Bow to -Z, standing still against the World's anchor as a buoy does.
##
## Spawn it through `World` from a scenario's `props[]` entry `{"type": "display_model", "asset": ..., "name": ...}`.

const TYPE: StringName = &"display_model"
## The assets it can show (the target menu's names for them are `TargetPreviewModel.PROP_CLASS_NAMES`).
const ASSETS: Array[String] = ["cargo_pod_craft", "maintenance_bot"]

var asset_id: String = ""
var targetable: Targetable = null


## A model of `p_asset_id` named `display_name`, ready for `World.spawn()`; its mesh is built from `asset_root` when it enters the tree.
static func create(p_asset_id: String, display_name: String) -> DisplayModel:
	var model := DisplayModel.new()
	model.asset_id = p_asset_id
	model.name = display_name.to_pascal_case().validate_node_name()
	var marker := Targetable.new()
	marker.name = "Targetable"
	marker.display_name = display_name
	marker.faction = Factions.EARTH_ALLIANCE
	marker.kind = Targetable.Kind.PROP
	marker.role = Targetable.Role.CIVILIAN
	model.targetable = marker
	model.add_child(marker)
	return model


## Builds the model under `asset_root`; false (and no model) when the asset is missing or not imported.
func build(asset_root: String = ShipSpec.ASSET_ROOT) -> bool:
	if asset_id == CargoPodRig.ASSET_ID:
		var rig := CargoPodRig.new()
		rig.name = "Rig"
		add_child(rig)
		if not rig.build(asset_root):
			return false
		rig.set_pose(0.0, 0.0, 1.0)  # neutral: barrels in, wrists level, jaws at rest
		return true
	var mesh: Mesh = preview_mesh(asset_root)
	if mesh == null:
		return false
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = mesh
	add_child(body)
	return true


## The textured mesh the target menu's wireframe draws (the pod's at rest); null when the asset is missing.
func preview_mesh(asset_root: String = ShipSpec.ASSET_ROOT) -> Mesh:
	return MeshAssets.for_asset(asset_id, asset_root)


func _init() -> void:
	add_to_group(WorldFrame.SHIFTABLE_GROUP)
	add_to_group(WorldFrame.ANCHORED_GROUP)


func _ready() -> void:
	if not build():
		push_warning("DisplayModel: no %s asset yet (run scripts/gen_assets.sh); %s stands undrawn" % [asset_id, name])
