class_name Hardpoints
extends RefCounted
## A ship's `hardpoints.json` (architecture §9.1, schema in docs/assets-starfury.md): the centre of mass, cockpit
## camera, chase anchor, gun muzzles and collision primitives, parsed into Godot types. Pure: reads a file, text or
## Dictionary and never touches the scene tree. Body frame, metres, relative to the body origin (which the generator
## puts on the hull's surface centroid, so this frame is also the rendered frame).
##
## The pod nozzles are the flight model's business: `thruster_layout()` hands the same parsed document to
## `ThrusterLayout`, so the file is read once.
##
## A malformed input is not fatal: `valid` is false and `error` says why (no `push_error` here, so tests can feed bad
## input quietly); the Ship decides whether to warn.

## Collision primitive kinds.
const TYPE_BOX: String = "box"
const TYPE_CAPSULE: String = "capsule"

## False when the input could not be read; `error` explains.
var valid: bool = false
var error: String = ""
## The parsed document, for `ThrusterLayout` and for fields this class does not model (`rcs[]`, pod radii).
var raw: Dictionary = {}
## Body-frame centre of mass (RigidBody3D `center_of_mass` with `CENTER_OF_MASS_MODE_CUSTOM`).
var center_of_mass: Vector3 = Vector3.ZERO
## Pilot eye point: origin at `cockpit_camera.position`, -Z along `forward`, +Y along `up` (a Camera3D looks down -Z).
var cockpit_camera: Transform3D = Transform3D.IDENTITY
## Ship-local chase camera offset (behind and above), handed to `CameraRig.setup`.
var chase_anchor: Vector3 = Vector3.ZERO
## One entry per gun barrel tip, in file order: `name` (String), `position` (Vector3), `direction` (unit Vector3),
## `transform` (Transform3D: origin at the tip, -Z along `direction`).
var muzzles: Array[Dictionary] = []
## One entry per collision primitive, in file order: `name` (String), `type` (`box` or `capsule`), `shape` (a new
## BoxShape3D or CapsuleShape3D) and `transform` (Transform3D: the primitive's `basis` and `position`; for a capsule
## also the turn that lays Godot's capsule axis, local Y, along the named `axis`).
var collision: Array[Dictionary] = []
## Break-up chunks (optional; M2-T04), one entry per group in file order: `name` (String), `obj` (a file name in the asset
## directory), `offset` (Vector3: the chunk's centroid in the body frame), `joint` (Vector3: where it detaches from the body, M3-T28;
## the offset when the file has none) and `mesh` (its textured mesh, a glb cut from the hull's on the hull's maps, M4-T30d; "" when
## it has none).
var chunks: Array[Dictionary] = []
## Running lights (optional; M3-T27), ship frame: `port`, `starboard` and `top` (markers), `top_lamp` (where the light on the top of the
## hull comes from), `cabin` (the cockpit glow) as Vector3, `top_lamp_range_m` and `cabin_range_m` as floats, and
## maybe `cabin_color` (the lamp over the pilot, red when not named). Empty when the file has none.
var nav_lights: Dictionary = {}
## The console's screens (optional; M3-T29), ship frame, by name: `center`, `normal` (to the pilot) and `up` as Vector3, `size` (metres) as Vector2,
## `corner` (metres cut off each corner; 0 for a rectangle), and `transform` (a screen's plane: +X the pilot's right, +Y up, +Z to the pilot).
## A screen may name its own `texels_per_m`, and a `tint` it is drawn in. Empty when the file has none.
var screens: Dictionary = {}
## The dome on the dash that holds the target's shape (optional), ship frame: `center` (Vector3) and `radius_m` (float), the ball the shape
## fits in. Empty when the file has none.
var target_dome: Dictionary = {}
## Defensive turrets (optional; M5-T21, D61), ship frame, in file order: `name` (String), `position` (Vector3: the mount's
## pivot), `up` (unit Vector3: its base's up), `arc_deg` (float: the cone round `up` the barrel may point into; 200 is a
## hemisphere and 10 degrees below the base) and `barrel_m` (float: pivot to barrel tip). Empty when the file has none.
var turrets: Array[Dictionary] = []
## Cargo pod mounts (optional; M5-T16, D59: the Brakiri Bokmai's removable pods), ship frame, in file order: `name` (String),
## `position` (Vector3: where the pod model's origin sits), `up` and `forward` (unit Vector3s: its frame), `slide` (Vector3: the way
## it comes off its spindle, zero for none) and `slide_m` (float: how far until it is clear of it). Empty when none.
var cargo_pods: Array[Dictionary] = []


