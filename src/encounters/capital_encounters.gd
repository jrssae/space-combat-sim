class_name CapitalEncounters
extends CommsOrders
## Free flight's capital encounters: warships that pass, stand by, hunt the player or fight each other near them, from the data the
## pools file's `capital` names (`CapitalEventData`). A child of the `EncounterDirector`, running while it is on, on a clock of its own:
## the smaller encounters come as they would without it.
##
## One at a time, and the wait for the next runs from the end of the last. An event whose free flight switch is off does not come; one
## that finds no clear place (`CapitalEventSpot`) gives way to another that is built, else it waits.
##
## Building a warship takes a moment, so the next few events' fleets are built behind the loading screen (`FleetSpawner`, waiting out of
## play), and one more each time an event is over.
##
## An event ends when a side is beaten and it has been quiet, or after its `stay_s`; whoever is left leaves by their own way out. What is
## gone, or `EncounterDirector.RELEASE_M` from the player, is freed; the last wrecks stay until the player is far from them.

const DIR: String = "res://data/encounters/"
const PROVIDER: StringName = &"capital_encounters"
const SPEAKER: StringName = &"control"
## Events built ahead.
const BUILT_AHEAD: int = 3
const CHECK_S: float = 1.0
## A beaten side leaves the field to the other this long before that goes too, s.
const QUIET_S: float = 60.0
## Whoever has not found a way out by then is let go once the player is this far off, s and m.
const LEAVING_S: float = 300.0
const FAR_M: float = 20000.0
## Wrecks kept, the newest, while the player is within `FAR_M` of them.
const MAX_HULKS: int = 2
## Warships keep this far from the station, those of its enemies much farther, and from the gate, other warships and a planet, m.
const STATION_CLEAR_M: float = 5000.0
const HOSTILE_CLEAR_M: float = 20000.0
const GATE_CLEAR_M: float = 5000.0
const SHIP_CLEAR_M: float = 4000.0
const PLANET_CLEAR_M: float = 200000.0
## A fleet that comes through the gate gathers this far along its axis; the player must be this near the gate to see it, m.
const GATE_OUT_M: float = 7000.0
const GATE_REACH_M: float = 25000.0
## How fast a fleet that only passes steams by, m/s.
const PASS_MPS: float = 40.0

## Where their hulls are put together, against the player, m: far from everything, for the moment before they are stowed.
const BUILD_AT: Vector3 = Vector3(0.0, -60000.0, 0.0)

enum Phase { WAITING, PLAYING, LEAVING }

var director: EncounterDirector = null
## The checked file.
var data: Dictionary = {}
var phase: Phase = Phase.WAITING
## Encounter seconds until the next event is due.
var due_in_s: float = 0.0
## Events drawn so far (each has its own index), and begun.
var drawn: int = 0
var begun: int = 0
## The event in play, and the last one's id.
var event: Dictionary = {}
var last_id: StringName = &""
## The fleets of the event in play.
var groups: Array[FleetGroup] = []
## The ship pool as the smaller encounters left it, before the first fleets here added their craft: ships built, by type.
var pool_before: Dictionary[StringName, int] = {}
## Milliseconds the last fleets took to build.
var build_ms: int = 0

var _built: Array[Dictionary] = []  # {event, index, sides, groups}, in the order they were drawn
var _sides: Array[Dictionary] = []
var _hulks: Array[CapitalShip] = []
var _check_in_s: float = 0.0
var _phase_s: float = 0.0
var _quiet_s: float = 0.0


## The capital encounters of `p_director`'s pools file; null when it names none, or (with a warning) when the file is broken.
static func create(p_director: EncounterDirector, file: String) -> CapitalEncounters:
	if file.is_empty():
		return null
	var read: Variant = CapitalEventData.load_file("%s%s.json" % [DIR, file])
	if read is String:
		push_warning("CapitalEncounters: %s" % read)
		return null
	var made := CapitalEncounters.new()
	made.name = "CapitalEncounters"
	made.director = p_director
	made.services = p_director.services
	made.data = read
	made.due_in_s = CapitalEventData.wait_s(read, p_director.seed_value, 0)
	p_director.add_child(made)
	return made


