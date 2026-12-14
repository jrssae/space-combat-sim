class_name LaneOrder
extends RefCounted
## The numbers a traffic order reaches the native brains as (M10-T115; `native/src/lane_run.rs`, `ORDER_FLOATS`): hold at a
## waiting point, or run a lane into a gate's mouth. Positions go as universe positions, so the frame's rebases never move
## them.

const FLOATS: int = 29
const FLAG_HOLD_SHORT: int = 1
const FLAG_PACED: int = 2
const FLAG_REVERSE: int = 4
const FLAG_LATCHED: int = 8


## A run down `lane` (x, y in the gate's frame) into `gate`'s mouth at `speed_mps`: latched onto the run-in or still lining
## up, with the vortex opening in `open_in_s` (INF: shut) and the run-in held short while `hold_short`.
static func run(world: WorldFrame, gate: Jumpgate, lane: Vector2, speed_mps: float, open_in_s: float, hold_short: bool,
		paced: bool, reverse: bool, latched: bool, rest: Vector3) -> PackedFloat64Array:
	var origin: Array = _universe(world, gate.global_position)
	var basis: Basis = gate.global_basis.orthonormalized()
	var semi: Vector2 = gate.fit.semi_axes()
	var flags: int = (FLAG_HOLD_SHORT if hold_short else 0) | (FLAG_PACED if paced else 0) \
			| (FLAG_REVERSE if reverse else 0) | (FLAG_LATCHED if latched else 0)
	var out := PackedFloat64Array([1.0])
	out.append_array(origin)
	out.append_array([basis.x.x, basis.x.y, basis.x.z, basis.y.x, basis.y.y, basis.y.z, basis.z.x, basis.z.y, basis.z.z])
	out.append_array([rest.x, rest.y, rest.z, semi.x, semi.y, lane.x, lane.y, speed_mps,
			open_in_s if is_finite(open_in_s) else -1.0, float(flags), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	return out


## A hold at `at` (World), arriving at rest and turning to `facing` there.
static func hold(world: WorldFrame, at: Vector3, facing: Vector3, rest: Vector3) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(FLOATS)
	out.fill(0.0)
	out[13] = rest.x
	out[14] = rest.y
	out[15] = rest.z
	var u: Array = _universe(world, at)
	out[23] = u[0]
	out[24] = u[1]
	out[25] = u[2]
	out[26] = facing.x
	out[27] = facing.y
	out[28] = facing.z
	return out


static func _universe(world: WorldFrame, at: Vector3) -> Array:
	if world == null:
		return [at.x, at.y, at.z]
	var u: UniversePos = world.to_universe(at)
	return [u.x, u.y, u.z]
