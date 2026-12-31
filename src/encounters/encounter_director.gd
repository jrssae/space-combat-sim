class_name EncounterDirector
extends Node
## Free-flight encounters in play (architecture §18 D58, Q3, Q9, Q12, AC14): starts each `EncounterPlan` event when it is
## due, from pools built when encounters turn on (behind the loading screen when the menu asked for them), and returns its
## ships to their pools once they are 40 km from the player or their route has ended. Raiders come out of a jump point;
## patrols and traffic cruise in from past the radar's reach.
##
## Pacing: one event at a time in all of free flight (`FreeFlightEvents`, the director's `events`). While a raid, a capital
## encounter or a raid on the station is in progress no other starts, and one that comes due is dropped; the wait for the next, its plan's gap
## (1 to 3 minutes at the default interval), begins when the event is over. The first is a raid, a minute after the pilot has the controls.
## Patrols and civilian traffic are no events and take no raid's turn. One that cannot start (the cap, or its pool spent) gives way to another kind
## that can, and waits only when none fits. A pools file with `station_run` (free flight) puts the traffic on the station's run from the jumpgate
## (`StationTraffic.lane_event`; the run keeps its own civilians going too) and builds its ships on top of what the station's
## raids and wings reserve; `station_raid_share` sends that share of the raids at the station, its wings scrambled against them.
##
## Cost (AC16): a tick only compares the encounter clock with the next event's time; the release check (`EncounterShips`) runs once a
## second over the director's own ships (at most the cap), never over every ship in play (`check_work`).
##
## Encounters run only when asked for (D58): the menu's request turns them on at load; every other run keeps them off
## until the console's `encounters on`, which builds the pools then (a hitch, for debugging).
##
## The jumpgate (M6-T14): a pools file's `gate` table (`EncounterPlan.gate_use`) sends a share of each kind's events through the
## scene's gate while the player is within `GATE_REACH_M` of it: arrivals come out of its blue vortex (raiders instead of a jump
## point, patrols and traffic flying out along its axis), departures fly their way in and leave through its orange one. With no
## table, no gate or the player far from it, every event is placed as before.
##
## Who opens a raid's jump point (M6-T23): raiders cannot open their own, so a raid not sent through the gate comes in behind a
## carrier (`CarrierJumps`: a strike carrier opens the point, its raiders come out with it, and it jumps back). The pools file's
## `via` table says which for raids (`carrier`, the default, or `gate`: every raid through the gate while it is in reach), and
## `carrier` its class and what it does after (`{"class": "strike_carrier", "then": "depart"}`).
##
## The capital encounters (`CapitalEncounters`) are a child with a clock of its own; their ships count against no cap here.
##
## Console (`EncounterConsole`): command `encounters`, provider `encounters`.

## A director sits in any scenario with a pools file here, named after the scenario.
const POOLS_DIR: String = "res://data/encounters/"
const NODE_NAME: StringName = &"EncounterDirector"
const CHECK_S: float = 1.0
## A raid goes for a civilian at most this far from the player.
const CIVILIAN_REACH_M: float = 20000.0
## Encounter civilians call out their position this far (a transponder), so a raid sent at one from 6-12 km finds it.
const TRANSPONDER_M: float = EncounterPlacer.TRANSPONDER_M
## Room for a carrier's arrival and departure points for a few raids at once.
const JUMP_POINTS: int = 8
## Carriers built with the pools: enough for the raids that can overlap under the ship cap.
const CARRIERS: int = 3
## How a raid not sent through the gate by the share comes in (the pools file's `via.raid`).
const VIA_CARRIER: StringName = EncounterPools.VIA_CARRIER
const VIA_GATE: StringName = EncounterPools.VIA_GATE
## Forced events' indices start here, far past any session's schedule.
const FORCED_INDEX: int = 1000000
## Events use the gate only while the player is this close to it, so its traffic is seen (and not released at once at 40 km).
const GATE_REACH_M: float = 25000.0
## A raid goes for the station only while the player is this close to it, so the fight is seen.
const STATION_RAID_REACH_M: float = 25000.0
## A station raid comes out this much farther from the station than a raid from its target, beyond its hull's box.
const STATION_STANDOFF_M: float = 3000.0

signal event_started(event: EncounterEvent)

