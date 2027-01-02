class_name CapitalGunPair
extends CapitalRotor
## A pair of guns that turns on a capital's hull (`CapitalGunArcs`): the model its mount names (`rig`), drawn and solid where the
## native rows aim it. Built like a rotating section, with a body and a hit surface of its own whose hits are the capital's, but
## posed by `aimed` each tick instead of spinning. Its body's frame stands on the tilting pin with the ship's own axes while the pair
## is at rest, so a hit on it is placed on the ship as it was built; its shapes are the model's `collision` (the tilting frame).
## A turret's housing, which turns but never tilts, is a second such body beside it (`housing`), with no picture of its own; what goes round
## by itself on it is a third (`CapitalGunCrest`). The rounds that lie in a housing (`CapitalGunHouse`) are drawn until they are fired.

## The pieces of the model's `collision`: the shapes of what tilts, and of the housing that only turns.
const SHAPES_PIECE: String = "pair"
const HOUSING_PIECE: String = "carriage"
## Its picture draws until its length spans no more than this, rad: past the hull's far mesh, which has no such pair. A model as big
## as a part of the hull names a smaller one (`seen_rad`), so that its ship keeps its outline.
const SEEN_RAD: float = 0.005
## Numbers `fold_lines` gives a line.
const LINE_LEN: int = 7
## The rounds in a housing draw this far, m.
const ROUNDS_SEEN_M: float = 3500.0

## The hardpoint it stands on, and that hardpoint's section.
var mount: String = ""
var section: String = ""
## Where the rows aim it, azimuth and elevation (rad) in its arc's frame, and the azimuth it rests at. Its body's frame has the ship's
## axes with the barrels level there, whatever tilt they rest at.
var aimed: Vector2 = Vector2.ZERO
var rest: float = 0.0
## The housing under it, null when its model has none that is solid; and whether this body is one.
var housing: CapitalGunPair = null
var turns_only: bool = false
## How far up it stands, 0 folded on the hull to 1; always 1 for a pair that never folds. Only its picture folds: it is as solid folded.
var raised: float = 1.0
## Where in the tilting frame the axis lies that it goes round by itself, and how fast; none for a gun.
var axle: Vector3 = Vector3.ZERO
var own_spin_rad_s: float = 0.0

var _at: Vector3 = Vector3.ZERO
var _up: Vector3 = Vector3.UP
var _zero: Vector3 = Vector3.FORWARD
var _trunnion: Vector3 = Vector3.ZERO
var _unrest: Basis = Basis.IDENTITY
# Its pose this tick, the one before (the picture moves between them) and the one last drawn.
var _now: Vector2 = Vector2.ZERO
var _was: Vector2 = Vector2.ZERO
var _drawn: Vector2 = Vector2.INF
var _drawn_size: float = 1.0
var _was_raised: float = 1.0
var _now_raised: float = 1.0
var _drawn_raised: float = -1.0
var _pitch: Node3D = null
# What moves as it unfolds: `{node, at, motion}`, as `TurretRig` moves it.
var _moving: Array[Dictionary] = []
var _volumes: int = 0
# The rounds it shows by weapon, in the order they are fired.
var _rounds: Dictionary[String, Array] = {}


## Every turning pair of `ship`'s hardpoints whose model is generated, added to it at rest.
static func add_to(ship: CapitalShip) -> void:
	for raw: Variant in ship.hardpoints().get("weapons", []) + ship.hardpoints().get("gun_houses", []):
		if not raw is Dictionary or not CapitalGunArcs.has_arc(raw as Dictionary) or (raw as Dictionary).has(CapitalGunArcs.HOUSING_OF):
			continue
		var entry: Dictionary = raw
		var rig: Dictionary = TurretRig.entry_of(str(entry.get("rig", "")))
		var solid: Dictionary = CollisionPieces.for_asset(str(entry.get("rig", ""))).piece(SHAPES_PIECE)
		if rig.is_empty() or solid.is_empty():
			push_warning("CapitalGunPair: %s's model %s is not generated; run scripts/gen_assets.sh, then import" % [
					entry.get("name", ""), entry.get("rig", "")])
			continue
		var pair: CapitalGunPair = _of(ship, entry, rig, solid)
		_join(ship, pair)
		var under: Dictionary = CollisionPieces.for_asset(str(entry["rig"])).piece(HOUSING_PIECE)
		if not under.is_empty():
			pair.housing = _of(ship, entry, rig, under, true)
			_join(ship, pair.housing)
		var crest: CapitalGunCrest = CapitalGunCrest.on_gun(ship, entry, rig)
		if crest != null:
			_join(ship, crest)


