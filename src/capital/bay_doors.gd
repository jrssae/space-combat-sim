class_name BayDoors
extends RefCounted
## A launch bay's roll-up door (M10-T22, Q58): the pure rules. The generator leaves each door in `hardpoints.json` (`doors`): the
## shut shutter's centre, the way it faces out (`forward`) and rolls (`up`), its size and how many slats it has; its roll housing
## over the mouth is part of the hull. A door is shut whenever its bay is idle; the launch and docking code (T17) opens it first
## and shuts it after. Opening winds the shutter up, slat by slat, into the housing.
##
## A `blind` door (`kind`) has no housing: each slat parts in the middle, turns edge-on about its long axis, and its two halves swing
## in on their outer ends until they lie flat along the hall's walls.

## Seconds a door takes to roll from shut to open or back, unless it names its own (`roll_s`).
const ROLL_SECONDS: float = 2.4
## The dark groove between two slats, as a share of a slat's pitch.
const GAP_SHARE: float = 0.1


## A blind's slats are turned edge-on by the first of these shares of its way, and start to turn back at the second.
const BLIND_TURNED: float = 0.35
const BLIND_BACK: float = 0.6
const BLIND_TURN: float = deg_to_rad(82.0)
## How much darker than its bars a blind's plates are, so that the bars show in any light.
const BLIND_PLATE_DARK: float = 0.6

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


## Whether a door is a blind, not a shutter that rolls up.
static func is_blind(door: Dictionary) -> bool:
	return str(door.get("kind", "")) == "blind"


## A blind's half slats with the door `amount` open, two to a slat from the lowest up, port first: each the frame of a mesh whose X runs
## from its hinge to the door's middle over one unit, whose Y is one unit tall and whose Z looks out of the bay, in the door's frame.
static func blind_halves(door: Dictionary, amount: float) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var count: int = maxi(int(door.get("slats", 1)), 1)
	var size: Vector3 = _vec(door.get("size_m"))
	var widths: Array = door.get("widths_m", []) as Array
	var pitch: float = size.y / float(count)
	var turn: float = BLIND_TURN * (smoothstep(0.0, BLIND_TURNED, amount) - smoothstep(BLIND_BACK, 1.0, amount))
	var swing: float = 0.5 * PI * smoothstep(BLIND_TURNED, 1.0, amount)
	for i: int in count:
		var half: float = 0.5 * (float(widths[i]) if i < widths.size() else size.x)
		var height: float = -0.5 * size.y + (float(i) + 0.5) * pitch
		for side: float in [-1.0, 1.0]:
			var inward: Basis = Basis.IDENTITY if side < 0.0 else Basis(Vector3.BACK, PI)
			var turned: Basis = Basis(Vector3.UP, -side * swing) * Basis(Vector3.RIGHT, turn) * inward
			out.append(Transform3D(turned * Basis.from_scale(Vector3(half, pitch, 1.0)), Vector3(side * half, height, 0.0)))
	return out


## A blind's bar along each slat: its height as a share of the slat's, and how far it stands out, m.
static func blind_bar(door: Dictionary) -> Vector2:
	var bar: Variant = door.get("bar_m")
	if not (bar is Array) or (bar as Array).size() != 2:
		return Vector2.ZERO
	var pitch: float = _vec(door.get("size_m")).y / float(maxi(int(door.get("slats", 1)), 1))
	return Vector2(float(bar[0]) / pitch, float(bar[1]))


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
