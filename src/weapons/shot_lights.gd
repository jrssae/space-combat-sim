class_name ShotLights
extends Node
## The light a glowing bolt throws on the hull it leaves (`WeaponSpec.bolt_light_m`): one `LightEmitter` a shot, in the `LightRig`'s
## competition, that flies ahead with the bolt, rides with the ship and fades out as the bolt gets clear of it. One node per World,
## made by the first such shot; nothing runs while no light is out.

const NODE_NAME: StringName = &"ShotLights"
## The most at once: the rig has seven slots, so a shot past these takes over the oldest light.
const LIGHTS: int = 6
## A light is out once its bolt has flown this many of its reaches.
const REACHES: float = 3.0
const FALLOFF: float = 1.0


class Shot:
	extends RefCounted
	var emitter: LightEmitter
	var from: Vector3  # the muzzle and the flight, m/s, in the ship's frame
	var velocity: Vector3
	var energy: float
	var age_s: float


var shots: Array[Shot] = []


## The lights under `world`, made on first ask; null without a world.
static func attach(world: Node) -> ShotLights:
	if world == null or not world.is_inside_tree():
		return null
	var found := world.get_node_or_null(NodePath(NODE_NAME)) as ShotLights
	if found != null:
		return found
	var made := ShotLights.new()
	made.name = NODE_NAME
	world.add_child(made)
	return made


## Lights the hull of `ship` with a bolt of `spec` that left it at `at`, flying toward `way` (both in the scene).
func shot(ship: Node3D, at: Vector3, way: Vector3, spec: WeaponSpec) -> void:
	var rig: LightRig = LightRig.of(self)
	if rig == null or spec.bolt_light_m <= 0.0:
		return
	var from: Variant = ShotCull.listener(self)
	if from != null and not ShotCull.within(from as Vector3, ship.global_position, ShotCull.FLASH_RANGE_M):
		return
	var made: Shot = null
	if shots.size() >= LIGHTS:
		made = shots.pop_front()
	else:
		made = Shot.new()
		made.emitter = LightEmitter.new("shot", LightEmitter.PRIORITY_MUZZLE_FLASH, Color.WHITE, 0.0, 1.0, FALLOFF)
		rig.add_emitter(made.emitter)
	var color: Color = spec.bolt_color
	made.emitter.color = Color(color / maxf(maxf(color.r, color.g), maxf(color.b, 1e-6)), 1.0)
	made.emitter.omni_range = spec.bolt_light_m
	made.emitter.anchor = ship
	made.from = ship.to_local(at)
	made.velocity = ship.global_basis.inverse() * way.normalized() * spec.muzzle_speed_mps
	made.energy = spec.bolt_light_energy
	made.age_s = 0.0
	shots.append(made)
	_place(made)
	set_process(true)


func _ready() -> void:
	set_process(not shots.is_empty())


func _process(delta: float) -> void:
	var rig: LightRig = LightRig.of(self)
	for k: int in range(shots.size() - 1, -1, -1):
		var one: Shot = shots[k]
		one.age_s += delta
		if not is_instance_valid(one.emitter.anchor) or one.age_s * one.velocity.length() >= REACHES * one.emitter.omni_range:
			one.emitter.energy = 0.0
			if rig != null:
				rig.remove_emitter(one.emitter)
			shots.remove_at(k)
		else:
			_place(one)
	set_process(not shots.is_empty())


func _place(one: Shot) -> void:
	one.emitter.offset = one.from + one.velocity * one.age_s
	one.emitter.energy = one.energy * (1.0 - one.age_s * one.velocity.length() / (REACHES * one.emitter.omni_range))
