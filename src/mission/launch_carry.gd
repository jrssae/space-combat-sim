class_name LaunchCarry
extends RefCounted
## The fighters `LaunchDirector` carries with the drum, and the ships a scripted cinematic holds.
##
## A fighter on the rack or the rail is put each tick where the drum carries it, with the drum's velocity there (and its spin),
## never as a free body beside a turning door: its body keeps integrating but feels no force (`custom_integrator`), touches
## nothing (no collision layers) and stays out of the low-attention tier. It is placed in the drum's pose from before Jolt's step,
## so after the step it stands where the drum's body does, and a rebase moves the two together. At the release it gets its layers
## back and flies on with the hand-off state.

## A fighter let go meets nothing big for at least this long, s, nor before the end of its way straight out (`LaunchClear.WAY_OUT_M`).
const WAY_OUT_S: float = 8.0

var _carried: Dictionary = {}  # Ship instance id -> {layer, mask, exempt}


## Takes a ship out of the flight model and out of reach; true when it was not held already.
func grip(ship: Ship) -> bool:
	var key: int = ship.get_instance_id()
	if _carried.has(key):
		return false
	_carried[key] = {"layer": ship.collision_layer, "mask": ship.collision_mask, "exempt": ship.tier_exempt}
	ship.collision_layer = 0
	ship.collision_mask = 0
	ship.custom_integrator = true  # no thrust or assist moves it while it rides the drum
	ship.tier_exempt = true
	ship.clamped = true  # the clamp moves it: no plume, puff or engine sound until the ejection
	InteriorLight.set_inside(ship, true)  # in the hall the sun does not reach it; back in the open at its hand-off
	return true


## Gives a held ship back to the flight model.
func release(ship: Ship) -> void:
	var key: int = ship.get_instance_id()
	var kept: Dictionary = _carried.get(key, {})
	if kept.is_empty():
		return
	ship.collision_layer = int(kept["layer"])
	ship.collision_mask = int(kept["mask"])
	ship.tier_exempt = bool(kept["exempt"])
	ship.custom_integrator = false
	ship.clamped = false
	InteriorLight.set_inside(ship, false)
	_carried.erase(key)


## Whether the ship is held now.
func holds(ship: Ship) -> bool:
	return _carried.has(ship.get_instance_id())


## Puts a ship at a World state: `transform`, `velocity`, `angular`.
static func place(ship: Ship, state: Dictionary) -> void:
	ship.global_transform = state["transform"]
	ship.linear_velocity = state["velocity"]
	ship.angular_velocity = state["angular"]


## The station frame's state in the World: the station's place and its velocity against the World (`rest`) added.
static func world_state(state: Dictionary, s: Station, rest: Vector3) -> Dictionary:
	var xform: Transform3D = s.global_transform
	return {"transform": xform * (state["transform"] as Transform3D), "velocity": xform.basis * (state["velocity"] as Vector3) + rest,
			"angular": xform.basis * (state["angular"] as Vector3)}


## Whether a fighter of launch `seq` let go from `bay` `lead_s` from now, the drum turned on by then, would meet no big ship and no wreck.
static func is_way_out_open(seq: LaunchSequence, bay: Dictionary, lead_s: float, s: Station, rest: Vector3) -> bool:
	var state: Dictionary = seq.handoff_at(bay, s.drum_origin)
	var turn := Basis(Vector3.BACK, seq.spin_rate_rad_s * lead_s)
	state["transform"] = Transform3D(Basis.IDENTITY, s.drum_origin + turn * ((state["transform"] as Transform3D).origin - s.drum_origin))
	state["velocity"] = turn * (state["velocity"] as Vector3)
	state = world_state(state, s, rest)
	var speed: float = maxf(((state["velocity"] as Vector3) - rest).length(), 1.0)
	return DockLookout.is_open(s.get_tree(), s, (state["transform"] as Transform3D).origin, state["velocity"], maxf(WAY_OUT_S, LaunchClear.WAY_OUT_M / speed))


## Whether a ship is in play and alive (the player's only while `services` says it lives).
static func is_alive(c: Combatant, services: GameServices) -> bool:
	return c != null and is_instance_valid(c) and c.ship != null and is_instance_valid(c.ship) and c.damageable != null \
			and c.damageable.is_active() and (not c.is_player or services.player_alive)
