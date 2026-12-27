class_name WingDirector
extends Node
## Owns the wings and carries their orders to the pilots (architecture §16 D36, §16.3, M3-T07). `Combat/WingDirector` in the
## main scene, `process_physics_priority` 290: after the resolvers (a member destroyed this tick is already down), before the
## waves (300).
##
## Each tick, for every wing (`refresh`): members that are down, left play or no longer fly an `AiPilot` leave their slot.
## When one was destroyed, the ones behind move up so the formation has no hole (`Wing.close_gaps`, M8-T13; they keep their
## callsigns and paint); a member that only left (released, made leader) leaves its slot open.
## Then each member's `AiContext` gets the wing's view: its order (`Wing.effective_order`: engage at will while the leader is
## dead), the leader's id and selected target, the engage radius, its slot offset, and the link to the leader that a member
## beyond sensor range flies on.
##
## Members: `add_member` takes a ship in play whose driver flies an `AiPilot` and gives it the formation behaviour if it has
## none; `remove_member` gives the ship back its own orders.
##
## Orders (`give_order`) come from `UiCommand` edges (keys 1-4, through `Main`) and the console, never from `Input`. An order
## changes every member's at once and posts one acknowledgement line (`acknowledged`, `last_ack`; `ack_text` is the HUD's
## line, held `ACK_HOLD_S` of sim time). ATTACK MY TARGET is refused, with a line saying so, while the leader has no hostile
## selected.
##
## Replenish (maintainer Q8, AC11): `replenish` gives every empty slot of the player's wing an allied Starfury from the pool
## (`WingReplenish`). `Main` calls it on `WaveDirector.wave_started`. It refreshes first, so a wingman shot down this very
## tick counts as empty whatever the physics order, and launches nothing while the game is paused.
##
## Scenario wings (M3-T10): `declare` takes a scenario's `wings[]`; `join` puts a ship spawned into a named wing, after the
## ships that left play this tick give up their slots, and warns when the wing cannot take it. The wing is
## created on first use (as declared, or a group engaging at will in a finger-four). The declared leader leads, or else the
## first to join. The player's wing is created by Main. An AI-led wing whose leader is down hands the lead to its lowest
## slot (`refresh`), so a raider group keeps flying as a group; the player's wing waits for the player.
##
## Running lights (M3-T27): the members of the player's wing copy the player's, every tick.
##
## Wing hulls (M10 Q120): which hulls fly together is `WingFit`'s (`hull_refusal`). The player in any other hull flies alone
## (`player_flies_alone`): it leads no wing and `player_wing` is null, so no wingman, order, roster or replenish reaches it.
## A change of ship in flight hands the player's wing to its first wingman (`release_player`, as a lead that docks does) and
## takes it back in a wing hull (`retake_player`).
##
## Flights of three (M8-T19, D85): a squadron split into flights is several wings of one name (`WingFlights`).
##
## Console (§16.4): `WingConsole`, for the player's wing (`player_wing`).

## A new acknowledgement (or refusal) line.
signal acknowledged(line: String)

const ACK_HOLD_S: float = 3.5
const PRIORITY: int = 290

var world: WorldFrame = null
## Where replacements come from (`ShipPool.ALLY_TYPE` ships); null: `replenish` launches nothing.
var pool: ShipPool = null
var wings: Array[Wing] = []
## The latest acknowledgement or refusal line ("" before the first order).
var last_ack: String = ""
## Orders the player's wing took so far (a refused one is not counted): M8's control checks read it.
var orders_given: int = 0

var _ack_age_s: float = INF
# Scenario `wings[]` declarations by lower-case name.
var _declared: Dictionary = {}
var _replenish: WingReplenish = WingReplenish.new()
## The player flies a hull that has no wing (Q120): `Main` sets it at load, `ShipSwapHost` on a change of ship.
var player_flies_alone: bool = false
## What the player's wing is called: free flight names it after the livery the player picked (`FreeFlightLivery`).
var player_wing_name: String = Wing.DEFAULT_NAME
## How flights fly (M8-T19); a test may set its own.
var flight_rules: FlightRules = FlightRules.shared()
## A squadron's most ships at once, by lowered name: what its losses on a capital ship count from (M10-T16).
var _squadron_peak: Dictionary = {}
var _abort_share: float = -1.0
# The wing the player left for a hull with no wing (`release_player`), taken back by `retake_player`.
var _left_wing: Wing = null


