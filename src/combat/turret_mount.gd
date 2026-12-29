class_name TurretMount
extends Node3D
## A defensive turret on a ship (M5-T21, D61): a gunner, not a pilot. The ship's brain keeps flying while its turrets pick
## their own targets. Everything a turret decides runs in the native core (`TurretRows`): the pick in the AI job one tick
## behind, the aim, gate and shot on the main thread each tick. This node is the mount's place on the ship (its origin the
## pivot, +Y its base's up, -Z the rest direction the core's azimuth starts from) and its model: `FramePasses` turns the
## model to the core's aim once a frame (no `_process` here). `ShipAssembly` builds one per `turrets[]` entry.
##
## The model hangs from two holders: `yaw` turns round the base's up by the azimuth, `pitch` (its child, at the trunnion) lifts
## by the elevation. A model's base goes under `yaw`, its barrels under `pitch`, both with the barrel along -Z at rest. The
## hull's own model is its manifest's `turret` entry (`model_for`, T27's textured mesh), pooled with the ship (D22). A model
## built in three parts (M7-T42's interceptor battery) also has a fixed pedestal, which stays on the mount itself.

## A shot left the barrel at `at` (World frame): the sound and anything else that follows a shot.
signal shot_fired(at: Vector3)
## An interceptor battery's pulse met a projectile at `point` (World frame), M7-T07 and M7-T41; `color` is the projectile's.
signal intercepted(point: Vector3, color: Color)
## The mount joined a core, its first or a new one that knows nothing of its ship yet.
signal bound

## `grid_kind` of a ship's own interceptor battery (the core's `grid_kernels::MOUNT_SHIP_BATTERY`): it guards the ship it stands on.
const SHIP_BATTERY: int = 5
## `take_only`'s id for a mount that may shoot at nothing.
const ONLY_NOTHING: int = -1

## The entry's name in `hardpoints.json`.
var mount_name: String = ""
## The cargo pod it hides in, by its break-up chunk's name (`GunPods`); "" for any other.
var pod: String = ""
## The base's up in the ship's frame, and the cone round it the barrel may point into, degrees (200: a hemisphere and 10
## degrees below the base).
var up: Vector3 = Vector3.UP
var arc_deg: float = 200.0
## m from the pivot to the barrel's tip, where a shot leaves; from the trunnion for a gun raised on one (M7-T43, `trunnion_m`).
var barrel_m: float = 3.0
var weapon: WeaponSpec = null
var faction: StringName = Factions.NEUTRAL:
	set(value):
		faction = value
		if _slot >= 0 and _sim != null and is_instance_valid(_sim) and _sim.core != null:
			for s: int in slots():
				_sim.core.set_turret_faction(s, value)

## The body the core binds the mount to (its row gives the pose each tick); null means the parent ship. The station's mounts
## hang from its visuals but bind to its frame or drum body (M7-T07).
var host: Node3D = null
## 0 a ship's turret (M5-T21); 1 to 4 one of the station grid's kinds: twin turrets, heavy cannons, interceptors or rapid guns
## (`StationGrid.Kind`, the core's `grid_kernels::MOUNT_*`); `SHIP_BATTERY` a ship's interceptors.
var grid_kind: int = 0
## An interceptor battery's barrels (M7-T41): the trunnion in the yaw frame and each muzzle in the pitch frame, metres, fired in
## turn, each recharging `barrel_recharge_s`. Empty: one barrel `barrel_m` down the axis, from the trunnion when it stands up the
## axis (M7-T43: the heavy cannon's line of fire and shots start there).
var trunnion_m: Vector3 = Vector3.ZERO
var muzzles_m: Array[Vector3] = []
var barrel_recharge_s: float = 0.0
## How long a rigged mount charges before each shot, s (its lenses glow), and whether it starts out or stowed.
var charge_s: float = 0.0
var starts_deployed: bool = true
## The one thing this mount may shoot at (`take_only`): 0 for whatever the grid's rules allow.
var only_id: int = 0
## The barrel of `muzzles_m` the latest shot left (-1 for a gun's), set before `shot_fired`.
var last_barrel: int = -1
## The rest direction (azimuth 0) in the ship's frame for a mount that looks out of a bay; zero keeps the ship's nose laid flat
## on the base (`base_basis`).
var forward: Vector3 = Vector3.ZERO
## How high the barrels rest above the base, degrees: a gun leaning on a slope resting toward its body's zenith. 0 rests them
## level (or on the arc's floor).
var rest_elevation_deg: float = 0.0
## The moving parts of a turret that stows (`TurretRig`), null for a plain turret.
var rig: TurretRig = null:
	set(value):
		rig = value
		_shown_azimuth = NAN
