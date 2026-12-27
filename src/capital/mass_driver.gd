class_name MassDriver
extends RefCounted
## The mass driver of one capital ship (a `mass_driver` block in its hardpoints, the Primus's alone): what it does, worked out from the sim
## times at which its last chase, shot and loading began, so a pause holds it and nothing drifts. `MassDrivers` ticks it and throws the rock.
##
## - **A shot** begins with the chase: the lamps on both drums run round, faster each turn, until all of them burn, and the rock leaves the
##   cradle in a flash (`MassDriverRules`). A chase that has begun needs no hand on the trigger. It is broken off, and the rock stays, as soon
##   as something is in its way (`Wait`).
## - **It fires at planets and moons**, never at a ship: the bow's line has to meet one. No crew does it by itself (`order`).
## - **Loading.** The ship comes with one rock. The next is pulled in along the rails, out of an asteroid field the ship is in: one on its
##   way comes in whatever the ship does then. With no field near, the cradle stays empty and the lamps dark.
## - It is a section of its own: shot off, it is gone, with a rock on it drifting free.

## Why it does not fire now; NONE: it can.
enum Wait { NONE, SHOT_OFF, NO_POWER, NO_FIELD, LOADS, CHASES, RECOVERS, NO_PLANET, IN_THE_WAY, DOCKING }

## How the HUD and the console say it.
const WAITS: Dictionary = {Wait.NONE: "ready", Wait.SHOT_OFF: "shot off", Wait.NO_POWER: "no power", Wait.NO_FIELD: "no rock: fly into an asteroid field",
		Wait.LOADS: "loads", Wait.CHASES: "fires", Wait.RECOVERS: "recovers", Wait.NO_PLANET: "no planet ahead",
		Wait.IN_THE_WAY: "a friend in the way", Wait.DOCKING: "a craft is docking"}
## How bright the lamps are at rest with a rock in the cradle or on its way in: a glow, no more.
const REST_LEVEL: float = 0.02
const NEVER: float = -INF

var ship: CapitalShip = null
## The section it is, and the piece of the hull that comes off with it.
var section: String = ""
var piece: String = ""
## Where its lamps are and which way each looks (body frame), and each one's place in the run round its drum.
var lamps: PackedVector3Array = PackedVector3Array()
var lamps_out: PackedVector3Array = PackedVector3Array()
var places: PackedInt32Array = PackedInt32Array()
var drums: PackedVector3Array = PackedVector3Array()
## The middle of the rock at rest, half its size, and where the rails begin.
var cradle: Vector3 = Vector3.ZERO
var rock_half: Vector3 = Vector3.ONE
var rails_fore: Vector3 = Vector3.ZERO

## Whether a rock lies in the cradle.
var loaded: bool = true
## When the chase under way began, when the last shot left, when the rock on the rails set off and when a chase was broken off, sim s.
var chase_at: float = NEVER
var fired_at: float = NEVER
var load_at: float = NEVER
var broken_at: float = NEVER
## Shots so far, broken off chases not among them.
var shots: int = 0
## A crew's order to fire: from this sim time on, at the first chance; INF without one.
var ordered_at: float = INF
## Why it does not fire, as of the last look, and what lies ahead: a body's id and how far off its surface is, m.
var waits: Wait = Wait.NONE
var ahead: StringName = &""
var ahead_name: String = ""
var ahead_m: float = 0.0
## Whether it stood in an asteroid field at the last look.
var in_field: bool = false
## It came off the ship.
var is_off: bool = false

var _broken_t: float = 0.0  # how far the broken off chase had come, s


## The driver of `p_ship`, or null for a hull without one.
static func make(p_ship: CapitalShip) -> MassDriver:
	var raw: Dictionary = block_of(p_ship.hardpoints())
	if raw.is_empty():
		return null
	var made := MassDriver.new()
	made.ship = p_ship
	made.section = str(raw["section"])
	made.piece = str(raw["piece"])
	for lamp: Dictionary in raw["lamps"]:
		made.lamps.append(JsonFile.vec3(lamp["position"]))
		made.lamps_out.append(JsonFile.vec3(lamp["out"]))
		made.places.append(int(lamp["place"]))
	for drum: Array in raw["drums"]:
		made.drums.append(JsonFile.vec3(drum))
	made.cradle = JsonFile.vec3(raw["cradle"])
	made.rock_half = JsonFile.vec3(raw["rock_half_m"])
	made.rails_fore = JsonFile.vec3(raw["rails_fore"])
	return made


static func block_of(hardpoints: Dictionary) -> Dictionary:
	return hardpoints.get("mass_driver", {})