static func load_file(path: String) -> Hardpoints:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failed("cannot open %s (error %d); run scripts/gen_assets.sh" % [path, FileAccess.get_open_error()])
	return from_json_text(file.get_as_text())


## The collision primitives of a hardpoints file that has nothing else a ship needs (a prop such as the nav buoy has no pods,
## muzzles or centre of mass): the same `collision` entries a full `Hardpoints` gives, or an empty array when the file or
## its `collision` list is unusable.
static func load_collision_only(path: String) -> Array[Dictionary]:
	var hp := Hardpoints.new()
	var out: Array[Dictionary] = []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return out
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not (data is Dictionary) or not ((data as Dictionary).get("collision") is Array):
		return out
	for value: Variant in (data as Dictionary)["collision"] as Array:
		if not hp._parse_collision(value).is_empty():
			return [] as Array[Dictionary]
	return hp.collision


static func from_json_text(text: String) -> Hardpoints:
	var json := JSON.new()
	if json.parse(text) != OK:
		return _failed("hardpoints are not valid JSON (line %d: %s)" % [json.get_error_line(), json.get_error_message()])
	if not (json.data is Dictionary):
		return _failed("hardpoints root is not an object")
	return from_dict(json.data as Dictionary)


static func from_dict(data: Dictionary) -> Hardpoints:
	var hp := Hardpoints.new()
	hp.raw = data
	hp.error = hp._parse(data)
	hp.valid = hp.error.is_empty()
	return hp


## The pod nozzles of this document as the flight model sees them (lever arms about `center_of_mass`). Check the
## result's `valid` too: the pods are validated there, not here.
func thruster_layout() -> ThrusterLayout:
	if not valid:
		var broken := ThrusterLayout.new()
		broken.error = error
		return broken
	return ThrusterLayout.from_dict(raw, center_of_mass)


## Muzzle names in file order.
func muzzle_names() -> PackedStringArray:
	var names := PackedStringArray()
	for muzzle: Dictionary in muzzles:
		names.append(muzzle["name"])
	return names


## The rotation that lays a Godot capsule (axis along local +Y) along local `axis` ("x", "y" or "z").
static func capsule_axis_basis(axis: String) -> Basis:
	match axis:
		"x":
			return Basis(Vector3.BACK, -PI / 2.0)  # +Y -> +X
		"z":
			return Basis(Vector3.RIGHT, PI / 2.0)  # +Y -> +Z
	return Basis.IDENTITY


## A basis whose -Z looks along `forward` with +Y towards `up`. When `up` is zero or parallel to `forward` it falls
## back to +Y (or +Z for a vertical `forward`); a zero `forward` gives the identity.
static func look_basis(forward: Vector3, up: Vector3 = Vector3.UP) -> Basis:
	if forward.is_zero_approx():
		return Basis.IDENTITY
	var f: Vector3 = forward.normalized()
	var u: Vector3 = up if not up.is_zero_approx() else Vector3.UP
	if absf(f.dot(u.normalized())) > 0.999:
		u = Vector3.BACK if absf(f.dot(Vector3.UP)) > 0.999 else Vector3.UP
	return Basis.looking_at(f, u)