## Knocked out (a grid mount whose health is gone, M7-T07): the core neither picks nor fires for it, and its model goes dark.
var knocked_out: bool = false:
	set(value):
		knocked_out = value
		if _slot >= 0 and _sim != null and is_instance_valid(_sim) and _sim.core != null:
			for s: int in slots():
				_sim.core.set_turret_out(s, value)
		_show_knocked_out()

var yaw: Node3D = null
var pitch: Node3D = null
## A three-part model's pedestal, fixed to the mount (M7-T42); null for a two-part model.
var pedestal: MeshInstance3D = null
## Shots this mount fired (a readout).
var shots: int = 0

# Every mount in a tree, so the core can bind them all when it comes or goes.
static var _live: Array[TurretMount] = []
# The turret models split for their mounts, by asset id (empty when the asset has none).
static var _models: Dictionary[String, Dictionary] = {}
# The dark look every knocked-out mount shares.
static var _burnt_material: StandardMaterial3D = null

var _body: Node3D = null
var _sim: SimCore = null
var _slot: int = -1
# A split twin's second gun (a rig with two heads): its own slot in the core, which aims and picks apart from the first and
# shares this mount's casemate, doors and health. -1 for every other mount.
var _twin_slot: int = -1
# The aim the model shows (NAN: none yet, so the next one is written whatever it is).
var _shown_azimuth: float = NAN
var _shown_elevation: float = NAN


## A mount from one `Hardpoints.turrets` entry, firing `p_weapon` for `p_faction`.
static func create(entry: Dictionary, p_weapon: WeaponSpec, p_faction: StringName) -> TurretMount:
	var mount := TurretMount.new()
	mount.mount_name = String(entry.get("name", "turret"))
	mount.name = "Turret_%s" % mount.mount_name
	mount.up = entry.get("up", Vector3.UP)
	mount.arc_deg = float(entry.get("arc_deg", 200.0))
	mount.barrel_m = float(entry.get("barrel_m", 3.0))
	mount.weapon = p_weapon
	mount.faction = p_faction
	mount.transform = Transform3D(base_basis(mount.up), entry.get("position", Vector3.ZERO))
	return mount


## The mount's basis in the ship's frame: +Y the base's up, -Z the rest direction (the ship's nose laid flat on the base,
## or its top when the base faces the nose), as the core's `rest_forward` takes it.
static func base_basis(p_up: Vector3) -> Basis:
	var u: Vector3 = p_up.normalized() if not p_up.is_zero_approx() else Vector3.UP
	var flat: Vector3 = Vector3.FORWARD - u * u.dot(Vector3.FORWARD)
	if flat.length_squared() <= 1e-4:
		flat = Vector3.UP - u * u.dot(Vector3.UP)
	var forward: Vector3 = flat.normalized()
	var z: Vector3 = -forward
	return Basis(u.cross(z), u, z)


## `base_basis` with the rest direction turned to `p_forward` laid flat on the base, as the core's `set_turret_forward` takes
## it; a direction along the base's axis keeps `base_basis`.
static func base_basis_toward(p_up: Vector3, p_forward: Vector3) -> Basis:
	var u: Vector3 = p_up.normalized() if not p_up.is_zero_approx() else Vector3.UP
	var flat: Vector3 = p_forward - u * u.dot(p_forward)
	if flat.length_squared() <= 1e-8:
		return base_basis(p_up)
	var z: Vector3 = -flat.normalized()
	return Basis(u.cross(z), u, z)


func _init() -> void:
	yaw = Node3D.new()
	yaw.name = "Yaw"
	add_child(yaw)
	pitch = Node3D.new()
	pitch.name = "Pitch"
	yaw.add_child(pitch)


func _enter_tree() -> void:
	_live.append(self)
	_body = host if host != null else (get_parent() as RigidBody3D)
	_bind()
	var passes: FramePasses = FramePasses.of(self)
	if passes != null:
		passes.add_turret(self)


func _exit_tree() -> void:
	_live.erase(self)
	_unbind()
	var passes: FramePasses = FramePasses.current()
	if passes != null:
		passes.remove_turret(self)


