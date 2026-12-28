class_name TurretFocus
extends RefCounted
## The player's trigger over the turrets of the hull it flies (M10-T100 follow-up, Q119): while the trigger is held with a
## target selected, every turret that can bear on it fires at it; the others, and all of them with the trigger let go, keep
## picking their own targets in the core. AI ships never set a focus, so their turrets fire as before. Main hands it the
## player's trigger once a tick; the core hears of a change only. A ship ordered on the player's target (`OwnGunPods`) has it so without
## the trigger too.

## The body the turrets are ordered on, 0 for none: what they go for with the trigger let go.
var standing_id: int = 0

var _sim: SimCore = null
var _body_id: int = 0
var _target_id: int = 0


## This tick's trigger for the player's `combatant`: held on its selection, or let go (`fire` false, or no player).
func step(combatant: Combatant, fire: bool, sim: SimCore) -> void:
	var body_id: int = 0
	var target_id: int = 0
	if combatant != null and combatant.ship != null and is_instance_valid(combatant.ship) and not combatant.turrets.is_empty():
		body_id = combatant.ship.get_instance_id()
		target_id = target_body_id(combatant.ship) if fire else 0
		if target_id == 0:
			target_id = standing_id
	if sim == _sim and body_id == _body_id and target_id == _target_id:
		return
	_send(_body_id, 0)  # the last ship lets go first: a swap or a new core starts clean
	_sim = sim
	_body_id = body_id
	_target_id = target_id
	if body_id != 0:
		_send(body_id, target_id)


## The body of the ship's selected target, 0 for none (a selection that is not a body, or gone).
static func target_body_id(ship: Ship) -> int:
	var targeting: TargetingController = ship.targeting
	if targeting == null or not targeting.system.has_selection() or not is_instance_id_valid(targeting.selected_id()):
		return 0
	var targetable := instance_from_id(targeting.selected_id()) as Targetable
	var body := targetable.get_parent() as Node3D if targetable != null and targetable.is_active() else null
	return body.get_instance_id() if body != null else 0


func _send(body_id: int, target_id: int) -> void:
	if body_id != 0 and _sim != null and is_instance_valid(_sim) and _sim.core != null:
		_sim.core.set_turret_focus(body_id, target_id)
