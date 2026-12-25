class_name SnoutLight
extends Node
## The light in a Shadow fighter's snout before each of its shots (`ShadowSkinMaterial.set_shot`): dim at rest, it swells to
## blue-white over the last moments of the gun's recharge, stands until the ball leaves, and dies away behind it. A ship not in a
## fight stays dim: only one that has just fired, or whose trigger is held, gathers for the next shot. Drawn only.

## s before the gun is ready that the light begins to swell, and s it takes to die away after a shot.
const SWELL_S: float = 0.6
const FADE_S: float = 0.35
## s after its last shot that a ship still gathers for the next, beyond the gun's own cycle.
const SPARE_S: float = 0.3
## The skin's number that a hull with such a light has above zero.
const ENERGY: StringName = &"bore_energy"

var _cannon: PulseCannon = null
var _hulls: Array[MeshInstance3D] = []
var _fired_s: float = -INF
var _level: float = 0.0


## Gives `ship` its snout's light, on the nodes `hulls` that draw it, if its skin has one; null for any other ship.
static func join(ship: Node, cannon: PulseCannon, hulls: Array[MeshInstance3D]) -> SnoutLight:
	var lit: Array[MeshInstance3D] = []
	for hull: MeshInstance3D in hulls:
		if _has_light(hull):
			lit.append(hull)
	if lit.is_empty():
		return null
	var out := SnoutLight.new()
	out.name = "SnoutLight"
	out._cannon = cannon
	out._hulls = lit
	cannon.shot_fired.connect(out._on_shot)
	ship.add_child(out)
	return out


## How bright the light is, `cooldown_s` before the gun can fire again and `since_s` after its last shot; `cycle_s` lies between two
## shots. 0 at rest, 1 as the ball leaves.
static func level_at(cooldown_s: float, since_s: float, cycle_s: float) -> float:
	if since_s > cycle_s + SPARE_S:
		return clampf(1.0 - (since_s - cycle_s - SPARE_S) / FADE_S, 0.0, 1.0)
	var swelling: float = smoothstep(0.0, 1.0, 1.0 - cooldown_s / minf(SWELL_S, 0.5 * cycle_s))
	return maxf(swelling, 1.0 - since_s / FADE_S)


## The light as it stands, 0 to 1.
func level() -> float:
	return _level


func _process(_delta: float) -> void:
	if _cannon == null or _cannon.weapon == null:
		return
	var now: float = SimClock.now()
	var next: float = level_at(_cannon.cooldown_remaining(now), now - _fired_s, _cannon.weapon.shot_interval_s)
	if is_equal_approx(next, _level):
		return
	_level = next
	for hull: MeshInstance3D in _hulls:
		if is_instance_valid(hull):
			ShadowSkinMaterial.set_shot(hull, _level)


func _on_shot(_muzzle: int, _at: Vector3) -> void:
	_fired_s = SimClock.now()


static func _has_light(hull: MeshInstance3D) -> bool:
	for i: int in hull.mesh.get_surface_count() if hull.mesh != null else 0:
		var skin := hull.mesh.surface_get_material(i) as ShaderMaterial
		if skin != null and skin.shader == ShadowSkinMaterial.SHADER and float(skin.get_shader_parameter(ENERGY)) > 0.0:
			return true
	return false
