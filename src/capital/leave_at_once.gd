class_name LeaveAtOnce
extends CarrierLeave
## A ship that waits for none of its craft (`wait_s` 0 in `carrier_launch`: the battlecrab, whose fighters are expendable). Told to
## leave, it sends nobody out any more and goes; those out keep their orders until then. As it fades the ones near it go along
## (`PhaseFighters`), and the rest are nobody's: not counted as left behind, unless the ship comes back for them (the player's).

const AT_ONCE: StringName = &"at once"


## How `ship` leaves with its craft.
static func of(ship: CapitalShip) -> CarrierLeave:
	return LeaveAtOnce.new(ship) if ship.hangar != null and not waits(ship) else CarrierLeave.new(ship)


## Whether `ship` has craft that it waits for.
static func waits(ship: CapitalShip) -> bool:
	return ship.hangar != null and float(ship.hangar.options["wait_s"]) > 0.0


func call_up(_in_combat: bool) -> void:
	form_up()


# Nobody forms up: the ways out are shut, no more.
func form_up() -> void:
	if stage == Stage.HERE:
		stage = Stage.FREE
		_hangar().form_to_jump(true)


func verdict(_exit_s: float, _far: bool) -> StringName:
	step()
	return AT_ONCE


func go(why: StringName = AT_ONCE) -> void:
	reason = why


# Nobody is waited for.
func count(_within_m: float = CLOSE_M) -> Vector2i:
	return Vector2i.ZERO


func last_s() -> float:
	return 0.0


func fade(near: Array[Combatant]) -> Array[Combatant]:
	for c: Combatant in crew():
		if not comes_back and not near.has(c) and _hangar().hand_over(c.ship):
			c.ship.tier_exempt = false
	return _going(near, Vector3.ZERO, INF)


func describe() -> String:
	return "%s, waits for none of its %d fighters out" % [STAGE_NAMES[stage], crew().size()]