## Hands each of `ship`'s pairs its angles from `poses` (the rows' `arc_poses`), `names` the mounts they are for, in order.
static func aim_all(ship: CapitalShip, names: PackedStringArray, poses: PackedFloat64Array) -> void:
	for pair: CapitalGunPair in ship.gun_pairs:
		var k: int = 2 * names.find(pair.mount)
		if k >= 0 and k + 1 < poses.size():
			pair.aimed = Vector2(poses[k], poses[k + 1])


## Hands each of `ship`'s folding turrets how far up it is, from `lines` (the rows' `fold_lines`), `names` the mounts they are for.
static func raise_all(ship: CapitalShip, names: PackedStringArray, lines: PackedFloat64Array) -> void:
	for pair: CapitalGunPair in ship.gun_pairs:
		var k: int = LINE_LEN * names.find(pair.mount)
		if k >= 0 and k < lines.size():
			pair.raised = lines[k]


## `ship` has `left` rounds of `weapon` in its housing: the ones fired are gone from it.
static func show_rounds(ship: CapitalShip, weapon: String, left: int) -> void:
	for pair: CapitalGunPair in ship.gun_pairs:
		var shown: Array = pair._rounds.get(weapon, [])
		for k: int in shown.size():
			(shown[k] as MeshInstance3D).visible = k >= shown.size() - left


## Its model's tilting frame on the ship at `turn` (azimuth, elevation): its muzzles and collision are given in it.
func tilted(turn: Vector2) -> Transform3D:
	var yaw: Basis = CapitalGunArcs.turned(_up, _zero, turn.x)
	return Transform3D(yaw * Basis(Vector3.RIGHT, turn.y), _at + yaw * _trunnion)


## Where its body stands on the ship at `turn`: the tilting frame (a housing: the turning one), its axes the ship's at rest.
func held(turn: Vector2) -> Transform3D:
	if turns_only:
		return Transform3D(CapitalGunArcs.turned(_up, _zero, turn.x) * _unrest, _at)
	return tilted(turn) * Transform3D(_unrest, Vector3.ZERO)


func pose_for(hull_xform: Transform3D, _turn: float) -> Transform3D:
	return hull_xform * held(_now)


func take(turn: float, near: bool, pose: Transform3D) -> void:
	_was = _now
	_was_raised = _now_raised
	_now = aimed
	_now_raised = raised
	super.take(turn, near, pose)


func hand_stand(core: Object, body_id: int, index: int) -> void:
	core.capital_set_rotor_stand(body_id, index, _at, _up, _zero, _trunnion, _unrest, turns_only, aimed)


func draw_turn(fraction: float) -> void:
	var turn := Vector2(lerp_angle(_was.x, _now.x, fraction), lerpf(_was.y, _now.y, fraction))  # by the shorter way: a turret passes 180
	var up: float = lerpf(_was_raised, _now_raised, fraction)
	if turn == _drawn and size == _drawn_size and up == _drawn_raised:
		return
	if up != _drawn_raised:
		_drawn_raised = up
		for item: Dictionary in _moving:
			TurretRig.move(item["node"], item["at"], item["motion"], up)
	_drawn = turn
	_drawn_size = size
	visual_pivot.transform = Transform3D(CapitalGunArcs.turned(_up, _zero, turn.x) * size, _at * size)
	_pitch.rotation = Vector3(turn.y, 0.0, 0.0)


## Its picture's two frames on the ship as it is drawn now: what only turns, then what tilts too (`tilts`).
func picture_poses() -> Array[Transform3D]:
	return [visual_pivot.transform, visual_pivot.transform * _in_pivot(_pitch)]


## Whether `part` of its picture tilts with the guns.
func tilts(part: MeshInstance3D) -> bool:
	return _pitch.is_ancestor_of(part)


