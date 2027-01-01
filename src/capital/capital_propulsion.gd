class_name CapitalPropulsion
extends RefCounted
## How a capital hull's drive meets the flight step (M10-T07, Q51). The flight step knows four nozzle groups and the RCS; a
## capital's hardpoints give only its main `engines[]`. The statics are pure: dictionaries and specs in, a layout and a spec out.
## An instance is one ship's drive as it is refitted when an engine is lost or the reactor's power changes (`refit`): it keeps the
## as-built layout and the power the drive last had; everything else arrives per call.
##
## - **Reaction** (EA, Drazi and other reaction drives): the mains, and stand-in retros at the mains' places pointing the other
##   way at the spec's `pod_retro_thrust` a nozzle. Below `RETRO_BRAKE_SHARE` of the mains they are only maneuvering thrust: the
##   hull turns about and burns to brake (the native helm, M10-T16), as one with none (0) does.
##   A hull whose model has braking engines (the hardpoints' `retros[]`, `RetroEngines`) brakes on those in place of the stand-ins.
## - **Gravitic** (Minbari, Vorlon, Shadow, ISA): the same nozzles, but backward and sideways thrust are fractions of the forward
##   thrust (`gravitic_fraction`, `gravitic_side_fraction`), so it never needs to flip. A gravitic hull with no `engines[]` at all
##   (the Shadows') is its own drive (`HULL_DRIVE`): it pushes at its centre of mass as two main nozzles, no hit takes a part of it,
##   and only the reactor's power weakens it.

const REACTION: StringName = &"reaction"
const GRAVITIC: StringName = &"gravitic"
## The least share of the main thrust a hull's retros need for its helm to brake on them with the bow held.
const RETRO_BRAKE_SHARE: float = 0.2
## What the thrusters alone, with every engine lost, give of the whole ship's side push and turning.
const THRUSTERS_ALONE: float = 0.2
## The one drive of a gravitic hull that has no engines.
const HULL_DRIVE: StringName = &"hull"

## Every engine's nozzles, as built.
var full_layout: ThrusterLayout = null
## The power the drive last had; kept while a disabled hull winds down.
var drive_power: float = 1.0
## The power the last refit gave the drive: what its engines burn with at full thrust (0 cold or destroyed).
var fitted_power: float = 1.0
## A civilian ship's crew is lost: she drifts, her engines mended or not, but while a tender that holds her flies her by `towed`, in the
## helm's place.
var crew_lost: bool = false
var towed: FlightCommand = null


## The engines as the flight step's nozzles, about the hardpoints' centre of mass: each engine a main, with a stand-in retro
## at its place. An engine on the centre line (x = 0), or every engine with `both_sides`, is listed on both sides, so its thrust
## counts twice. Invalid (with its `error`) when there are no engines, or they are all on one side without `both_sides`; with
## `gravitic` (what the hull flies on) a hull without engines gets its `HULL_DRIVE` instead.
static func layout(hardpoints: Dictionary, both_sides: bool = false, gravitic: bool = false) -> ThrusterLayout:
	var pods: Array = []
	var engines: Array = [{"name": HULL_DRIVE, "position": hardpoints.get("center_of_mass", [0.0, 0.0, 0.0])}] \
			if gravitic and is_engineless(hardpoints) else _engines(hardpoints)
	# On the hull's own middle, whichever side of x = 0 that lies.
	both_sides = both_sides or (gravitic and is_engineless(hardpoints))
	var retros: Dictionary = RetroEngines.places(hardpoints)
	for raw: Variant in engines:
		if not (raw is Dictionary):
			continue
		var engine: Dictionary = raw
		var at: Array = engine.get("position", [0.0, 0.0, 0.0])
		var exhaust: Array = engine.get("exhaust", [0.0, 0.0, 1.0])
		var reverse: Array = [-float(exhaust[0]), -float(exhaust[1]), -float(exhaust[2])]
		var sides := PackedStringArray()
		if float(at[0]) >= 0.0 or both_sides:
			sides.append("right")
		if float(at[0]) <= 0.0 or both_sides:
			sides.append("left")
		for side: String in sides:
			pods.append({"name": "%s_%s" % [engine.get("name", "engine"), side], "side": side,
					"main": {"position": at, "exhaust": exhaust}, "retro": retros.get(side, {"position": at, "exhaust": reverse})})
	var com: Variant = hardpoints.get("center_of_mass", [0.0, 0.0, 0.0])
	var centre := Vector3.ZERO
	if com is Array and (com as Array).size() == 3:
		centre = Vector3(float(com[0]), float(com[1]), float(com[2]))
	if pods.is_empty():
		var none := ThrusterLayout.new()
		none.error = "hardpoints have no engines[]"
		return none
	return ThrusterLayout.from_dict({"pods": pods}, centre)


