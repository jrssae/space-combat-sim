class_name CapitalTubeRounds
extends MultiMeshInstance3D
## The rounds that show in a launcher's open tubes: one picture in each tube that is loaded, gone when it fires and back when it is
## loaded again. A launcher's hardpoint names their model (`round_rig`) and where each tube ends (`tube_mouths`). One drawing for all the
## tubes of a ship, on its hull's picture, so it goes wherever that goes.

const NODE_NAME: StringName = &"TubeRounds"
## They draw this far, m, as the rounds in a turning housing do.
const SEEN_M: float = CapitalGunPair.ROUNDS_SEEN_M

# The launchers by name: `{name, section, first, count}`, where their tubes start among the places.
var _launchers: Array[Dictionary] = []
var _places: PackedVector3Array = []
# Which of the places hold a round, a bit each.
var _shown: int = 0


## Gives `ship` its rounds from its launchers `mounts` (`CapitalGunMounts`), in place of those it had, every tube loaded.
static func add_to(ship: CapitalShip, mounts: Array[Dictionary]) -> void:
	var old: CapitalTubeRounds = of(ship)
	if old != null:
		old.free()
	var made := CapitalTubeRounds.new()
	var model: String = ""
	for m: Dictionary in mounts:
		var mouths: PackedVector3Array = m.get("tube_mouths", PackedVector3Array())
		if mouths.is_empty() or str(m.get("round_rig", "")).is_empty() or int(m.get("tubes", 0)) <= 0:
			continue
		model = m["round_rig"]
		made._launchers.append({"name": str(m["name"]), "section": str(m["section"]), "first": made._places.size(), "count": mouths.size()})
		for at: Vector3 in mouths:
			made._places.append((m["position"] as Vector3) + at)
	var mesh: Mesh = _mesh_of(model) if not model.is_empty() and ship.hull_piece != null else null
	if mesh == null:
		made.free()
		return
	made.name = NODE_NAME
	made.visibility_range_end = SEEN_M
	made.multimesh = MultiMesh.new()
	made.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	made.multimesh.mesh = mesh
	made.multimesh.instance_count = made._places.size()
	made._draw((1 << made._places.size()) - 1)
	ship.hull_piece.add_child(made)


## The rounds that show on `ship`, or null for one without.
static func of(ship: CapitalShip) -> CapitalTubeRounds:
	return ship.hull_piece.get_node_or_null(NodePath(NODE_NAME)) as CapitalTubeRounds if ship.hull_piece != null else null


## The tubes of launcher `mount` whose bits are set in `loaded` hold a round now.
func show_loaded(mount: String, loaded: int) -> void:
	for launcher: Dictionary in _launchers:
		if launcher["name"] == mount:
			var mask: int = (1 << int(launcher["count"])) - 1
			var all: int = _shown & ~(mask << int(launcher["first"])) | (loaded & mask) << int(launcher["first"])
			if all != _shown:
				_draw(all)


## Which tubes of launcher `mount` show a round, a bit each (a readout for tests).
func shown(mount: String) -> int:
	for launcher: Dictionary in _launchers:
		if launcher["name"] == mount:
			return _shown >> int(launcher["first"]) & (1 << int(launcher["count"])) - 1
	return 0


## What rides on the chunk of `section` when its ship breaks up, as `CapitalGunPair.remains` gives it.
func remains(section: String) -> Dictionary:
	var meshes: Array[Dictionary] = []
	for launcher: Dictionary in _launchers:
		if launcher["section"] != section:
			continue
		for k: int in range(int(launcher["first"]), int(launcher["first"]) + int(launcher["count"])):
			if _shown >> k & 1:
				meshes.append({"mesh": multimesh.mesh, "transform": Transform3D(Basis.IDENTITY, _places[k])})
	return {"shapes": [] as Array[Dictionary], "meshes": meshes}


# An empty tube's picture is drawn with no size at all.
func _draw(all: int) -> void:
	_shown = all
	for k: int in _places.size():
		var size: Vector3 = Vector3.ONE if all >> k & 1 else Vector3.ZERO
		MultiMeshUpload.set_instance_transform(multimesh, k, Transform3D(Basis.from_scale(size), _places[k]))


static func _mesh_of(model: String) -> Mesh:
	var rig: Dictionary = TurretRig.entry_of(model)
	for node: Dictionary in rig.get("rig", []):
		return MeshAssets.section_mesh(ShipSpec.ASSET_ROOT.path_join(model), rig.get("mesh", {}), str(node.get("file", "")))
	push_warning("CapitalTubeRounds: %s is not generated; run scripts/gen_assets.sh, then import" % model)
	return null
