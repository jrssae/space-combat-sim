class_name PlayerSide
extends RefCounted
## Has ships in play fly for another side, whatever they are: a pooled ship or the player's own, a capital with its rotors, beams and
## turrets, and either as a row of the low-attention tier. Static.


## `c` flies for `faction` from now on.
static func give(c: Combatant, faction: StringName) -> void:
	if c == null or not is_instance_valid(c.ship) or c.faction == faction:
		return
	HangarCraft.give_faction(c, faction)
	for mount: TurretMount in c.turrets:
		if is_instance_valid(mount):
			mount.faction = faction
	if c.ship is FlownCapital:
		give_capital((c.ship as FlownCapital).capital, faction)
		return
	_tell_core(c.ship, c.targetable, c.damageable, faction)


## `cap` flies for `faction` from now on, its rotors and weapons with it.
static func give_capital(cap: CapitalShip, faction: StringName) -> void:
	if not is_instance_valid(cap):
		return
	cap.set_faction(faction)
	var beams: CapitalBeams = CapitalBeams.of(cap.get_parent()) if cap.get_parent() != null else null
	if beams != null:
		beams.faction_changed(cap)
	for rotor: CapitalRotor in cap.rotors:
		ContactScan.touch(rotor)
	_tell_core(cap, cap.targetable, cap.damageable, faction)


# The core holds a copy of the side: with the body's other attributes, or on its far row.
static func _tell_core(body: Node3D, marker: Targetable, hull: Damageable, faction: StringName) -> void:
	ContactScan.touch(body)
	var sim: SimCore = SimCore.current()
	if sim != null and body.has_meta(TierParking.TIER_META):
		sim.core.tier_set_attrs(body.get_instance_id(), marker.get_instance_id(), faction, marker.display_name, hull.bounding_radius,
				marker.broadcast_range_m, hull.hull.fraction())
