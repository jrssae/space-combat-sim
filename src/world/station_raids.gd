class_name StationRaids
extends RefCounted
## Raids on the station (`StationTraffic`): raiders with the station as their objective (they aim at the grid's mounts,
## native), and the wings named in the data scrambled against them from the Cobra bays. Only the console and a mission send one here; free
## flight's own come from the `EncounterDirector`.

const RAIDER_AI: Dictionary = {"type": "ai", "profile": "raider", "orders": "attack"}
## Without a gate a raid starts this far off the bow, above it (station frame).
const RAID_FROM: Vector3 = Vector3(0.0, 2500.0, -11000.0)
const RAID_SPEED_MPS: float = 120.0
const RAID_SPREAD_M: float = 150.0
const DEFAULT_RAID: int = 6
## The most raiders one raid sends (the console's clamp); the pool is built for this many.
const MAX_RAID: int = 12
## A scrambled wing at or above this share of a full wing is still out and takes the next raid; below it the next wing goes.
const WING_FIT_SHARE: float = 0.5
## Full wings built at load: one goes against a raid at a time.
const RESERVED_WINGS: int = 1

var raids: int = 0
## Milliseconds the load spent building the ships the raids and wings need (`reserve_pools`).
var reserved_ms: float = 0.0
var scramble_wings: PackedStringArray = PackedStringArray()

var _services: GameServices = null
var _ships: TrafficShips = null


func _init(services: GameServices, ships: TrafficShips) -> void:
	_services = services
	_ships = ships


## `count` raiders sent at the station, and the data's wings scrambled against them. Returns "" or why not.
func raid(count: int = DEFAULT_RAID, scramble_defenders: bool = true) -> String:
	var s: Station = _ships.station()
	if s == null:
		return "no station in this scenario"
	count = clampi(count, 1, MAX_RAID)
	_ships.ensure_free(ShipPool.DEFAULT_TYPE, count)
	var behaviour: Dictionary = RAIDER_AI.duplicate()
	behaviour["objective"] = Station.DISPLAY_NAME
	var gate: Jumpgate = _ships.gate()
	var placed: int = 0
	var services: GameServices = _services
	var own: Array[Dictionary] = _ships.own
	var sent: Array[Dictionary] = []
	var raiders: Array[Callable] = []  # through the gate the raid comes as one group, out of one opening
	for k: int in count:
		var made: Dictionary = BrainFactory.from_behaviour(behaviour, services.world.to_universe(s.global_position),
				hash([services.scenario_seed, "station raid", raids, k]))
		# Ships asked of the gate are taken from the pool later, when its vortex is open.
		if not bool(made["ok"]) or services.ships.free_count(ShipPool.DEFAULT_TYPE) <= (placed if gate != null else 0):
			break
		var brain: PilotBrain = made["brain"]
		var offset := Vector3((float(k) - float(count - 1) * 0.5) * RAID_SPREAD_M, 0.0, 0.0)
		placed += 1
		if gate != null:
			raiders.append(func() -> void:
				var xform: Transform3D = gate.arrival_transform(offset)
				var c: Combatant = services.ships.acquire(services.ships.next_name(), services.world.to_universe(xform.origin), xform.basis,
						gate.arrival_velocity() + services.world.rest_velocity(), brain, ShipPool.DEFAULT_TYPE)
				if c != null:
					gate.bring_through(c.ship)
					sent.append({"combatant": c, "brain": brain, "kind": &"raid", "state": &"raid", "cargo": null})
					own.append(sent[-1]))
		else:
			var at: Vector3 = s.global_transform * (RAID_FROM + offset)
			var toward: Vector3 = (s.global_position - at).normalized()
			var c: Combatant = services.ships.acquire(services.ships.next_name(), services.world.to_universe(at),
					Basis.looking_at(toward, Vector3.UP), services.world.rest_velocity() + toward * RAID_SPEED_MPS, brain, ShipPool.DEFAULT_TYPE)
			if c != null:
				sent.append({"combatant": c, "brain": brain, "kind": &"raid", "state": &"raid", "cargo": null})
				own.append(sent[-1])
	if not raiders.is_empty():
		gate.traffic.ask_arrivals(raiders, false, "station raid %d" % (raids + 1))
	if placed == 0:
		return "no raider is free in the ship pool"
	raids += 1
	_begin(s, sent, placed)
	if scramble_defenders:
		scramble_for_raid()
	return ""


