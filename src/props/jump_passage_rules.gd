class_name JumpPassageRules
extends RefCounted
## The numbers of a ship's way through a jump vortex and of the drive that holds it (`data/jump/passage.json`, which explains them), and
## the speed of a ship coming out. Pure.

const PATH: String = "res://data/jump/passage.json"

## A long hull is clear of the mouth this long before the vortex has to close, s.
const SPARE_S: float = 2.0

static var EXIT_MPS: float = _number("exit_mps", 300.0)
static var SETTLE_MPS: float = _number("settle_mps", 60.0)
static var BRAKE_S: float = _number("brake_s", 3.0)
static var OPEN_COST: float = clampf(_number("open_cost", 0.6), 0.0, 1.0)
static var BEHIND_ALPHA: float = _number("behind_alpha", 0.3)
static var RIM_ALPHA: float = _number("rim_alpha", 0.75)


## The speed out of a vortex that may stay open `left_s` more, for a way of `way_m` until the longest ship's stern is clear: `EXIT_MPS`, more
## only for a hull so long that its drive would give out before.
static func exit_mps(way_m: float, left_s: float) -> float:
	return maxf(EXIT_MPS, way_m / maxf(left_s - SPARE_S, 1.0))


## A ship's velocity `since_s` after its stern left the mouth: from `exit` along `out` (unit) smoothly to `settle`.
static func leaving_velocity(out: Vector3, settle: Vector3, since_s: float, exit: float = EXIT_MPS) -> Vector3:
	return (out * exit).lerp(settle, smoothstep(0.0, 1.0, since_s / maxf(BRAKE_S, 1e-3)))


## How far a ship flies while it slows from `EXIT_MPS` to `settle_mps`, m.
static func brake_m(settle_mps: float = SETTLE_MPS) -> float:
	return 0.5 * (EXIT_MPS + settle_mps) * BRAKE_S


## How far in front of the mouth the middle of a ship `length_m` long is once it has slowed down, m.
static func out_m(length_m: float) -> float:
	return 0.5 * length_m + brake_m()


## From the ring until a ship `half_length_m` from middle to stern has slowed down, out of a funnel `depth_m` deep, s.
static func way_out_s(depth_m: float, half_length_m: float) -> float:
	return (depth_m + half_length_m) / EXIT_MPS + BRAKE_S


static func _number(key: String, fallback: float) -> float:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	var value: Variant = (parsed as Dictionary).get(key) if parsed is Dictionary else null
	return float(value) if (value is float or value is int) and float(value) >= 0.0 else fallback