func is_chasing() -> bool:
	return chase_at != NEVER


func is_loading() -> bool:
	return load_at != NEVER


## Whether a shot could begin now but for what lies ahead: what stands in its way of its own.
func own_wait(now: float) -> Wait:
	if is_off or ship.damage.is_destroyed:
		return Wait.SHOT_OFF
	if not ship.damage.has_power() or ship.is_hulk() or ship.in_shock:
		return Wait.NO_POWER
	if is_chasing():
		return Wait.CHASES
	if is_loading():
		return Wait.LOADS
	if not loaded:
		return Wait.LOADS if in_field else Wait.NO_FIELD
	if ready_in(now) > 0.0:
		return Wait.RECOVERS
	return Wait.NONE


## The chase begins.
func begin(now: float) -> void:
	chase_at = now
	broken_at = NEVER


## The chase is broken off: its lamps wind down, the rock stays where it is.
func break_off(now: float) -> void:
	if not is_chasing():
		return
	_broken_t = now - chase_at
	broken_at = now
	chase_at = NEVER


## The rock has left the cradle.
func shoot(now: float) -> void:
	fired_at = now
	chase_at = NEVER
	loaded = false
	shots += 1
	ordered_at = INF


## One tick of the loading: a rock sets off along the rails while the ship is in a field, and lies in the cradle `load_s` later. True on the
## tick one sets off.
func load_on(now: float) -> bool:
	if is_loading():
		if now - load_at >= MassDriverRules.rule("load_s"):
			loaded = true
			load_at = NEVER
		return false
	if loaded or not in_field or now < fired_at + MassDriverRules.FADE_S:
		return false
	load_at = now
	return true


## A rock lies in the cradle at once, and the next shot need not wait.
func fill() -> void:
	loaded = true
	load_at = NEVER
	fired_at = NEVER


## As the ship was built: a rock in the cradle, nothing under way.
func reset() -> void:
	fill()
	chase_at = NEVER
	broken_at = NEVER
	ordered_at = INF


## Seconds until the next chase may begin, 0 when it may: the rock on its way in and the pause after a shot. With no rock to come: INF.
func ready_in(now: float) -> float:
	var pause: float = maxf(fired_at + MassDriverRules.rule("cycle_s") - MassDriverRules.rule("fires_s") - now, 0.0)
	if is_loading():
		return maxf(load_at + MassDriverRules.rule("load_s") - now, pause)
	return pause if loaded else maxf(pause, MassDriverRules.rule("load_s")) if in_field else INF


## How ready it is, 0 to 1: the chase as it runs, else the rock's way in.
func readiness(now: float) -> float:
	if is_off:
		return 0.0
	if is_chasing():
		return clampf((now - chase_at) / MassDriverRules.rule("fires_s"), 0.0, 1.0)
	if is_loading():
		return rock_way(now)
	return 1.0 if loaded else 0.0


## How far along the rails the rock is, 0 to 1; 1 in the cradle, -1 with none.
func rock_way(now: float) -> float:
	if is_loading():
		return clampf((now - load_at) / MassDriverRules.rule("load_s"), 0.0, 1.0)
	return 1.0 if loaded else -1.0


## How brightly the lamps at `place` of both drums burn, 0 to 1.
func lamp_level(place: int, now: float) -> float:
	if is_off or ship.is_hulk():
		return 0.0
	var rest: float = REST_LEVEL if loaded or is_loading() else 0.0
	if is_chasing():
		return maxf(MassDriverRules.lamp_at(place, now - chase_at), rest)
	if now - fired_at < MassDriverRules.FADE_S:
		return 1.0 - (now - fired_at) / MassDriverRules.FADE_S
	if now - broken_at < MassDriverRules.WIND_DOWN_S:
		return maxf(MassDriverRules.lamp_at(place, _broken_t) * (1.0 - (now - broken_at) / MassDriverRules.WIND_DOWN_S), rest)
	return rest


## How many lamps burn at more than half their strength (a readout).
func lamps_lit(now: float) -> int:
	var lit: int = 0
	for place: int in places:
		lit += int(lamp_level(place, now) > 0.5)
	return lit


## How bright the flash of the last shot is now, 0 to 1.
func flash(now: float) -> float:
	return MassDriverRules.flash_at(now - fired_at) if fired_at != NEVER else 0.0


## Why it waits, as the pilot reads it.
func wait_text(now: float) -> String:
	if waits == Wait.LOADS or waits == Wait.RECOVERS:
		return "%s, %.0f s" % [WAITS[waits], ceilf(ready_in(now))]
	return WAITS[waits]
