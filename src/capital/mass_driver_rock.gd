class_name MassDriverRock
extends Node3D
## A rock a mass driver threw, on its way to the planet or moon it was fired at (`MassDrivers` owns it). Its place is worked out from the
## time since the shot, relative to that body's middle in 64 bits, so no rebase, boost or tick length moves it: it leaves with the ship's own
## motion, along the line it was fired on, and ends on the point where that line met the ground. Up to `dot_from_m` away it is drawn itself;
## beyond that a point of light stands for it, that far along the way to it.

const GLOW: Color = Color(0.263, 0.332, 1.0)  # #8C9CFF, linear
const GLOW_M: float = 110.0  # of the point that stands for it far away
const TUMBLE_RPS: float = 0.05

## The ship that threw it, by its body's id: a kill by the rock is that ship's.
var thrower_id: int = 0
var thrower: String = ""
var faction: StringName = &""
var shot: int = 0
## What it was fired at, when, and how long it flies.
var target: StringName = &""
var fired_at: float = 0.0
var flight_s: float = 0.0
## Where it lands: the unit vector from the body's middle, and how far that is over the ground from the point aimed at, m.
var lands_at: Vector3 = Vector3.UP
var off_m: float = 0.0
var radius_m: float = 1.0

var _from := PackedFloat64Array()  # where it left the cradle, from the body's middle
var _drift := PackedFloat64Array()  # the ship's velocity there
var _way_m: float = 0.0
var _body_m: float = 0.0
var _way: Vector3 = Vector3.FORWARD
var _lies := Basis.IDENTITY
var _picture: MeshInstance3D = null
var _glow: MultiMeshInstance3D = null


## Sets it on its way from `from` with the ship's `drift` (both relative to the middle of a body with `body_m` for a radius) along the unit
## vector `way`, for a ship whose bow points along `bow`; false when `way` misses the body.
func throw(from: PackedFloat64Array, drift: PackedFloat64Array, bow: Vector3, way: Vector3, body_m: float, now: float) -> bool:
	_way_m = MassDriverRules.meets(from, way, body_m)
	if _way_m < 0.0:
		return false
	_from = from
	_drift = drift
	_body_m = body_m
	_way = way
	fired_at = now
	flight_s = MassDriverRules.flight_s(_way_m)
	lands_at = _on_ball(from, way, _way_m)
	var aimed_m: float = MassDriverRules.meets(from, bow, body_m)
	off_m = lands_at.angle_to(_on_ball(from, bow, aimed_m)) * body_m if aimed_m >= 0.0 else -1.0
	return true


static func _on_ball(from: PackedFloat64Array, way: Vector3, way_m: float) -> Vector3:
	var at: Array[float] = [from[0] + way.x * way_m, from[1] + way.y * way_m, from[2] + way.z * way_m]
	var away: float = sqrt(at[0] * at[0] + at[1] * at[1] + at[2] * at[2])
	return Vector3(at[0] / away, at[1] / away, at[2] / away)


## Where it is at sim time `now`, from its target's middle, m.
func place_at(now: float) -> PackedFloat64Array:
	var t: float = clampf(now - fired_at, 0.0, flight_s)
	var done: float = MassDriverRules.way_at(t) / _way_m
	var out := PackedFloat64Array()
	for k: int in 3:
		out.append((_from[k] + _drift[k] * t) * (1.0 - done) + float(lands_at[k]) * _body_m * done)
	return out


## The same in `world`'s local frame; INF when the body cannot be placed.
func local_at(world: WorldFrame, now: float) -> Vector3:
	var middle: PackedFloat64Array = world.body_state(target)
	if middle.size() < 3:
		return Vector3.INF
	var at: PackedFloat64Array = place_at(now)
	return Vector3(middle[0] + at[0], middle[1] + at[1], middle[2] + at[2])


func has_landed(now: float) -> bool:
	return now - fired_at >= flight_s


## How far it has come, m.
func way_done(now: float) -> float:
	return MassDriverRules.way_at(clampf(now - fired_at, 0.0, flight_s))


## Draws it as `mesh` in the pose and size `lies` had in the cradle.
func dress(mesh: Mesh, material: Material, lies: Basis) -> void:
	name = "Rock"
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_picture = MeshInstance3D.new()
	_picture.name = "Picture"
	_picture.mesh = mesh
	_picture.material_override = material
	_picture.basis = lies
	_lies = lies
	add_child(_picture)
	_glow = MultiMeshInstance3D.new()
	_glow.name = "Glow"
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.extra_cull_margin = 200.0
	var one := MultiMesh.new()
	one.transform_format = MultiMesh.TRANSFORM_3D
	one.use_custom_data = true
	one.mesh = CapitalTipLights.shared_quad()
	one.instance_count = 1
	MultiMeshUpload.set_instance_transform(one, 0, Transform3D.IDENTITY)
	_glow.multimesh = one
	add_child(_glow)


## Puts it where a camera at `eye` sees it at sim time `now`.
func draw(world: WorldFrame, eye: Vector3, now: float) -> void:
	var at: Vector3 = local_at(world, now)
	visible = at.is_finite()
	if not visible:
		return
	var away: Vector3 = at - eye
	var dot_from: float = MassDriverRules.rule("dot_from_m")
	var far: bool = away.length() > dot_from
	_picture.visible = not far
	global_position = eye + away.normalized() * dot_from if far else at
	_picture.basis = Basis(Vector3.RIGHT, -TAU * TUMBLE_RPS * (now - fired_at)) * _lies
	var strength: float = 0.9 if far else 0.12  # near by the rock itself is seen, and only a haze of light round it
	var size_m: float = GLOW_M if far else 1.8 * radius_m
	_glow.multimesh.set_instance_custom_data(0, Color(GLOW.r * strength, GLOW.g * strength, GLOW.b * strength, size_m))
