class_name FreeFlightCalls
extends CommsOrders
## Babylon 5's Control on the radio in free flight: it welcomes the pilot once he has the controls, and says when
## a raid comes, on whom and how far off, and how it ended. When his ship is lost it says that another launches. It keeps quiet towards a
## pilot it holds for an enemy, and once the station has no power.
##
## `FreeFlightEvents`' child; the lines are data.

const PATH: String = "res://data/encounters/free_flight_calls.json"
const SPEAKER: StringName = &"control"
const RAID_CALL: StringName = &"raid_call"
const RAID_MORE: StringName = &"raid_more"
const RAID_OVER: StringName = &"raid_over"
const WELCOME: StringName = &"welcome"
const LOSS: StringName = &"loss"
const TOW: StringName = &"tow"
## He has the controls this long before Control speaks to him.
const WELCOME_S: float = 2.0

var events: FreeFlightEvents = null

var _welcomed: bool = false
var _welcome_in_s: float = -1.0


static func create(p_services: GameServices, p_events: FreeFlightEvents) -> FreeFlightCalls:
	var made := FreeFlightCalls.new()
	made.name = "FreeFlightCalls"
	made.services = p_services
	made.events = p_events
	made.lines = _read_data(PATH, "FreeFlightCalls")
	p_events.add_child(made)
	p_events.ended.connect(made._on_ended)
	p_events.grew.connect(made._on_grew)
	p_services.flight_started.connect(made._on_flight_started)
	p_services.player_died.connect(made._on_player_died)
	if p_services.stopped_ships != null:
		p_services.stopped_ships.mended.connect(func(ship: Targetable) -> void: made._about_tow(ship, "mended"))
		p_services.stopped_ships.brought_home.connect(func(ship: Targetable, takes_in: bool) -> void:
			made._about_tow(ship, "home" if takes_in else "home_outside"))
	return made


func _ready() -> void:
	_setup_comms()


func _physics_process(delta: float) -> void:
	super(delta)
	if _welcome_in_s < 0.0 or services.controls_locked() or (services.launches != null and services.launches.flies_player()):
		return
	_welcome_in_s -= delta
	if _welcome_in_s < 0.0:
		_welcome()


func _on_flight_started() -> void:
	if not _welcomed:
		_welcome_in_s = WELCOME_S


# Once a flight: a greeting, and how to call the wing.
func _welcome() -> void:
	_welcomed = true
	if not is_on_air():
		return
	var craft: String = _craft()
	_say(WELCOME, SPEAKER, _line("welcome", _in_peace("welcome", craft), {"you": services.standing.his_name()}))
	var wing: String = services.station_commands.own_wing() if craft == "fighter" else ""
	_say(WELCOME, SPEAKER, _line("standing_by", _in_peace("standing_by", craft if craft != "fighter" or not wing.is_empty() else "ship"), {"wing": wing.capitalize()}))


# `key` of `table`, or its line for a flight in which no raid can come: Control promises no call and warns of nobody then.
func _in_peace(table: String, key: String) -> String:
	var director: EncounterDirector = services.encounter_director
	var quiet: bool = not director.on or not director.kind_on(&"raid")
	return key + "_quiet" if quiet and lines[table].has(key + "_quiet") else key


# "ship" for a big one, "freighter" or "fighter": what the player flies.
func _craft() -> String:
	if services.ship is FlownCapital:
		return "ship"
	return "freighter" if ShipCatalog.is_civilian(services.player_type()) else "fighter"


# His ship is lost; the next one starts by itself.
func _on_player_died() -> void:
	if not is_on_air():
		return
	var raid: bool = events.open.any(func(e: FreeFlightEvent) -> bool: return not e.raiders().is_empty())
	_say(LOSS, SPEAKER, _line("loss", _craft() + ("_raid" if raid else ""), {"you": services.standing.his_name(), "ship": StandingCalls.named(services.standing.his_name())}))
	queue.hurry(String(LOSS))