func _notification(what: int) -> void:
	# A parked ship's turrets hold fire; back in play, each starts afresh (a new binding in the core).
	if _slot >= 0 and (what == NOTIFICATION_DISABLED or what == NOTIFICATION_ENABLED) and is_instance_valid(_sim) \
			and _sim.core != null:
		for s: int in slots():
			_sim.core.set_turret_live(s, what == NOTIFICATION_ENABLED)


## Puts a model on the mount: `base` turns with the azimuth, `barrel` (optional) lifts with the elevation too.
func set_model(base: Node3D, barrel: Node3D = null) -> void:
	_shown_azimuth = NAN
	if base != null:
		yaw.add_child(base)
	if barrel != null:
		pitch.add_child(barrel)


## Puts a model from `model_for` on the mount: its base on `yaw`, its barrels on `pitch` at the trunnion.
func use_model(model: Dictionary) -> void:
	if model.is_empty():
		return
	var trunnion: Vector3 = model["trunnion"]
	pitch.position = trunnion
	if model.has("pitch"):
		# Three parts, each from its own file; the pitch part's origin is already the trunnion.
		pedestal = _part(model["pedestal"], "Pedestal")
		add_child(pedestal)
		set_model(_part(model["yaw"], "Yoke"), _part(model["pitch"], "Barrels"))
		return
	var base := MeshInstance3D.new()
	base.name = "Base"
	base.mesh = model["base"]
	var barrel := MeshInstance3D.new()
	barrel.name = "Barrels"
	barrel.mesh = model["barrel"]
	barrel.position = -trunnion
	set_model(base, barrel)


# One part of a model as its own node.
static func _part(mesh: Mesh, part_name: String) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = part_name
	part.mesh = mesh
	return part


## The turret model an asset's manifest names (`turret`), once per asset: a model in three parts (`parts`: its pedestal, yaw and
## pitch files, M7-T42) as `pedestal`, `yaw` and `pitch`; else one mesh in the turret's frame split into `base` (what turns round
## the base) and `barrel` (the barrels, which lift too). Both with `trunnion`; empty when the asset has no turret model or a part
## is missing.
static func model_for(asset_id: String) -> Dictionary:
	if _models.has(asset_id):
		return _models[asset_id]
	var entry: Dictionary = MeshAssets.read_manifest(asset_id).get("turret", {})
	var model: Dictionary = _parts_model(asset_id, entry) if entry.has("parts") else _split_model(asset_id, entry)
	_models[asset_id] = model
	return model


## The muzzles of an asset's turret model in its pitch frame (origin at the trunnion, -Z down the barrels), metres, in firing
## order: the manifest's `pitch_muzzles` (M7-T42); empty when it names none.
static func pitch_muzzles(asset_id: String) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for m: Variant in (MeshAssets.read_manifest(asset_id).get("turret", {}) as Dictionary).get("pitch_muzzles", []):
		out.append(JsonFile.vec3(m))
	return out


## How far an asset's turret model reaches from its pivot to the muzzles, metres (the manifest's `barrel_m`), else `fallback`.
static func barrel_reach(asset_id: String, fallback: float) -> float:
	return float((MeshAssets.read_manifest(asset_id).get("turret", {}) as Dictionary).get("barrel_m", fallback))


# A three-part model: each part's own file, drawn with the whole model's maps.
static func _parts_model(asset_id: String, entry: Dictionary) -> Dictionary:
	var dir: String = ShipSpec.ASSET_ROOT.path_join(asset_id)
	var files: Dictionary = entry["parts"]
	var model: Dictionary = {"trunnion": JsonFile.vec3(entry.get("trunnion", [0.0, 0.0, 0.0]))}
	for pair: Array in [["pedestal", "base"], ["yaw", "yaw"], ["pitch", "pitch"]]:
		var mesh: Mesh = MeshAssets.section_mesh(dir, entry.get("mesh", {}), String(files.get(pair[1], "")))
		if mesh == null:
			return {}
		model[pair[0]] = mesh
	return model


# A one-mesh model split at its barrels.
static func _split_model(asset_id: String, entry: Dictionary) -> Dictionary:
	var model: Dictionary = {}
	var mesh: Mesh = null
	if not (entry.get("mesh", {}) as Dictionary).is_empty():
		mesh = MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join(asset_id), entry["mesh"])
	if mesh != null:
		var trunnion: Vector3 = JsonFile.vec3(entry.get("trunnion", [0.0, 0.0, 0.0]))
		var muzzles: Array[Vector3] = []
		for m: Variant in entry.get("muzzles", []):
			muzzles.append(JsonFile.vec3(m))
		var parts: Array[ArrayMesh] = split_barrels(mesh, muzzles, trunnion)
		model = {"base": parts[0], "barrel": parts[1], "trunnion": trunnion}
	return model


