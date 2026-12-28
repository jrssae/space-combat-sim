class_name FxSpecs
extends RefCounted
## The particle effects of combat (M3-T23, architecture D8): how many emitters each pool holds, how much each throws and how
## fast, plus the pure maths that aims a burst and scales it by `settings.particle_density`. The process materials and meshes
## that realise these numbers are in `assets/fx/`; a test keeps the two in step.

const HIT: int = 0
const RAM: int = 1
const EXPLOSION_SPARKS: int = 2
const EXPLOSION_FRAGMENTS: int = 3
const EXPLOSION_GAS: int = 4
const DEBRIS: int = 5
## An interceptor pulse meeting a projectile (M7-T41): a small scatter of sparks in the projectile's colour (`FxPool.tint`).
const INTERCEPT: int = 6
## The welder's spatter (`WeldArc`): a few slow drops of glowing metal, thrown many times a second.
const WELD: int = 7
## The sprays of glowing bits a cutscene's explosion throws, by the blast's size, and the torn scraps that drift out of it. Their
## speeds and sizes are in blast radii: a burst takes the radius as its `size` (`FxPool.burst`).
const SPRAY_SMALL: int = 8
const SPRAY_MEDIUM: int = 9
const SPRAY_LARGE: int = 10
const SPRAY_SCRAPS: int = 11
## What a bolt throws off the hull it strikes, a light one's few bits and a heavy one's burst; their speeds and sizes are in
## `hit_reach_m`.
const STRIKE_LIGHT: int = 12
const STRIKE_HEAVY: int = 13
## The short streaks round every explosion in play, by the blast's size, in blast radii too: they stay close round the fireball.
const BURST_SMALL: int = 14
const BURST_MEDIUM: int = 15
const BURST_LARGE: int = 16
const COUNT: int = 17

## The blast radii where the middle and the large spray take over, and where the large one is at its fullest, m.
const SPRAY_MEDIUM_FROM_M: float = 25.0
const SPRAY_LARGE_FROM_M: float = 60.0
const SPRAY_FULL_M: float = 200.0
## The share of a spray's bits thrown at the small end of its range of sizes.
const SPRAY_LEAST: float = 0.5
## A strike's reach unless its weapon has its own (`WeaponSpec.spray_reach_m`), m: a 10 point bolt's, growing with the square root of the damage, within limits; plasma throws farther.
const STRIKE_REACH_M: float = 3.4
const STRIKE_REACH_LIMITS := Vector2(2.4, 18.0)
const STRIKE_PLASMA_REACH: float = 1.6
## From this reach on a strike is a heavy one's.
const STRIKE_HEAVY_FROM_M: float = 6.0

## A chunk vents for this long (2-4 s), always well inside its own 8 s life.
const DEBRIS_MIN_S: float = 2.0
const DEBRIS_MAX_S: float = 4.0

const _STREAK_MESH: String = "res://assets/fx/fx_streak_mesh.tres"
const _SPARK_MESH: String = "res://assets/fx/fx_spark_mesh.tres"
const _FRAGMENT_MESH: String = "res://assets/fx/fx_fragment_mesh.tres"
const _GAS_MESH: String = "res://assets/fx/fx_gas_mesh.tres"
const _BIT_MESH: String = "res://assets/fx/fx_bit_mesh.tres"
const _SCRAP_MESH: String = "res://assets/fx/fx_scrap_mesh.tres"
const _BURST_MESH: String = "res://assets/fx/fx_burst_mesh.tres"
const _STRIKE_MESH: String = "res://assets/fx/fx_strike_mesh.tres"