## The HUD's line for the hit that destroyed his ship: who did it, or what.
func killed_by(info: HitInfo) -> String:
	var words: Dictionary = lines["killed_by"]
	var body := instance_from_id(info.shooter_id) as Node3D if info != null and is_instance_id_valid(info.shooter_id) else null
	var marker: Targetable = null
	if body != null:
		marker = body.get_meta(Targetable.SPEAKS_FOR) as Targetable if body.has_meta(Targetable.SPEAKS_FOR) else Targetable.of(body)
	if marker != null and body != services.ship.flown_body():
		return str(words["ram" if info.cause == HitInfo.CAUSE_RAM else "ship"]).format({"who": marker.display_name.to_upper()})
	return str(words.get(String(info.cause) if info != null else "", words["other"]))


## Whether Control speaks to the player.
func is_on_air() -> bool:
	var station: Station = services.standing.babylon() if services.standing != null else null
	return station != null and station.has_power() and not services.standing.station_hostile()


## What Control says as raid `event` comes, "" for an event of another kind or when it keeps quiet.
func raid_text(event: FreeFlightEvent) -> String:
	var about: String = _about(event)
	if about.is_empty() or not is_on_air():
		return ""
	var from: Vector3 = services.ship.global_position
	if event.subject != null and about == "civilian":
		from = TierDirector.flying_position(event.subject.get_parent() as Node3D)
	elif event.entry != null:
		from = services.world.universe_to_local(event.entry)
	var fill: Dictionary = _fill(event)
	fill["km"] = kilometers(from.distance_to(services.ship.global_position))
	return _line("raid", about + "_gate" if event.by_gate and lines["raid"].has(about + "_gate") else about, fill)


## `meters` as Control says it: "8 kilometers", at least "1 kilometer".
static func kilometers(meters: float) -> String:
	var km: int = maxi(roundi(meters / 1000.0), 1)
	return "%d kilometer%s" % [km, "" if km == 1 else "s"]


## Says `text`, what `raid_text` gave: before whatever else waits.
func say_raid(text: String) -> void:
	_say(RAID_CALL, SPEAKER, text)
	queue.hurry(String(RAID_CALL))


# More raiders join raid `event`: they come `how`.
func _on_grew(_event: FreeFlightEvent, how: StringName) -> void:
	if is_on_air():
		_say(RAID_MORE, SPEAKER, _line("more", String(how), {"you": services.standing.his_name()}))
		queue.hurry(String(RAID_MORE))


# The ship they were too late for: he has mended her, or has brought her home.
func _about_tow(ship: Targetable, what: String) -> void:
	if is_on_air():
		_say(TOW, SPEAKER, _line("tow", what, {"you": services.standing.his_name(), "ship": StandingCalls.named(ship.display_name)}))


# How a raid ended; when it was the player himself they shot down, his loss has its own call.
func _on_ended(event: FreeFlightEvent) -> void:
	var how: String = {FreeFlightEvent.WON: "won", FreeFlightEvent.SAFE: "won", FreeFlightEvent.LOST: "lost", FreeFlightEvent.OVER: "over"}.get(event.how, "")
	if how == "lost" and event.subject != null and services.stopped_ships != null and services.stopped_ships.is_lost(event.subject.get_parent()):
		how = "adrift"  # crippled, not destroyed
	var key: String = "%s_%s" % [_about(event), how]
	if not event.ran_from.is_empty():
		key = "ran" if event.ran_from_him else "ran_other"
	if (lines["over"] as Dictionary).has(key) and is_on_air():
		_say(RAID_OVER, SPEAKER, _line("over", key, _fill(event)))


# Whom raid `event` is after: "player", "civilian", "station"; "" when it is no raid.
static func _about(event: FreeFlightEvent) -> String:
	match event.kind:
		FreeFlightEvent.STATION_RAID:
			return "station"
		FreeFlightEvent.RAID:
			return "player" if event.about.is_empty() else "civilian"
	return ""


func _fill(event: FreeFlightEvent) -> Dictionary:
	return {"you": services.standing.his_name(), "ship": StandingCalls.named(event.about), "from": StandingCalls.named(event.ran_from)}


func _line(table: String, key: String, fill: Dictionary) -> String:
	return StandingCalls.filled(str(lines[table][key]), fill)