func _ready() -> void:
	_setup_comms()
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"phase": {"get": func() -> String: return String(Phase.keys()[phase]).to_lower(), "doc": "waiting, playing or leaving"},
		&"event": {"get": func() -> String: return String(event.get("id", "none")), "doc": "The capital encounter in play"},
		&"next_in_s": {"get": func() -> float: return due_in_s if phase == Phase.WAITING else -1.0, "unit": "s",
				"doc": "Encounter time to the next one (-1 while one is in play)"},
		&"built": {"get": func() -> String: return ", ".join(built_ids()), "doc": "The events whose fleets are built, in their order"},
		&"begun": {"get": func() -> int: return begun, "doc": "Capital encounters begun so far"},
		&"wrecks": {"get": func() -> int: return _hulks.size(), "doc": "Wrecks of past ones still adrift"},
		&"build_ms": {"get": func() -> int: return build_ms, "unit": "ms", "doc": "Time the last fleets took to build"},
	}), self)


## Builds the next events' fleets (behind the loading screen, as the pools).
func prepare() -> void:
	if pool_before.is_empty():
		for ship: Combatant in services.ships.all_ships():
			var type: StringName = services.ships.type_of(ship)
			pool_before[type] = pool_before.get(type, 0) + 1
	while _built.size() < BUILT_AHEAD and _built.size() < _open_events().size():
		if not _build_next():
			return


func built_ids() -> PackedStringArray:
	var out: PackedStringArray = []
	for each: Dictionary in _built:
		out.append(String(each["event"]["id"]))
	return out


func ids() -> PackedStringArray:
	var out: PackedStringArray = []
	for each: Dictionary in data["events"]:
		out.append(String(each["id"]))
	return out


func _physics_process(delta: float) -> void:
	super(delta)
	if phase == Phase.WAITING and director.on:
		due_in_s = maxf(due_in_s - delta, 0.0)
	_check_in_s -= delta
	if _check_in_s > 0.0:
		return
	_check_in_s = CHECK_S
	_drop_hulks()
	match phase:
		Phase.WAITING:
			if director.on and due_in_s <= 0.0 and not _start_any():
				due_in_s = CapitalEventSpot.TRIES  # nowhere is clear now: it looks again when the player has flown on
		Phase.PLAYING:
			_step_play()
		Phase.LEAVING:
			_step_leaving()


## Starts event `id` now, whatever its time (the console's). "" or why not.
func force(id: StringName) -> String:
	if phase != Phase.WAITING:
		return "%s is still in play" % event["id"]
	var found: int = (data["events"] as Array).find_custom(func(e: Dictionary) -> bool: return e["id"] == id)
	if found < 0:
		return "no capital encounter '%s' (%s)" % [id, ", ".join(ids())]
	var ready_one: int = _built.find_custom(func(b: Dictionary) -> bool: return b["event"]["id"] == id)
	if ready_one < 0:
		_built.append(_build(data["events"][found]))
		ready_one = _built.size() - 1
	var by_gate: bool = (_built[ready_one]["groups"] as Array).any(func(g: FleetGroup) -> bool: return g.arrive == FleetData.GATE)
	if _start(ready_one):
		return ""
	return "nowhere near is clear for %s%s" % [id, " (it comes through the gate: fly within %.0f km of it)" % (GATE_REACH_M / 1000.0) if by_gate else ""]


# --- the next events ---------------------------------------------------------------------------------------------------------


# The events whose switch is on.
func _open_events() -> Array[Dictionary]:
	return (data["events"] as Array[Dictionary]).filter(func(e: Dictionary) -> bool: return director.kind_on(e["switch"]))


# Builds the next drawn event that is not built already; false when all are, or none may come.
func _build_next() -> bool:
	var built: PackedStringArray = built_ids()
	var open: Array[Dictionary] = _open_events().filter(func(e: Dictionary) -> bool: return not built.has(String(e["id"])))
	if open.is_empty():
		return false
	_built.append(_build(CapitalEventData.pick(open, director.seed_value, drawn, last_id)))
	return true


func _build(wanted: Dictionary) -> Dictionary:
	var t0: int = Time.get_ticks_msec()
	var spawner: FleetSpawner = FleetSpawner.attach(services)
	var sides: Array[Dictionary] = CapitalEventData.sides_of(wanted, director.seed_value, drawn)
	var out: Array[FleetGroup] = []
	for side: Dictionary in sides:
		out.append(spawner.add({"fleet": side["fleet"], "faction": side["faction"], "at": services.world.to_universe(services.ship.global_position + BUILD_AT),
				"forward": Vector3.FORWARD, "arrive": side["arrive"], "at_s": INF, "closing": sides.size() == 2,
				"helm": ScenarioWings.HELM_FREE if side["does"] == CapitalEventData.FIGHT else ScenarioWings.HELM_HOLD}))
	build_ms = Time.get_ticks_msec() - t0
	drawn += 1
	return {"event": wanted, "index": drawn - 1, "sides": sides, "groups": out}


