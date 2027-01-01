class_name MainGun
extends Node3D
## A gun that takes all of its ship's power (a `WeaponSpec` with `blackout_s`: the Victory's). It is a beam locked ahead on the native
## rows like any other (`CapitalBeams`), whose damage goes to the whole hull it strikes. This is what is special about it:
##
## - **Set off by a hold:** a pilot holds the trigger for the weapon's `hold_s`. From then on the charge and the shot run to their end,
##   whatever the pilot does; only the loss of the gun or its ship stops them. The next shot takes a new press.
## - **The charge:** from the press on, arcs grow from the places the hardpoints name (`seats` with the role `big_gun_arc`, `meet` the way from each to where
##   they meet), ahead of the bow, on the line the gun fires along.
## - **The shot,** and the fade after it, in which the arcs break up into orange lightning.
## - **No power:** the ship is in shock for the weapon's `blackout_s` (`CapitalRecovery`): no thrust, no weapon, no lights, no engine glow.
## - **An AI captain** spends it only on a big ship with enough of its hull left (`capitals.json`, `main_gun`), and never while it withdraws.
##
## A child of its `CapitalShip`, made as the ship joins the beams. `CapitalBeams` tells it what the gun does; what it shows is a visual.

const NODE_NAME: StringName = &"MainGun"
const ARC_SHADER: Shader = preload("res://assets/shaders/main_gun_arc.gdshader")
const GLOW_MATERIAL: Material = preload("res://assets/materials/muzzle_flash.tres")
const ARC_ROLE: String = "big_gun_arc"
## An arc's points, and how far along its way ahead it still runs beside the hull before it bends to the middle.
const ARC_POINTS: int = 65
const ARC_AHEAD: float = 0.55
## The shot stays this bright, then fades this long, s; the ship's lights go out and come back over these times.
const HOLD_S: float = 0.7
const FADE_S: float = 2.2
const LIGHTS_OUT_S: float = 1.6
const LIGHTS_BACK_S: float = 3.0
## Widths against the shot's: an arc's, the glow at an arc's root, and the one where they meet.
const ARC_WIDTH: float = 0.6
const ROOT_GLOW: float = 3.0
const MEET_GLOW: float = 7.0
## The light it throws on its hull, and the orange its glows fade to. It falls off slowly, so the whole hull behind it is lit.
const LIGHT_COLOR: Color = Color(1.0, 0.5, 0.16)
const LIGHT_ENERGY: float = 90.0
const LIGHT_RANGE_M: float = 4200.0
const LIGHT_FALLOFF: float = 0.5
const PHASE_CHARGING: int = 1
const PHASE_FIRING: int = 2
const PHASE_COOLING: int = 3

var ship: CapitalShip = null
var spec: WeaponSpec = null
## How far it has charged, 0 to 1.
var charge: float = 0.0
## How much of the pilot's hold is done, 0 to 1.
var hold: float = 0.0
## Its shot has left the ship without power, and it is not back yet.
var out: bool = false
## How far it is from the press of the trigger (or, without a pilot, the start of its charge) to its shot, 0 to 1: what it shows and what is heard.
var build_up: float = 0.0

var _phase: int = 0
var _held_s: float = 0.0  # how long a hold set off this charge, s
var _meet: Vector3 = Vector3.ZERO
var _since_shot_s: float = INF
var _ready_share: float = 1.0
var _lights: float = 1.0
var _arcs: MeshInstance3D = null
var _shot: MeshInstance3D = null
var _glows: Array[MeshInstance3D] = []
var _glow_material: StandardMaterial3D = null
var _light: LightEmitter = null
var _rig: LightRig = null


## `p_ship`'s gun that takes all power, from its beam mount (`BeamMounts` entry).
static func add_to(p_ship: CapitalShip, mount: Dictionary) -> MainGun:
	var made := MainGun.new()
	made.name = NODE_NAME
	made.ship = p_ship
	made.spec = mount["spec"]
	made.out = p_ship.in_shock
	made._build(mount["position"])
	p_ship.add_child(made)
	return made


## The one on `p_ship`, or null.
static func of(p_ship: CapitalShip) -> MainGun:
	var beams: CapitalBeams = CapitalBeams.of(p_ship.get_parent()) if p_ship != null and p_ship.is_inside_tree() else null
	return beams.main_gun(p_ship) if beams != null else null


## Whether its ship's AI captain gives up its power to hit body `body_id`: a capital with at least the data's hull points left. A ship on its
## way out needs its engines more.
func worth_it(body_id: int) -> bool:
	var brains: CapitalBrains = CapitalBrains.of(ship.get_parent())
	if brains != null and not brains.withdrawing_via(ship).is_empty():
		return false
	var target: CapitalShip = CapitalShip.of_body(body_id)
	return target != null and not target.is_hulk() and target.damageable.hull.hp >= float(CapitalData.table("main_gun").get("least_hull", 40000.0))