## A turret mesh split into what turns round the base and the barrels: a triangle is a barrel's when every corner lies within
## a barrel's reach of a muzzle's axis (along -Z through the muzzle) between the muzzle and the trunnion, and it is a barrel's
## side (facing across the axis) or one of its flat rings (all at one depth), not the dome its root sinks into. Public for the
## tests.
static func split_barrels(mesh: Mesh, muzzles: Array[Vector3], trunnion: Vector3) -> Array[ArrayMesh]:
	var base := ArrayMesh.new()
	var barrel := ArrayMesh.new()
	# The barrels sit a fifth of their spacing in radius (the generator's proportions); the reach leaves room for the brake.
	var reach: float = 0.3 * muzzles[0].distance_to(muzzles[1]) if muzzles.size() >= 2 else 0.0
	for s: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			indices.resize(vertices.size())
			for i: int in vertices.size():
				indices[i] = i
		var on_barrel := PackedByteArray()
		on_barrel.resize(vertices.size())
		for i: int in vertices.size():
			var v: Vector3 = vertices[i]
			for m: Vector3 in muzzles:
				if reach > 0.0 and v.z >= m.z - 1e-3 and v.z <= trunnion.z and Vector2(v.x - m.x, v.y - m.y).length() <= reach:
					on_barrel[i] = 1
					break
		var kept := PackedInt32Array()
		var lifted := PackedInt32Array()
		for t: int in range(0, indices.size() - 2, 3):
			var a: int = indices[t]
			var b: int = indices[t + 1]
			var c: int = indices[t + 2]
			var into: PackedInt32Array = kept
			if on_barrel[a] == 1 and on_barrel[b] == 1 and on_barrel[c] == 1 \
					and _barrel_shaped(vertices[a], vertices[b], vertices[c]):
				into = lifted
			into.append(a)
			into.append(b)
			into.append(c)
		for pair: Array in [[base, kept], [barrel, lifted]]:
			var target: ArrayMesh = pair[0]
			if (pair[1] as PackedInt32Array).is_empty():
				continue
			var part: Array = arrays.duplicate()
			part[Mesh.ARRAY_INDEX] = pair[1]
			target.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part)
			target.surface_set_material(target.get_surface_count() - 1, mesh.surface_get_material(s))
	return [base, barrel]


# A barrel's face: its side runs along the axis, its rings (the brake's step, the muzzle, the root) lie at one depth.
static func _barrel_shaped(a: Vector3, b: Vector3, c: Vector3) -> bool:
	if absf(a.z - b.z) < 1e-4 and absf(a.z - c.z) < 1e-4:
		return true
	var n: Vector3 = (b - a).cross(c - a)
	return n.length_squared() > 1e-12 and absf(n.normalized().z) < 0.2


# A knocked-out mount's model is dark (burnt), its own look when repaired.
func _show_knocked_out() -> void:
	var look: Material = _burnt() if knocked_out else null
	if pedestal != null:
		pedestal.material_override = look
	if rig != null:  # a rig's parts hang at any depth under the mount; its lens glows keep their own look
		for node: Node in find_children("*", "MeshInstance3D", true, false):
			if not String(node.name).begins_with("LensGlow"):
				(node as MeshInstance3D).material_override = look
		return
	for holder: Node3D in [yaw, pitch]:
		for child: Node in holder.get_children():
			var mesh := child as MeshInstance3D
			if mesh != null:
				mesh.material_override = look


static func _burnt() -> StandardMaterial3D:
	if _burnt_material == null:
		_burnt_material = StandardMaterial3D.new()
		_burnt_material.albedo_color = Color(0.04, 0.035, 0.03)
		_burnt_material.roughness = 1.0
	return _burnt_material


## Turns the model to an azimuth and elevation (rad), as the core's row holds them (the frame pass calls it). An aim it shows already is
## not written again.
func turn_to(azimuth: float, elevation: float) -> void:
	if azimuth != _shown_azimuth or elevation != _shown_elevation:
		_shown_azimuth = azimuth
		_shown_elevation = elevation
		yaw.rotation = Vector3(0.0, azimuth, 0.0)
		pitch.rotation = Vector3(elevation, 0.0, 0.0)
	if rig != null and _twin_slot < 0:
		rig.turn(azimuth, elevation)