# The first built event that may come and finds a place.
func _start_any() -> bool:
	for i: int in _built.size():
		if director.kind_on(_built[i]["event"]["switch"]) and _start(i):
			return true
	if _built.is_empty():
		_build_next()
	return false


func _start(i: int) -> bool:
	var chosen: Dictionary = _built[i]
	var places: Array[Dictionary] = _places_for(chosen)
	if places.is_empty():
		return false
	_built.remove_at(i)
	event = chosen["event"]
	groups = chosen["groups"]
	_sides = chosen["sides"]
	last_id = event["id"]
	begun += 1
	for k: int in groups.size():
		FleetSpawner.attach(services).call_in(groups[k], services.world.to_universe(places[k]["at"]), places[k]["forward"],
				float(_sides[k]["after_s"]))
	_turn_to(Phase.PLAYING)
	_quiet_s = 0.0
	_call(places)
	return true


# --- where ---------------------------------------------------------------------------------------------------------------------


func _places_for(chosen: Dictionary) -> Array[Dictionary]:
	var sides: Array[Dictionary] = chosen["sides"]
	var keep_off: Array[Dictionary] = _keep_off(sides)
	var player_at: Vector3 = services.ship.global_position
	var altitude_m: float = services.flight_reference.frame.altitude_m if services.flight_reference != null else NAN
	if not is_nan(altitude_m) and altitude_m < PLANET_CLEAR_M:
		return []
	if (chosen["groups"] as Array).any(func(g: FleetGroup) -> bool: return g.arrive == FleetData.GATE):
		return _places_at_gate(sides, player_at, keep_off)
	var view: Vector3 = -services.ship.global_basis.z
	return CapitalEventSpot.find(sides, float(chosen["event"]["apart_m"]), player_at, view, func(salt: int) -> float:
		return CapitalEventData.unit(director.seed_value, int(chosen["index"]), salt), keep_off)


# A fleet through the gate gathers ahead of it; the one that meets it there comes from the side.
func _places_at_gate(sides: Array[Dictionary], player_at: Vector3, keep_off: Array[Dictionary]) -> Array[Dictionary]:
	var gate: Jumpgate = services.gates.gate() if services.gates != null else null
	if gate == null or gate.global_position.distance_to(player_at) > GATE_REACH_M:
		return []
	var out: Transform3D = gate.arrival_transform()
	var ahead: Vector3 = -out.basis.z
	var at: Vector3 = out.origin + ahead * GATE_OUT_M
	var side: Vector3 = out.basis.x if out.basis.x.dot(player_at - at) < 0.0 else -out.basis.x
	var places: Array[Dictionary] = []
	for each: Dictionary in sides:
		places.append({"at": at, "forward": ahead} if each["arrive"] == FleetData.GATE
				else {"at": at + (ahead + side).normalized() * CapitalEventData.APART_M.y, "forward": -(ahead + side).normalized()})
	var others: Array[Dictionary] = keep_off.filter(func(each: Dictionary) -> bool: return not each.has("gate"))  # it gathers near it
	return places if CapitalEventSpot.is_clear(places, player_at, others) else ([] as Array[Dictionary])


