class_name FighterSupport
extends Node
## Fighter support from Babylon 5: wings of the station that fly with the player's ship on their word, a fighter or a capital. A wing
## aboard launches, one already out comes over; each of its fighters has a place by the ship, covers it, and goes for a hostile farther off
## that fights it. Never the player's own wing, which takes the wing orders.
##
## A wing goes home when the player sends it, when they start a jump (`JumpLaunchStop.is_jumping`), and `clear_s` after the last enemy
## within `enemy_m` of the ship is gone. One that never met an enemy stays. Beyond the docking range it first flies back toward the station.
##
## Its pilots are told as a carrier's are (`AiContext.carrier_wing`): they find the ship at any range, measure from its hull, keep off
## their friends, and `WingDirector` leaves them to this node. Child of `StationCommands`, which speaks for it.

## What a wing's state gets for its HUD row (`CapitalStatus`): what it is doing.
const KEY: String = "support"
## After the wing director (290), which closes up the flights first.
const PRIORITY: int = 291
const LOOK_S: float = 0.5
## Half a wing this near the ship has arrived, m.
const ARRIVED_M: float = 3000.0
## A hull longer than this, half of it, has its wings above its bow, out of reach of its turns; a smaller one beside it, m.
const BIG_M: float = 100.0
const SIDE_GAP_M: float = 120.0
## How far ahead of a small ship the front row flies, where its pilot sees it, m.
const AHEAD_M: float = 200.0
const OVER_GAP_M: float = 60.0
const OVER_MOST_M: float = 1500.0
const WING_GAP_M: float = 90.0
## Where a wing waits that cannot dock yet, in the station's frame, off its bow, m.
const HOME_PLACE: Vector3 = Vector3(0.0, 800.0, -12000.0)

var services: GameServices = null
var commands: StationCommands = null
var enemy_m: float = 10000.0
var clear_s: float = 20.0
var cover_m: float = 2500.0
var reach_m: float = 200000.0

# The wings with the player (lower case) -> {met: an enemy was near since the call, arrived}.
var _with: Dictionary[String, Dictionary] = {}
# Those on their way back of which some do not dock yet.
var _homing: Array[String] = []
# The pilots told where to fly, by wing: context -> its ship. They may be in another wing by the time they are let go.
var _told: Dictionary[String, Dictionary] = {}
var _foe_at_s: float = -INF
var _fights: bool = false
var _target_id: int = 0
var _look_in_s: float = 0.0


func _init() -> void:
	name = "FighterSupport"
	process_physics_priority = PRIORITY


func load_data(data: Dictionary) -> void:
	enemy_m = float(data.get("enemy_km", enemy_m / 1000.0)) * 1000.0
	clear_s = float(data.get("clear_s", clear_s))
	cover_m = float(data.get("cover_radius_m", cover_m))
	reach_m = float(data.get("reach_km", reach_m / 1000.0)) * 1000.0


## The wings that may be called with `own` the one the player leads ("" for none): never Alpha, and never that one.
static func wings_for(own: String) -> Array[String]:
	var out: Array[String] = []
	out.assign(Array(LaunchDirector.WINGS).filter(func(w: String) -> bool: return w != LaunchDirector.WINGS[0] and w != own))
	return out