func _init() -> void:
	process_physics_priority = PRIORITY


func _ready() -> void:
	WingConsole.register(self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func setup(p_world: WorldFrame, p_pool: ShipPool = null) -> void:
	world = p_world
	pool = p_pool
	if pool != null and not pool.acquired.is_connected(_on_somebody_new):
		pool.acquired.connect(_on_somebody_new)


# A ship of the pool starts its next life in no wing, also when it left play and came back within one tick.
func _on_somebody_new(c: Combatant) -> void:
	for wing: Wing in wings:
		wing.remove_member(c)
		if wing.leader == c:
			wing.leader = null


## A new wing led by `leader` (empty, COVER ME, finger-four).
func create_wing(wing_name: String, leader: Combatant) -> Wing:
	var wing := Wing.new(wing_name, leader)
	wings.append(wing)
	return wing


## Records a scenario's `wings[]` declarations (replacing earlier ones). A declared wing led by the player gets its order
## and formation on the player's wing at once.
func declare(declarations: Array[Dictionary]) -> void:
	_declared.clear()
	for d: Dictionary in declarations:
		_declared[String(d["name"]).to_lower()] = d
		var wing: Wing = wing_named(String(d["name"]))
		if wing != null and String(d["leader"]) == "player":
			wing.order = int(d["order"]) as AiContext.Order
			wing.formation.shape = int(d["formation"]) as Formation.Shape
			if not String(d.get("home", "")).is_empty():
				wing.home = StringName(d["home"])
			if bool(d.get("flight", false)):
				command_flight(wing)


## The wing called `wing_name` (case-insensitive), or null.
func wing_named(wing_name: String) -> Wing:
	for wing: Wing in wings:
		if wing.name.to_lower() == wing_name.to_lower():
			return wing
	return null


## Puts `ship`, just placed in play from a spawn naming `wing_name`, into that wing (see the class notes). Ships that left
## play this tick give up their slots first. Returns the wing, or null with a warning when the ship cannot join (no
## `AiPilot`, the wing full).
func join(wing_name: String, ship: Combatant) -> Wing:
	if wing_name.is_empty():
		return null
	if _pilot_of(ship) == null:
		push_warning("WingDirector: %s could not join %s: it flies no AiPilot" % [ship.display_name if ship != null else "null",
				wing_name])
		return null
	var d: Dictionary = _declared.get(wing_name.to_lower(), {})
	var wing: Wing = wing_named(wing_name)
	if bool(d.get("flight", false)):
		# A squadron of flights (M8-T19): the player's own flight first while it has room, then the AI flights.
		var own: Wing = wing if wing != null and wing.leader != null and wing.leader.is_player else null
		if own != null:
			refresh(own)
			if not own.is_full():
				give_home(own, ship)
				return _add_joining(own, ship)
		# Behind the player's own flight the others fly under their own AI: the declared order is the player's wing's.
		var order: AiContext.Order = AiContext.Order.ENGAGE_AT_WILL if own != null \
				else int(d.get("order", AiContext.Order.ENGAGE_AT_WILL)) as AiContext.Order
		var place: Dictionary = next_flight_place(String(d.get("name", wing_name)), 2 if own != null else 1,
				StringName(d.get("home", "")), order, int(d.get("formation", Formation.Shape.FINGER_FOUR)) as Formation.Shape)
		return take_place(place, ship)
	if wing == null:
		wing = create_wing(String(d.get("name", wing_name)), null)
		wing.order = int(d.get("order", AiContext.Order.ENGAGE_AT_WILL)) as AiContext.Order
		wing.formation.shape = int(d.get("formation", Formation.Shape.FINGER_FOUR)) as Formation.Shape
		wing.home = StringName(d.get("home", ""))
		wing.press = bool(d.get("press", false))
	else:
		refresh(wing)
	var unfit: String = hull_refusal(wing, ship)
	if not unfit.is_empty():
		push_warning("WingDirector: %s could not join %s: %s" % [ship.display_name, wing.name, unfit])
		return null
	give_home(wing, ship)
	var named_leader: String = String(d.get("leader", ""))
	if wing.leader != null and wing.leader.is_player:
		return _add_joining(wing, ship)
	if not leader_alive(wing) and (named_leader.is_empty() or named_leader.to_lower() == ship.display_name.to_lower()
			or wing.members().is_empty()):
		_lead(wing, ship)
		return wing
	if named_leader.to_lower() == ship.display_name.to_lower():
		_lead(wing, ship)
		return wing
	return _add_joining(wing, ship)


## Forwards to `WingFit.give_home`.
static func give_home(wing: Wing, ship: Combatant) -> void:
	WingFit.give_home(wing, ship)


# A joining ship takes a slot; a refusal is a scenario that does not fit its wing, so it is reported.
func _add_joining(wing: Wing, ship: Combatant) -> Wing:
	if add_member(wing, ship) > 0:
		return wing
	var why: String = hull_refusal(wing, ship)
	if why.is_empty():
		why = "already in it" if wing.slot_of(ship) > 0 else ("not in play" if ship.damageable == null
				or not ship.damageable.is_active() else "the wing is full")
	push_warning("WingDirector: %s could not join %s: %s" % [ship.display_name, wing.name, why])
	return null


## Hands `wing`'s lead to its lowest slot; the old lead, still flying, takes a slot of its own flight (M8-T06: a lead that
## goes to dock leaves the flight in the air under its wingman). False when nobody can take over.
func hand_lead(wing: Wing) -> bool:
	if wing == null or wing.members().is_empty() or (wing.leader != null and wing.leader.is_player):
		return false
	_lead(wing, wing.members()[0])
	refresh(wing)
	return true


# Makes `ship` lead `wing`. A living old leader takes a slot.
func _lead(wing: Wing, ship: Combatant) -> void:
	var old: Combatant = wing.leader
	if wing.slot_of(ship) > 0:
		remove_member(wing, ship)
	var pilot: AiPilot = _pilot_of(ship)
	if pilot != null:
		pilot.context.clear_wing()
		WingFit.give_rally(pilot)
		if wing.flight > 0 and pilot.behaviour(&"formation") == null:
			pilot.add_behaviour(AiBehaviour.new(&"formation"))  # a flight's lead forms on its squadron's (M8-T19)
	wing.leader = ship
	WingFit.paint(wing, ship, 1 if wing.flight == 0 else WingFit.wing_number(wing, ship.display_name, wing.first_number), pool)
	if old != null and old != ship and not old.is_player and old.damageable != null and old.damageable.is_active():
		add_member(wing, old)


## Makes `wing`, which the player leads, the player's own flight (M8-T19, D85): it keeps only a flight's slots, so only those
## wingmen take the player's orders. Returns false, changing nothing, when a slot beyond them is flown.
func command_flight(wing: Wing) -> bool:
	if wing == null or not wing.resize(flight_rules.wingmen()):
		return false
	wing.flight = 1
	return true


## Forwards to `WingFlights.flights_of`.
func flights_of(squadron_name: String) -> Array[Wing]:
	return WingFlights.flights_of(wings, squadron_name)


## Forwards to `WingFlights.flight_strength`.
func flight_strength(squadron_name: String) -> int:
	return WingFlights.flight_strength(wings, squadron_name, refresh)


## Forwards to `WingFlights.next_flight_place`.
func next_flight_place(squadron_name: String, first_flight: int = 1, home: StringName = &"",
		order: AiContext.Order = AiContext.Order.ENGAGE_AT_WILL, shape: Formation.Shape = Formation.Shape.FINGER_FOUR) -> Dictionary:
	return WingFlights.next_flight_place(wings, flight_rules, refresh, squadron_name, first_flight, home, order, shape)


## Forwards to `WingReplenish.place_callsign`.
func place_callsign(place: Dictionary) -> String:
	return WingReplenish.place_callsign(place, pool)


## Puts `ship` in `place`: it leads the flight, or takes the slot. Returns the flight, or null with a warning.
func take_place(place: Dictionary, ship: Combatant) -> Wing:
	var wing: Wing = place["wing"]
	if _pilot_of(ship) == null:
		push_warning("WingDirector: %s could not join %s: it flies no AiPilot" % [ship.display_name if ship != null else "null",
				wing.name])
		return null
	var unfit: String = hull_refusal(wing, ship)
	if not unfit.is_empty():
		push_warning("WingDirector: %s could not join %s flight %d: %s" % [ship.display_name, wing.name, wing.flight, unfit])
		return null
	give_home(wing, ship)
	if int(place["slot"]) == 0:
		_lead(wing, ship)
		refresh(wing)
		return wing
	if add_member(wing, ship, int(place["slot"])) > 0:
		return wing
	push_warning("WingDirector: %s could not join %s flight %d" % [ship.display_name, wing.name, wing.flight])
	return null


## Forwards to `WingFlights.drop_empty_flights`.
func drop_empty_flights(squadron_name: String) -> void:
	WingFlights.drop_empty_flights(wings, squadron_name)


## Forwards to `WingFlights.squadron_lead`.
func squadron_lead(squadron_name: String) -> Combatant:
	return WingFlights.squadron_lead(wings, squadron_name)


## The wing the player leads, else the first wing, else null; null while the player flies alone (Q120).
func player_wing() -> Wing:
	for wing: Wing in wings:
		if wing.leader != null and wing.leader.is_player and not wing.of_carrier:
			return wing
	return wings[0] if not wings.is_empty() and not player_flies_alone else null


## The player leaves its wing for a hull with no wing (Q120): the first wingman leads the flight on, as when a lead docks
## (`hand_lead`); a wing with nobody left to lead is dropped. Either way the player flies alone from now on. The flight
## engages at will under its new lead, whatever the player last ordered (maintainer, 2026-12-03); a docking lead's hand-over
## keeps the order.
func release_player(player: Combatant) -> void:
	player_flies_alone = true
	_left_wing = null
	for wing: Wing in wings.duplicate():
		if wing.leader != player:
			continue
		wing.leader_away = false
		wing.order = AiContext.Order.ENGAGE_AT_WILL
		refresh(wing)
		if wing.members().is_empty():
			wings.erase(wing)
			continue
		_lead(wing, wing.members()[0])  # the player is not given a slot back
		refresh(wing)
		_left_wing = wing


## The player is back in a wing hull (Q120): it leads the wing it left if that still flies, else a new empty one that fills
## as the player's wing always does. Returns the player's wing.
func retake_player(player: Combatant) -> Wing:
	player_flies_alone = false
	var wing: Wing = _left_wing if _left_wing != null and wings.has(_left_wing) else null
	_left_wing = null
	if wing == null:
		wing = create_wing(player_wing_name, player)
		wing.home = player.home
		return wing
	_lead(wing, player)  # its AI lead, if still flying, takes a slot again
	refresh(wing)
	return wing


## The wing the player left does not take him back.
func forget_left_wing() -> void:
	_left_wing = null


## Calls the player's wing `wing_name` from now on, and with it every flight of its squadron: callsigns and paint follow. Returns the
## callsigns that changed, old -> new.
func rename_player_wing(wing_name: String) -> Dictionary:
	player_wing_name = wing_name
	var wing: Wing = player_wing()
	if wing == null or wing.leader == null or not wing.leader.is_player or wing.name == wing_name:
		return {}
	var renamed: Dictionary = {}
	for each: Wing in (flights_of(wing.name) if wing.flight > 0 else ([wing] as Array[Wing])):
		renamed.merge(WingReplenish.rename(each, wing_name, pool))
	return renamed


## Why `ship` may not fly in `wing`, or "": its hull does not fit (`WingFit.hull_refusal`), or it is hostile to the wing's leader.
func hull_refusal(wing: Wing, ship: Combatant) -> String:
	var unfit: String = WingFit.hull_refusal(wing, ship, pool, player_flies_alone)
	if unfit.is_empty() and wing != null and wing.leader != null and ship != null and Factions.is_hostile(wing.leader.faction, ship.faction):
		return "it is hostile to its leader"
	return unfit


## Puts a ship in play into `slot` of `wing` (-1: the one `Wing.fill_order` picks) and briefs its pilot. Returns the slot, or -1 when the
## wing refuses it (full, or its hull does not fit: `hull_refusal`), it does not fly an `AiPilot`, or it is not in play (`refresh`
## would drop it).
func add_member(wing: Wing, member: Combatant, slot: int = -1) -> int:
	var pilot: AiPilot = _pilot_of(member)
	if wing == null or pilot == null or member.damageable == null or not member.damageable.is_active():
		return -1
	if not hull_refusal(wing, member).is_empty():
		return -1
	var at: int = wing.add_member(member, slot)
	if at < 0:
		return -1
	WingFit.paint(wing, member, WingFit.wing_number(wing, member.display_name, at + wing.first_number), pool)
	if pilot.behaviour(&"formation") == null:
		pilot.add_behaviour(AiBehaviour.new(&"formation"))
	WingFit.give_rally(pilot)
	refresh(wing)
	return at


## Gives every empty slot of `wing` (default: the player's) a replacement from the ally pool and returns the ships launched
## (see the class notes).
func replenish(wing: Wing = null) -> Array[Combatant]:
	var launched: Array[Combatant] = []
	if wing == null:
		wing = player_wing()
	if wing == null or pool == null or world == null or not is_inside_tree() or get_tree().paused:
		return launched
	refresh(wing)  # a wingman shot down this very tick is an empty slot already
	return _replenish.launch(wing, pool, world, add_member)


## `WaveDirector.wave_started`: the downed wingmen are replaced (Q8).
func on_wave_started(_number: int, _wave_name: String) -> void:
	replenish()


## Takes `member` out of `wing`; its pilot flies on its own (engage at will, no slot, no leader).
func remove_member(wing: Wing, member: Combatant) -> void:
	if wing == null or not wing.remove_member(member):
		return
	var pilot: AiPilot = _pilot_of(member)
	if pilot != null:
		pilot.context.clear_wing()


## Takes `member` out of `wing` whether it flies a slot or leads it, so a launch that falls through leaves no ghosts behind.
## A leaderless wing takes the next ship `join`s as its leader.
func leave(wing: Wing, member: Combatant) -> void:
	if wing == null:
		return
	if wing.leader == member:
		wing.leader = null
		var pilot: AiPilot = _pilot_of(member)
		if pilot != null:
			pilot.context.clear_wing()
	remove_member(wing, member)


## Gives `wing` (default: the player's) a new order and posts one acknowledgement line. Returns `{"ok", "line"}`. ATTACK MY
## TARGET without a hostile selected is refused (`ok` false, order unchanged, the refusal is the line).
func give_order(new_order: AiContext.Order, wing: Wing = null) -> Dictionary:
	if wing == null:
		wing = player_wing()
	if wing == null:
		return {"ok": false, "line": "there is no wing to order"}
	refresh(wing)  # the line comes from a member that is still flying
	var target_name: String = ""
	if new_order == AiContext.Order.ATTACK_MY_TARGET:
		var target: Targetable = leader_hostile_target(wing)
		if target == null:
			_post(wing.refusal_no_hostile())
			return {"ok": false, "line": last_ack}
		target_name = target.display_name
	wing.order = new_order
	if wing == player_wing():
		orders_given += 1
	refresh(wing)
	_post(wing.ack_for(new_order, target_name))
	return {"ok": true, "line": last_ack}


## Changes `wing`'s (default: the player's) formation; the members take their new slots at once.
func set_formation(shape: Formation.Shape, wing: Wing = null) -> void:
	if wing == null:
		wing = player_wing()
	if wing == null:
		return
	wing.formation.shape = shape
	refresh(wing)


## The HUD's acknowledgement line: the latest one for `ACK_HOLD_S` after it was posted, then "".
func ack_text() -> String:
	return last_ack if _ack_age_s < ACK_HOLD_S else ""


## The hostile the leader of `wing` has selected, or null (none, not hostile, gone, or the leader is dead).
func leader_hostile_target(wing: Wing) -> Targetable:
	if not leader_alive(wing):
		return null
	var id: int = wing.leader.ship.targeting.selected_id()
	if id == 0 or not is_instance_id_valid(id):
		return null
	var target := instance_from_id(id) as Targetable
	if target == null or not target.is_active() or not Factions.is_hostile(wing.leader.faction, target.faction_seen_by(wing.leader.faction)):
		return null
	return target


func leader_alive(wing: Wing) -> bool:
	return WingBriefing.leader_alive(wing)


## Whether a ship still counts for its wing: active, or flying as a low-attention tier row and not destroyed.
static func is_in_play(c: Combatant) -> bool:
	return WingBriefing.in_play(c)


static func _in_play(c: Combatant) -> bool:
	return WingBriefing.in_play(c)


## One row per member of `wing` (default: the player's), in slot order (`WingBriefing.roster`). The console's `wing.members`.
func roster(wing: Wing = null) -> Array[Dictionary]:
	if wing == null:
		wing = player_wing()
	return WingBriefing.roster(wing) if wing != null else ([] as Array[Dictionary])


## The HUD roster of `wing` (default: the player's), one row per slot flown or lost (`WingBriefing.hud_roster`).
func hud_roster(wing: Wing = null) -> Array[Dictionary]:
	if wing == null:
		wing = player_wing()
	return WingBriefing.hud_roster(wing) if wing != null else ([] as Array[Dictionary])


func _physics_process(delta: float) -> void:
	_ack_age_s += delta
	for wing: Wing in wings:
		refresh(wing)


## The player is back after its death (M8-T17; maintainer, 2026-11-20: they fly back, no teleport): its wing drops whatever it
## was doing for the player (a jump's break-off) and is briefed under its order again, so its wingmen fly back to their slots
## round the respawned player as formation flies them (far off at the profile's cruise plus `FormationState`'s far extra,
## through the leader's link while it is out of sight).
func regroup(wing: Wing) -> void:
	if wing == null or wing.leader == null or not wing.leader.is_player:
		return
	wing.leader_away = false
	refresh(wing)


## Drops the members that are down and briefs the others (see the class notes). Runs every tick; public for the tests.
func refresh(wing: Wing) -> void:
	var shot_down: bool = false
	for member: Combatant in wing.members():
		if wing.is_away(member):
			continue  # docked for repair (M8-T06): out of play with its slot kept, not lost
		if _pilot_of(member) == null or not _in_play(member):
			var slot: int = wing.slot_of(member)
			remove_member(wing, member)
			wing.mark_lost(slot, member.display_name)
			shot_down = shot_down or (member.damageable != null and member.damageable.hull.destroyed)
	if shot_down:
		wing.close_gaps()  # the ones behind the hole move up; their new offsets go out below
	var alive: bool = leader_alive(wing)
	if not alive and (wing.leader == null or not wing.leader.is_player) and not wing.members().is_empty():
		_lead(wing, wing.members()[0])  # the lowest slot leads on
		alive = true
	# The player is docking (M8-T06): its wingmen break off. No leader to follow or form on, and the order `away_order` gives.
	var detached: bool = wing.leader_away and wing.leader != null and wing.leader.is_player
	if detached:
		alive = false
	var order: AiContext.Order = wing.away_order() if detached else wing.effective_order(alive)
	var lead_ctx: AiContext = WingBriefing.brief(wing, alive, detached, order, capital_abort_of(wing), world, flight_rules)
	if lead_ctx != null and wing.flight > 0:
		WingFlights.brief_flight_lead(wings, wing, lead_ctx, flight_rules, world)


## Whether `wing`'s squadron (its flights, or the wing alone) has lost `fighter_runs.abort_share` of the most ships it had
## at once, so its runs on a capital ship break off and regroup (M10-T16, D12.10); never for a squadron told to press.
func capital_abort_of(wing: Wing) -> bool:
	if _abort_share < 0.0:
		var runs: Variant = CapitalData.table("capital_brain").get("fighter_runs")
		_abort_share = float((runs as Dictionary).get("abort_share", 0.5)) if runs is Dictionary else 0.5
	var flights: Array[Wing] = flights_of(wing.name) if wing.flight > 0 else ([wing] as Array[Wing])
	var strength: int = 0
	var press: bool = false
	for w: Wing in flights:
		strength += w.members().size() + (1 if leader_alive(w) else 0)
		press = press or w.press
	var key: String = wing.name.to_lower()
	press = press or bool((_declared.get(key, {}) as Dictionary).get("press", false))
	var peak: int = maxi(int(_squadron_peak.get(key, 0)), strength)
	_squadron_peak[key] = peak
	return not press and peak > 1 and float(strength) <= float(peak) * (1.0 - _abort_share)


## The wing says `line` by itself, as it answers an order.
func report(line: String) -> void:
	_post(line)


func _post(line: String) -> void:
	last_ack = line
	_ack_age_s = 0.0
	acknowledged.emit(line)


## Forwards to `WingReplenish.callsign_for`.
func callsign_for(wing: Wing, slot: int) -> String:
	return WingReplenish.callsign_for(wing, slot, pool)


static func _pilot_of(member: Combatant) -> AiPilot:
	return WingBriefing.pilot_of(member)
