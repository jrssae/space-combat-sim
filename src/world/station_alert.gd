class_name StationAlert
extends Node
## The station's alert (M10-T160, Q172): whether a hostile ship is near the station. A hostile fighter or capital within
## `threat_radius_m` of the station's centre raises it; the all clear comes once none has been that near for `all_clear_s`. The
## defense grid stands down (stowed, not firing) until the alert, comes up with it and stows again at the all clear
## (`StationGrid`). Control's sitrep counts raiders with the same check (`hostiles_within`).
##
## Polled every `POLL_S` of sim time, never per tick: the ships in Jolt from the core's rows (`SimCore.ships_near`), the far
## tier's ships from its rows (`TierTargets`), and the capitals in play. A ship counts when the station takes it for hostile
## (a disguised raider broadcasting a friendly transponder does not) and it is no hulk. The showcase's own targets never count, nor does
## a ship without a gun, which the station leaves alone (`SimCore.spares`).
##
## Civilians wait for it too (Q178): every poll sends the raised alerts to the native brains (`set_station_alerts`), and a
## civilian within one that has fled keeps running or sheltering until its all clear, not its own.
##
## The all clear comes as the cargo pods' does (`CargoRaidWatch.RESUME_S` after the last threat), so after a fight the grid
## stows as the station's civilian work resumes and the HUD reads its all clear.
##
## Data: `data/station/alert.json`. Console: provider and command `alert`.

const DATA_PATH: String = "res://data/station/alert.json"
const PROVIDER: StringName = &"alert"
const GROUP: StringName = &"station_alerts"
## How often the alert looks for hostiles, s of sim time.
const POLL_S: float = 1.0
const ACTIONS: Array[StringName] = [&"info", &"poll"]

## A hostile came near: the alert is raised.
signal raised
## The all clear: no hostile has been near for `all_clear_s`.
signal all_clear
## Every poll, after the alert has taken it in.
signal polled

## How near the station's centre a hostile raises the alert, m (Q172: 40 km).
var threat_radius_m: float = 40000.0
## How long no hostile must be near before the all clear, s: the cargo pods' all clear.
var all_clear_s: float = CargoRaidWatch.RESUME_S
var station: Station = null
## Whom the station takes for hostile: its own side.
var faction: StringName = Factions.EARTH_ALLIANCE
## Raised now.
var alerted: bool = false
## Hostile ships within `threat_radius_m` at the last poll.
var hostiles: int = 0
## Alerts raised and all clears given since the station came into play.
var raised_count: int = 0
var clear_count: int = 0

var _last_threat_s: float = -INF
var _last_poll_s: float = -INF


## An alert for `p_station`, its side `p_faction`, its radius and hold from the data file.
static func make(p_station: Station, p_faction: StringName) -> StationAlert:
	var alert := StationAlert.new()
	alert.name = "Alert"
	alert.station = p_station
	alert.faction = p_faction
	alert.load_data(DATA_PATH)
	return alert


func _ready() -> void:
	add_to_group(GROUP)
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if alerted:  # a station leaving play holds no civilian
		alerted = false
		send_to_brains(get_tree())


func _physics_process(_delta: float) -> void:
	var now_s: float = SimClock.now()
	if now_s - _last_poll_s >= POLL_S or now_s < _last_poll_s:  # a reset clock polls at once
		poll(now_s)


## Looks for hostiles now and raises the alert or gives the all clear as they say.
func poll(now_s: float) -> void:
	_last_poll_s = now_s
	hostiles = hostiles_within(threat_radius_m)
	step(hostiles > 0, now_s)
	send_to_brains(get_tree())
	polled.emit()


## Sends every station's raised alert in `tree` to the native brains: each station's body and its alert's radius.
static func send_to_brains(tree: SceneTree) -> void:
	var host: Object = NativeBrains.host(tree) if tree != null else null
	if host == null:
		return
	var bodies := PackedInt64Array()
	var radii := PackedFloat64Array()
	for node: Node in tree.get_nodes_in_group(GROUP):
		var alert := node as StationAlert
		if alert != null and alert.alerted and alert.station != null and is_instance_valid(alert.station):
			bodies.append(alert.station.get_instance_id())
			radii.append(alert.threat_radius_m)
	host.set_station_alerts(bodies, radii)


