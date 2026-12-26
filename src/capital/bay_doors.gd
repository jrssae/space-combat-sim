class_name BayDoors
extends RefCounted
## A launch bay's roll-up door (M10-T22, Q58): the pure rules. The generator leaves each door in `hardpoints.json` (`doors`): the
## shut shutter's centre, the way it faces out (`forward`) and rolls (`up`), its size and how many slats it has; its roll housing
## over the mouth is part of the hull. A door is shut whenever its bay is idle; the launch and docking code (T17) opens it first
## and shuts it after. Opening winds the shutter up, slat by slat, into the housing.

## Seconds a door takes to roll from shut to open or back, unless it names its own (`roll_s`).
const ROLL_SECONDS: float = 2.4
## The dark groove between two slats, as a share of a slat's pitch.
const GAP_SHARE: float = 0.1

## A shutter's slats, unless the door names its own colour.
const SLAT_COLOR: Color = Color(0.52, 0.53, 0.55)
## A bay's red lamp, fully open (as the station's `BayLights`): the grey hall reads red-lit only from it.
const LIGHT_ENERGY: float = 3.5
const LIGHT_ATTENUATION: float = 1.2


## The doors in a hardpoints dictionary (empty when the hull has none).
static func doors_of(hardpoints: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if hardpoints.get("doors") is Array:
		for d: Variant in hardpoints["doors"]:
			if d is Dictionary:
				out.append(d)
	return out


## The bay a door belongs to: "bay_fury_1_r_door" gives "bay_fury_1_r".
static func bay_of(door_name: String) -> String:
	return door_name.trim_suffix("_door")


## The shutter's frame in the hull: X across the mouth, Y the way it rolls up, Z out of the bay.
static func frame(door: Dictionary) -> Transform3D:
	return Transform3D(HullMarks.quad_basis(_vec(door.get("forward")), _vec(door.get("up"))), _vec(door.get("position")))


## The slats still out of the housing with the door `amount` open (0 shut, 1 open), bottom first: each its centre's height in
## the shutter's frame and its own height (the top one cut where it enters the housing).
static func slats(door: Dictionary, amount: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var size: Vector3 = _vec(door.get("size_m"))
	var count: int = maxi(int(door.get("slats", 1)), 1)
	var pitch: float = size.y / float(count)
	var top: float = 0.5 * size.y
	var lift: float = clampf(amount, 0.0, 1.0) * size.y
	for i: int in count:
		var lo: float = -top + float(i) * pitch + lift
		var hi: float = minf(lo + pitch * (1.0 - GAP_SHARE), top)
		if hi - lo <= 1e-3:
			break
		out.append(Vector2(0.5 * (lo + hi), hi - lo))
	return out


## Whether a door is the hull's own living skin, which gives way.
static func is_skin(door: Dictionary) -> bool:
	return str(door.get("kind", "")) == "skin"


## The dark plate behind the slats still out of the housing, so no bay light shows through their grooves: its centre's height
## in the shutter's frame and its own height (none when open).
static func backing(door: Dictionary, amount: float) -> Vector2:
	var tall: float = _vec(door.get("size_m")).y
	var lift: float = clampf(amount, 0.0, 1.0) * tall
	return Vector2(0.5 * lift, tall - lift)


## The `bay` light inside a door's bay (empty when it has none), so the door can light its hall as it opens.
static func light_of(hardpoints: Dictionary, bay: String) -> Dictionary:
	for light: Variant in hardpoints.get("lights", []) if hardpoints.get("lights") is Array else []:
		if light is Dictionary and str((light as Dictionary).get("name", "")) == bay + "_light":
			return light
	return {}


## The lamp a door lights as it opens: its bay's light, or none when that lamp stays lit (`steady`).
static func door_light_of(hardpoints: Dictionary, bay: String) -> Dictionary:
	var light: Dictionary = light_of(hardpoints, bay)
	return {} if is_steady(light) else light


## Whether a bay's lamp is lit with its door shut too (a hall someone looks into from inside, as a bridge's gallery does).
static func is_steady(light: Dictionary) -> bool:
	return bool(light.get("steady", false))


## A bay lamp's energy fully lit, and its falloff: its own (`energy`, `attenuation`), or a fighter bay's red.
static func lamp_energy(light: Dictionary) -> float:
	return float(light.get("energy", LIGHT_ENERGY))


static func lamp_attenuation(light: Dictionary) -> float:
	return float(light.get("attenuation", LIGHT_ATTENUATION))


## How strongly a bay lamp glints off its hall's walls: its own (`specular`; 0 for a soft lamp), or a light's usual glint.
static func lamp_specular(light: Dictionary) -> float:
	return float(light.get("specular", LightEmitter.DEFAULT_SPECULAR))


## The bay lamp's energy with the door `amount` open: dark while shut, so no light leaks round a closed door onto the hull.
static func light_energy(amount: float, lit: float = LIGHT_ENERGY) -> float:
	return lit * clampf(amount, 0.0, 1.0)


## Where a bay's light sits in the door's own frame.
static func light_offset(door: Dictionary, light: Dictionary) -> Vector3:
	return frame(door).affine_inverse() * _vec(light.get("position"))


## The slats' colour: the door's own (`colour`, sRGB), or a fighter bay's pale steel.
static func colour_of(door: Dictionary) -> Color:
	var c: Variant = door.get("colour")
	return Color(float(c[0]), float(c[1]), float(c[2])) if c is Array and (c as Array).size() == 3 else SLAT_COLOR


## Seconds this door takes to roll from shut to open or back: its own (`roll_s`, a tall door's), or a fighter bay's.
static func roll_seconds(door: Dictionary) -> float:
	return maxf(float(door.get("roll_s", ROLL_SECONDS)), 0.1)


## `amount` moved toward `target` by `delta` seconds of rolling, for a door that rolls in `roll_s`.
static func advance(amount: float, target: float, delta: float, roll_s: float = ROLL_SECONDS) -> float:
	return move_toward(amount, target, delta / roll_s)


static func _vec(v: Variant) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() == 3 else Vector3.ZERO