## The nozzles of the engines `live` names, of those in `hardpoints` (M10-T08: the engines whose sections stand), as
## `{layout, nozzle_scale}`: engines left on one side only are each listed on both, at the same place, so the step still takes
## them, and `nozzle_scale` is what each nozzle's thrust is multiplied by so each live engine gives the thrust it had as built.
## The layout is invalid with no live engine.
static func live_layout(hardpoints: Dictionary, live: PackedStringArray) -> Dictionary:
	var kept: Array = []
	var built_nozzles: int = 0
	var engines: Variant = hardpoints.get("engines")
	var lopsided: bool = is_lopsided(hardpoints)
	for raw: Variant in (engines as Array) if engines is Array else []:
		if raw is Dictionary and live.has(str((raw as Dictionary).get("name", ""))):
			kept.append(raw)
			var at: Array = (raw as Dictionary).get("position", [0.0, 0.0, 0.0])
			built_nozzles += 2 if lopsided or float(at[0]) == 0.0 else 1
	var subset: Dictionary = {"engines": kept, "center_of_mass": hardpoints.get("center_of_mass", [0.0, 0.0, 0.0]),
			RetroEngines.KEY: RetroEngines.of(hardpoints)}
	var out: ThrusterLayout = layout(subset)
	if not out.valid and not kept.is_empty():
		out = layout(subset, true)
	var nozzles: int = main_count(out) if out.valid else 0
	return {"layout": out, "nozzle_scale": float(built_nozzles) / float(nozzles) if nozzles > 0 else 0.0}


## Whether a hull as built has every engine on one side of its middle: each is then listed on both, as two nozzles.
static func is_lopsided(hardpoints: Dictionary) -> bool:
	return not is_engineless(hardpoints) and not layout(hardpoints).valid and layout(hardpoints, true).valid


## Whether a hull's hardpoints name no engine.
static func is_engineless(hardpoints: Dictionary) -> bool:
	return _engines(hardpoints).is_empty()


## Whether a hull flying `spec` is its own drive: gravitic, with no engine named.
static func is_own_drive(hardpoints: Dictionary, spec: ShipSpec) -> bool:
	return is_gravitic(spec) and is_engineless(hardpoints)


## Whether `spec` flies a gravitic drive.
static func is_gravitic(spec: ShipSpec) -> bool:
	return spec != null and spec.propulsion == GRAVITIC


## Whether `spec` brakes without turning about: a gravitic drive, or a reaction hull with retros worth braking on.
static func has_retros(spec: ShipSpec) -> bool:
	return is_gravitic(spec) or (spec != null and spec.pod_retro_thrust > 0.0 \
			and spec.pod_retro_thrust >= RETRO_BRAKE_SHARE * spec.pod_main_thrust)


## Whether `spec` has only a weak push backward: it turns about to brake, its retros pushing back meanwhile.
static func has_weak_retros(spec: ShipSpec) -> bool:
	return spec != null and spec.pod_retro_thrust > 0.0 and not has_retros(spec)


## The spec the flight step is given: `spec` itself for a reaction hull; for a gravitic one a copy whose retros and RCS give
## their fractions of the forward thrust (`mains` main nozzles of `pod_main_thrust` each): `gravitic_fraction` backward,
## `gravitic_side_fraction` sideways and up.
static func flight_spec(spec: ShipSpec, mains: int) -> ShipSpec:
	if not is_gravitic(spec):
		return spec
	var out: ShipSpec = spec.duplicate() as ShipSpec
	var fraction: float = clampf(spec.gravitic_fraction, 0.0, 1.0)
	var side: float = fraction if spec.gravitic_side_fraction < 0.0 else minf(spec.gravitic_side_fraction, 1.0)
	side *= spec.pod_main_thrust * float(maxi(mains, 0))
	out.pod_retro_thrust = spec.pod_main_thrust * fraction
	out.rcs_force_max = Vector3(side, side, 0.0)
	return out


