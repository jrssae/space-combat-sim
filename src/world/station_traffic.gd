class_name StationTraffic
extends Node
## Traffic at the station (M7-T10, AC9, Q8 as refined): civilians into and out of the main docking bay, freighters at the
## cargo bay, raids sent at the station and its defenders scrambled from the Cobra bays. Main's child; every ship is a
## pooled ship flown by the native brains on a `Route` (a `DockingPlan` lane near the station), so this node only starts
## things and looks at its own few ships once a tick.
##
## Its parts: `TrafficShips` (the ships and the plan), `TrafficPlaces` (routes and the run's points), `TrafficBay` (docking and
## undocking, fighters first), `TrafficCargo` (the freighter cycle), `StationRaids` (raids and the wings scrambled),
## `TrafficFlow` (the starts and the run), `TrafficConsole`.
##
## - **Shelter** (M8-T34, Control's "shelter civilians"): no new ship starts; ships docking go on in, ships waiting in the void
##   stay there, and every other civilian (leaving, undocking once clear, freighters) stands off behind the station, away from
##   the gate, until the shelter is lifted and they leave. The run's own spawn rule (T28's switch) is untouched.
##
## - **No power** (M10-T65, Q78): nothing starts, and a civilian still on its way in turns away and leaves.
##
## - **Liners** (M10-T53, Q85; `LinerTraffic`): an Asimov liner comes through the gate, holds off the docking sphere while its
##   two shuttles fly into the docking bay and back twice, and leaves through the gate; about every 20 min while the run is on.
##
## Console: command and provider `traffic`.

const NODE_NAME: StringName = &"StationTraffic"
const DATA_PATH: String = "res://data/station/traffic.json"
const PROVIDER: StringName = &"traffic"
## Sheltering civilians wait this far behind the station's hull box, this far apart, metres (M8-T34).
const STANDOFF_M: float = 3000.0
const STANDOFF_SPACING_M: float = 250.0
const TRANSIT_CRUISE_MPS: float = TrafficPlaces.TRANSIT_CRUISE_MPS
const RUN_END_M: float = TrafficPlaces.RUN_END_M
const RUN_SIDE_M: float = TrafficPlaces.RUN_SIDE_M
const ENTRY_OUT_M: float = TrafficPlaces.ENTRY_OUT_M
const QUEUE_SPACING_M: float = TrafficPlaces.QUEUE_SPACING_M
const DOCK_VIEW_OUT_M: float = TrafficPlaces.DOCK_VIEW_OUT_M
const FOLD_IN_M: float = TrafficBay.FOLD_IN_M
const FOLD_OUT_M: float = TrafficBay.FOLD_OUT_M
const YIELD_SPACING_M: float = TrafficBay.YIELD_SPACING_M
const JOIN_CLEAR_OF_PLAYER_M: float = TrafficFlow.JOIN_CLEAR_OF_PLAYER_M
const MAX_RAID: int = StationRaids.MAX_RAID

signal docked(ship_name: String)
signal undocked(ship_name: String)
signal freighter_unloading(ship_name: String)
signal freighter_loading(ship_name: String)
signal freighter_left(ship_name: String)

var services: GameServices = null
## Whether the run keeps itself going (set when encounters are on; the console's `traffic auto on|off` overrides).
var auto: bool = false
var auto_forced: bool = false
var elapsed_s: float = 0.0
var docked_count: int = 0
## Control's shelter is on (M8-T34): see the class comment.
var sheltering: bool = false
## The Asimov liners and their shuttles (M10-T53).
var liners: LinerTraffic = LinerTraffic.new(self)

var plan: DockingPlan:
	get: return _ships.plan if _ships != null else null
var last_event: String:
	get: return _ships.last_event
	set(value): _ships.last_event = value
var undocked_count: int:
	get: return _ships.undocked_count
var freighters_done: int:
	get: return _ships.freighters_done
var yielded_count: int:
	get: return _bay.yielded_count
var gave_way_count: int:
	get: return _cargo.gave_way_count
var pods_in: int:
	get: return _cargo.pods_in
var pods_out: int:
	get: return _cargo.pods_out
var raids: int:
	get: return _raids.raids
var reserved_ms: float:
	get: return _raids.reserved_ms
var scramble_wings: PackedStringArray:
	get: return _raids.scramble_wings
	set(value): _raids.scramble_wings = value
var lane_ships: int:
	get: return _flow.lane_ships
	set(value): _flow.lane_ships = value
var lane_spacing_s: float:
	get: return _flow.lane_spacing_s
var events: int:
	get: return _flow.events
