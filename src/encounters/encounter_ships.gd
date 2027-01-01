class_name EncounterShips
extends RefCounted
## The encounters' own ships (`EncounterDirector.ships`): one entry each from the moment it is placed until it is destroyed or goes back to its
## pool, and the release check that sends it there.

## A ship this far from the player goes back to its pool.
const RELEASE_M: float = 40000.0
## A raider farther than this from the player has flown off (raids arrive 6 to 12 km out): it holds no slot under the cap.
const FLOWN_OFF_M: float = 20000.0

## One entry a ship in play: {combatant, brain, path (BehaviourFollowPath or null), index, kind}.
var own: Array[Dictionary] = []
var released_count: int = 0
## Ships the last release check looked at (its work count), and checks so far.
var check_work: int = 0
var checks: int = 0
## Ships waiting for the gate's arrival vortex (counted against the cap).
var in_transit: int = 0

var _services: GameServices = null


func _init(services: GameServices) -> void:
	_services = services


## The encounters' ships in play.
func alive() -> Array[Combatant]:
	var out: Array[Combatant] = []
	for entry: Dictionary in own:
		out.append(entry["combatant"])
	return out


## Ships in play of one kind (raid, patrol, traffic).
func alive_of(kind: StringName) -> int:
	var n: int = 0
	for entry: Dictionary in own:
		n += 1 if entry["kind"] == kind else 0
	return n


## The ships in play that event `index` sent.
func of_event(index: int) -> Array[Combatant]:
	var out: Array[Combatant] = []
	for entry: Dictionary in own:
		if entry["index"] == index and is_ours(entry):
			out.append(entry["combatant"])
	return out


## The route a ship of the encounters flies, or null (a raider, or not one of them).
func path_of(combatant: Combatant) -> BehaviourFollowPath:
	for entry: Dictionary in own:
		if entry["combatant"] == combatant:
			return entry["path"]
	return null


## Raider `combatant` flies `path` now, and goes back to its pool at the end of it.
func set_path(combatant: Combatant, path: BehaviourFollowPath) -> void:
	for entry: Dictionary in own:
		if entry["combatant"] == combatant:
			entry["path"] = path


## The patrols' Starfuries in play.
func patrols() -> Array[Combatant]:
	var out: Array[Combatant] = []
	for entry: Dictionary in own:
		if entry["kind"] == &"patrol" and is_ours(entry):
			out.append(entry["combatant"])
	return out


## The civilians among them a raid may go for, at most `reach_m` from the player.
func prey(reach_m: float) -> Array[Combatant]:
	var out: Array[Combatant] = []
	for entry: Dictionary in own:
		var c: Combatant = entry["combatant"]
		if entry["kind"] == &"traffic" and is_ours(entry) and CivilianWatch.is_prey(_services, c) and from_player_m(c) <= reach_m:
			out.append(c)
	return out


## What counts against the cap (its budget is ships in Jolt near the player): the encounters' own ships in the fight and those
## waiting for the gate. A ship in the low-attention tier (a cheap native row far out), a raider docked aboard its carrier, or one
## that has flown off beyond `FLOWN_OFF_M` (going home before its release at 40 km) holds no slot; nor do civilians that joined
## the station's run (bounded by their pools): the schedule stalled behind them.
func in_play() -> int:
	var n: int = in_transit
	for entry: Dictionary in own:
		var c: Combatant = entry["combatant"]
		if not is_instance_valid(c.ship):
			n += 1
		elif c.ship.has_meta(CarrierDock.DOCKED_META) or c.ship.has_meta(TierDirector.TIER_META):
			continue
		elif entry["kind"] == &"raid" and from_player_m(c) > FLOWN_OFF_M:
			continue
		else:
			n += 1
	return n


## Looks at the encounters' own ships (never every ship in play): one gone from play is forgotten, one 40 km from the
## player or at its route's end goes back to its pool, and the engine voices are re-ranked once after releases.
func check_releases() -> void:
	checks += 1
	check_work = 0
	var before: int = released_count
	for i: int in range(own.size() - 1, -1, -1):
		check_work += 1
		var entry: Dictionary = own[i]
		if not is_ours(entry):
			own.remove_at(i)
			continue
		var path := entry["path"] as BehaviourFollowPath
		var route_done: bool = path != null and path.phase == BehaviourFollowPath.Phase.DONE
		if StoppedShips.is_given_up((entry["combatant"] as Combatant).ship):
			continue  # `StoppedShips` takes it away, once nobody can want it any more
		if route_done or from_player_m(entry["combatant"]) > RELEASE_M:
			_release_at(i)
	if released_count > before:
		_services.audio.reallocate_engines()


## Returns every encounter ship to its pool now (the console's `clear`). Returns how many.
func release_all() -> int:
	var n: int = own.size()
	for i: int in range(own.size() - 1, -1, -1):
		if is_ours(own[i]):
			_release_at(i)
		else:
			own.remove_at(i)
	if n > 0:
		_services.audio.reallocate_engines()
	return n


## A departing ship went through the gate: back to its pool, if it still flies for the encounters.
func release_ship(c: Combatant, brain: PilotBrain) -> void:
	for i: int in own.size():
		if own[i]["combatant"] == c and own[i]["brain"] == brain and is_ours(own[i]):
			_release_at(i)
			_services.audio.reallocate_engines()
			return


## A destroyed ship is counted out at once.
func forget(combatant: Combatant, _info: HitInfo) -> void:
	for i: int in own.size():
		if own[i]["combatant"] == combatant:
			_silence(combatant)
			own.remove_at(i)
			return


## Whether the entry's ship is still flying for the encounters: a destroyed ship went back to its pool and may already fly
## for someone else (a new brain).
func is_ours(entry: Dictionary) -> bool:
	var c: Combatant = entry["combatant"]
	return is_instance_valid(c.ship) and c.driver != null and c.driver.brain == entry["brain"]


## How far a ship is from the player, m.
func from_player_m(c: Combatant) -> float:
	return TierDirector.flying_position(c.ship).distance_to(_services.ship.global_position) if is_instance_valid(_services.ship) else 0.0


func _release_at(i: int) -> void:
	var c: Combatant = own[i]["combatant"]
	own.remove_at(i)
	_silence(c)
	_services.ships.release(c)
	released_count += 1


# A civilian's call sign is on the air only while it flies.
func _silence(c: Combatant) -> void:
	if ShipCatalog.is_civilian(_services.ships.type_of(c)):
		c.targetable.broadcast_range_m = 0.0
