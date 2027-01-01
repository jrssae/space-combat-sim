class_name RaiderTactics
extends Resource
## The attack brain's numbers (architecture §15.8, M2-T07): ranges, speeds, the firing cone and timings of a raider's gun
## run. One resource, `assets/ai/raider_tactics.tres`; the defaults below are those values. Tune in (H).

## APPROACH: the closing speed to fly at beyond `near_range_m`, and inside it (m/s).
@export var closing_far_mps: float = 120.0
@export var closing_near_mps: float = 60.0
@export var near_range_m: float = 1500.0
## APPROACH: face the intercept lead once the velocity error is below this (m/s); before that, face the error.
@export var face_lead_delta_v_mps: float = 40.0
## FIRE while approaching: inside this range (m) and this angle off the lead (degrees).
@export var fire_range_m: float = 1200.0
@export var fire_cone_deg: float = 2.5
## FIRE: also only when the aim error would miss by less than this (m) at the target's range: `atan(fire_miss_m / range)`
## caps the cone, so the trigger tightens as the range grows. A hull a few metres across is hit within about this.
@export var fire_miss_m: float = 3.0
## CIRCLE: from `circle_far_m` in it stays around the target with its nose on it, each course at a distance between these two (m).
@export var circle_near_m: float = 400.0
@export var circle_far_m: float = 800.0
## CIRCLE: the speed (m/s) sideways around the target, less where its engines could not hold the curve, and how long (s) it keeps
## a course before it turns to another, give or take a third and by its skill.
@export var circle_mps: float = 120.0
@export var course_s: float = 5.0
## Speed cap, m/s, World frame (0 = none). It seeks at most this or the target's own speed, whichever is higher, plus its speed
## toward or around it, so a chaser always gains, even on a player flat out. Without it two
## ships each seeking the other's velocity plus a closing speed feed on each other, so the cap keeps a dogfight at fighting
## speed (M3-T10).
@export var max_speed_mps: float = 150.0
