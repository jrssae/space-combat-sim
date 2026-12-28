class_name NativeThink
extends RefCounted
## Lets a test fly an `AiPilot` on a hand-built `Perception`, with no ship and no physics: every think loads the perception
## into a brain host of its own as rows (the pilot's ship, its contacts and statics, what `broadcasts` and `incoming_fire`
## say) and asks the pilot's native slot there. The host's command has passed the avoidance filter; the wish in
## `desired_velocity` is the behaviour's own. A pilot keeps the capability and the guns of its first perception.

const HOST_CLASS: StringName = &"ScsBrains"
## The faction index of the pilot's own ship; contact `i` is faction `i + 1`, so each keeps the relation the test gave it.
const OWN_FACTION: int = 0
const FAR_REACH_M: float = 1.0e9

var host: Object = null
## The contacts heard from beyond the sensors, and the hostile bolts about to pass through the ship.
var broadcasts: Array[Contact] = []
var incoming_fire: int = 0


func _init() -> void:
	host = NativeLib.instantiate(HOST_CLASS)
	host.set_settings(0, 16)  # no cut: the pilot sees every contact it is given


## One think of `pilot` on `p`, `dt` after the last.
func think(pilot: AiPilot, p: Perception, dt: float) -> PilotCommand:
	if pilot.base_profile.tactics == null:  # a profile built in the test: a slot is made with tactics
		pilot.base_profile.tactics = load(BrainFactory.DEFAULT_TACTICS_PATH) as RaiderTactics
	_load(p)
	return pilot.think(p, dt)


func _load(p: Perception) -> void:
	if p.self_id == 0:
		p.self_id = 1
	var seen: Array[Contact] = p.contacts + p.statics + broadcasts
	var ids := PackedInt64Array([p.self_id])
	var positions := PackedVector3Array([p.position])
	var velocities := PackedVector3Array([p.velocity])
	var bases := PackedVector3Array([p.basis.x, p.basis.y, p.basis.z])
	var radii := PackedFloat64Array([p.bounding_radius])
	var kinds := PackedByteArray([BodyKind.SHIP])
	var factions := PackedInt32Array([OWN_FACTION])
	var is_ship := PackedByteArray([1])
	var hulls := PackedFloat64Array([p.hull_fraction])
	var targets := PackedInt64Array([-1])
	var reaches := PackedFloat64Array([0.0])
	var names := PackedStringArray(["SELF"])
	var relations := PackedByteArray([Factions.Relation.FRIENDLY])
	for i: int in seen.size():
		var c: Contact = seen[i]
		ids.append(c.id)
		positions.append(c.position)
		velocities.append(c.velocity)
		var forward: Vector3 = c.forward.normalized()
		var right: Vector3 = forward.cross(c.up).normalized()
		bases.append_array([right, right.cross(forward), -forward])
		radii.append(c.bounding_radius)
		kinds.append(c.kind if c.is_ship or c.kind != BodyKind.SHIP else BodyKind.PROP)
		factions.append(i + 1)
		is_ship.append(1 if c.is_ship else 0)
		hulls.append(c.hull_fraction)
		targets.append(c.target_id)
		reaches.append(FAR_REACH_M if broadcasts.has(c) else 0.0)
		names.append(c.name)
		relations.append(c.relation)
	relations.append(Factions.Relation.HOSTILE)  # whoever fired the bolts
	assert(host.load_rows(ids, positions, velocities, bases, radii, kinds, factions, is_ship, hulls, targets, reaches, names),
			"the rows load")
	_load_bolts(p, relations.size() - 1)
	p.brains = host
	p.own_body_id = p.self_id
	p.relation_row = relations
	p.muzzle_local = p.basis.inverse() * p.muzzle_offset


# `incoming_fire` hostile bolts about to pass through the ship.
func _load_bolts(p: Perception, faction: int) -> void:
	var positions := PackedVector3Array()
	var velocities := PackedVector3Array()
	var factions := PackedInt32Array()
	var shooters := PackedInt64Array()
	for i: int in incoming_fire:
		positions.append(p.position + Vector3(0.0, float(i), 300.0))
		velocities.append(p.velocity + Vector3(0.0, 0.0, -600.0))
		factions.append(faction)
		shooters.append(0)
	assert(host.load_bolts(positions, velocities, factions, shooters), "the bolts load")