## Where a wing's twelve fly, in the frame of a ship with these half extents: on both sides of a small one, above the bow of a big one. `group` keeps
## several wings apart.
static func places(half: Vector3, spacing: float, group: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i: int in LaunchDirector.WING_SIZE:
		if half.z > BIG_M:
			var over: float = minf(half.length() + OVER_GAP_M, half.y + OVER_MOST_M) + group * WING_GAP_M
			@warning_ignore("integer_division")
			out.append(Vector3((i % 4 - 1.5) * spacing, over, (i / 4 - 1) * spacing - half.z))
		else:
			@warning_ignore("integer_division")
			var column: int = i / 2 % 3
			@warning_ignore("integer_division")
			var row: int = i / 6
			out.append(Vector3((half.x + SIDE_GAP_M + column * spacing) * (1.0 if i % 2 == 0 else -1.0), half.y + 40.0 + group * WING_GAP_M,
					(row * 2.0 + column * 0.5) * spacing - AHEAD_M))
	return out


func is_with(wing: String) -> bool:
	return _with.has(wing)


func wings_with() -> Array[String]:
	return _with.keys()


## The entries of the comms menu's page, given the wings' `standing` (`LaunchWings.state`).
func entries(own: String, standing: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for wing: String in wings_for(own):
		var sub: String = "send home" if is_with(wing) else "call"
		for state: Dictionary in standing:
			if state["callsign"] == wing and not is_with(wing):
				var recalled: String = WingPage.recalled_text(state).to_lower()
				sub = recalled if not recalled.is_empty() else sub
		out.append({"label": wing.to_upper(), "sub": sub, "payload": "%sfighters:%s" % [StationCommands.PAYLOAD_PREFIX, wing]})
	return out


## Calls `wing` to the player, or sends it home when it is there. Returns `{ok, line}`, the line a key of Control's answers.
func ask(wing: String) -> Dictionary:
	if not wings_for(commands.own_wing()).has(wing):
		return {"ok": false, "line": "support_not"}
	if is_with(wing):
		send_home(wing)
		return {"ok": true, "line": "support_home"}
	if services.launches == null or marker() == null:
		return {"ok": false, "line": "launch_refused"}
	if services.own_ship != null and services.own_ship.launches.is_jumping():
		return {"ok": false, "line": "support_jumping"}
	if _ship_at().distance_to(commands.station().global_position) > reach_m:
		return {"ok": false, "line": "support_far"}
	var out: int = _flying(wing).size()
	var launched: bool = false
	if services.launches.wings.left(wing) > 0:
		var before: int = services.launches.launches.size()
		launched = services.launches.launch_wing(wing).is_empty()
		for launch: Dictionary in services.launches.launches.slice(before):
			launch["ordered"] = true  # a jump of the player's keeps those still in the bay aboard
	if out == 0 and not launched:
		return {"ok": false, "line": "launch_refused" if services.launches.wings.left(wing) > 0 else "none_ready"}
	_homing.erase(wing)
	_with[wing] = {"met": false, "arrived": false}
	for flight: Wing in services.wings.flights_of(wing):
		_end_patrol(flight)
	_look_in_s = 0.0
	return {"ok": true, "line": "support_launch" if out == 0 else "support_come"}


## `wing` leaves the player and docks, those out of docking range once they are in it.
func send_home(wing: String) -> void:
	_with.erase(wing)
	if not _homing.has(wing):
		_homing.append(wing)
	_go_home(wing, false)


func send_all_home() -> void:
	for wing: String in wings_with():
		send_home(wing)


## Adds what each supporting wing is doing, and how strong it is, to its state; the others stay as they are.
func marked(states: Array[Dictionary]) -> Array[Dictionary]:
	for state: Dictionary in states:
		var wing: String = state["callsign"]
		if is_with(wing):
			state["left"] = int(state["out"]) + int(state["launching"])
			state[KEY] = "ON THE WAY" if not bool(_with[wing]["arrived"]) else ("ENGAGING" if _fights else "COVERING YOU")
		elif _homing.has(wing):
			state[KEY] = "GOING HOME"
	return states


## Whether `wing` has a row on the HUD for the player's call.
func shows(wing: String) -> bool:
	return is_with(wing) or _homing.has(wing)


## The `Targetable` of the ship the player flies, null for none in play.
func marker() -> Targetable:
	if services == null or not services.player_alive or not is_instance_valid(services.ship) or services.ship.inside_station:
		return null
	var cap: CapitalShip = services.own_ship.flown() if services.own_ship != null else null
	return cap.targetable if cap != null else services.combatant.targetable


func _physics_process(delta: float) -> void:
	if _with.is_empty() and _homing.is_empty():
		return
	if commands.station() == null or not commands.is_ally():
		for wing: String in wings_with() + _homing:
			_let_go(wing)
		_with.clear()
		_homing.clear()
		return
	var own: String = commands.own_wing()
	if _with.has(own) or _homing.has(own):
		_let_go(own)  # the player took its livery: it is their own wing now
		_with.erase(own)
		_homing.erase(own)
	if not _with.is_empty() and services.own_ship != null and services.own_ship.launches.is_jumping():
		_all_leave("support_jump")
	_look_in_s -= delta
	if _look_in_s <= 0.0:
		_look_in_s = LOOK_S
		_look()
	for wing: String in _with:
		_brief(wing)


# Who is near the player, who has arrived, and which wings are done or lost.
func _look() -> void:
	for wing: String in _homing.duplicate():
		_go_home(wing)
	var me: Targetable = marker()
	if me == null or _with.is_empty():
		_foe_at_s = SimClock.now()  # the time does not run while the player is away
		_fights = false
		_target_id = 0
		return
	_find_foes(me)
	var over: bool = SimClock.now() - _foe_at_s >= clear_s
	var clear: Array[String] = []
	for wing: String in wings_with():
		var flying: Array[Combatant] = _flying(wing)
		if flying.is_empty() and not _under_repair(wing):
			_with.erase(wing)
			commands.report("support_lost", [wing])
			continue
		var state: Dictionary = _with[wing]
		var near: int = flying.filter(func(c: Combatant) -> bool: return c.ship.global_position.distance_to(_ship_at()) < ARRIVED_M + _half().length()).size()
		state["arrived"] = state["arrived"] or near * 2 >= flying.size() and not flying.any(func(c: Combatant) -> bool: return c.ship.clamped)
		if state["met"] and over:
			clear.append(wing)
	for wing: String in clear:
		send_home(wing)
	if not clear.is_empty():
		commands.report("support_clear", clear)


# The hostiles near the player's ship `me`. With none close enough to cover against, the nearest that fights it is the target.
func _find_foes(me: Targetable) -> void:
	_fights = false
	_target_id = 0
	var best_m: float = INF
	var any: bool = false
	for foe: Dictionary in _hostiles(me):
		any = true
		var off_m: float = foe["off_m"]
		_fights = _fights or off_m <= cover_m
		if bool(foe["fights"]) and off_m < best_m:
			best_m = off_m
			_target_id = foe["id"]
	if any:
		_foe_at_s = SimClock.now()
		for wing: String in _with:
			_with[wing]["met"] = true
	if _fights:
		_target_id = 0
	_fights = _fights or _target_id != 0


# Each hostile fighter and warship within `enemy_m` of the hull: `{id, off_m, fights}`, `fights` for a warship and whoever has the player selected.
func _hostiles(me: Targetable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var bodies: Array[Node3D] = []
	for c: Combatant in services.ships.alive():
		if is_instance_valid(c.ship):
			bodies.append(c.ship)
	for node: Node in get_tree().get_nodes_in_group(CapitalShip.GROUP):
		if node is CapitalShip and FleetGroup.is_in_play(node as CapitalShip):
			bodies.append(node as CapitalShip)
	for body: Node3D in bodies:
		var foe: Targetable = Targetable.of(body)
		if foe == null or not Factions.is_hostile(me.faction, foe.faction_seen_by(me.faction)) or SimCore.spares(me.faction, body.get_instance_id()):
			continue
		var off_m: float = _off_hull(TierDirector.flying_position(body))
		if off_m <= enemy_m:
			var fights: bool = body is CapitalShip or (body as Ship).targeting.selected_id() == me.get_instance_id()
			out.append({"id": foe.get_instance_id(), "off_m": off_m, "fights": fights})
	return out


# Every fighter of `wing` that flies its own pilot has its place by the player's ship; with the player away they fight where they are.
func _brief(wing: String) -> void:
	var me: Targetable = marker()
	var flying: Array[Combatant] = _flying(wing)
	var spots: PackedVector3Array = PackedVector3Array()
	if me != null:
		spots = places(_half(), _spacing(flying), LaunchDirector.WINGS.find(wing) - 1)
	var order: AiContext.Order = AiContext.Order.ATTACK_MY_TARGET if _target_id != 0 else AiContext.Order.COVER_ME
	_tell(wing, flying, me, spots, order, _target_id)


func _tell(wing: String, flying: Array[Combatant], lead: Targetable, spots: PackedVector3Array, order: AiContext.Order, target: int) -> void:
	var ids := PackedInt64Array()
	for c: Combatant in flying:
		ids.append(c.targetable.get_instance_id())
	for i: int in flying.size():
		var c: Combatant = flying[i]
		var pilot: AiPilot = WingBriefing.pilot_of(c)
		if pilot.behaviour(&"formation") == null:
			pilot.add_behaviour(AiBehaviour.new(&"formation"))
		# A fighter keeps its place while others are lost: it goes by its number.
		var spot: int = posmod(int(Livery.parse_name(c.display_name)[1]) - 1, LaunchDirector.WING_SIZE)
		var ctx: AiContext = CarrierWings.join_mates(pilot, c, ids)
		ctx.cover = false
		ctx.cohesion_m = 0.0
		ctx.leash_m = 0.0
		ctx.leader_link_position = null
		ctx.order = order
		ctx.leader_target_id = target
		ctx.engage_radius_m = cover_m
		ctx.leader_id = lead.get_instance_id() if lead != null else 0
		ctx.has_slot = lead != null
		ctx.slot_offset = spots[spot] if lead != null else Vector3.ZERO
		(_told.get_or_add(wing, {}) as Dictionary)[ctx] = c.ship
		c.ship.tier_exempt = true  # it flies in full play, however far it has to come


# Calls each of `wing` in to dock as it comes in docking range; the others fly toward the station. The wing stays on its way until every one
# of them docks or is lost, so one that cannot start yet is asked `again`.
func _go_home(wing: String, again: bool = true) -> void:
	for c: Combatant in _flying(wing):
		c.home = commands.station().home_id if c.home == &"" else c.home
		if c.ship.clamped or c.ship.global_position.distance_to(commands.station().docking_bay.global_position) <= services.docking.tuning.dock_range_m:
			_untell(wing, c)
	services.docking.recall_all(wing, again)
	var flying: Array[Combatant] = _flying(wing)
	if flying.is_empty():
		_let_go(wing)
		_homing.erase(wing)
		return
	var spots: PackedVector3Array = places(Vector3.ZERO, _spacing(flying), LaunchDirector.WINGS.find(wing) - 1)
	for i: int in spots.size():
		spots[i] += HOME_PLACE
	# One still on its launch rack docks from there.
	_tell(wing, flying.filter(func(c: Combatant) -> bool: return not c.ship.clamped), commands.station().targetable, spots, AiContext.Order.FORM_ON_ME, 0)


# The pilots of `wing` are their own flights' again.
func _let_go(wing: String) -> void:
	for ctx: AiContext in (_told.get(wing, {}) as Dictionary).keys():
		_untell_pilot(wing, ctx)
	_told.erase(wing)


# So is the pilot of `c` alone.
func _untell(wing: String, c: Combatant) -> void:
	_untell_pilot(wing, WingBriefing.pilot_of(c).context)


func _untell_pilot(wing: String, ctx: AiContext) -> void:
	var told: Dictionary = _told.get(wing, {})
	if not told.has(ctx):
		return
	ctx.clear_wing()
	if is_instance_valid(told[ctx]):
		(told[ctx] as Ship).tier_exempt = false
	told.erase(ctx)


func _all_leave(line: String) -> void:
	var wings: Array[String] = wings_with()
	for wing: String in wings:
		send_home(wing)
	commands.report(line, wings)


# The fighters of `wing` in play under their own pilots: none that docks, for a repair or for good.
func _flying(wing: String) -> Array[Combatant]:
	var out: Array[Combatant] = []
	for flight: Wing in services.wings.flights_of(wing):
		var ships: Array[Combatant] = flight.members()
		if flight.leader != null and not flight.leader.is_player:
			ships.push_front(flight.leader)
		for c: Combatant in ships:
			if WingDirector.is_in_play(c) and WingBriefing.pilot_of(c) != null and c.targetable != null \
					and services.docking.passage.entry_named(c.display_name).is_empty():
				out.append(c)
	return out


func _under_repair(wing: String) -> bool:
	return services.docking.passage.entries.any(func(entry: Dictionary) -> bool:
		return entry["wing"] == wing and (entry["visit"] as DockVisit).why != DockVisit.WHY_RECALL)


static func _end_patrol(flight: Wing) -> void:
	flight.patrol = null
	flight.order = AiContext.Order.ENGAGE_AT_WILL
	WingFit.end_patrol(WingBriefing.pilot_of(flight.leader))


static func _spacing(flying: Array[Combatant]) -> float:
	return flying.reduce(func(most: float, c: Combatant) -> float:
		return maxf(most, c.ship.spec.formation_spacing_m if c.ship.spec != null else 0.0), 60.0)


func _half() -> Vector3:
	var cap: CapitalShip = services.own_ship.flown() if services.own_ship != null else null
	return cap.half_extents() if cap != null else Vector3.ONE * services.ship.bounding_radius()


func _ship_at() -> Vector3:
	return services.ship.flown_body().global_position


func _off_hull(at: Vector3) -> float:
	var half: Vector3 = _half()
	var local: Vector3 = services.ship.flown_body().global_transform.affine_inverse() * at
	return local.distance_to(local.clamp(-half, half))