# In free flight a raid is the event in progress, so nothing else starts until it is over (`FreeFlightEvents`).
func _begin(station: Station, sent: Array[Dictionary], count: int) -> void:
	var events: FreeFlightEvents = FreeFlightEvents.of(_services)
	if events == null:
		return
	var ships := func() -> Array[Combatant]:
		var out: Array[Combatant] = []
		for entry: Dictionary in sent:
			if TrafficShips.still_ours(entry):
				out.append(entry["combatant"])
		return out
	var watch := EncounterWatch.new(_services, ships, func() -> Vector3: return station.global_position, null, station)
	var event := FreeFlightEvent.new(FreeFlightEvent.STATION_RAID, "%d raiders" % count, EncounterWatch.MOST_S[FreeFlightEvent.STATION_RAID],
			func() -> StringName: return watch.step())
	event.subject = station.targetable
	event.attackers = ships
	events.begin_event(event)


## Builds, at load, the ships the station's raids and wings take from the pools, so none is built in the middle of a fight: the
## largest raid's raiders, and a full wing (on top of the allies already in play). Nothing
## in a scenario without the station (a scenario asks for it: `station.reserve_traffic`), nor for a pool whose size the caller fixed (`Main.raider_pool_size`, `ally_pool_size`).
func reserve_pools() -> void:
	if _ships.station() == null:
		return
	var t0: int = Time.get_ticks_usec()
	# A pool size asked for outright (the benchmark's layouts, tests of a dry pool) is the whole answer.
	if _services.raider_pool_size < 0:
		_services.ships.reserve_more(ShipPool.DEFAULT_TYPE, MAX_RAID)
	if _services.ally_pool_size < 0:
		_services.ships.reserve_more(ShipPool.ALLY_TYPE, LaunchDirector.WING_SIZE * RESERVED_WINGS)
	reserved_ms = float(Time.get_ticks_usec() - t0) / 1000.0


## Ships of `type` that `reserve_pools` keeps for the station's raids and wings: none without the station, nor for a pool size
## the caller fixed. The encounters build their own on top.
func reserved_count(type: StringName) -> int:
	if _ships.station() == null:
		return 0
	if type == ShipPool.DEFAULT_TYPE and _services.raider_pool_size < 0:
		return MAX_RAID
	if type == ShipPool.ALLY_TYPE and _services.ally_pool_size < 0:
		return LaunchDirector.WING_SIZE * RESERVED_WINGS
	return 0


## Sends the defenders against a new raid: a scrambled wing that is still out (launching, or at least half strong) takes the
## raid at will and nothing launches; the next wing in the data's order goes only when the ones before it are gone or weaker
## than half. When every wing has flown and is spent, the first is refilled to full. The wing the player leads is his, and one that supports him stays with him: another goes.
## Returns "" or why not.
func scramble_for_raid() -> String:
	if _services.launches == null:
		return ""
	var launches: LaunchDirector = _services.launches
	var ready: Array = Array(scramble_wings).filter(func(wing: String) -> bool: return launches.wings.led_by_player(wing.to_upper()) == null \
			and (_services.station_commands == null or not _services.station_commands.fighters.is_with(wing)))
	if ready.is_empty():
		return ""
	var floor_strength: int = ceili(float(LaunchDirector.WING_SIZE) * WING_FIT_SHARE)
	for wing: String in ready:
		if launches.is_launching(wing) or launches.wing_strength(wing) >= floor_strength:
			_engage_at_will(wing)
			return ""
		if not launches.has_flown(wing):
			return scramble(wing)
	var first: String = ready[0]
	return scramble(first, LaunchDirector.WING_SIZE - launches.wing_strength(first))


## The station's wing `wing` launches from its Cobra arm (two waves of six). Returns "" or why not.
func scramble(wing: String, count: int = LaunchDirector.WING_SIZE) -> String:
	if _services.launches == null:
		return "no launch director"
	return _services.launches.launch_wing(wing, count)


# A wing already out engages the raid at will (a wing the player leads keeps its own order).
func _engage_at_will(wing_name: String) -> void:
	if _services.wings == null:
		return
	for flight: Wing in _services.wings.flights_of(wing_name):  # the station's wings fly as flights of three
		if not (flight.leader != null and flight.leader.is_player):
			flight.order = AiContext.Order.ENGAGE_AT_WILL