## How many main nozzles `layout` has.
static func main_count(layout: ThrusterLayout) -> int:
	return layout.nozzles_in_group(ThrusterLayout.Group.R_MAIN).size() + layout.nozzles_in_group(ThrusterLayout.Group.L_MAIN).size()


## Whether nobody is there to fly her: her crew is lost, and no tender has her in tow.
func has_no_helm() -> bool:
	return crew_lost and towed == null


func set_crew_lost(on: bool, damage: CapitalDamage) -> void:
	if crew_lost != on:
		crew_lost = on
		damage.drive_changed.emit()


## The tender's `command` for her this tick, null once it lets go.
func set_towed(command: FlightCommand, damage: CapitalDamage) -> void:
	var before: bool = has_no_helm()
	towed = command
	if has_no_helm() != before:
		damage.drive_changed.emit()


## The layout and flight spec for the engines `damage` leaves live: `{layout, flight_spec}`. With none left it has no thrust ahead or
## back, and turns and nudges sideways at `THRUSTERS_ALONE` of what it did. A `drifter` (a civilian the player does not
## fly) gives nothing at all then, nor with nobody at its helm.
func refit(hardpoints: Dictionary, damage: CapitalDamage, hulk_stages: HulkStages, spec: ShipSpec, drifter: bool = false) -> Dictionary:
	var live: Dictionary = {"layout": full_layout, "nozzle_scale": 1.0} if is_own_drive(hardpoints, spec) \
			else live_layout(hardpoints, damage.live_engines())
	var fitted: ThrusterLayout = live["layout"] if (live["layout"] as ThrusterLayout).valid else full_layout
	var base: ShipSpec = flight_spec(spec, main_count(full_layout))
	var dead: bool = drifter and (damage.engine_share() <= 0.0 or has_no_helm())
	var power: float = _power_for_drive(damage, hulk_stages) if not dead else 0.0
	fitted_power = power
	var per_nozzle: float = power * float(live["nozzle_scale"])
	var scaled: ShipSpec = base.duplicate() as ShipSpec
	scaled.pod_main_thrust = base.pod_main_thrust * per_nozzle
	scaled.pod_retro_thrust = base.pod_retro_thrust * per_nozzle
	if not RetroEngines.of(hardpoints).is_empty():
		fitted = _brake_on_retros(hardpoints, damage, fitted, scaled, base.pod_retro_thrust * power)
	# The engines feed the side push and the turning too: what is lost of them is missed there, down to the thrusters alone.
	var fed: float = lerpf(THRUSTERS_ALONE, 1.0, damage.engine_share()) if not is_engineless(hardpoints) else 1.0
	scaled.rcs_force_max = base.rcs_force_max * power * fed
	scaled.rcs_torque_max = base.rcs_torque_max * power * fed
	scaled.rate_max = base.rate_max * fed
	return {"layout": fitted, "flight_spec": scaled}


# A hull with retros of its own brakes on those that stand, whatever its mains are: their thrust (`per_nozzle` as built) goes into
# `scaled`, and the layout it flies on, `fitted` with the braking nozzles at their places, comes back.
func _brake_on_retros(hardpoints: Dictionary, damage: CapitalDamage, fitted: ThrusterLayout, scaled: ShipSpec, per_nozzle: float) -> ThrusterLayout:
	var left: Dictionary = RetroEngines.standing(hardpoints, damage)
	var live: ThrusterLayout = live_layout(left, damage.live_engines())["layout"]
	if live.valid:
		fitted = live
	elif not RetroEngines.of(left).is_empty():
		fitted = layout(left, is_lopsided(hardpoints))
	scaled.pod_retro_thrust = per_nozzle * RetroEngines.share_left(hardpoints, left) * float(main_count(full_layout)) / float(main_count(fitted))
	return fitted


static func _engines(hardpoints: Dictionary) -> Array:
	var engines: Variant = hardpoints.get("engines")
	return engines if engines is Array else []


# The power the drive flies with: the reactors' while it fights; while a disabled hull winds down, what it had before the loss
# (its thrust then falls by the stage's share of the command); none once cold or destroyed.
func _power_for_drive(damage: CapitalDamage, hulk_stages: HulkStages) -> float:
	if damage.is_destroyed:
		return 0.0
	var power: float = damage.power()
	if not damage.is_disabled and power > 0.0:
		drive_power = power
		return power
	return 0.0 if hulk_stages.is_cold() else drive_power