func _enter_tree() -> void:
	_rig = LightRig.of(self)
	if _rig != null:
		_rig.add_emitter(_light)


func _exit_tree() -> void:
	if _rig != null and is_instance_valid(_rig):
		_rig.remove_emitter(_light)
	_rig = null
	if out and is_instance_valid(ship):
		_set_lights(1.0)


## Whether the build-up to a shot begins this tick: with the pilot's press (`p_hold`), or with the charge (`phase`) where no pilot holds the trigger.
func begins(phase: int, p_hold: float) -> bool:
	return build_up <= 0.0 and (p_hold > 0.0 or phase == PHASE_CHARGING)


## The seconds from `build_up` to the shot.
func shot_in_s() -> float:
	return (1.0 - build_up) * (_held_s + spec.beam_charge_s)


## What the gun does this tick, from its row: the phase it is in with `timer` left of it, and how much of the pilot's hold is done.
func follow(phase: int, timer: float, p_hold: float, delta: float) -> void:
	hold = p_hold
	_phase = phase
	charge = clampf(1.0 - timer / maxf(spec.beam_charge_s, 0.001), 0.0, 1.0) if phase == PHASE_CHARGING else 0.0
	if p_hold > 0.0 and phase != PHASE_CHARGING:
		_held_s = spec.hold_s
		build_up = p_hold * _held_s / (_held_s + spec.beam_charge_s)
	elif phase == PHASE_CHARGING:
		build_up = (_held_s + charge * spec.beam_charge_s) / (_held_s + spec.beam_charge_s)
	else:
		_held_s = 0.0
		build_up = 0.0
	_ready_share = clampf(1.0 - timer / maxf(spec.shot_interval_s, 0.001), 0.0, 1.0) if phase == PHASE_COOLING else 1.0
	_since_shot_s += delta
	if out and not ship.is_hulk():  # a hulk's lights and engines stay as dark as they are
		var left: float = left_s()
		out = left > 0.0
		_set_lights(maxf(1.0 - _since_shot_s / LIGHTS_OUT_S, 1.0 - left / LIGHTS_BACK_S))


## It fired from `from` to `to` (World): the ship has no power from now.
func fired(from: Vector3, to: Vector3) -> void:
	_since_shot_s = 0.0
	out = true
	_shot.mesh = _strips([PackedVector3Array([ship.to_local(from), ship.to_local(to)])])
	var recovery: CapitalRecovery = CapitalRecovery.of(ship.get_parent())
	if recovery != null:
		recovery.shock(ship, spec.blackout_s)


## Where its arcs meet ahead of the bow, World.
func meeting_point() -> Vector3:
	return ship.to_global(_meet)


## Whether it charges or fires, or its ship is still without power after it.
func is_firing() -> bool:
	return out or _phase == PHASE_CHARGING or _phase == PHASE_FIRING


## The seconds until the ship has its power back, 0 while it has it.
func left_s() -> float:
	var recovery: CapitalRecovery = CapitalRecovery.of(ship.get_parent()) if out and is_instance_valid(ship) else null
	return recovery.shock_left_s(ship) if recovery != null else 0.0


## What the HUD tells the pilot: `{left_s, charge, hold, ready, blackout_s, works}`.
func state() -> Dictionary:
	return {"left_s": left_s(), "charge": charge, "hold": hold, "ready": 0.0 if out else _ready_share, "blackout_s": spec.blackout_s, "works": ship.damage.has_power()}


## What the weapon's bar on the HUD shows, 0 to 1: the hold as it fills, then the charge, else how ready the gun is.
func shown_share() -> float:
	return hold if hold > 0.0 else charge if charge > 0.0 else 0.0 if out else _ready_share


func _process(_delta: float) -> void:
	var fade: float = clampf((_since_shot_s - HOLD_S) / FADE_S, 0.0, 1.0)
	var firing: bool = _since_shot_s < HOLD_S + FADE_S
	var power: float = 1.0 - fade if firing else build_up
	visible = power > 0.0
	if _light != null:
		_light.energy = LIGHT_ENERGY * power * power
	if not visible:
		return
	_show(_arcs, power, 1.0 if firing else smoothstep(0.0, 0.7, build_up), fade if firing else 0.35 * (1.0 - build_up))
	_shot.visible = firing
	if firing:
		_show(_shot, power, 1.0, fade)
	_glow_material.albedo_color = spec.bolt_color.lerp(LIGHT_COLOR, smoothstep(0.05, 0.6, fade) if firing else 0.0)
	for i: int in _glows.size():
		var meets: bool = i == _glows.size() - 1
		var level: float = smoothstep(0.6, 1.0, build_up) if meets and not firing else power
		_glows[i].visible = level > 0.0
		_glows[i].scale = Vector3.ONE * (0.4 + 0.6 * level)


