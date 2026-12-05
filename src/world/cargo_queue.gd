class_name CargoQueue
extends RefCounted
## The cargo bay's line (M10-T101, Q138): one ship on the cargo lane at a time. A player who asks for a cargo visit while a
## freighter's cargo is being worked (or it is pulling out) waits in line at the waiting spot beside the lane and goes in once the
## bay is free; a freighter still positioning (on its way in or backing in, no pods at work yet) gives way to the player, waits at
## the same spot and comes in after. Pure: the bay's phases, who goes first and the waiting spot; `CargoBayHost` (the player) and
## `StationTraffic` (the freighters) are the node side.

enum Phase { FREE, POSITIONING, WORKING, LEAVING }
const PHASE_NAMES: Array[String] = ["free", "positioning", "working", "leaving"]
## The waiting spot lies this far out along the lane from the hold point and this far off the lane, m: clear of a Saturn 8 at the
## hold point or turning at the turning point, of the cargo pods (they fly between the bay and the hull) and of the freighters'
## way in and out along the lane, and within the cargo bay's reach.
const SPOT_OUT_M: float = 400.0
const SPOT_SIDE_M: float = 500.0


static func phase_name(phase: Phase) -> String:
	return PHASE_NAMES[phase]


## A traffic freighter's phase on the cargo lane from its cargo state (`StationTraffic`'s `cargo_state`): no pods yet, pods at
## work, or done and pulling out.
static func phase_of(cargo_state: StringName) -> Phase:
	if cargo_state == &"":
		return Phase.POSITIONING
	if cargo_state == &"working":
		return Phase.WORKING
	return Phase.LEAVING


## The phase that decides when two freighters are on the lane at once (a console spawn): work outranks pulling out, which outranks
## positioning.
static func busier(a: Phase, b: Phase) -> Phase:
	return a if _rank(a) >= _rank(b) else b


## The player waits in line: the bay's freighter is being worked or is pulling out.
static func player_waits(phase: Phase) -> bool:
	return phase == Phase.WORKING or phase == Phase.LEAVING


## The bay's freighter gives way to the player: it is still positioning, so the player goes in first.
static func gives_way(phase: Phase) -> bool:
	return phase == Phase.POSITIONING


## The waiting spot in the station's frame: `SPOT_OUT_M` out from `hold` along the lane (`toward` points into the bay) and
## `SPOT_SIDE_M` off it straight away from `away_from` (toward what to keep clear of: Babylon 5's docking lane runs below the cargo
## lane); with none, to the lane's side.
static func spot(hold: Vector3, toward: Vector3, away_from: Vector3 = Vector3.ZERO) -> Vector3:
	var along: Vector3 = toward.normalized()
	var side: Vector3 = -(away_from - along * away_from.dot(along))
	if side.length_squared() < 1e-6:
		side = along.cross(Vector3.UP)
		if side.length_squared() < 1e-6:
			side = along.cross(Vector3.RIGHT)
	return hold - along * SPOT_OUT_M + side.normalized() * SPOT_SIDE_M


## From `at` to the nearest point of `plan`'s docking lane line (the station's frame): what the waiting spot keeps away from.
static func to_dock_lane(plan: DockingPlan, at: Vector3) -> Vector3:
	if plan == null or not plan.valid:
		return Vector3.ZERO
	var a: Vector3 = plan.dock_in[0]["at"]
	var axis: Vector3 = (plan.mouth - a).normalized()
	return a + axis * (at - a).dot(axis) - at


static func _rank(phase: Phase) -> int:
	match phase:
		Phase.WORKING:
			return 3
		Phase.LEAVING:
			return 2
		Phase.POSITIONING:
			return 1
	return 0