# Fills the fields from `data`; returns "" or the first problem found.
func _parse(data: Dictionary) -> String:
	if not _is_vec3(data.get("center_of_mass")):
		return "hardpoints have no center_of_mass [x, y, z]"
	center_of_mass = _to_vec3(data["center_of_mass"])

	var camera: Variant = data.get("cockpit_camera")
	if not (camera is Dictionary) or not _is_vec3((camera as Dictionary).get("position")):
		return "hardpoints have no cockpit_camera.position"
	var camera_dict: Dictionary = camera
	var forward: Vector3 = _vec3_or(camera_dict.get("forward"), Vector3.FORWARD)
	var up: Vector3 = _vec3_or(camera_dict.get("up"), Vector3.UP)
	cockpit_camera = Transform3D(look_basis(forward, up), _to_vec3(camera_dict["position"]))

	var chase: Variant = data.get("chase_anchor")
	if not (chase is Dictionary) or not _is_vec3((chase as Dictionary).get("position")):
		return "hardpoints have no chase_anchor.position"
	chase_anchor = _to_vec3((chase as Dictionary)["position"])

	var muzzle_list: Variant = data.get("muzzles")
	if not (muzzle_list is Array):
		return "hardpoints have no muzzles[]"
	for value: Variant in muzzle_list as Array:
		var problem: String = _parse_muzzle(value)
		if not problem.is_empty():
			return problem

	var collision_list: Variant = data.get("collision")
	if not (collision_list is Array):
		return "hardpoints have no collision[]"
	for value: Variant in collision_list as Array:
		var problem: String = _parse_collision(value)
		if not problem.is_empty():
			return problem

	var chunk_list: Variant = data.get("chunks", [])
	if not (chunk_list is Array):
		return "hardpoints chunks must be an array"
	for value: Variant in chunk_list as Array:
		var problem: String = _parse_chunk(value)
		if not problem.is_empty():
			return problem
	var turret_list: Variant = data.get("turrets", [])
	if not (turret_list is Array):
		return "hardpoints turrets must be an array"
	for value: Variant in turret_list as Array:
		var problem: String = _parse_turret(value)
		if not problem.is_empty():
			return problem
	var pod_list: Variant = data.get("cargo_pods", [])
	if not (pod_list is Array):
		return "hardpoints cargo_pods must be an array"
	for value: Variant in pod_list as Array:
		var problem: String = _parse_cargo_pod(value)
		if not problem.is_empty():
			return problem
	var lights_problem: String = _parse_nav_lights(data.get("nav_lights", {}))
	if not lights_problem.is_empty():
		return lights_problem
	var dome_problem: String = _parse_target_dome(data.get("target_dome", {}))
	if not dome_problem.is_empty():
		return dome_problem
	return _parse_screens(data.get("screens", {}))


func _parse_target_dome(value: Variant) -> String:
	if not (value is Dictionary):
		return "hardpoints target_dome must be an object"
	var entry: Dictionary = value
	if entry.is_empty():
		return ""
	var radius_m: float = _number_or(entry.get("radius_m"), 0.0)
	if not _is_vec3(entry.get("center")) or radius_m <= 0.0:
		return "hardpoints target_dome needs center [x, y, z] and a radius_m above 0"
	target_dome = {"center": _to_vec3(entry["center"]), "radius_m": radius_m}
	return ""


func _parse_nav_lights(value: Variant) -> String:
	if not (value is Dictionary):
		return "hardpoints nav_lights must be an object"
	var entry: Dictionary = value
	if entry.is_empty():
		return ""
	var out: Dictionary = {}
	# A hull with no running lights (a Vorlon's) names its cabin alone.
	var lit: bool = ["port", "starboard", "top", "top_lamp", "top_lamp_range_m"].any(func(key: String) -> bool: return entry.has(key))
	for key: String in (["port", "starboard", "top", "top_lamp", "cabin"] if lit else ["cabin"]):
		if not _is_vec3(entry.get(key)):
			return "hardpoints nav_lights.%s must be [x, y, z]" % key
		out[key] = _to_vec3(entry[key])
	for key: String in (["top_lamp_range_m", "cabin_range_m"] if lit else ["cabin_range_m"]):
		var range_m: float = _number_or(entry.get(key), 0.0)
		if range_m <= 0.0:
			return "hardpoints nav_lights.%s must be a number above 0" % key
		out[key] = range_m
	if entry.has("cabin_color"):
		if not _is_vec3(entry["cabin_color"]):
			return "hardpoints nav_lights.cabin_color must be [r, g, b]"
		var lamp: Vector3 = _to_vec3(entry["cabin_color"])
		out["cabin_color"] = Color(lamp.x, lamp.y, lamp.z)
	var corners: Variant = entry.get("corners", [])
	if not (corners is Array):
		return "hardpoints nav_lights.corners must be a list of [x, y, z]"
	var points: Array[Vector3] = []
	for point: Variant in corners as Array:
		if not _is_vec3(point):
			return "hardpoints nav_lights.corners must be a list of [x, y, z]"
		points.append(_to_vec3(point))
	out["corners"] = points
	nav_lights = out
	return ""