# One of its strips at `power`, grown to `reach` of its length, `broken` up into lightning (0 smooth, 1 fully).
static func _show(strip: MeshInstance3D, power: float, reach: float, broken: float) -> void:
	var material: ShaderMaterial = strip.material_override
	material.set_shader_parameter(&"power", power)
	material.set_shader_parameter(&"reach", reach)
	material.set_shader_parameter(&"broken", broken)


# The hull's lights and its engines' glow at `level`.
func _set_lights(level: float) -> void:
	level = clampf(level, 0.0, 1.0)
	if level == _lights:
		return
	_lights = level
	ship.dim_lights(level)
	var plumes: CapitalPlumes = CapitalPlumes.of(ship)
	if plumes != null:
		plumes.dim(level)


func _build(muzzle: Vector3) -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	var lines: Array[PackedVector3Array] = []
	var roots := PackedVector3Array()
	_meet = muzzle
	for raw: Variant in ship.hardpoints().get("seats", []):
		var seat: Dictionary = raw
		if str(seat.get("role", "")) != ARC_ROLE:
			continue
		var root: Vector3 = JsonFile.vec3(seat.get("position"), Vector3.ZERO)
		_meet = root + JsonFile.vec3(seat.get("meet"), Vector3.ZERO)
		roots.append(root)
		lines.append(arc(root, _meet))
	_arcs = _strip("Arcs", ARC_WIDTH * spec.beam_width_m)
	_arcs.mesh = _strips(lines)
	_shot = _strip("Shot", spec.beam_width_m)
	_glow_material = GLOW_MATERIAL.duplicate() as StandardMaterial3D
	_glow_material.emission_enabled = false
	_glow_material.albedo_color = spec.bolt_color
	for root: Vector3 in roots:
		_add_glow(root, ROOT_GLOW)
	_add_glow(_meet, MEET_GLOW)
	_light = LightEmitter.new("big gun", LightEmitter.PRIORITY_EXPLOSION, LIGHT_COLOR, 0.0, LIGHT_RANGE_M, LIGHT_FALLOFF)
	_light.anchor = ship
	_light.offset = _meet
	visible = false


## The way of an arc from `root` to `meet`: on ahead first, then in to the middle.
static func arc(root: Vector3, meet: Vector3) -> PackedVector3Array:
	var bend := Vector3(root.x, root.y, lerpf(root.z, meet.z, ARC_AHEAD))
	var points := PackedVector3Array()
	for i: int in ARC_POINTS:
		var t: float = float(i) / float(ARC_POINTS - 1)
		points.append(root.lerp(bend, t).lerp(bend.lerp(meet, t), t))
	return points


func _strip(label: String, width_m: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	var material := ShaderMaterial.new()
	material.shader = ARC_SHADER
	material.set_shader_parameter(&"width_m", width_m)
	material.set_shader_parameter(&"edge", spec.bolt_color)
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.extra_cull_margin = 4.0 * width_m
	add_child(node)
	return node


# Lines as strips the shader turns to the eye: each point twice, its line's way there as the normal, how far along (UV.x), and which
# side (UV.y). A line of two points is cut into as many as an arc has, for its lightning.
static func _strips(lines: Array[PackedVector3Array]) -> ArrayMesh:
	var at := PackedVector3Array()
	var ways := PackedVector3Array()
	var uvs := PackedVector2Array()
	var faces := PackedInt32Array()
	for line: PackedVector3Array in lines:
		var first: int = at.size()
		for i: int in ARC_POINTS:
			var t: float = float(i) / float(ARC_POINTS - 1)
			var point: Vector3 = line[i] if line.size() == ARC_POINTS else line[0].lerp(line[-1], t)
			var way: Vector3 = (line[-1] - line[0]).normalized()
			if line.size() == ARC_POINTS:
				way = (line[mini(i + 1, ARC_POINTS - 1)] - line[maxi(i - 1, 0)]).normalized()
			for side: float in [0.0, 1.0]:
				at.append(point)
				ways.append(way)
				uvs.append(Vector2(t, side))
			if i > 0:
				var k: int = first + 2 * i
				faces.append_array([k - 2, k - 1, k, k, k - 1, k + 1])
	var mesh := ArrayMesh.new()
	if at.is_empty():
		return mesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = at
	arrays[Mesh.ARRAY_NORMAL] = ways
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = faces
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _add_glow(at: Vector3, widths: float) -> void:
	var glow := MeshInstance3D.new()
	glow.name = "Glow%d" % _glows.size()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * widths * spec.beam_width_m
	glow.mesh = quad
	glow.material_override = _glow_material
	glow.position = at
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glow)
	_glows.append(glow)
