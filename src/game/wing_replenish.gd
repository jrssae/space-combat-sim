class_name WingReplenish
extends RefCounted
## Replacements for a wing's empty slots, the callsigns newcomers take, and a wing's change of name.
##
## Replenish gives every empty slot of a wing an allied Starfury from the pool, named by `Wing.callsign(slot)`,
## `REPLENISH_DISTANCE_M` behind the leader along the body frame's +Z (the leader's velocity may be zero or anything), at the
## leader's velocity, on the `ally_starfury` profile and the wing's order. It launches nothing while the leader is down, fills
## what the pool can, and warns once if it falls short (not when the scenario pools no allies). A replacement takes the
## callsign of the wingman whose loss left its slot empty (`callsign_for`). A callsign already carried by a ship in play is not
## given twice: that slot takes the next free number.

## Replacements enter this far behind the leader.
const REPLENISH_DISTANCE_M: float = 1500.0
const REPLENISH_PROFILE: String = "ally_starfury"

# Replacements launched so far; part of each brain seed so a run repeats.
var _launched: int = 0


## Launches a replacement into each empty slot of `wing` from `pool`, joined through the director's `add_member`. Returns the
## ships launched.
func launch(wing: Wing, pool: ShipPool, world: WorldFrame, add_member: Callable) -> Array[Combatant]:
	var launched: Array[Combatant] = []
	var empty: PackedInt32Array = wing.fill_order()  # the arms stay even if the pool runs dry
	if empty.is_empty() or not WingBriefing.leader_alive(wing) or pool.pool_size(ShipPool.ALLY_TYPE) == 0:
		return launched
	var leader: Ship = wing.leader.ship
	var basis: Basis = leader.global_basis.orthonormalized()
	var velocity: Vector3 = leader.linear_velocity
	# Universe positions, used at once: nothing outlives the call, since a rebase moves the origin.
	var anchor: UniversePos = world.to_universe(leader.global_position)
	for slot: int in empty:
		if pool.free_count(ShipPool.ALLY_TYPE) == 0:
			break
		var lane: Vector3 = wing.slot_offset(slot)
		var at: UniversePos = anchor.plus_local(basis * Vector3(lane.x, lane.y, REPLENISH_DISTANCE_M))
		var callsign: String = callsign_for(wing, slot, pool)
		var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": REPLENISH_PROFILE,
				"orders": String(AiContext.order_word(wing.order))}, at, hash([callsign, _launched]))
		if not bool(made["ok"]):
			push_warning("WingDirector: replenish: %s" % made["error"])
			break
		var ally: Combatant = pool.acquire(callsign, at, basis, velocity, made["brain"] as PilotBrain, ShipPool.ALLY_TYPE)
		if ally == null:
			break
		WingFit.give_home(wing, ally)
		if int(add_member.call(wing, ally, slot)) != slot:
			pool.release(ally)  # leave the slot for the next call
			break
		_launched += 1
		launched.append(ally)
	if launched.size() < empty.size():
		push_warning("WingDirector: replenish launched %d of %d wingmen for %s: %d of %d allied ships were free" % [
				launched.size(), empty.size(), wing.name, pool.free_count(ShipPool.ALLY_TYPE) + launched.size(),
				pool.pool_size(ShipPool.ALLY_TYPE)])
	return launched


## Why a replenish of `wing` had nothing to launch, for the console.
static func why_not(wing: Wing, pool: ShipPool, world: WorldFrame, in_tree: bool, paused: bool) -> String:
	if pool == null or world == null or not in_tree:
		return "no ship pool"
	if paused:
		return "the game is paused"
	if not WingBriefing.leader_alive(wing):
		return "the leader is down"
	if pool.free_count(ShipPool.ALLY_TYPE) == 0:
		return "no free allied ship: %d of %d in the pool are in use" % [pool.alive(ShipPool.ALLY_TYPE).size(),
				pool.pool_size(ShipPool.ALLY_TYPE)]
	return "no ship could join"


## The callsign for a newcomer to `slot`: that of the wingman whose loss left it empty (the survivors moved up and kept
## theirs), else the slot's own. If a ship in play carries it (a console `spawn ally`, a wingman that moved up): the first
## free number after the wing's own, so no two ships share a name.
static func callsign_for(wing: Wing, slot: int, pool: ShipPool) -> String:
	var lost: String = wing.lost_callsign(slot)
	if not lost.is_empty() and not _callsign_in_play(wing, lost, pool):
		return lost
	var callsign: String = wing.callsign(slot)
	if not _callsign_in_play(wing, callsign, pool):
		return callsign
	# An AI flight looks through its own numbers first; a wing the player leads past its own (the player is number 1).
	var ai_flight: bool = wing.flight > 0 and not (wing.leader != null and wing.leader.is_player)
	return pool.next_name(wing.name, wing.first_number if ai_flight else wing.size + ShipPool.ALLY_FIRST_NUMBER)


## The callsign for the newcomer to `place` (`next_flight_place`): the place's own, or the lost wingman's, or the next free
## number when a ship in play carries it.
static func place_callsign(place: Dictionary, pool: ShipPool) -> String:
	var wing: Wing = place["wing"]
	var slot: int = place["slot"]
	if slot > 0:
		return callsign_for(wing, slot, pool)
	var callsign: String = wing.callsign(0)
	return pool.next_name(wing.name, wing.first_number) if pool != null and _callsign_in_play(wing, callsign, pool) else callsign


## Calls `wing` `new_name`: its ships and its lost wingmen keep their numbers under the new name (a number another ship in play has
## already gives way to the next free one) and its ships wear the new wing's paint. A ship that flew under a name of its own
## keeps it. Returns the callsigns that changed, old -> new.
static func rename(wing: Wing, new_name: String, pool: ShipPool) -> Dictionary:
	var old_name: String = wing.name
	var renamed: Dictionary = {}
	wing.name = new_name
	var flown: Array[Combatant] = wing.members()
	if wing.leader != null and not wing.leader.is_player:
		flown.append(wing.leader)
	for ship: Combatant in flown:
		var parsed: Array = Livery.parse_name(ship.display_name)
		if String(parsed[0]).to_lower() == old_name.to_lower():
			var callsign: String = "%s %d" % [new_name, int(parsed[1])]
			if pool != null and _callsign_in_play(wing, callsign, pool):
				callsign = pool.next_name(new_name, wing.size + ShipPool.ALLY_FIRST_NUMBER)
			renamed[ship.display_name] = callsign
			ship.display_name = callsign
			ship.targetable.display_name = callsign
		WingFit.paint(wing, ship, WingFit.wing_number(wing, ship.display_name, maxi(wing.slot_of(ship), 0) + wing.first_number), pool)
	for slot: int in range(1, wing.size + 1):
		var lost: Array = Livery.parse_name(wing.lost_callsign(slot))
		if String(lost[0]).to_lower() == old_name.to_lower():
			wing.mark_lost(slot, "%s %d" % [new_name, int(lost[1])])
	return renamed


static func _callsign_in_play(wing: Wing, callsign: String, pool: ShipPool) -> bool:
	if wing.leader != null and wing.leader.display_name == callsign:
		return true
	for other: Combatant in pool.alive():
		if other.display_name == callsign:
			return true
	return false