## Where `part` of its picture stands now in the one of its two frames it rides in.
func place_of(part: MeshInstance3D) -> Transform3D:
	return _in_pivot(_pitch).affine_inverse() * _in_pivot(part) if tilts(part) else _in_pivot(part)


## What rides on its section's chunk when the ship breaks up: `{shapes, meshes}` as it stands now, the shapes as
## `CapitalSections.shapes_of` gives them and each mesh with its `transform`, in the ship's frame.
func remains() -> Dictionary:
	var stands: Transform3D = _stands_now()
	var shapes: Array[Dictionary] = []
	var meshes: Array[Dictionary] = []
	for node: Node in get_children():
		if node is CollisionShape3D:
			var shape: CollisionShape3D = node
			shapes.append({"name": "%s_%s" % [mount, shape.name], "shape": shape.shape, "transform": stands * shape.transform})
	draw_turn(1.0)
	for part: MeshInstance3D in visual_pivot.find_children("*", "MeshInstance3D", true, false):
		if part.visible:
			meshes.append({"mesh": part.mesh, "transform": visual_pivot.transform * _in_pivot(part)})
	return {"shapes": shapes, "meshes": meshes}


# Where its body stands on the ship now.
func _stands_now() -> Transform3D:
	return held(_now)


# Where `node` of its picture stands in what turns.
func _in_pivot(node: Node3D) -> Transform3D:
	var at: Transform3D = node.transform
	var parent: Node3D = node.get_parent() as Node3D
	while parent != visual_pivot:
		at = parent.transform * at
		parent = parent.get_parent() as Node3D
	return at


static func _join(ship: CapitalShip, body: CapitalGunPair) -> void:
	ship.surfaces.volume_sections[body.piece_name] = body._sections()
	ship.add_child(body.visual_pivot)
	ship.add_child(body)
	ship.rotors.append(body)
	ship.gun_pairs.append(body)


static func _of(ship: CapitalShip, entry: Dictionary, rig: Dictionary, solid: Dictionary, p_turns_only: bool = false) -> CapitalGunPair:
	var pair := CapitalGunPair.new()
	pair.turns_only = p_turns_only
	_fill(pair, ship, entry, rig, solid)
	return pair


# Makes `pair` the body of the gun on hardpoint `entry` with the shapes `solid`, and its picture.
static func _fill(pair: CapitalGunPair, ship: CapitalShip, entry: Dictionary, rig: Dictionary, solid: Dictionary) -> void:
	var turning: Dictionary = CapitalGunArcs.of_entry(entry)
	pair.mount = str(entry["name"])
	pair.section = str(entry.get("section", ""))
	pair._at = JsonFile.vec3(entry.get("position"), Vector3.ZERO)
	pair._up = turning["axis"]
	pair._zero = turning["zero"]
	pair._trunnion = JsonFile.vec3(rig.get("trunnion"), Vector3.ZERO)
	pair.rest = deg_to_rad((turning["arc"] as Dictionary)["rest_deg"])
	var rest_yaw: Basis = CapitalGunArcs.turned(pair._up, pair._zero, pair.rest)
	pair._unrest = rest_yaw.inverse()
	pair.aimed = Vector2(pair.rest, deg_to_rad((turning["arc"] as Dictionary)["rest_tilt_deg"]))
	pair._now = pair.aimed
	pair._was = pair.aimed
	if bool(entry.get("folds", false)):
		pair.raised = 0.0
		pair._was_raised = 0.0
		pair._now_raised = 0.0
	var place: Vector3 = pair._at + (Vector3.ZERO if pair.turns_only else rest_yaw * (pair._trunnion + pair.axle))
	var turned := Transform3D(rest_yaw, Vector3.ZERO)
	var shapes: Array[Dictionary] = []
	for shape: Dictionary in solid["shapes"]:
		shapes.append(_turned_shape(shape, turned))
	var volumes: Array[HitShape] = []
	for volume: HitShape in solid["hit_volumes"]:
		var copy: HitShape = volume.scaled(1.0)
		copy.transform = turned * volume.transform
		volumes.append(copy)
	var up: Vector3 = Vector3.UP if pair.own_spin_rad_s != 0.0 else Vector3.BACK
	pair.setup(ship, pair._label(), {"pivot": [place.x, place.y, place.z], "axis": [up.x, up.y, up.z], "spin_rad_s": pair.own_spin_rad_s},
			shapes, volumes)
	pair._volumes = volumes.size()
	pair._build_picture(rig if not pair.turns_only else {}, str(entry["rig"]))