## The alert's rule, given whether a hostile is near at `now_s`: raised at once, cleared `all_clear_s` after the last one.
func step(threat_near: bool, now_s: float) -> void:
	if threat_near or now_s < _last_threat_s:
		_last_threat_s = now_s
	if threat_near and not alerted:
		alerted = true
		raised_count += 1
		raised.emit()
	elif not threat_near and alerted and now_s - _last_threat_s >= all_clear_s:
		alerted = false
		clear_count += 1
		all_clear.emit()


## Hostile ships within `reach_m` of the station's centre now: the ships in Jolt, the capitals and the far tier's rows.
func hostiles_within(reach_m: float) -> int:
	if station == null or not is_instance_valid(station) or not station.is_inside_tree():
		return 0
	var at: Vector3 = station.global_position
	var n: int = 0
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim != null:
		for id: int in (sim.ships_near(at, reach_m)[0] as PackedInt64Array):
			var body: Node3D = instance_from_id(id) as Node3D if is_instance_id_valid(id) else null
			if body != null and not (body is ShipBody and (body as ShipBody).hulk) and _counts(body, Targetable.of(body)):
				n += 1
	for node: Node in get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var capital := node as CapitalShip
		if capital != null and not capital.is_tier_parked() and not capital.is_hulk() \
				and capital.global_position.distance_to(at) <= reach_m and _counts(capital, capital.targetable):
			n += 1
	var far: TierTargets = TierTargets.gather(get_tree(), at, 0, reach_m)
	for k: int in far.size():
		if far.hulls[k] > 0.0 and far.positions[k].distance_to(at) <= reach_m and Factions.is_hostile(faction, far.factions[k]) \
				and not SimCore.spares(faction, far.bodies[k]):
			n += 1
	return n


## Reads `threat_radius_km` from `path`; a missing file or key keeps the default.
func load_data(path: String) -> void:
	var parsed: Variant = JsonFile.read_if_any(path)
	if not (parsed is Dictionary):
		push_warning("StationAlert: %s is missing or not a JSON object; the defaults hold" % path)
		return
	var data: Dictionary = parsed
	threat_radius_m = maxf(float(data.get("threat_radius_km", threat_radius_m / 1000.0)), 0.0) * 1000.0


# Whether `body`, seen through `targetable`, is a live hostile in play that is not one of the showcase's targets.
func _counts(body: Node3D, targetable: Targetable) -> bool:
	if targetable == null or not body.visible or body.process_mode == Node.PROCESS_MODE_DISABLED:
		return false
	if station.grid != null and station.grid.showcase != null and station.grid.showcase.owns(body):
		return false
	return Factions.is_hostile(faction, targetable.faction_seen_by(faction)) and not SimCore.spares(faction, body.get_instance_id())


func text() -> String:
	return "%s; %d hostiles within %.0f km at the last poll; %d raised, %d all clears" % [_state_text(), hostiles,
			threat_radius_m / 1000.0, raised_count, clear_count]


func _state_text() -> String:
	if alerted:
		var quiet: float = SimClock.now() - _last_threat_s
		return "RAISED" if hostiles > 0 else "RAISED, all clear in %.0f s" % maxf(all_clear_s - quiet, 0.0)
	return "all clear"


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"raised": {"get": func() -> bool: return alerted, "type": TYPE_BOOL,
				"doc": "The station's alert is up: a hostile came within the radius and the all clear has not come (Q172)"},
		&"hostiles": {"get": func() -> int: return hostiles, "type": TYPE_INT,
				"doc": "Hostile ships within the radius at the last poll (every second)"},
		&"radius_km": {"get": func() -> float: return threat_radius_m / 1000.0, "unit": "km",
				"doc": "How near the station a hostile raises the alert (data/station/alert.json)"},
		&"all_clear_s": {"get": func() -> float: return all_clear_s, "unit": "s",
				"doc": "How long no hostile must be near before the all clear (the cargo pods' all clear, CargoRaidWatch)"},
		&"state": {"get": text, "doc": "The alert, the hostiles near, and the alerts and all clears so far"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"The station's alert (M10-T160, Q172): a hostile within the radius raises it and the defense grid comes up; the all clear "
					+ "stows the grid again. info, poll (look for hostiles now)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info")]), _cmd_alert, self)


func _cmd_alert(args: Dictionary) -> ConsoleResult:
	if StringName(args[&"action"]) == &"poll":
		poll(SimClock.now())
	return ConsoleResult.line("alert: %s" % text())