# What the sides stay clear of: the station (its enemies far more), the gate and every warship in play.
func _keep_off(sides: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var station: Station = services.far_props.station if services.far_props != null else null
	if station != null:
		for k: int in sides.size():
			var foe: bool = Factions.is_hostile(Factions.EARTH_ALLIANCE, sides[k]["faction"])
			out.append({"at": station.global_position, "m": HOSTILE_CLEAR_M if foe else STATION_CLEAR_M + station.half_extent.length(), "side": k})
	var gate: Jumpgate = services.gates.gate() if services.gates != null else null
	if gate != null:
		out.append({"at": gate.global_position, "m": GATE_CLEAR_M, "gate": true})
	for ship: CapitalShip in CapitalFlight.attach(services.world).ships():
		if FleetGroup.is_in_play(ship):
			out.append({"at": TierDirector.flying_position(ship), "m": SHIP_CLEAR_M})
	return out


# --- in play --------------------------------------------------------------------------------------------------------------------


func _turn_to(next: Phase) -> void:
	phase = next
	_phase_s = 0.0


func _step_play() -> void:
	_phase_s += CHECK_S
	for k: int in groups.size():
		if groups[k].state == FleetGroup.State.HERE:
			_keep_on(groups[k], _sides[k])
	if not groups.all(func(g: FleetGroup) -> bool: return g.state == FleetGroup.State.HERE):
		return
	var beaten: bool = groups.any(func(g: FleetGroup) -> bool: return g.live_capitals().is_empty())
	_quiet_s = _quiet_s + CHECK_S if beaten else 0.0
	if _quiet_s >= QUIET_S or _phase_s >= float(event["stay_s"]):
		for group: FleetGroup in groups:
			FleetSpawner.attach(services).leave(group)
		_turn_to(Phase.LEAVING)
	elif _all_far():
		_end()


# A fleet that passes steams on; one that is shot at, passing or standing by, fights.
func _keep_on(group: FleetGroup, side: Dictionary) -> void:
	if not group.held or group.closing != null:
		return
	var ships: Array[CapitalShip] = group.live_capitals()
	if ships.any(func(ship: CapitalShip) -> bool: return ship.damage != null and ship.damage.hull_fraction() < 0.999):
		group.held = false
		for ship: CapitalShip in ships:
			ship.release_helm()
	elif side["does"] == CapitalEventData.PASS:
		var ahead: Vector3 = group.basis * Vector3.FORWARD
		for ship: CapitalShip in ships:
			ship.set_course(ahead, services.world.rest_velocity() + ahead * PASS_MPS)


func _step_leaving() -> void:
	_phase_s += CHECK_S
	var transits: VortexTransits = VortexTransits.of(services.world)
	if groups.all(func(g: FleetGroup) -> bool: return FleetRelease.is_gone(g, transits)) or _all_far() \
			or _phase_s > LEAVING_S and _nearest_m() > FAR_M:
		_end()


# Everything of the event is freed but its wrecks, and the wait for the next begins.
func _end() -> void:
	var spawner: FleetSpawner = FleetSpawner.attach(services)
	for group: FleetGroup in groups:
		_hulks.append_array(FleetRelease.hulks(group))
		FleetRelease.take_back(spawner, group)
	groups = []
	_sides = []
	event = {}
	due_in_s = CapitalEventData.wait_s(data, director.seed_value, begun)
	_turn_to(Phase.WAITING)
	prepare()


## Ends the event in play at once (the console's `clear`). Whether there was one.
func clear() -> bool:
	if phase == Phase.WAITING:
		return false
	_end()
	return true


func _all_far() -> bool:
	return _nearest_m() > EncounterDirector.RELEASE_M


# How near the event's nearest ship is to the player, m; INF with none in play.
func _nearest_m() -> float:
	var out: float = INF
	for group: FleetGroup in groups:
		if group.state != FleetGroup.State.HERE:
			return 0.0
		for ship: CapitalShip in group.live_capitals():
			out = minf(out, TierDirector.flying_position(ship).distance_to(services.ship.global_position))
		for c: Combatant in group.live_craft():
			out = minf(out, TierDirector.flying_position(c.ship).distance_to(services.ship.global_position))
	return out


func _drop_hulks() -> void:
	for i: int in range(_hulks.size() - 1, -1, -1):
		var hulk: Variant = _hulks[i]
		if not is_instance_valid(hulk) or JumpCapability.is_destroyed(hulk as Node):
			_hulks.remove_at(i)
		elif (hulk as CapitalShip).global_position.distance_to(services.ship.global_position) > FAR_M:
			FleetRelease.free_ship(hulk as CapitalShip, services.ships)
			_hulks.remove_at(i)
	while _hulks.size() > MAX_HULKS and _hulks[0].global_position.distance_to(services.ship.global_position) > CapitalEventSpot.PLAYER_CLEAR_M:
		FleetRelease.free_ship(_hulks.pop_front(), services.ships)


# Control tells everyone what the station sees.
func _call(places: Array[Dictionary]) -> void:
	var text: String = event["call"]
	if text.is_empty():
		return
	var middle := Vector3.ZERO
	for place: Dictionary in places:
		middle += (place["at"] as Vector3) / float(places.size())
	_say(&"capital_encounter", SPEAKER, text.format({"km": roundi(middle.distance_to(services.ship.global_position) / 1000.0)}))
