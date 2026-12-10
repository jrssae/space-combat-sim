class_name CapitalDrive
extends RefCounted
## A capital ship's drive as it is refitted when an engine is lost or the reactor's power changes: the flight step flies the
## live engines' nozzles, each at the thrust it had as built, scaled by the power left. Keeps the as-built layout and the power
## the drive last had; everything else arrives per call.

## Every engine's nozzles, as built.
var full_layout: ThrusterLayout = null
## The power the drive last had; kept while a disabled hull winds down.
var drive_power: float = 1.0


## The layout and flight spec for the engines `damage` leaves live: `{layout, flight_spec}`.
func refit(hardpoints: Dictionary, damage: CapitalDamage, hulk_stages: HulkStages, spec: ShipSpec) -> Dictionary:
	var live: Dictionary = CapitalPropulsion.live_layout(hardpoints, damage.live_engines())
	var fitted: ThrusterLayout = live["layout"] if (live["layout"] as ThrusterLayout).valid else full_layout
	var base: ShipSpec = CapitalPropulsion.flight_spec(spec, CapitalPropulsion.main_count(full_layout))
	var power: float = _power_for_drive(damage, hulk_stages)
	var per_nozzle: float = power * float(live["nozzle_scale"])
	var scaled: ShipSpec = base.duplicate() as ShipSpec
	scaled.pod_main_thrust = base.pod_main_thrust * per_nozzle
	scaled.pod_retro_thrust = base.pod_retro_thrust * per_nozzle
	# A gravitic drive's sideways push is its engines'; a reaction hull's thrusters only need power.
	var side: float = power * (damage.engine_share() if CapitalPropulsion.is_gravitic(spec) else 1.0)
	scaled.rcs_force_max = base.rcs_force_max * side
	scaled.rcs_torque_max = base.rcs_torque_max * power
	return {"layout": fitted, "flight_spec": scaled}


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
