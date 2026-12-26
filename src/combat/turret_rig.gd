class_name TurretRig
extends RefCounted
## The moving parts of a turret that stows (a defense grid turret behind its doors): the nodes its model's manifest names
## (`turret.rig`: the housing, the doors, the carriage, each head's yaw and pitch, and extras such as a shield), built under a
## `TurretMount` and posed from the core's row once a frame. The core holds the state (how far the turret is deployed, its aim,
## the charge before a shot); this only shows it.
##
## Each node is one cut of the model about its own origin (`tools/procgen/parts/grid_turret_kit.py`). A node may move with the
## deployment over a share of it (`motion.t`), eased: `slide` from one offset to another, `hinge` about an axis, or `scale`.
## The mount's own `yaw` and `pitch` holders become the first head's, on the carriage, so everything that reads them (the
## muzzle flashes) rides with the gun; a second head gets holders of its own and turns with the first.

const MOUNT: String = "mount"
const YAW: String = "yaw"
const PITCH: String = "pitch"
## The numbers a slot in the core's `turret_poses`: azimuth, elevation, share deployed, charge, next barrel.
const POSE_STRIDE: int = 5
## The lens glow's colour scale against the turret's bolts and its size against the lens (a charged lens blooms past its rim).
const GLOW_SIZE: float = 3.2
const GLOW_MATERIAL: Material = preload("res://assets/materials/muzzle_flash.tres")

## The model's asset and its numbers, as the manifest gives them (metres, degrees, seconds).
var asset_id: String = ""
## Each head's place on the carriage, the trunnion in a head's yaw frame and the muzzles in its pitch frame, in firing order.
var heads: Array[Vector3] = []
var trunnion: Vector3 = Vector3.ZERO
var muzzles: Array[Vector3] = []
## How many barrels of each head fire together.
var volley: int = 1
## The lenses that glow while the gun charges, in the pitch frame, and each muzzle's radius.
var lenses: Array[Vector3] = []
var muzzle_radius_m: float = 0.5
var deploy_s: float = 2.0
var park_elevation_deg: float = 0.0
var unpark_at: float = 1.0
## How far a head turns to each side of its rest (180: all round) and how high its barrels lift.
var traverse_deg: float = 180.0
var max_elevation_deg: float = 90.0
var arc_deg: float = 200.0
## What the model shows now: the share deployed (0 stowed, 1 out) and the charge before a shot (0 to 1).
var deploy: float = -1.0
var charge: float = 0.0
## The barrel that fires next (the first of its volley): the lenses of that volley alone glow with the charge.
var next_barrel: int = 0
## The glow's colour at full charge.
var glow_color: Color = Color(1.0, 1.0, 1.0)

# The turret entries read so far, by asset id (empty for an asset with no rig).
static var _entries: Dictionary[String, Dictionary] = {}

# Every head's holders; the first are the mount's own.
var _yaws: Array[Node3D] = []
var _pitches: Array[Node3D] = []
# The nodes that move with the deployment: `{node, at, motion}`.
var _moving: Array[Dictionary] = []
# The nodes every head shares (what is not under a yaw node), while the heads are built.
var _shared: Dictionary[String, Node3D] = {}
var _glows: Array[MeshInstance3D] = []
var _glow_material: StandardMaterial3D = null
# The aim the heads `turn` moves show (NAN: none yet).
var _shown_azimuth: float = NAN
var _shown_elevation: float = NAN


## The manifest's `turret` entry of `asset_id` when it is a rig, else empty.
static func entry_of(p_asset_id: String) -> Dictionary:
	if not _entries.has(p_asset_id):
		var entry: Dictionary = MeshAssets.read_manifest(p_asset_id).get("turret", {})
		_entries[p_asset_id] = entry if entry.get("rig") is Array else {}
	return _entries[p_asset_id]


## Builds `asset_id`'s rig under `mount` (its numbers alone when the meshes are not imported, so the core is told the same
## turret either way); null when the asset has no rig.
static func build(mount: TurretMount, p_asset_id: String) -> TurretRig:
	var entry: Dictionary = entry_of(p_asset_id)
	if entry.is_empty():
		return null
	var rig := TurretRig.new()
	rig.asset_id = p_asset_id
	rig._read(entry)
	rig._build(mount, entry)
	rig.pose(1.0, 0.0)
	return rig