# Per effect: pool size, particles per full burst, particle lifetime (the longest), launch speed range relative to the source,
# cone half-angle around the burst direction, whether it keeps emitting until stopped (a vent), and its resources. A `tinted`
# effect's emitters each own their process material, so a burst can take its own colour. An `explosiveness` under 1 throws the
# bits over the first part of the life instead of at once; a `fan` is the material of a burst that has a direction.
const _SPECS: Array[Dictionary] = [
	{"name": "hit", "emitters": 12, "amount": 24, "lifetime_s": 0.45, "speed_mps": Vector2(20.0, 70.0), "spread_deg": 28.0,
			"continuous": false, "material": "res://assets/fx/fx_hit.tres", "mesh": _STREAK_MESH},
	{"name": "ram", "emitters": 6, "amount": 48, "lifetime_s": 0.9, "speed_mps": Vector2(10.0, 60.0), "spread_deg": 70.0,
			"continuous": false, "material": "res://assets/fx/fx_ram.tres", "mesh": _STREAK_MESH},
	{"name": "explosion_sparks", "emitters": 4, "amount": 80, "lifetime_s": 1.2, "speed_mps": Vector2(40.0, 150.0), "spread_deg": 180.0,
			"continuous": false, "material": "res://assets/fx/fx_explosion_sparks.tres", "mesh": _STREAK_MESH},
	{"name": "explosion_fragments", "emitters": 4, "amount": 20, "lifetime_s": 3.0, "speed_mps": Vector2(5.0, 20.0), "spread_deg": 180.0,
			"continuous": false, "material": "res://assets/fx/fx_explosion_fragments.tres", "mesh": _FRAGMENT_MESH},
	{"name": "explosion_gas", "emitters": 4, "amount": 10, "lifetime_s": 0.7, "speed_mps": Vector2(8.0, 18.0), "spread_deg": 180.0,
			"continuous": false, "material": "res://assets/fx/fx_explosion_gas.tres", "mesh": _GAS_MESH},
	{"name": "debris", "emitters": 16, "amount": 36, "lifetime_s": 0.8, "speed_mps": Vector2(1.0, 6.0), "spread_deg": 180.0,
			"continuous": true, "material": "res://assets/fx/fx_debris.tres", "mesh": _STREAK_MESH},
	{"name": "intercept", "emitters": 24, "amount": 12, "lifetime_s": 0.3, "speed_mps": Vector2(15.0, 45.0), "spread_deg": 180.0,
			"continuous": false, "material": "res://assets/fx/fx_intercept.tres", "mesh": _SPARK_MESH, "tinted": true},
	{"name": "weld", "emitters": 14, "amount": 14, "lifetime_s": 0.9, "speed_mps": Vector2(1.5, 9.0), "spread_deg": 75.0,
			"continuous": false, "material": "res://assets/fx/fx_weld.tres", "mesh": "res://assets/fx/fx_weld_mesh.tres"},
	{"name": "spray_small", "emitters": 8, "amount": 480, "lifetime_s": 1.7, "speed_mps": Vector2(0.3, 3.6), "spread_deg": 180.0, "explosiveness": 0.8,
			"continuous": false, "material": "res://assets/fx/fx_spray_small.tres", "fan": "res://assets/fx/fx_spray_small_fan.tres", "mesh": _BIT_MESH},
	{"name": "spray_medium", "emitters": 8, "amount": 1600, "lifetime_s": 3.0, "speed_mps": Vector2(0.12, 1.9), "spread_deg": 180.0, "explosiveness": 0.6,
			"continuous": false, "material": "res://assets/fx/fx_spray_medium.tres", "fan": "res://assets/fx/fx_spray_medium_fan.tres", "mesh": _BIT_MESH},
	{"name": "spray_large", "emitters": 12, "amount": 3200, "lifetime_s": 5.0, "speed_mps": Vector2(0.06, 1.15), "spread_deg": 180.0, "explosiveness": 0.6,
			"continuous": false, "material": "res://assets/fx/fx_spray_large.tres", "fan": "res://assets/fx/fx_spray_large_fan.tres", "mesh": _BIT_MESH},
	{"name": "spray_scraps", "emitters": 16, "amount": 80, "lifetime_s": 6.0, "speed_mps": Vector2(0.05, 0.6), "spread_deg": 180.0, "explosiveness": 0.9,
			"continuous": false, "material": "res://assets/fx/fx_spray_scraps.tres", "fan": "res://assets/fx/fx_spray_scraps_fan.tres", "mesh": _SCRAP_MESH},
	{"name": "strike_light", "emitters": 32, "amount": 36, "lifetime_s": 0.8, "speed_mps": Vector2(0.5, 3.4), "spread_deg": 48.0,
			"continuous": false, "material": "res://assets/fx/fx_strike_light.tres", "mesh": _STRIKE_MESH},
	{"name": "strike_heavy", "emitters": 16, "amount": 240, "lifetime_s": 1.2, "speed_mps": Vector2(0.15, 2.3), "spread_deg": 55.0, "explosiveness": 0.85,
			"continuous": false, "material": "res://assets/fx/fx_strike_heavy.tres", "mesh": _STRIKE_MESH},
	{"name": "burst_small", "emitters": 16, "amount": 480, "lifetime_s": 0.9, "speed_mps": Vector2(1.0, 2.4), "spread_deg": 180.0,
			"continuous": false, "material": "res://assets/fx/fx_burst_small.tres", "mesh": _BURST_MESH},
	{"name": "burst_medium", "emitters": 12, "amount": 800, "lifetime_s": 1.4, "speed_mps": Vector2(0.8, 1.7), "spread_deg": 180.0, "explosiveness": 0.9,
			"continuous": false, "material": "res://assets/fx/fx_burst_medium.tres", "mesh": _BURST_MESH},
	{"name": "burst_large", "emitters": 12, "amount": 900, "lifetime_s": 2.0, "speed_mps": Vector2(0.4, 1.05), "spread_deg": 180.0, "explosiveness": 0.85,
			"continuous": false, "material": "res://assets/fx/fx_burst_large.tres", "mesh": _BURST_MESH},
]


## The numbers of `effect` (`HIT` ... `BURST_LARGE`).
static func spec(effect: int) -> Dictionary:
	return _SPECS[effect]