func _parse_screens(value: Variant) -> String:
	if not (value is Dictionary):
		return "hardpoints screens must be an object"
	var out: Dictionary = {}
	for key: Variant in value as Dictionary:
		var entry: Variant = (value as Dictionary)[key]
		if not (entry is Dictionary):
			return "screen %s is not an object" % str(key)
		var screen: Dictionary = entry
		for field: String in ["center", "normal", "up"]:
			if not _is_vec3(screen.get(field)):
				return "screen %s needs %s [x, y, z]" % [str(key), field]
		var extent: Variant = screen.get("size")
		if not (extent is Array) or (extent as Array).size() != 2 or _number_or((extent as Array)[0], 0.0) <= 0.0 or _number_or((extent as Array)[1], 0.0) <= 0.0:
			return "screen %s needs a positive size [width, height]" % str(key)
		var normal: Vector3 = _to_vec3(screen["normal"])
		var up: Vector3 = _to_vec3(screen["up"])
		if normal.is_zero_approx() or up.is_zero_approx():
			return "screen %s has a zero normal or up" % str(key)
		normal = normal.normalized()
		up = (up - normal * up.dot(normal)).normalized()
		var center: Vector3 = _to_vec3(screen["center"])
		out[str(key)] = {
			"center": center,
			"normal": normal,
			"up": up,
			"size": Vector2(float((extent as Array)[0]), float((extent as Array)[1])),
			"corner": _number_or(screen.get("corner"), 0.0),
			"transform": Transform3D(Basis(up.cross(normal), up, normal), center),
		}
		if screen.has("texels_per_m"):
			if _number_or(screen["texels_per_m"], 0.0) <= 0.0:
				return "screen %s needs texels_per_m above 0" % str(key)
			out[str(key)]["texels_per_m"] = float(screen["texels_per_m"])
		if screen.has("tint"):
			if not _is_vec3(screen["tint"]):
				return "screen %s needs tint [r, g, b]" % str(key)
			var tint: Vector3 = _to_vec3(screen["tint"])
			out[str(key)]["tint"] = Color(tint.x, tint.y, tint.z)
	screens = out
	return ""


func _parse_chunk(value: Variant) -> String:
	var index: int = chunks.size()
	if not (value is Dictionary):
		return "chunk %d is not an object" % index
	var entry: Dictionary = value
	if not (entry.get("name") is String) or not (entry.get("obj") is String):
		return "chunk %d needs string name and obj" % index
	if not _is_vec3(entry.get("offset")):
		return "chunk %d needs offset [x, y, z]" % index
	chunks.append({
		"name": String(entry["name"]),
		"obj": String(entry["obj"]),
		"offset": _to_vec3(entry["offset"]),
		"joint": _to_vec3(entry["joint"]) if _is_vec3(entry.get("joint")) else _to_vec3(entry["offset"]),
		"mesh": String(entry.get("mesh", "")) if entry.get("mesh") is String else "",
	})
	return ""


func _parse_turret(value: Variant) -> String:
	var index: int = turrets.size()
	if not (value is Dictionary) or not _is_vec3((value as Dictionary).get("position")):
		return "turret %d needs position [x, y, z]" % index
	var entry: Dictionary = value
	var up: Vector3 = _vec3_or(entry.get("up"), Vector3.UP)
	if up.is_zero_approx():
		return "turret %d has a zero up" % index
	var arc_deg: float = _number_or(entry.get("arc_deg"), 200.0)
	if arc_deg <= 0.0 or arc_deg > 360.0:
		return "turret %d arc_deg must be above 0 and at most 360" % index
	var barrel_m: float = _number_or(entry.get("barrel_m"), 0.0)
	if barrel_m < 0.0:
		return "turret %d barrel_m must not be negative" % index
	turrets.append({
		"name": str(entry.get("name", "turret_%d" % index)),
		"position": _to_vec3(entry["position"]),
		"up": up.normalized(),
		"arc_deg": arc_deg,
		"barrel_m": barrel_m,
	})
	return ""


func _parse_cargo_pod(value: Variant) -> String:
	var index: int = cargo_pods.size()
	if not (value is Dictionary) or not _is_vec3((value as Dictionary).get("position")):
		return "cargo pod %d needs position [x, y, z]" % index
	var entry: Dictionary = value
	var up: Vector3 = _vec3_or(entry.get("up"), Vector3.UP)
	var forward: Vector3 = _vec3_or(entry.get("forward"), Vector3.FORWARD)
	if up.is_zero_approx() or forward.is_zero_approx() or absf(up.normalized().dot(forward.normalized())) > 0.01:
		return "cargo pod %d needs a non-zero up and forward at right angles" % index
	up = up.normalized()
	forward = forward.normalized()
	cargo_pods.append({
		"name": str(entry.get("name", "pod_%d" % index)),
		"position": _to_vec3(entry["position"]),
		"up": up,
		"forward": forward,
		"transform": Transform3D(Basis(up.cross(-forward), up, -forward), _to_vec3(entry["position"])),
		# The way the pod comes off its spindle and how far before it is clear of it (M10-T97, Q131: first in, last out).
		"slide": _vec3_or(entry.get("slide"), Vector3.ZERO),
		"slide_m": float(entry.get("slide_m", 0.0)),
	})
	return ""