## Shows the turret a share `p_deploy` deployed and `p_charge` charged, with `p_next` the barrel that fires next (the frame
## pass, from the core's row).
func pose(p_deploy: float, p_charge: float, p_next: int = 0) -> void:
	if not is_equal_approx(p_deploy, deploy):
		deploy = p_deploy
		for item: Dictionary in _moving:
			move(item["node"], item["at"], item["motion"], deploy)
	if not is_equal_approx(p_charge, charge) or p_next != next_barrel:
		charge = p_charge
		next_barrel = p_next
		_show_charge()


## Turns every head but the mount's own to an azimuth and elevation (rad), unless they show it already; `TurretMount.turn_to` turns the first.
func turn(azimuth: float, elevation: float) -> void:
	if azimuth == _shown_azimuth and elevation == _shown_elevation:
		return
	_shown_azimuth = azimuth
	_shown_elevation = elevation
	for k: int in range(1, _yaws.size()):
		_yaws[k].rotation = Vector3(0.0, azimuth, 0.0)
		_pitches[k].rotation = Vector3(elevation, 0.0, 0.0)


## The pitch holder of the head that carries barrel `barrel` (the core's index: the head times the muzzles a head, plus the
## muzzle), and that muzzle in its frame.
func barrel_holder(barrel: int) -> Node3D:
	var head: int = clampi(barrel / maxi(muzzles.size(), 1), 0, _pitches.size() - 1) if not _pitches.is_empty() else 0
	return _pitches[head] if not _pitches.is_empty() else null


func barrel_muzzle(barrel: int) -> Vector3:
	return muzzles[posmod(barrel, muzzles.size())] if not muzzles.is_empty() else Vector3.ZERO


## How many heads the model has.
func head_count() -> int:
	return maxi(heads.size(), 1)


## The node the rig built for `node_name` (the first head's for a head's node), or null: for the tests.
func node(mount: TurretMount, node_name: String) -> Node3D:
	return mount.find_child("Rig_%s" % node_name, true, false) as Node3D