## Turns a split twin's second gun to its own azimuth and elevation (rad), as the core's row for `twin_slot` holds them.
func turn_twin_to(azimuth: float, elevation: float) -> void:
	if rig != null:
		rig.turn(azimuth, elevation)


## Whether the mount is called out (`out`) or stowed behind its doors; only a mount whose rig stows answers. The core moves it
## and the frame pass shows it.
func set_deployed(out: bool) -> bool:
	var sim: SimCore = bound_sim()
	if sim == null:
		return false
	var answered: bool = bool(sim.core.set_turret_deployed(_slot, out))
	if _twin_slot >= 0:
		sim.core.set_turret_deployed(_twin_slot, out)
	return answered


## The mount's rig in the core (`ScsSimCore.turret_rig`: `deploy`, `want`, `ready`, `charge`, ...); empty for a plain turret or
## an unbound one.
func rig_state() -> Dictionary:
	var sim: SimCore = bound_sim()
	return sim.core.turret_rig(_slot, sim.turrets.now_s) if sim != null else {}


## Tells the mount the one thing it may shoot at: a gun the body with this instance id, an interceptor battery the
## projectiles of this shooter id. `ONLY_NOTHING` lets it take nothing; 0 gives it back to the grid's rules. A split twin's
## second gun takes `second_id` instead when it is given (not 0).
func take_only(id: int, second_id: int = 0) -> void:
	only_id = id
	if _slot >= 0 and is_instance_valid(_sim) and _sim.core != null:
		_sim.core.set_turret_only(_slot, id)
		if _twin_slot >= 0:
			_sim.core.set_turret_only(_twin_slot, second_id if second_id != 0 else id)


## The core's slot for this mount, -1 when unbound.
func slot() -> int:
	return _slot


## A split twin's second gun's slot in the core (`TurretRows.register_grid` binds it), -1 for any other mount.
func twin_slot() -> int:
	return _twin_slot


## Every slot this mount holds in the core: its own and a split twin's second gun's.
func slots() -> PackedInt32Array:
	var out := PackedInt32Array()
	if _slot >= 0:
		out.append(_slot)
	if _twin_slot >= 0:
		out.append(_twin_slot)
	return out


## Binds a split twin's second gun to slot `s` (`TurretRows`).
func bind_twin(s: int) -> void:
	_twin_slot = s


## The core this mount is bound to, or null.
func bound_sim() -> SimCore:
	return _sim if _slot >= 0 and is_instance_valid(_sim) else null


## The core fired a shot from this mount (`TurretRows.step`): from `barrel` of a battery's `muzzles_m`, -1 for a gun.
func on_fired(at: Vector3, barrel: int = -1) -> void:
	shots += 1
	last_barrel = barrel
	shot_fired.emit(at)


## A pulse of this mount's battery met a projectile of colour `color` at `point` (`TurretRows.step`).
func on_intercepted(point: Vector3, color: Color) -> void:
	intercepted.emit(point, color)


## Binds every mount to the core, as the core stands now (it came or went).
static func rebind_all() -> void:
	for mount: TurretMount in _live:
		if is_instance_valid(mount):
			mount._bind()


# Joins the core's mounts (a turret's shot is a bolt row); without a core the turret holds fire.
func _bind() -> void:
	var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
	if sim == null or sim.turrets == null or not sim.bolt_rows_on() or _body == null or weapon == null:
		_unbind()
		return
	if _slot >= 0 and _sim == sim:
		return
	_unbind()
	var slot_now: int = sim.turrets.register(self, _body.get_instance_id(), weapon, faction) if grid_kind == 0 or grid_kind == SHIP_BATTERY \
			else sim.turrets.register_grid(self, _body.get_instance_id(), weapon, faction, grid_kind)
	if slot_now < 0:
		return
	_sim = sim
	_slot = slot_now
	for s: int in slots():
		if knocked_out:
			_sim.core.set_turret_out(s, true)
		if not can_process():
			_sim.core.set_turret_live(s, false)
	bound.emit()


func _unbind() -> void:
	if _slot >= 0 and is_instance_valid(_sim) and _sim.turrets != null:
		for s: int in slots():
			_sim.turrets.unregister(s)
	_slot = -1
	_twin_slot = -1
	_sim = null