var services: GameServices = null
## Ships to build a type when encounters turn on, and the kinds' weights (the pools file).
var pools: Dictionary[StringName, int] = {}
var weights: Dictionary = EncounterPlan.DEFAULT_WEIGHTS
var pools_path: String = ""
const SWITCHES: Dictionary = {&"traffic": &"encounters_civilian", &"patrol": &"encounters_allied", &"raid": &"encounters_enemy"}

var on: bool = false
var pools_built: bool = false
## The session seed (the request's), so the same seed brings the same encounters.
var seed_value: int = 0
var plan: EncounterPlan = null
## Sim seconds with encounters on: the plan's clock.
var elapsed_s: float = 0.0
## The next event the plan has not handed out yet.
var next_index: int = 0
## Encounter time the next event is due at (its gap after the last scheduled one started).
var next_due_s: float = 0.0
## Encounter time before which nothing starts, a capital encounter neither: the last event was over a gap before it.
var rest_until_s: float = 0.0
## Events forced from the console so far: they draw from their own indices, so the schedule stays as it was.
var forced: int = 0
## An event that is due but held by the cap or the pools.
var waiting: EncounterEvent = null
var _try_in_s: float = 0.0
var last_event: EncounterEvent = null
var events_started: int = 0
## Its own ships in play, and the check that gives them back to their pools.
var ships: EncounterShips = null
## Milliseconds the pools took to build.
var build_ms: int = 0
var jumps: JumpPointPool = null
## The pools file's `gate` table (`EncounterPlan.parse_gate_shares`); empty for none.
var gate_shares: Dictionary = {}
## Events that used the gate so far.
var gate_events: int = 0
## The pools file's share of raids sent at the station, and whether traffic flies the station's run (M7-T56).
var station_raid_share: float = 0.0
var station_run: bool = false
## The pools file's `via.raid` and its carrier options (M6-T23).
var raid_via: StringName = VIA_CARRIER
var carrier_options: Dictionary = {}
## The capital encounters, or null when the pools file names none.
var capital: CapitalEncounters = null
## The one owner of the event in progress, whoever started it.
var events: FreeFlightEvents = FreeFlightEvents.new()

## How strong a raid is, and its second wave.
var raids: RaidWaves = RaidWaves.new(self)
## The hulls raiders keep away from, and the raids that run from one.
var fear: RaidFear = null

var _placer: EncounterPlacer = null
var _check_in_s: float = 0.0


## The pools file for `scenario_id`, or "" when it has none.
static func pools_file(scenario_id: StringName) -> String:
	var path: String = POOLS_DIR + String(scenario_id) + ".json"
	return path if FileAccess.file_exists(path) else ""


## A director for the scene the services belong to from the pools file at `path`, under its root, off. Null (with a warning) when the file is broken.
static func create(p_services: GameServices, path: String) -> EncounterDirector:
	var parsed: Dictionary = EncounterPools.parse(path)
	if parsed.is_empty():
		return null
	var director := EncounterDirector.new()
	director.name = NODE_NAME
	director.services = p_services
	director.ships = EncounterShips.new(p_services)
	director.pools_path = path
	director.seed_value = p_services.scenario_seed
	director.pools = parsed["pools"]
	director.weights = parsed["weights"]
	director.gate_shares = parsed["gate_shares"]
	director.station_raid_share = parsed["station_raid_share"]
	director.raids.sizes = parsed["raid_size"]
	director.station_run = parsed["station_run"]
	director.raid_via = parsed["raid_via"]
	director.carrier_options = parsed["carrier"]
	director.process_mode = Node.PROCESS_MODE_PAUSABLE
	director.add_child(director.events)
	director.fear = RaidFear.create(director, parsed["raiders_fear"])
	p_services.scene_root.add_child(director)
	(director.events.get_node(RaidDefense.NODE_NAME) as RaidDefense).chase_m = parsed["defenders_chase_m"]
	director.capital = CapitalEncounters.create(director, parsed["capital"])
	return director