var _own: Array[Dictionary]:
	get: return _ships.own

# The parts, made in `_ready` once `services` is set (the one build site sets it before `add_child`).
var _ships: TrafficShips = null
var _bay: TrafficBay = null
var _cargo: TrafficCargo = null
var _raids: StationRaids = null
var _flow: TrafficFlow = null
## The cargo bay's traffic control and its rules (Q138): the freighters and the player's cargo visit ask it.
var cargo_rules: CargoTraffic = null
var cargo_traffic: TrafficControl = null


func _init() -> void:
	name = NODE_NAME
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _ready() -> void:
	_ships = TrafficShips.new(services, undocked, freighter_left)
	_bay = TrafficBay.new(services, _ships)
	_cargo = TrafficCargo.new(services, _ships, freighter_loading, freighter_unloading)
	_raids = StationRaids.new(services, _ships)
	_flow = TrafficFlow.new(services, _ships, _bay, _cargo)
	cargo_rules = CargoTraffic.new(services, _ships, _cargo)
	cargo_traffic = TrafficControl.new(cargo_rules, "Babylon 5 cargo bay")
	add_child(cargo_traffic)
	_load_data()
	TrafficConsole.register(self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func station() -> Station:
	return _ships.station()


## Arrivals asked of the gate that wait for its vortex to open (a few seconds).
func waiting_for_gate() -> int:
	return _flow.pending_gate


## The traffic's ships in play, and those of one kind.
func alive_count() -> int:
	return _ships.alive_count()


func alive_of(kind: StringName) -> int:
	return _ships.alive_of(kind)


## How the cargo bay stands for the player's cargo visit (`CargoTraffic.phase`).
func cargo_bay_phase() -> CargoTraffic.Phase:
	return cargo_rules.phase()


## Each freighter at the cargo bay or on its way there: its hull, unloading or loading, and what it does (`cargo status`).
func cargo_bay_ships() -> String:
	return _cargo.cargo_text()


## The cargo bay's waiting spot in the station's frame (`CargoTraffic.spot`).
func cargo_wait_spot() -> Vector3:
	return _cargo.cargo_wait_spot()


## Of them, ships inside the station now (in the docking bay's black void, unavailable to everyone outside).
func inside_count() -> int:
	return _ships.inside_count()


## Of them, ships an encounter's traffic event sent onto the run: they count against the encounters' cap.
func encounter_count() -> int:
	return _ships.encounter_count()


## The last ship started, or null.
func last_ship() -> Combatant:
	return _ships.last_ship()


## A civilian flies into the main docking bay (`TrafficFlow.dock`). Returns "" or why not.
func dock(type: StringName = &"", near: bool = false, extra: Dictionary = {}) -> String:
	return _flow.dock(type, near, extra)


## A civilian comes out of the main docking bay and leaves. Returns "" or why not.
func undock(type: StringName = &"", extra: Dictionary = {}) -> String:
	return _flow.undock(type, extra)


## A craft already in play (a liner's shuttle) joins the docking bay's queue. Returns its entry.
func adopt_docking(c: Combatant, brain: PilotBrain, extra: Dictionary = {}) -> Dictionary:
	return _flow.adopt_docking(c, brain, extra)


## Sends a craft kept inside the station (`LinerTraffic.shuttle_inside`) out through the docking bay as an undocking ship; with the
## station dark it is let out off the bow instead and goes its way from there.
func send_out(entry: Dictionary) -> void:
	var s: Station = station()
	if s == null or s.has_power():
		_flow.send_out(entry)
		return
	_flow.let_out(entry)
	_leave(entry)


## Sends one of the traffic's ships away as any leaving civilian (a shuttle whose liner is lost).
func send_away(entry: Dictionary) -> void:
	entry["kind"] = &"undock"
	_leave(entry)


## Lets go of an entry without touching its ship (its owner took the ship back: a shuttle home in its liner's bay).
func forget(entry: Dictionary) -> void:
	var own: Array[Dictionary] = _ships.own
	for i: int in own.size():
		if is_same(own[i], entry):
			_ships.let_doors_go(entry)
			own.remove_at(i)
			return


## Whether the docking lane, the tunnel or the void is taken, a fighter is cleared to dock, or the inner doors are not yet shut:
## nobody else starts in or out.
func lane_taken() -> bool:
	return _ships.lane_busy() or not _ships.doors_shut()


## A Saturn flies the cargo bay's cycle, unloading or `loading` (`TrafficFlow.freighter`). Returns "" or why not.
func freighter(type: StringName = &"", loading: bool = false, start: StringName = &"", extra: Dictionary = {}) -> String:
	return _flow.freighter(type, loading, start, extra)


## Puts the player beside the docking lane just outside the mouth, looking at it. "" or why not.
func view_docking_bay() -> String:
	var s: Station = _ships.station()
	var why: String = _ships.ready_plan()
	if not why.is_empty():
		return why
	return TrafficPlaces.view_docking_bay(services, s, _ships.plan)


## `count` raiders sent at the station, and the data's wings scrambled against them. Returns "" or why not.
func raid(count: int = StationRaids.DEFAULT_RAID, scramble_defenders: bool = true) -> String:
	return _raids.raid(count, scramble_defenders)


## Builds, at load, the ships the station's raids and wings take from the pools (`StationRaids.reserve_pools`).
func reserve_pools() -> void:
	_raids.reserve_pools()


## Ships of `type` that `reserve_pools` keeps for the station's raids and wings.
func reserved_count(type: StringName) -> int:
	return _raids.reserved_count(type)


## Whether the station and its lanes are there for traffic.
func lanes_ready() -> bool:
	return _ships.ready_plan().is_empty()


## The traffic's ships in play, in the order they started; with `flow_only`, the run's own.
func ships(flow_only: bool = false) -> Array[Combatant]:
	return _ships.ships(flow_only)


## The traffic state of `c` (`transit`, `lane`, `airlock`, `leave`; &"" for a ship that is not traffic's).
func state_of(c: Combatant) -> StringName:
	return _ships.state_of(c)


## What `c` is here for (`dock`, `undock`, `freighter`, `raid`), or &"" when it is not the traffic's.
func kind_of(c: Combatant) -> StringName:
	return _ships.kind_of(c)


## The run's own civilians on their way, and those asked of the gate.
func flow_count() -> int:
	return _flow.flow_count()


## Starts an encounter's traffic event on the run (`TrafficFlow.lane_event`). Whether any ship started.
func lane_event(e: EncounterEvent, seed_value: int) -> bool:
	return _flow.lane_event(e, seed_value)


## Sends the defenders against a new raid (`StationRaids.scramble_for_raid`). Returns "" or why not.
func scramble_for_raid() -> String:
	return _raids.scramble_for_raid()


## The station's wing `wing` launches from its Cobra arm. Returns "" or why not.
func scramble(wing: String, count: int = LaunchDirector.WING_SIZE) -> String:
	return _raids.scramble(wing, count)


## Whether one of the traffic's ships has the docking bay and cannot be asked aside (`TrafficBay.bay_busy`).
func bay_busy() -> bool:
	return _bay.bay_busy()


## The traffic's ships docking or undocking at the docking bay, for its traffic control (`BayTraffic`).
func bay_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in _ships.own:
		if (entry["kind"] == &"dock" or entry["kind"] == &"undock") and TrafficShips.still_ours(entry):
			out.append(entry)
	return out


func _run_length(lane: Array[Dictionary]) -> float:
	return TrafficPlaces.run_length(_ships.station(), _ships.gate(), lane)


func _join_inbound(type: StringName, along: float, extra: Dictionary) -> Combatant:
	return _flow.join_inbound(type, along, extra)


func _join_outbound(type: StringName, along: float, extra: Dictionary) -> Combatant:
	return _flow.join_outbound(type, along, extra)


func _free_hull(types: Array[StringName], start: int) -> StringName:
	return _flow.free_hull(types, start)


func _tunnel_types() -> Array[StringName]:
	return _flow.tunnel_types()


## Every traffic ship back to its pool. Returns how many.
func clear() -> int:
	var n: int = liners.clear()
	var own: Array[Dictionary] = _ships.own
	for i: int in range(own.size() - 1, -1, -1):
		if TrafficShips.still_ours(own[i]):
			_ships.release(i)
			n += 1
		else:
			own.remove_at(i)
	return n


func _physics_process(delta: float) -> void:
	var director: EncounterDirector = services.encounter_director if services != null else null
	if not auto_forced:
		auto = director != null and director.on and director.station_run and director.kind_on(&"traffic") and station() != null
	if auto:
		elapsed_s += delta
		if not sheltering:
			_flow.keep_flow(elapsed_s)
	var s: Station = station()
	if s != null and not s.has_power():
		_turn_away(s)
	for i: int in range(_ships.own.size() - 1, -1, -1):
		_step(i)
	liners.step(delta)


# The station lost power (Q78): every civilian still on its way in, the lane included, gives up and leaves; one already
# through the doors is inside. A freighter at the cargo bay, or backing in to it, goes out by its lane first.
func _turn_away(s: Station) -> void:
	for entry: Dictionary in _ships.own:
		var freighter: bool = entry["kind"] == &"freighter"
		if not (freighter or entry["kind"] == &"dock") or bool(entry.get("through", false)) or not TrafficShips.still_ours(entry):
			continue
		var state: StringName = entry["state"]
		if freighter and state == &"lane":
			_cargo.break_off(entry)
		elif state == &"transit" or state == &"lane" or state == &"yield" or state == &"give_way":
			if freighter:
				TrafficCargo.abort(entry)
			_ships.let_doors_go(entry)
			var c: Combatant = entry["combatant"]
			_leave(entry, (c.ship.global_position - s.global_position).normalized())


# One of the traffic's ships this tick: a transit that reached the lane takes the lane, a freighter at the hold point
# has its cargo carried and leaves when the cargo pods are done, a ship at its lane's end docks or leaves, and one that left is let go.
func _step(i: int) -> void:
	var entry: Dictionary = _ships.own[i]
	if not TrafficShips.still_ours(entry):
		TrafficShips.drop_pods(entry)
		_ships.let_doors_go(entry)
		TrafficShips.spread(entry)
		_ships.own.remove_at(i)
		return
	var kind: StringName = entry["kind"]
	if kind == &"raid" or kind == &"shuttle":  # a liner's shuttle inside the station or flying home is `LinerTraffic`'s
		return
	if kind == &"dock" or kind == &"undock":
		_bay.shelter(entry)
		_bay.fold_step(entry)
	if StoppedShips.is_given_up((entry["combatant"] as Combatant).ship):  # nobody flies it any more: `StoppedShips` has it
		_ships.let_doors_go(entry)
		return
	var path := (entry["brain"] as AiPilot).behaviour(&"follow_path") as BehaviourFollowPath
	var done: bool = path != null and path.phase == BehaviourFollowPath.Phase.DONE
	match entry["state"]:
		&"transit":
			# A docking ship waits its turn at its entry point, a freighter until the cargo bay's control lets it on the lane.
			if done and not (kind == &"dock" and _ships.lane_busy()) and not (kind == &"freighter" and not cargo_rules.freighter_may_enter()):
				var lane: Array[Dictionary] = _ships.plan.freighter if kind == &"freighter" else _ships.plan.dock_in
				BehaviourFollowPath.attach(entry["brain"] as AiPilot, TrafficPlaces.lane_route(station(), services.world, kind, lane))
				entry["state"] = &"lane"
		&"shelter":  # standing off behind the station until the shelter is lifted
			return
		&"give_way":  # at the cargo bay's waiting spot while the player's cargo visit has the bay (Q138), then in after it
			if cargo_rules.freighter_may_enter():
				_cargo.resume_lane(entry)
		&"airlock":  # an undocking ship waits in the void until the inner doors stand open
			if sheltering:
				return
			var lock: StationAirlock = _ships.airlock()
			if lock == null or lock.doors.is_open():
				BehaviourFollowPath.attach(entry["brain"] as AiPilot, DockingPlan.route_of(_ships.plan.dock_out,
						station().global_transform, services.world, DockingPlan.DOCK_CRUISE_MPS, "UNDOCKING"))
				entry["state"] = &"lane"
		&"yield":  # beside the lane until the fighters are in, then round to an entry point and in again
			if not _ships.fighters_claim():
				_bay.requeue(entry)
		&"lane":
			if kind == &"dock":
				if _ships.fighters_claim() and not _bay.committed(entry):
					_bay.yield_lane(entry)
					return
				if _bay.dock_step(entry, path, done):
					_docked(i)
				return
			if kind == &"undock":
				_bay.undock_step(entry)
			if kind == &"freighter":
				_cargo.step(entry, path)
			if done:
				if sheltering and not entry.has("liner"):
					_stand_off(entry)
				else:
					_leave(entry)
		&"leave":
			if done:
				_ships.finish(i)


## Control's shelter on or off (M8-T34). On: freighters and leaving ships go to the stand-off at once (an undocking ship once it
## is clear of the doors); off: those standing off leave. Returns how many ships it moved.
func set_shelter(on: bool) -> int:
	sheltering = on
	var n: int = 0
	for entry: Dictionary in _ships.own:
		if not TrafficShips.still_ours(entry):
			continue
		var kind: StringName = entry["kind"]
		var state: StringName = entry["state"]
		if on and state != &"shelter" and (kind == &"freighter" or state == &"leave"):
			_stand_off(entry)
			n += 1
		elif not on and state == &"shelter":
			_leave(entry)
			n += 1
	return n


## Ships standing off behind the station now.
func sheltered_count() -> int:
	var n: int = 0
	for entry: Dictionary in _ships.own:
		n += 1 if entry["state"] == &"shelter" else 0
	return n


# The lowest stand-off point no sheltering ship holds, so a ship lost from the group leaves its point for the next.
func _free_slot() -> int:
	var taken: Array[int] = []
	for entry: Dictionary in _ships.own:
		if entry["state"] == &"shelter" and TrafficShips.still_ours(entry):
			taken.append(int(entry.get("shelter_slot", -1)))
	var slot: int = 0
	while taken.has(slot):
		slot += 1
	return slot


# A sheltering ship waits behind the station, on the side away from the gate (where raids come from), each at its own point.
func _stand_off(entry: Dictionary) -> void:
	var s: Station = station()
	if s == null:
		return
	if entry["kind"] == &"freighter":
		TrafficCargo.abort(entry)  # as an aborted cargo visit
	var gate: Jumpgate = _ships.gate()
	if gate != null:
		gate.traffic.cancel((entry["combatant"] as Combatant).ship)  # else its order flies the ship on through the gate
	var away: Vector3 = s.global_basis.z
	if gate != null and not gate.global_position.is_equal_approx(s.global_position):
		away = (s.global_position - gate.global_position).normalized()
	var side: Vector3 = away.cross(Vector3.UP if absf(away.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT).normalized()
	var slot: int = _free_slot()
	entry["shelter_slot"] = slot
	var at: Vector3 = s.global_position + away * (s.clear_reach(away) + STANDOFF_M) + side * STANDOFF_SPACING_M * float((slot + 1) / 2) \
			* (1.0 if slot % 2 == 0 else -1.0)
	var route := Route.new()
	route.name = "SHELTER"
	route.pace = Route.PACE_NONE
	route.cruise_mps = TrafficPlaces.TRANSIT_CRUISE_MPS
	route.add(services.world.to_universe(at), &"", 1.0e9)
	BehaviourFollowPath.attach(entry["brain"] as AiPilot, route)
	entry["state"] = &"shelter"


# The way out after a lane: through the gate when there is one, else straight on (or along `away`) to where it is let go.
func _leave(entry: Dictionary, away: Vector3 = Vector3.ZERO) -> void:
	if entry.has("liner") and liners.take_home(entry):
		return  # a liner's shuttle flies back to its liner
	var c: Combatant = entry["combatant"]
	var brain: PilotBrain = entry["brain"]
	entry["state"] = &"leave"
	var gate: Jumpgate = _ships.gate()
	if gate != null:
		BehaviourFollowPath.attach(brain as AiPilot, TrafficPlaces.departure_route(station(), gate, services.world,
				c.ship.global_position, c.ship.capability()))
		_ships.watch_departure(entry, gate)
		return
	var route := Route.new()
	route.name = "LEAVING"
	route.pace = Route.PACE_NONE
	route.cruise_mps = TrafficPlaces.TRANSIT_CRUISE_MPS
	var heading: Vector3 = away if away != Vector3.ZERO else -c.ship.global_basis.z
	route.add(services.world.to_universe(c.ship.global_position + heading * TrafficPlaces.LEAVE_OUT_M))
	BehaviourFollowPath.attach(brain as AiPilot, route)


func _docked(i: int) -> void:
	var own: Array[Dictionary] = _ships.own
	docked_count += 1
	docked.emit((own[i]["combatant"] as Combatant).display_name)
	if own[i].has("liner"):
		liners.shuttle_inside(own[i])  # it waits inside and comes out again
		if own[i].has("liner"):
			return
	_ships.release(i)


func _load_data() -> void:
	var parsed: Variant = JsonFile.read_if_any(DATA_PATH)
	if not (parsed is Dictionary):
		push_warning("StationTraffic: %s is missing or not a JSON object; no traffic by itself" % DATA_PATH)
		return
	var data: Dictionary = parsed
	_flow.lane_ships = maxi(int(data.get("lane_ships", _flow.lane_ships)), 0)
	_flow.lane_spacing_s = maxf(float(data.get("lane_spacing_s", _flow.lane_spacing_s)), 1.0)
	var raw_weights: Variant = data.get("weights", {})
	if raw_weights is Dictionary:
		for kind: StringName in TrafficFlow.KINDS:
			_flow.weights[kind] = float((raw_weights as Dictionary).get(String(kind), 0.0))
	if data.get("liner") is Dictionary:
		liners.load_data(data["liner"])
	var wings: Variant = data.get("scramble", [])
	if wings is Array:
		for wing: Variant in wings:
			_raids.scramble_wings.append(str(wing))
