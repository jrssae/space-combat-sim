class_name BatteryFlare
extends MeshInstance3D
## The ball of light under a belly battery while it fires (the Vree saucer's hub): every shot sends it up, it sinks at once, so a rain of
## uneven shots keeps it flickering, and it lights the hull round it (one `LightEmitter` in the `LightRig`'s competition). Its size, its
## reach and its colors are the weapon's (`WeaponSpec.flare_*`); a battery that cannot fire has none. A child of the `CapitalShip`, on
## the axis its guns stand round; nothing runs while it is out.

const NODE_NAME: StringName = &"BatteryFlare"
const SHADER: Shader = preload("res://assets/shaders/battery_flare.gdshader")
## How long the ball takes to sink to about a third of itself, s, and the level under which it is out.
const SINK_S: float = 0.22
const OUT: float = 0.01
## The share of the way to full that one shot sends it up.
const KICK: float = 0.24
## The quad against the ball: the halo reaches this many balls across.
const HALO: float = 7.0
## How strongly the ball tints the collar round the battery, and in how many sides that is drawn.
const WASH: float = 0.9
const WASH_SIDES: int = 48
## How much farther out than the ball its light stands, in balls, so that it reaches the hull round the battery too, and how fast it falls off.
const LIGHT_DROP: float = 0.4
const FALLOFF: float = 3.2

var ship: CapitalShip = null
var level: float = 0.0

var _light: LightEmitter = null
var _full_energy: float = 0.0
var _material: ShaderMaterial = null
var _wash: StandardMaterial3D = null
var _wash_color := Color.BLACK


## Gives `p_ship` a flare for the first of its `mounts` (`CapitalGunMounts`) whose weapon has one, in place of the one it had.
static func add_to(p_ship: CapitalShip, mounts: Array[Dictionary]) -> void:
	var old: BatteryFlare = of(p_ship)
	if old != null:
		old.free()
	var spec: WeaponSpec = null
	var at := Vector3.ZERO
	var axis := Vector3.ZERO
	var count: int = 0
	for m: Dictionary in mounts:
		var own: WeaponSpec = m["spec"]
		if own.flare_m <= 0.0 or (spec != null and own != spec):
			continue
		spec = own
		at += m["position"] as Vector3
		axis += m["axis"] as Vector3
		count += 1
	if spec == null:
		return
	var made := BatteryFlare.new()
	made.name = NODE_NAME
	made.ship = p_ship
	made._dress(spec, axis.normalized())
	made.position = at / count + axis.normalized() * spec.flare_drop_m
	p_ship.add_child(made)


## The flare of `p_ship`, or null.
static func of(p_ship: Node) -> BatteryFlare:
	return p_ship.get_node_or_null(NodePath(NODE_NAME)) as BatteryFlare


## A hidden flare, for the shader warm-up to find before any such ship has come.
static func stand_in() -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.name = "BatteryFlareWarmup"
	out.mesh = _quad(1.0, Color.WHITE)
	out.visible = false
	out.add_child(_collar(Vector3.ONE))
	return out


## One of its battery's guns fired.
func shot() -> void:
	level += (1.0 - level) * KICK
	set_process(true)


func _ready() -> void:
	_show()


func _process(delta: float) -> void:
	level *= exp(-delta / SINK_S)
	if level < OUT:
		level = 0.0
	_show()


# Draws the ball and its light at the level; a flare that is out stops until the next shot.
func _show() -> void:
	visible = level > 0.0
	set_process(visible)
	_material.set_shader_parameter(&"level", level)
	_light.energy = level * _full_energy
	if _wash != null:
		_wash.albedo_color = Color(_wash_color.r * level, _wash_color.g * level, _wash_color.b * level)
	if visible:
		var rig: LightRig = LightRig.of(self)
		if rig != null:
			rig.add_emitter(_light)


func _dress(spec: WeaponSpec, axis: Vector3) -> void:
	mesh = _quad(spec.flare_m, spec.flare_color)
	_material = (mesh as QuadMesh).material as ShaderMaterial
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_light = LightEmitter.new("battery flare", LightEmitter.PRIORITY_MUZZLE_FLASH, spec.flare_color, 0.0, spec.flare_light_m, FALLOFF)
	_full_energy = spec.flare_energy
	_light.anchor = self
	_light.offset = axis * spec.flare_m * LIGHT_DROP
	if spec.flare_wash.z > 0.0:
		var collar: MeshInstance3D = _collar(spec.flare_wash)
		_wash = (collar.mesh as CylinderMesh).material as StandardMaterial3D
		_wash_color = spec.flare_color * WASH
		# From the muzzles' level up: against the axis, which the cylinder's own runs along.
		var side: Vector3 = axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.BACK).normalized()
		collar.transform = Transform3D(Basis(side, -axis, side.cross(-axis)), -axis * (spec.flare_drop_m + 0.5 * spec.flare_wash.z))
		add_child(collar)


static func _quad(ball_m: float, color: Color) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * ball_m * HALO
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"halo", color)
	material.set_shader_parameter(&"wide", HALO)
	quad.material = material
	return quad


# The collar's tint: an open cone just outside the hull there, which adds the ball's color to it.
static func _collar(size: Vector3) -> MeshInstance3D:
	var cone := CylinderMesh.new()
	cone.bottom_radius = size.x
	cone.top_radius = size.y
	cone.height = size.z
	cone.cap_top = false
	cone.cap_bottom = false
	cone.radial_segments = WASH_SIDES
	cone.rings = 1
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.disable_fog = true
	cone.material = material
	var out := MeshInstance3D.new()
	out.name = "Collar"
	out.mesh = cone
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return out
