class_name BehaviourIdle
extends AiBehaviour
## Nothing to do (architecture §16 D34): hold position with the brake (`AiProfile.idle_hold`) or coast. The fallback,
## always scoring `SCORE`, so a pilot with nothing better idles. A flight's lead eases off at `EASE_MPS2` instead of
## braking at full while a wingman is still fighting or not yet back: a wingman on the same thrust could not catch a lead
## that stops dead.

const SCORE: float = 0.05
## How hard a flight's lead slows while it waits for its wingmen, m/s^2: a third of a Starfury's retros.
const EASE_MPS2: float = 10.0

var hold: bool = false


func _init(p_hold: bool = false) -> void:
	id = &"idle"
	hold = p_hold


func score(_ctx: AiContext) -> float:
	return SCORE


func think(ctx: AiContext, _dt: float) -> PilotCommand:
	var cmd := PilotCommand.new()
	if not hold:
		return cmd
	var p: Perception = ctx.perception
	var speed: float = p.velocity.length()
	if not _waits_for_its_wing(ctx) or speed <= EASE_MPS2 * PilotSteering.HORIZON_S:
		cmd.flight.brake = true
		return cmd
	seek_velocity(cmd.flight, p, p.velocity * (1.0 - EASE_MPS2 * PilotSteering.HORIZON_S / speed), true)
	return cmd


# Whether the pilot leads a flight (it has a rejoin distance and no leader) with a wingmate in sight or heard that has a
# target selected or is farther than the rejoin distance.
static func _waits_for_its_wing(ctx: AiContext) -> bool:
	if ctx.rejoined_m <= 0.0 or ctx.leader_id != 0 or ctx.wing_ids.is_empty():
		return false
	var p: Perception = ctx.perception
	var rejoined_sq: float = ctx.rejoined_m * ctx.rejoined_m
	for list: Array[Contact] in [p.contacts, p.broadcasts]:
		for c: Contact in list:
			if ctx.wing_ids.has(c.id) and (c.target_id > 0 or c.position.distance_squared_to(p.position) > rejoined_sq):
				return true
	return false


func describe() -> Dictionary:
	return {"state": "hold" if hold else "coast"}
