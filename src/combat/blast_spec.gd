class_name BlastSpec
extends RefCounted
## One kind of blast (M10-T09, D12.6, Q53): its damage at the centre, its fireball, its push, and the curve both fall off by. Pure:
## `BlastTable` makes these from `data/capitals/capitals.json`, `BlastResolver` lands them.
##
## One number, `fireball_m`, is both how large the blast is drawn (`drawn_radius_m`) and how far it hurts (`radius_m`: the fireball's
## edge or a little farther, `reach` fireballs), so a blast never hurts where it is not seen.
##
## Damage `d0 x f(d)` and push `dv = impulse x f(d) x A / m` (capped), with `f(d) = (1 - x^2)^2`, `x` the share of the way from the
## core (the skin of the hull that blew, 0 for none) to the radius: 1 as far as the core, easing to nothing at the radius, `d`
## measured to the hull's nearest hit volume.

## A blast's energy per point of centre damage, J, and the push's cap, m/s (D12.6's defaults; the table overrides them).
const FLASH_J_PER_D0: float = 5.0e6
const PUSH_CAP_MPS: float = 50.0

## The table's row this came from (`fighter_death`, `capital_reactor`, ...), for readouts.
var source: StringName = &""
## Hull points at the centre.
var d0: float = 0.0
## The fireball's radius at its largest, m: the one number its size and its reach come from.
var fireball_m: float = 0.0
## How far the blast hurts, in fireballs, and so in metres.
var reach: float = 1.0
var radius_m: float:
	get:
		return fireball_m * reach
## How far out the blast has its full strength, m.
var core_m: float = 0.0
## N s/m^2: the push's impulse per square metre of the hull's face at the centre.
var impulse: float = 0.0
var flash_j_per_d0: float = FLASH_J_PER_D0
## Drawn no smaller than this on the screen, its fireball's radius at its largest, px at 1080 lines; 0: its true size. Looks alone.
var least_px: float = 0.0
## Drawn with tongues of flame in place of a round rim while it is kept that large.
var ragged: bool = false
var push_cap_mps: float = PUSH_CAP_MPS


## A blast drawn `p_fireball_m` large that hurts out to `p_reach` times that.
static func make(p_source: StringName, p_d0: float, p_fireball_m: float, p_impulse: float, p_reach: float = 1.0) -> BlastSpec:
	var out := BlastSpec.new()
	out.source = p_source
	out.d0 = maxf(p_d0, 0.0)
	out.fireball_m = maxf(p_fireball_m, 0.0)
	out.reach = maxf(p_reach, 1.0)
	out.impulse = maxf(p_impulse, 0.0)
	return out


## The curve at `distance_m` from the centre: 1 as far as `core` (or inside a hull), 0 at the radius and beyond.
static func falloff(distance_m: float, radius: float, core: float = 0.0) -> float:
	if not (radius > 0.0) or not (distance_m < radius):
		return 0.0
	if distance_m <= core:
		return 1.0
	var x: float = maxf(distance_m - core, 0.0) / (radius - core)
	var k: float = 1.0 - x * x
	return k * k


## Hull points a hull whose nearest hit volume is `distance_m` away takes.
func damage_at(distance_m: float) -> float:
	return d0 * falloff(distance_m, radius_m, core_m)


## The speed a hull of `mass_kg` with a mean box face of `area_m2` gains `distance_m` away, m/s, capped.
func push_at(distance_m: float, area_m2: float, mass_kg: float) -> float:
	if not (mass_kg > 0.0):
		return 0.0
	return minf(impulse * falloff(distance_m, radius_m, core_m) * maxf(area_m2, 0.0) / mass_kg, push_cap_mps)


## The blast's energy, J: what the far flashes read (how long one lasts).
func energy_j() -> float:
	return flash_j_per_d0 * d0


## What `ExplosionPool` and the level of detail take for this blast, m: they draw its fireball `FIREBALL_FINAL_SCALE` times as large.
func drawn_radius_m() -> float:
	return fireball_m / ExplosionPool.FIREBALL_FINAL_SCALE


## A copy with its damage, fireball and push scaled (a death's cargo).
func scaled(d0_scale: float, fireball_scale: float, impulse_scale: float) -> BlastSpec:
	var out: BlastSpec = make(source, d0 * d0_scale, fireball_m * fireball_scale, impulse * impulse_scale, reach)
	out.core_m = core_m
	out.flash_j_per_d0 = flash_j_per_d0
	out.push_cap_mps = push_cap_mps
	return out


## A copy with a fireball of `p_fireball_m`, set off inside a hull whose skin is `skin_m` from the centre: at full strength as far as
## that, so a smaller reach takes nothing from what the blast does right beside the hull. The core ends at the fireball's edge at most.
func sized(p_fireball_m: float, skin_m: float) -> BlastSpec:
	var out: BlastSpec = scaled(1.0, 1.0, 1.0)
	out.fireball_m = maxf(p_fireball_m, 0.0)
	out.core_m = clampf(skin_m, 0.0, out.fireball_m)
	return out


## The mean face area of a box of `size` (full extents), m^2: what a push acts on.
static func mean_face_area(size: Vector3) -> float:
	var s: Vector3 = size.abs()
	return (s.x * s.y + s.y * s.z + s.z * s.x) / 3.0


func _to_string() -> String:
	return "BlastSpec(%s d0 %.0f fireball %.0f m R %.0f m I0 %.0f)" % [source, d0, fireball_m, radius_m, impulse]