# Its body's name among its ship's.
func _label() -> String:
	return ("housing_%s" if turns_only else "pair_%s") % mount


# A shape of the model's tilting frame in the body's: a hull's points themselves, as the core packs those, else its transform.
static func _turned_shape(shape: Dictionary, turned: Transform3D) -> Dictionary:
	var out: Dictionary = shape.duplicate()
	if shape["shape"] is ConvexPolygonShape3D:
		var hull_shape := ConvexPolygonShape3D.new()
		hull_shape.points = turned * (shape["shape"] as ConvexPolygonShape3D).points
		out["shape"] = hull_shape
	else:
		out["transform"] = turned * (shape["transform"] as Transform3D)
	return out


# The model's cuts: what turns only on the pivot, what tilts too on the pin, an arm's links between them on nodes of their own. A
# housing's body shows none: its pair's picture has it.
func _build_picture(rig: Dictionary, rig_id: String) -> void:
	_make_pivot()
	_pitch = Node3D.new()
	_pitch.name = "Pitch"
	_pitch.position = _trunnion
	var holders: Dictionary[String, Node3D] = {}
	for node: Dictionary in rig.get("rig", []):
		var motion: Dictionary = node["motion"] if node.get("motion") is Dictionary else {}
		if str(motion.get("kind", "")) == CapitalGunCrest.MOTION:
			continue  # a body of its own draws it
		if str(motion.get("kind", "")) == "rounds":
			_lay_rounds(node, rig, rig_id)
			continue
		var parent: Node3D = holders.get(str(node.get("parent", "")), visual_pivot)
		var holder: Node3D = parent
		if str(node["name"]) == TurretRig.PITCH:
			holder = _pitch
			if parent != visual_pivot:
				_pitch.position = JsonFile.vec3(node.get("origin"), Vector3.ZERO)
				parent.add_child(_pitch)
		elif not motion.is_empty():
			holder = Node3D.new()
			holder.position = JsonFile.vec3(node.get("origin"), Vector3.ZERO)
			parent.add_child(holder)
			holders[str(node["name"])] = holder
			_moving.append({"node": holder, "at": holder.position, "motion": motion})
		_add_part(holder, node, rig, rig_id)
	if _pitch.get_parent() == null:
		visual_pivot.add_child(_pitch)
	draw_turn(1.0)


func _make_pivot() -> void:
	visual_pivot = Node3D.new()
	visual_pivot.name = "%sPivot" % piece_name.to_pascal_case()
	visual_pivot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # posed each frame, not each tick


# The model's cut `node` under `holder`; null when it is not generated.
func _add_part(holder: Node3D, node: Dictionary, rig: Dictionary, rig_id: String) -> MeshInstance3D:
	var mesh: Mesh = MeshAssets.section_mesh(ShipSpec.ASSET_ROOT.path_join(rig_id), rig.get("mesh", {}), str(node.get("file", "")))
	if mesh == null:
		return null
	var part := MeshInstance3D.new()
	part.name = str(node["name"]).to_pascal_case()
	part.mesh = mesh
	part.visibility_range_end = float(rig.get("barrel_m", 0.0)) / float(rig.get("seen_rad", SEEN_RAD))
	holder.add_child(part, true)
	return part


# The rounds drawn by the model's cut `node`, one where each lies in the tilting frame.
func _lay_rounds(node: Dictionary, rig: Dictionary, rig_id: String) -> void:
	for lying: Dictionary in rig.get("rounds", []):
		if str(lying["node"]) != str(node["name"]):
			continue
		var laid: Array[MeshInstance3D] = []
		for at: Variant in lying["places"]:
			var part: MeshInstance3D = _add_part(_pitch, node, rig, rig_id)
			if part == null:
				return
			part.position = JsonFile.vec3(at, Vector3.ZERO)
			part.visibility_range_end = ROUNDS_SEEN_M
			laid.append(part)
		_rounds[str(lying["weapon"])] = laid


# Its mount's section, once for each of its volumes.
func _sections() -> PackedStringArray:
	var out := PackedStringArray()
	out.resize(_volumes)
	out.fill(section)
	return out