func _ready() -> void:
	jumps = JumpPointPool.new()
	jumps.name = "EncounterJumpPoints"
	jumps.world = services.world
	services.effects.add_child(jumps)
	jumps.prepare(JUMP_POINTS)
	_placer = EncounterPlacer.new(services)
	_placer.on_placed = func(entry: Dictionary) -> void: ships.own.append(entry)
	_placer.on_transit = func(change: int) -> void: ships.in_transit += change
	_placer.release_ship = ships.release_ship
	raids.placer = _placer
	services.director.ship_destroyed.connect(ships.forget)
	events.ended.connect(func(_event: FreeFlightEvent) -> void: _rest())
	FreeFlightTally.create(services, events, FreeFlightObjectives.create(services, events))
	EncounterConsole.register(self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## Turns encounters on, building the pools the first time. Returns what it built, as a line for the console.
func enable() -> String:
	var built: int = 0
	if not pools_built:
		var t0: int = Time.get_ticks_msec()
		for type: StringName in pools:
			# The station's raids and wings draw on the same pools: the file's ships come on top of what they reserve.
			var reserved: int = services.traffic.reserved_count(type) if services.traffic != null and station_run else 0
			built += services.ensure_pool(type, pools[type] + reserved)
		CarrierJumps.attach(services.world).prepare(CARRIERS)  # raids behind a carrier (a gate raid with the gate out of reach too)
		if capital != null:
			capital.prepare()
		build_ms = Time.get_ticks_msec() - t0
		pools_built = true
	if plan == null:
		plan = EncounterPlan.new(seed_value, float(Settings.get_value(&"encounter_interval_s")), weights)
		plan.gate_shares = gate_shares
		plan.civilian_types = traffic_types()
		plan.station_raid_share = station_raid_share
		next_due_s = elapsed_s + plan.wait_of(next_index)
	sync_switches()
	on = true
	return "encounters on (seed %d, every %.0f s, at most %d ships)%s" % [seed_value, plan.interval_s, cap(),
			" - built %d pooled ships in %d ms" % [built, build_ms] if built > 0 else ""]


## Stops new encounters; ships in play fly on until they are released.
func disable() -> void:
	on = false


## Ships the encounters may have in play at once (`encounter_max_ships`, live).
func cap() -> int:
	return int(Settings.get_value(&"encounter_max_ships"))


## The encounters' ships in play.
func alive() -> Array[Combatant]:
	return ships.alive()


func alive_count() -> int:
	return ships.own.size()


## Ships in play of one kind (raid, patrol, traffic).
func alive_of(kind: StringName) -> int:
	return ships.alive_of(kind)


## Seconds of encounter time to the next event (0 while one waits).
func next_in_s() -> float:
	if plan == null:
		return -1.0
	return 0.0 if waiting != null else maxf(next_due_s - elapsed_s, 0.0)


func _physics_process(delta: float) -> void:
	if on:
		elapsed_s += delta
		_try_in_s -= delta
		_start_due()
	_check_in_s -= delta
	if _check_in_s <= 0.0:
		_check_in_s = CHECK_S
		ships.check_releases()


# At most one event a tick: the one waiting, tried again every `CHECK_S`, else the next once its time has come.
func _start_due() -> void:
	sync_switches()
	if waiting != null and not plan.kind_on(waiting.kind):
		waiting = null  # its kind was switched off while the cap held it: the next draw picks from the kinds still on
	if not plan.any_on():
		return
	if next_index == 0 and services.controls_locked():
		next_due_s = elapsed_s + plan.wait_of(0)  # it counts from when the pilot has the controls
	if waiting == null and elapsed_s >= next_due_s:
		waiting = take_next()
		_try_in_s = 0.0
	if waiting != null and waiting.kind == &"raid" and not may_begin():
		waiting = null  # it does not stand in line: when the event in progress is over, a new one is drawn
		next_due_s = elapsed_s + plan.gap_of(next_index)
	if waiting == null or _try_in_s > 0.0:
		return
	_try_in_s = CHECK_S
	if start_scheduled(waiting):
		waiting = null
	elif waiting.kind == &"raid" and not has_prey(waiting):
		waiting = null
		next_due_s = elapsed_s + plan.gap_of(next_index)


## Whether an event may come now: none is in progress, and the pause after the last one is over.
func is_quiet() -> bool:
	return events.is_free() and elapsed_s >= rest_until_s


## Whether a raid may: a capital encounter that is due goes before it.
func may_begin() -> bool:
	return is_quiet() and (capital == null or capital.leaves_room())


# An event is over: the next one, whoever starts it, is drawn a whole gap from now.
func _rest() -> void:
	if plan == null:
		return
	if waiting != null and waiting.kind == &"raid":
		waiting = null
	rest_until_s = elapsed_s + plan.gap_of(next_index)
	next_due_s = rest_until_s


## Starts scheduled event `e`, or another kind in its place when it cannot start now, and times the next one from now.
## False (nothing placed, the clock untouched) when no kind fits. `forced_in`: whatever else is in progress (the console's).
func start_scheduled(e: EncounterEvent, forced_in: bool = false) -> bool:
	sync_switches()
	var started: bool = start(e)
	for kind: StringName in plan.substitutes(e.kind):
		if started:
			break
		if not forced_in and kind == &"raid" and not may_begin():
			continue
		started = start(plan.event(e.index, kind))
	if started:
		next_due_s = elapsed_s + (plan.wait_of(next_index, last_event.kind) if events.is_free() else plan.gap_of(next_index))  # a raid's end sets it anew
	return started


## Whether free flight's switch for `kind` is on (civilian traffic = traffic, allied patrols = patrol, enemy encounters = raid).
func kind_on(kind: StringName) -> bool:
	var key: StringName = SWITCHES.get(kind, &"")
	return key != &"" and bool(Settings.get_value(key))


## Brings the plan's kinds up to the settings, so a switch flipped mid-flight applies to the next event.
func sync_switches() -> void:
	if plan == null:
		return
	for kind: StringName in EncounterPlan.KINDS:
		plan.enabled[kind] = kind_on(kind)


## The plan's next event, and moves past it.
func take_next() -> EncounterEvent:
	sync_switches()
	var e: EncounterEvent = plan.scheduled(next_index)
	next_index += 1
	return e


## An event of `kind` off the schedule (the console's `force`), drawn from indices the schedule never reaches.
func take_forced(kind: StringName) -> EncounterEvent:
	var e: EncounterEvent = plan.event(FORCED_INDEX + forced, kind)
	forced += 1
	return e


## Starts `e` now when the cap and the pools allow it; false (nothing placed) when it must wait.
func start(e: EncounterEvent) -> bool:
	if not has_prey(e):
		return false
	var station: Station = raids.station_of(e)
	if e.kind == &"raid":
		raids.fit(e, station)
	var admitted: int = EncounterPlan.admit(ships.in_play(), e.count(), cap())
	if admitted == 0:
		return false
	if admitted < e.count():
		e.trim(admitted)
	if e.kind == &"traffic" and _lane() != null:
		if not _lane().lane_event(e, seed_value):
			return false
		_started(e)
		return true
	var types: Array[StringName] = _placer.available_types(e, pools)
	if types.is_empty():
		return false
	var target: Combatant = _raid_target(e) if e.kind == &"raid" and station == null else null
	e.at_station = station != null  # what it goes for after all, whatever it was drawn for
	e.at_civilian = target != null
	send(e, types, station, target)
	if station != null:
		services.traffic.scramble_for_raid()
	_started(e)
	if e.kind == &"raid":
		EncounterWatch.begin(self, e, station, target)
	return true


## Whether raid `e` has anybody to go for: with neither the station nor a civilian near it goes for the player, unless he flies a hull
## raiders fear.
func has_prey(e: EncounterEvent) -> bool:
	return e.kind != &"raid" or fear.flown() == null or raids.station_of(e) != null or _raid_target(e) != null


## Places the ships of `e`, of `types`: a raid's go for `station` or civilian `target`, with neither for the player.
func send(e: EncounterEvent, types: Array[StringName], station: Station, target: Combatant) -> void:
	var anchor: UniversePos = _anchor_of(e, target)
	var anchor_velocity: Vector3 = _reference_rest()  # planned velocities are against the player's reference (M6-T08, T09)
	if e.anchor == EncounterEvent.ANCHOR_TARGET:
		anchor_velocity = target.ship.linear_velocity if target != null else services.ship.linear_velocity
	var target_name: String = raids.target_name(station, target)
	if station != null:
		anchor = services.world.to_universe(station.global_position)
		anchor_velocity = services.world.rest_velocity()
		var out: Vector3 = e.positions[0].normalized()
		var push: Vector3 = out * (station.clear_reach(out) + STATION_STANDOFF_M)
		for k: int in e.count():
			e.positions[k] += push
	else:
		_placer.clear_of_station(e, anchor)
	var gate: Jumpgate = _gate_for(e)
	var via: StringName = plan.gate_use(e.index, e.kind) if gate != null else &""
	if e.jumps and raid_via == VIA_GATE and gate == null and services.gates != null:
		gate = services.gates.gate()  # every raid through the gate, wherever the player is
	if e.jumps and (raid_via == VIA_GATE or e.sent_before > 0) and gate != null:
		via = EncounterPlan.GATE_ARRIVE
	if via != &"":
		gate_events += 1
	_placer.seed_value = seed_value
	_placer.jumps = jumps
	_placer.carrier_options = carrier_options
	for k: int in e.count():
		if via == EncounterPlan.GATE_ARRIVE:
			_placer.arrive_at_gate(e, k, types[k], target_name, gate)
		else:
			_placer.place(e, k, types[k], anchor, anchor_velocity, target_name, gate if via == EncounterPlan.GATE_DEPART else null)
	_placer.ask_gate(e, gate)
	e.by_gate = via == EncounterPlan.GATE_ARRIVE
	e.entry = services.world.to_universe(gate.global_position) if e.by_gate else anchor.plus_local(e.positions[0])


## The ships in play that event `index` sent.
func ships_of(index: int) -> Array[Combatant]:
	return ships.of_event(index)


func _started(e: EncounterEvent) -> void:
	e.time_s = elapsed_s
	last_event = e
	events_started += 1
	event_started.emit(e)


## Returns every encounter ship to its pool now (the console's `clear`). Returns how many.
func release_all() -> int:
	return ships.release_all()


# --- placing ----------------------------------------------------------------------------------------------------


## The civilian hulls this scenario's traffic draws from: the catalogue's pool and the `traffic_only` hulls the pools file lists.
func traffic_types() -> Array[StringName]:
	return ShipCatalog.traffic_types(pools)


# The station's traffic, when the scene has the station and its lanes: traffic events fly its run.
func _lane() -> StationTraffic:
	var traffic: StationTraffic = services.traffic
	return traffic if station_run and traffic != null and traffic.lanes_ready() else null


# A raid for a civilian takes one of the encounters' civilians within reach of the player, by the event's pick; else (or
# with none near) it goes for the player. On the station's run its traffic is the encounters' (M7-T55): their events join
# it, so a raid finds the run's civilians between the gate and the station (never one on a docking lane).
func _raid_target(e: EncounterEvent) -> Combatant:
	if not e.at_civilian:
		return null
	var near: Array[Combatant] = ships.prey(CIVILIAN_REACH_M)
	var lane: StationTraffic = _lane()
	if lane != null:
		for c: Combatant in lane.ships():
			var state: StringName = lane.state_of(c)
			if (state == &"transit" or state == &"leave") and CivilianWatch.is_prey(services, c) \
					and ships.from_player_m(c) <= CIVILIAN_REACH_M:
				near.append(c)
	if near.is_empty():
		return null
	return near[mini(floori(e.target_pick * float(near.size())), near.size() - 1)]


# What "at rest" is where the player is (M6-T09): the player's reference's velocity (a station, a gate, or the circular orbit
# under a planet), else the World's anchor's.
func _reference_rest() -> Vector3:
	var reference: FlightReference = services.flight_reference
	if reference != null and is_instance_valid(reference) and reference.frame.is_set():
		return reference.frame.rest_velocity
	return services.world.rest_velocity()


func _anchor_of(e: EncounterEvent, target: Combatant) -> UniversePos:
	var at: Vector3 = TierDirector.flying_position(target.ship) if target != null else services.ship.global_position
	return services.world.to_universe(at)


# The scene's gate when this event may use it: a gate table, a gate, and the player within reach of it.
func _gate_for(_e: EncounterEvent) -> Jumpgate:
	if gate_shares.is_empty() or services.gates == null:
		return null
	var gate: Jumpgate = services.gates.gate()
	if gate == null or gate.global_position.distance_to(services.ship.global_position) > GATE_REACH_M:
		return null
	return gate


## The callsign a civilian of `type` with no name list calls in under: its catalogue `callsign`.
static func civilian_callsign(type: StringName) -> String:
	return EncounterPlacer.civilian_callsign(type)
