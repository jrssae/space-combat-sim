class_name ArrivalFacing
extends RefCounted
## Which end of a ship comes out of a jump point or a gate first: the bow, but the stern of a hull that jumps tail first (`GateFacing.reverse`,
## the Vorlons), which turns round once it is out. Where there is a fight those come out bow first too, ready to fire. Asked as the ship
## is put into the funnel and again as it comes out of the ring, so a fight that began meanwhile counts.

## There is a fight where an enemy that can fight is this near, m: as far as an ally's fight counts for a ship that comes back.
const FIGHT_M: float = CapitalComeback.FIGHT_M


## The pose `body` comes out in along `out` (World, unit): its own, turned end for end when the other end is to lead. `fighting`: its fleet
## comes out to attack, however far the enemy still is.
static func basis_for(body: RigidBody3D, out: Vector3, fighting: bool = false) -> Basis:
	var now: Basis = body.global_basis
	if not GateFacing.reverse(body):
		return now
	var nose: Vector3 = out if fighting or in_a_fight(body) else -out
	return now if (-now.z).dot(nose) >= 0.0 else now * Basis(Vector3.UP, PI)


## Turns an arriving `body` where it stands so that the end that is to lead points out of the funnel of `frame` (its vortex's); whether that
## is its stern. It keeps its velocity and stops turning.
static func turn(body: RigidBody3D, frame: Transform3D, fighting: bool) -> bool:
	var out: Vector3 = -frame.basis.z.normalized()
	var facing: Basis = basis_for(body, out, fighting)
	if facing != body.global_basis:
		var velocity: Vector3 = body.linear_velocity
		place(body, Transform3D(facing, body.global_position))
		body.linear_velocity = velocity
		body.reset_physics_interpolation()
	return (-body.global_basis.z).dot(out) < 0.0


## Puts `body` at `xform` (World) without a turn on it; its velocity is the caller's to set.
static func place(body: RigidBody3D, xform: Transform3D) -> void:
	if body is Ship:
		(body as Ship).reset_to(xform)
	else:
		body.global_transform = xform
		body.angular_velocity = Vector3.ZERO


## Whether an enemy of `body` that can fight is within `FIGHT_M` of it.
static func in_a_fight(body: Node3D) -> bool:
	var sim: SimCore = SimCore.for_tree(body.get_tree())
	var hull: Damageable = Damageable.of(body)
	if sim == null or sim.core == null or hull == null:
		return false
	sim.turrets.refresh_relations()
	return sim.core.foe_near((sim.core.factions() as Array).find(hull.faction), body.global_position, FIGHT_M)