# The share of a motion done at a share `p_deploy` of the deployment, eased (the generator's `eased`).
static func share_of(motion: Dictionary, p_deploy: float) -> float:
	var span: Array = motion.get("t", [0.0, 1.0])
	var x: float = clampf((p_deploy - float(span[0])) / maxf(float(span[1]) - float(span[0]), 1e-6), 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


## Puts `target`, at rest `at`, where its `motion` has it at a share `p_deploy` of the deployment.
static func move(target: Node3D, at: Vector3, motion: Dictionary, p_deploy: float) -> void:
	var share: float = share_of(motion, p_deploy)
	match String(motion.get("kind", "")):
		"slide":
			target.position = at + _vec3(motion.get("from")).lerp(_vec3(motion.get("to")), share)
		"hinge":
			var degrees: float = lerpf(float(motion.get("from_deg", 0.0)), float(motion.get("to_deg", 0.0)), share)
			target.basis = Basis(_vec3(motion.get("axis")).normalized(), deg_to_rad(degrees))
		"scale":
			target.scale = _vec3(motion.get("from")).lerp(_vec3(motion.get("to")), share)


func _read(entry: Dictionary) -> void:
	for h: Variant in entry.get("heads", []):
		heads.append(_vec3(h))
	if heads.is_empty():
		heads.append(Vector3.ZERO)
	trunnion = _vec3(entry.get("trunnion"))
	for m: Variant in entry.get("pitch_muzzles", []):
		muzzles.append(_vec3(m))
	for l: Variant in entry.get("lenses", []):
		lenses.append(_vec3(l))
	volley = maxi(int(entry.get("volley", 1)), 1)
	muzzle_radius_m = float(entry.get("muzzle_radius_m", muzzle_radius_m))
	deploy_s = float(entry.get("deploy_s", deploy_s))
	park_elevation_deg = float(entry.get("park_elevation_deg", 0.0))
	unpark_at = float(entry.get("unpark_at", 1.0))
	traverse_deg = float(entry.get("traverse_deg", 180.0))
	max_elevation_deg = float(entry.get("max_elevation_deg", 90.0))
	arc_deg = float(entry.get("arc_deg", arc_deg))


# The nodes, parents first as the manifest lists them. A head's nodes (the yaw node and everything under it) are built once
# per head.
func _build(mount: TurretMount, entry: Dictionary) -> void:
	var dir: String = ShipSpec.ASSET_ROOT.path_join(asset_id)
	var under_yaw: Dictionary[String, bool] = {YAW: true}
	for item: Dictionary in entry["rig"]:
		if under_yaw.has(String(item.get("parent", MOUNT))):
			under_yaw[String(item["name"])] = true
	for head: int in heads.size():
		var placed: Dictionary[String, Node3D] = {MOUNT: mount}
		if head > 0:
			for shared: String in _shared:
				placed[shared] = _shared[shared]
		for item: Dictionary in entry["rig"]:
			var node_name: String = String(item["name"])
			if head > 0 and not under_yaw.has(node_name):
				continue
			var parent: Node3D = placed.get(String(item.get("parent", MOUNT)), mount)
			var holder: Node3D = _holder(mount, node_name, head)
			if holder.get_parent() != parent:
				if holder.get_parent() != null:
					holder.get_parent().remove_child(holder)
				parent.add_child(holder)
			var at: Vector3 = heads[head] if node_name == YAW else _vec3(item.get("origin"))
			holder.position = at
			var mesh: Mesh = MeshAssets.section_mesh(dir, entry.get("mesh", {}), String(item.get("file", "")))
			if mesh != null:
				var part := MeshInstance3D.new()
				part.name = "Mesh"
				part.mesh = mesh
				holder.add_child(part)
			if item.get("motion") is Dictionary:
				_moving.append({"node": holder, "at": at, "motion": item["motion"]})
			placed[node_name] = holder
			if head == 0 and not under_yaw.has(node_name):
				_shared[node_name] = holder
		_add_glows(_pitches[head] if head < _pitches.size() else null)
	_shared.clear()


# The holder for one node of one head: the mount's own yaw and pitch for the first head's, a new node for any other.
func _holder(mount: TurretMount, node_name: String, head: int) -> Node3D:
	var holder: Node3D = null
	if node_name == YAW and head == 0:
		holder = mount.yaw
	elif node_name == PITCH and head == 0:
		holder = mount.pitch
	else:
		holder = Node3D.new()
		holder.name = "Rig_%s" % node_name if head == 0 else "Rig_%s_%d" % [node_name, head + 1]
	if node_name == YAW:
		_yaws.append(holder)
	elif node_name == PITCH:
		_pitches.append(holder)
	return holder


# A glow at each lens of one head: a billboard that brightens with the charge.
func _add_glows(pitch_holder: Node3D) -> void:
	if pitch_holder == null or lenses.is_empty():
		return
	if _glow_material == null:
		_glow_material = GLOW_MATERIAL.duplicate() as StandardMaterial3D
		_glow_material.emission_enabled = false  # the charge alone sets how bright it is
	for lens: Vector3 in lenses:
		var glow := MeshInstance3D.new()
		glow.name = "LensGlow%d" % _glows.size()
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * muzzle_radius_m * GLOW_SIZE
		glow.mesh = quad
		glow.material_override = _glow_material
		glow.position = lens
		glow.visible = false
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pitch_holder.add_child(glow)
		_glows.append(glow)


func _show_charge() -> void:
	var on: bool = charge > 0.01
	if _glow_material != null:
		var c: Color = glow_color * (0.3 + 1.7 * charge * charge)
		_glow_material.albedo_color = Color(c.r, c.g, c.b, clampf(charge, 0.0, 1.0))
	for i: int in _glows.size():
		_glows[i].visible = on and glows_now(i % lenses.size())
		_glows[i].scale = Vector3.ONE * (0.45 + 0.55 * charge)


## Whether lens `lens` is one that glows for the coming shot: with a lens a barrel, only the barrels about to fire; a gun
## with one lens for all its fire, that one.
func glows_now(lens: int) -> bool:
	if lenses.size() != muzzles.size() or muzzles.is_empty():
		return true
	return posmod(lens - next_barrel, muzzles.size()) < maxi(volley, 1)


static func _vec3(v: Variant) -> Vector3:
	var a: Array = v if v is Array else []
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a.size() >= 3 else Vector3.ZERO
