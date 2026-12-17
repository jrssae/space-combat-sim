class_name CinematicKeyLight
extends RefCounted
## A soft key light from the sun's side and an optional rim from behind on a cinematic shot's subject ship (M8-T29, maintainer
## 2026-11-19: the show always key-lit its ships, even in deep space), so a fighter reads in open space. Shared by every shot
## sequencer (the gate jump, the launches, the docking): `attach(ship, to_sun)` when its shots start, `update(to_sun)` each frame
## while they play, `detach()` when they end. The strength is data (`data/camera/key_light.json`). Scene glue: two lights
## parented to the ship.
##
## The data's `camera_share` (0 to 1) swings the key from the sun's side toward the camera, so the side on screen is lit.
##
## With the data's `subject_only`, the lights shine on `LightRig.SUBJECT_LAYER` alone and the subject's meshes join that layer
## while it is lit, so a strong key never brightens the hull or hall round it. A section's `radii` keeps its light that many
## bounding radii out, so a large hull is lit from outside it, and its range reaches past the far side.

const PATH: String = "res://data/camera/key_light.json"
## A light's range is at least this many times its distance from the ship, so the far side of the hull is in reach.
const RANGE_OVER_DISTANCE: float = 2.5
## How many key lights hold a ship on the subject layer now (node metadata): it leaves the layer when the last lets go.
const LIT_META: StringName = &"cinematic_key_lit"

var _key: OmniLight3D = null
var _rim: OmniLight3D = null
var _ship: Node3D = null
var _radius: float = 0.0
var _settings: Dictionary = {}


func _init(settings: Dictionary = {}) -> void:
	_settings = settings if not settings.is_empty() else load_settings()


## The data file's settings (empty sections fall back to the built-in light).
static func load_settings(path: String = PATH) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## Lights `ship`, the key from `to_sun` (World, toward the star; zero: from above and in front of the ship).
func attach(ship: Node3D, to_sun: Vector3 = Vector3.ZERO) -> void:
	if ship == _ship and is_attached():
		update(to_sun)
		return
	detach()
	if ship == null or not is_instance_valid(ship):
		return
	_ship = ship
	_radius = float(ship.call(&"bounding_radius")) if ship.has_method(&"bounding_radius") else 0.0
	_key = _make("CinematicKey", _section("key"), 45.0)
	var rim: Dictionary = _section("rim")
	if bool(rim.get("enabled", true)):
		_rim = _make("CinematicRim", rim, 40.0)
	if subject_only():
		ship.set_meta(LIT_META, int(ship.get_meta(LIT_META, 0)) + 1)
	update(to_sun)


## Keeps the lights on the sun's side as the ship turns and moves; call it each frame while the shots play.
func update(to_sun: Vector3 = Vector3.ZERO) -> void:
	if not is_attached():
		return
	var sun: Vector3 = to_sun.normalized() if not to_sun.is_zero_approx() else (_ship.global_basis * Vector3(0.4, 0.7, -0.6)).normalized()
	var at: Vector3 = _ship.global_position
	var share: float = float(_settings.get("camera_share", 0.0))
	var camera: Camera3D = _ship.get_viewport().get_camera_3d() if share > 0.0 and _ship.is_inside_tree() else null
	if camera != null and not camera.global_position.is_equal_approx(at):
		# Swung toward the lens, so the side the camera sees is the lit one; the rim stays behind, opposite the key.
		var lit: Vector3 = sun.lerp((camera.global_position - at).normalized(), clampf(share, 0.0, 1.0))
		sun = lit.normalized() if not lit.is_zero_approx() else sun
	_key.global_position = at + sun * distance_m(_section("key"), 45.0)
	if _rim != null:
		var rim: Dictionary = _section("rim")
		_rim.global_position = at - sun * distance_m(rim, 40.0) + _ship.global_basis.y * float(rim.get("lift_m", 12.0))
	if subject_only():
		mark(_ship, true)  # again each frame: a mesh swapped in since (a nearer level of detail) joins too


## Takes the lights away (the shots ended, or the ship is gone).
func detach() -> void:
	if _ship != null and is_instance_valid(_ship) and _ship.has_meta(LIT_META):
		var left: int = int(_ship.get_meta(LIT_META)) - 1
		if left > 0:
			_ship.set_meta(LIT_META, left)
		else:
			_ship.remove_meta(LIT_META)
			mark(_ship, false)
	for light: OmniLight3D in [_key, _rim]:
		if light != null and is_instance_valid(light):
			light.queue_free()
	_key = null
	_rim = null
	_ship = null


## Whether a ship is lit now.
func is_attached() -> bool:
	return _ship != null and is_instance_valid(_ship) and _key != null and is_instance_valid(_key)


## The ship lit now, or null.
func subject() -> Node3D:
	return _ship if is_attached() else null


## Whether the lights shine on the subject alone (the data's `subject_only`).
func subject_only() -> bool:
	return bool(_settings.get("subject_only", false))


## How far from the subject a section's light sits, m: its `distance_m` (else `fallback`), or its `radii` bounding radii when
## that is farther.
func distance_m(section: Dictionary, fallback: float) -> float:
	return maxf(float(section.get("distance_m", fallback)), _radius * float(section.get("radii", 0.0)))


## Puts every mesh under `root` (and `root` itself) on the subject layer, or takes it off.
static func mark(root: Node, on: bool) -> void:
	if root is GeometryInstance3D:
		var mesh := root as GeometryInstance3D
		mesh.layers = (mesh.layers | LightRig.SUBJECT_LAYER) if on else (mesh.layers & ~LightRig.SUBJECT_LAYER)
	for child: Node in root.get_children():
		mark(child, on)


func _section(name: String) -> Dictionary:
	var raw: Variant = _settings.get(name)
	return raw if raw is Dictionary else {}


func _make(node_name: String, data: Dictionary, fallback_m: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.name = node_name
	light.light_energy = float(data.get("energy", 1.5))
	var away: float = distance_m(data, fallback_m)
	light.omni_range = maxf(float(data.get("range_m", 120.0)), away * RANGE_OVER_DISTANCE)
	light.omni_attenuation = float(data.get("attenuation", 1.0))
	var colour: Variant = data.get("colour")
	if colour is Array and (colour as Array).size() >= 3:
		light.light_color = Color(float(colour[0]), float(colour[1]), float(colour[2]))
	light.shadow_enabled = false
	if subject_only():
		light.light_cull_mask = LightRig.SUBJECT_LAYER
	_ship.add_child(light)
	return light
