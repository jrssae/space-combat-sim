class_name PlanetHits
extends RefCounted
## Rocks that struck a planet or moon, as its surface shows them (`scaled_planet.gdshader`): a flash, a ball of fire and its glow at the
## place each one hit, gone after `LASTS_S`, with no mark left. At most `MOST` on one body: the oldest gives way.

const MOST: int = 16
const LASTS_S: float = 12.0

## Everything that struck so far, on every body.
var landed: int = 0

var _hits: Dictionary[StringName, Array] = {}  # body -> [place (unit vector in the body's own frame), when, sim s]


## A rock struck `body` at sim time `now`, on the ground in the direction `way` from its middle (local frame axes).
func strike(body: StringName, way: Vector3, now: float) -> void:
	var list: Array = _hits.get_or_add(body, [])
	list.append([PlanetLook.orientation().inverse() * way.normalized(), now])
	if list.size() > MOST:
		list.pop_front()
	landed += 1


## Those on `body` still to be seen at `now`, as the shader takes them: the place and the age in seconds.
func burning(body: StringName, now: float) -> PackedVector4Array:
	var out := PackedVector4Array()
	var list: Array = _hits.get(body, [])
	while not list.is_empty() and now - float(list[0][1]) >= LASTS_S:
		list.pop_front()
	for hit: Array in list:
		var at: Vector3 = hit[0]
		out.append(Vector4(at.x, at.y, at.z, now - float(hit[1])))
	return out


## Writes `body`'s hits to its surface's `material`; `had` is how many it shows now. Returns how many it shows after.
func paint(material: ShaderMaterial, body: StringName, had: int, now: float) -> int:
	var list: PackedVector4Array = burning(body, now)
	if list.is_empty() and had == 0:
		return 0
	var count: int = list.size()
	list.resize(MOST)
	material.set_shader_parameter(&"hits", list)
	material.set_shader_parameter(&"hit_count", count)
	return count