## One collision primitive as `collision` holds it, from its JSON (a manifest's `pod` entry has the same form, M5-T16);
## empty when it does not parse.
static func collision_entry(value: Variant) -> Dictionary:
	var hp := Hardpoints.new()
	return hp.collision[0] if hp._parse_collision(value).is_empty() else {}


func _parse_muzzle(value: Variant) -> String:
	var index: int = muzzles.size()
	if not (value is Dictionary) or not _is_vec3((value as Dictionary).get("position")):
		return "muzzle %d needs position [x, y, z]" % index
	var entry: Dictionary = value
	var direction: Vector3 = _vec3_or(entry.get("direction"), Vector3.FORWARD)
	if direction.is_zero_approx():
		return "muzzle %d has a zero direction" % index
	direction = direction.normalized()
	var position: Vector3 = _to_vec3(entry["position"])
	muzzles.append({
		"name": str(entry.get("name", "muzzle_%d" % index)),
		"position": position,
		"direction": direction,
		"transform": Transform3D(look_basis(direction), position),
	})
	return ""


func _parse_collision(value: Variant) -> String:
	var index: int = collision.size()
	if not (value is Dictionary):
		return "collision %d is not an object" % index
	var entry: Dictionary = value
	var label: String = str(entry.get("name", "collision_%d" % index))
	if not _is_vec3(entry.get("position")):
		return "collision %s needs position [x, y, z]" % label
	var basis: Basis = Basis.IDENTITY
	if entry.has("basis"):
		var parsed: Variant = _parse_basis(entry["basis"])
		if parsed == null:
			return "collision %s basis must be {x, y, z} columns of a rotation" % label
		basis = parsed
	var shape: Shape3D
	var type: String = str(entry.get("type", ""))
	match type:
		TYPE_BOX:
			var size: Variant = entry.get("size")
			if not _is_vec3(size) or not _positive(_to_vec3(size)):
				return "collision %s box needs a positive size [x, y, z]" % label
			var box := BoxShape3D.new()
			box.size = _to_vec3(size)
			shape = box
		TYPE_CAPSULE:
			var radius: float = _number_or(entry.get("radius"), 0.0)
			var height: float = _number_or(entry.get("height"), 0.0)
			var axis: String = str(entry.get("axis", ""))
			if radius <= 0.0 or height < 2.0 * radius:
				return "collision %s capsule needs radius > 0 and height >= 2 * radius" % label
			if axis not in ["x", "y", "z"]:
				return "collision %s capsule needs axis x, y or z" % label
			var capsule := CapsuleShape3D.new()
			capsule.radius = radius
			capsule.height = height  # total length, caps included (Godot's meaning too)
			shape = capsule
			basis = basis * capsule_axis_basis(axis)
		_:
			return "collision %s has type '%s', expected box or capsule" % [label, type]
	collision.append({
		"name": label,
		"type": type,
		"shape": shape,
		"transform": Transform3D(basis, _to_vec3(entry["position"])),
	})
	return ""


# `{"x": [...], "y": [...], "z": [...]}` columns -> an orthonormal proper rotation, or null. The generator rounds to
# 5 decimals, so the columns are re-orthonormalised: Jolt warns about scaled shapes otherwise.
static func _parse_basis(value: Variant) -> Variant:
	if not (value is Dictionary):
		return null
	var columns: Dictionary = value
	for key: String in ["x", "y", "z"]:
		if not _is_vec3(columns.get(key)):
			return null
	var basis := Basis(_to_vec3(columns["x"]), _to_vec3(columns["y"]), _to_vec3(columns["z"]))
	if basis.determinant() < 0.5:
		return null  # degenerate or a reflection
	return basis.orthonormalized()


static func _failed(message: String) -> Hardpoints:
	var hp := Hardpoints.new()
	hp.error = message
	return hp


static func _positive(v: Vector3) -> bool:
	return v.x > 0.0 and v.y > 0.0 and v.z > 0.0


static func _number_or(value: Variant, fallback: float) -> float:
	return float(value) if value is float or value is int else fallback


static func _vec3_or(value: Variant, fallback: Vector3) -> Vector3:
	return _to_vec3(value) if _is_vec3(value) else fallback


static func _is_vec3(value: Variant) -> bool:
	if not (value is Array) or (value as Array).size() != 3:
		return false
	for part: Variant in value as Array:
		if not (part is float or part is int):
			return false
	return true


static func _to_vec3(value: Variant) -> Vector3:
	var parts: Array = value
	return Vector3(float(parts[0]), float(parts[1]), float(parts[2]))