## The streaks of an explosion of `radius_m` in play; `spray_share` is the share of them it throws.
static func burst_for(radius_m: float) -> int:
	return BURST_SMALL + spray_for(radius_m) - SPRAY_SMALL


## The spray of a cutscene's explosion of `radius_m`, and the share of its bits it throws: more of them the larger the blast.
static func spray_for(radius_m: float) -> int:
	if radius_m < SPRAY_MEDIUM_FROM_M:
		return SPRAY_SMALL
	return SPRAY_MEDIUM if radius_m < SPRAY_LARGE_FROM_M else SPRAY_LARGE


static func spray_share(radius_m: float) -> float:
	match spray_for(radius_m):
		SPRAY_SMALL:
			return lerpf(SPRAY_LEAST, 1.0, clampf(radius_m / SPRAY_MEDIUM_FROM_M, 0.0, 1.0))
		SPRAY_MEDIUM:
			return lerpf(SPRAY_LEAST, 1.0, inverse_lerp(SPRAY_MEDIUM_FROM_M, SPRAY_LARGE_FROM_M, radius_m))
	return lerpf(SPRAY_LEAST, 1.0, clampf(inverse_lerp(SPRAY_LARGE_FROM_M, SPRAY_FULL_M, radius_m), 0.0, 1.0))


## How far a bolt of `damage` throws its bits off a hull, m (their speeds and sizes follow it), and its spray.
static func hit_reach_m(damage: float, plasma: bool) -> float:
	var reach: float = STRIKE_REACH_M * sqrt(maxf(damage, 0.0) / 10.0) * (STRIKE_PLASMA_REACH if plasma else 1.0)
	return clampf(reach, STRIKE_REACH_LIMITS.x, STRIKE_REACH_LIMITS.y)


static func strike_for(reach_m: float) -> int:
	return STRIKE_LIGHT if reach_m < STRIKE_HEAVY_FROM_M else STRIKE_HEAVY


## The share of a strike's bits a bolt throws: by its reach within its spray's range, all of them for plasma.
static func strike_share(reach_m: float, plasma: bool) -> float:
	if plasma:
		return 1.0
	if reach_m < STRIKE_HEAVY_FROM_M:
		return lerpf(0.4, 1.0, inverse_lerp(STRIKE_REACH_LIMITS.x, STRIKE_HEAVY_FROM_M, reach_m))
	return lerpf(0.4, 0.8, inverse_lerp(STRIKE_HEAVY_FROM_M, STRIKE_REACH_LIMITS.y, reach_m))


## Particles a burst throws at `density` (0-1, `settings.particle_density`): 0 at 0, the full amount at 1.
static func amount_for(effect: int, density: float) -> int:
	return roundi(int(_SPECS[effect]["amount"]) * clampf(density, 0.0, 1.0))


## The share of the emitter's particles that `amount_for` keeps, for `GPUParticles3D.amount_ratio`.
static func ratio_for(effect: int, density: float) -> float:
	return float(amount_for(effect, density)) / float(int(_SPECS[effect]["amount"]))


## Where hull-hit sparks fly: the bolt's direction mirrored about the hull's surface normal, always on the outer side.
static func hit_direction(bolt_direction: Vector3, surface_normal: Vector3) -> Vector3:
	if surface_normal.length_squared() < 1e-12:
		return -bolt_direction.normalized() if bolt_direction.length_squared() > 1e-12 else Vector3.UP
	var normal: Vector3 = surface_normal.normalized()
	if bolt_direction.length_squared() < 1e-12:
		return normal
	var incoming: Vector3 = bolt_direction.normalized()
	if incoming.dot(normal) > 0.0:
		normal = -normal  # a normal that faces away from the bolt is the far side of the same surface
	return (incoming - 2.0 * incoming.dot(normal) * normal).normalized()


## A rotation whose +Y is `direction`, which is the way a burst's cone points. Identity for no direction.
static func basis_facing(direction: Vector3) -> Basis:
	if direction.length_squared() < 1e-12:
		return Basis.IDENTITY
	var y: Vector3 = direction.normalized()
	var helper: Vector3 = Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD
	var z: Vector3 = helper.cross(y).normalized()
	return Basis(y.cross(z), y, z)


## How long a chunk vents, from `unit` in 0-1 (a seeded random number, so a break-up looks the same each time).
static func debris_duration_s(unit: float) -> float:
	return lerpf(DEBRIS_MIN_S, DEBRIS_MAX_S, clampf(unit, 0.0, 1.0))


## How long an emitter stays taken by a burst: a one-shot until its last particle dies, a vent for `duration_s` plus that tail.
static func busy_s(effect: int, duration_s: float) -> float:
	var life: float = _SPECS[effect]["lifetime_s"]
	if not _SPECS[effect]["continuous"]:
		life *= 2.0 - float(_SPECS[effect].get("explosiveness", 1.0))
	return life + (maxf(duration_s, 0.0) if _SPECS[effect]["continuous"] else 0.0)
