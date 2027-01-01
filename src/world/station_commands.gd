class_name StationCommands
extends CommsOrders
## Babylon 5's commands (M8-T34, maintainer 2026-11-19): with the station selected as the target (an ally), the comms menu shows
## these instead of the wing orders. They go to the station, any pilot may give them, and Control answers each on the comms
## panel. Main's child; the work itself is the station's own systems':
##
## - **Launch wing** (a ring of Alpha, Beta, Delta, Zeta, All): `LaunchDirector.launch_wing`, all of the wing that hang ready in the hangar
##   while others may still be out or on their way in; a wing with nobody ready says so. The wing the player leads opens a ring of numbers: that many of it launch and form up on the player, and more may follow.
## - **Recall fighters**: `DockingDirector.recall_all`, every fighter of the station's, the player's wingmen too, docks, leaves its wing and
##   is soon ready to launch again.
## - **Defense grid** on/off: `StationGrid.set_on` (off, no gun or interceptor fires; on, the grid still stands down until the
##   station's alert, Q172).
## - **Fire support** on/off: covering fire round the player's ship, `StationGrid.set_cover` (the core's pick takes hostiles within
##   `cover_radius_m` of the player first, nearest the player first, latched or not). A toggle; it follows the player's ship.
## - **Fighter support** (a ring of the wings that are not the player's): `FighterSupport`, a wing flies with the player's ship until it is sent
##   home, the player jumps, or the enemy is gone.
## - **Shelter civilians** on/off: `StationTraffic.set_shelter`.
## - **Repairs** (in a capital only): the ship comes alongside and the station's crews make it whole and full (`StationRepairs`).
## - **Sitrep**: the station's damaged sections, how many of each wing are out and ready to launch, raiders near it and the grid's state.
##
## With the station's alert raised Control also speaks up unasked: once when the station is first hit, and for each grid mount and
## section it loses. Not while a mission runs, which has its own lines for that.
##
## Console: command `stationcmd`, provider `station_cmd`. The comms panel, the answers' data and the toggles are `CommsOrders`'.

const DATA_PATH: String = "res://data/station/commands.json"
const PROVIDER: StringName = &"station_cmd"
const SPEAKER: StringName = &"control"
## What a comms entry's payload starts with when it is a station command; the rest is `command[:arg]`.
const PAYLOAD_PREFIX: String = "station:"
const COMMANDS: Array[StringName] = [&"launch", &"recall", &"grid", &"support", &"fighters", &"shelter", &"sitrep", &"repairs"]
const LAUNCH_ALL: String = "all"
## How many of the player's own wing the comms menu offers to launch, beside all that are left.
const NUMBERS: Array[int] = [1, 2, 3, 5, 7]
## How many wings one line of the sitrep names: more do not fit a small window.
const WINGS_A_LINE: int = 2

var cover_radius_m: float = 2000.0
var raider_scan_km: float = 30.0
## Covering fire asked for and not yet ended.
var support_on: bool = false
## The wings that fly with the player.
var fighters: FighterSupport = FighterSupport.new()

# The station whose losses Control calls out, and whether this alert's attack was called.
var _watched: Station = null
var _attack_called: bool = false
var _ordered: bool = false  # wings launch or come home on the player's word


## The comms menu's page of station commands, given the grid's, covering fire's and the shelter's state now, and the wing the player
## leads ("" for none) with how many of it are left to launch. `called`: the ring of the wings that may come to them, none for no such entry.
static func page(grid_on: bool, covering: bool, sheltering: bool, own_wing: String = "", left: int = 0,
		standing: Array[Dictionary] = [], called: Array[Dictionary] = []) -> Array[Dictionary]:
	var home: String = WingPage.all_recalled_text(standing).to_lower()
	var wings: Array[Dictionary] = []
	for wing: String in LaunchDirector.WINGS:
		if wing == own_wing:
			wings.append(number_entry(wing, left).merged({"label": wing.to_upper(), "sub": "your wing"}, true))
			continue
		var recalled: String = ""
		for state: Dictionary in standing:
			recalled = WingPage.recalled_text(state).to_lower() if state["callsign"] == wing else recalled
		wings.append({"label": wing.to_upper(), "sub": recalled, "payload": "%slaunch:%s" % [PAYLOAD_PREFIX, wing]})
	wings.append({"label": LAUNCH_ALL.to_upper(), "sub": "every wing", "payload": "%slaunch:%s" % [PAYLOAD_PREFIX, LAUNCH_ALL]})
	var out: Array[Dictionary] = [
		{"label": "LAUNCH WING", "sub": "", "page": {"title": "LAUNCH WING", "entries": wings}},
		{"label": "RECALL", "sub": home if not home.is_empty() else "all fighters", "payload": PAYLOAD_PREFIX + "recall"},
		{"label": "DEFENSE GRID", "sub": "turn off" if grid_on else "turn on", "payload": PAYLOAD_PREFIX + "grid"},
		{"label": "FIRE SUPPORT", "sub": "end" if covering else "cover me", "payload": PAYLOAD_PREFIX + "support"},
		{"label": "SHELTER", "sub": "release civilians" if sheltering else "civilians", "payload": PAYLOAD_PREFIX + "shelter"},
		{"label": "SITREP", "sub": "", "payload": PAYLOAD_PREFIX + "sitrep"},
	]
	if not called.is_empty():
		out.insert(4, {"label": "FIGHTER SUPPORT", "sub": "pick a wing", "page": {"title": "FIGHTER SUPPORT", "entries": called}})
	return out


## Whether `payload` (a comms entry's) is a station command.
static func is_payload(payload: Variant) -> bool:
	return payload is String and (payload as String).begins_with(PAYLOAD_PREFIX)


func _ready() -> void:
	name = "StationCommands"
	fighters.services = services
	fighters.commands = self
	add_child(fighters)
	_load_data()
	_setup_comms()
	_register_console()
	if services != null and services.launches != null:
		services.launches.lane_blocked.connect(func(wing: String) -> void: _say(&"station_call", SPEAKER, _text("launch_hold", {"WING": wing.capitalize()})))


func _physics_process(delta: float) -> void:
	super(delta)
	if station() != _watched:
		_watch(station())
	# Covering fire follows the player's ship (a respawn is a new body); it ends with the pilot.
	if support_on and _grid() != null:
		var ship: Ship = services.ship if services.player_alive else null
		var body: int = ship.get_instance_id() if ship != null else 0
		if body != _grid().cover_body():
			_grid().set_cover(ship, cover_radius_m if ship != null else 0.0)


# Control calls out what `s` loses from now on.
func _watch(s: Station) -> void:
	_watched = s
	_attack_called = false
	if s == null:
		return
	s.section_damaged.connect(func(_index: int, _name: String, _health: float) -> void: _call_attack())
	s.section_lost.connect(func(_index: int, section: String) -> void: _call_out(&"section_lost", {"SECTION": section}))
	if s.grid != null:
		s.grid.mount_knocked_out.connect(func(mount: String) -> void: _call_out(&"mount_lost", {"MOUNT": mount.to_upper()}))
		if s.grid.alert != null:
			s.grid.alert.all_clear.connect(func() -> void: _attack_called = false)


func _call_attack() -> void:
	if not _attack_called and FreeFlightEvents.station_attacked(services):
		_attack_called = _call_out(&"under_attack")


# Control's line `key`, unasked; false when it keeps quiet: no hostile near (a stray shot), or a mission runs.
func _call_out(key: StringName, fill: Dictionary = {}) -> bool:
	var grid: StationGrid = _grid()
	if grid == null or grid.alert == null or not grid.alert.alerted or (services.mission != null and services.mission.api != null):
		return false
	_say(&"station_call", SPEAKER, _text(String(key), fill))
	return true


func station() -> Station:
	var s: Station = services.far_props.station if services != null and services.far_props != null else null
	return s if s != null and is_instance_valid(s) and s.targetable != null else null


## Whether the player has the station selected and it is an ally: the comms menu then shows `page`.
func targeted() -> bool:
	if services == null or services.ship == null or not services.ship.targeting.system.has_selection() or not is_ally():
		return false
	return services.ship.targeting.system.selected_id() == station().targetable.get_instance_id()


## Whether the player may call the station without selecting it: in free flight, while it is an ally and has power.
func on_call() -> bool:
	return services != null and services.encounter_director != null and is_ally() and station().has_power()


## Whether there is a station and the player is no enemy of it.
func is_ally() -> bool:
	return station() != null and services.combatant != null \
			and Factions.relation(services.combatant.faction, station().targetable.faction) == Factions.Relation.FRIENDLY


## The station's wing the player leads, "" for none.
func own_wing() -> String:
	var led: Wing = services.wings.player_wing() if services.wings != null else null
	var own: String = led.name.to_lower() if led != null and led.leader == services.combatant else ""
	return own if LaunchDirector.WINGS.has(own) else ""


## The comms entry that launches a wing for the player, {} for none: some of the one he leads, else the first still aboard.
func launch_entry() -> Dictionary:
	if services.launches == null or not on_call():
		return {}
	var own: String = own_wing()
	if not own.is_empty():
		var left: int = services.launches.wings.left(own)
		return number_entry(own, left) if left > 0 else {}
	for least: int in [LaunchDirector.WING_SIZE, 1]:  # a whole wing before one that is partly out
		for wing: String in LaunchDirector.WINGS:
			if services.launches.wings.left(wing) >= least:
				return {"label": "LAUNCH %s" % wing.to_upper(), "sub": "", "payload": "%slaunch:%s" % [PAYLOAD_PREFIX, wing]}
	return {}


## The comms entry that asks how many of `wing`, the player's own, to launch: a ring of numbers, those above the `left` in the bay dimmed.
static func number_entry(wing: String, left: int) -> Dictionary:
	var entries: Array[Dictionary] = []
	for n: int in NUMBERS:
		entries.append({"label": str(n), "sub": "", "payload": "%slaunch:%s:%d" % [PAYLOAD_PREFIX, wing, n], "empty": n > left, "off": n > left})
	entries.append({"label": LAUNCH_ALL.to_upper(), "sub": "%d left" % left, "payload": "%slaunch:%s:%d" % [PAYLOAD_PREFIX, wing, maxi(left, 1)], "empty": left == 0, "off": left == 0})
	return {"label": "LAUNCH %s" % wing.to_upper(), "sub": "how many", "page": {"title": "LAUNCH %s" % wing.to_upper(), "entries": entries}}


## The station commands page as things stand.
func current_page() -> Array[Dictionary]:
	var grid: StationGrid = _grid()
	var own: String = own_wing() if services.launches != null else ""
	var standing: Array[Dictionary] = wing_states()
	var out: Array[Dictionary] = page(grid == null or grid.is_on(), support_on, services.traffic != null and services.traffic.sheltering, own,
			services.launches.wings.left(own) if not own.is_empty() else 0, standing,
			fighters.entries(own, standing) if services.launches != null else ([] as Array[Dictionary]))
	var repairs: Dictionary = services.repairs.entry() if services.repairs != null else {}
	if not repairs.is_empty():
		out.append(repairs)
	return out


## Control's line `key` on its own (`StationRepairs`).
func tell(key: StringName, fill: Dictionary = {}) -> void:
	_say(&"station_call", SPEAKER, _text(String(key), fill))


## How each of the station's wings stands (`LaunchWings.state`).
func wing_states() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if services.launches != null and station() != null:
		out.assign(Array(LaunchDirector.WINGS).map(services.launches.wings.state))
	return fighters.marked(out)


## The wings that launch, come home, or fly with the player on their word.
func called_wings() -> Array[Dictionary]:
	if not _ordered:
		return []
	var busy: Array[Dictionary] = wing_states().filter(func(w: Dictionary) -> bool:
		return int(w["launching"]) > 0 or (w["recalled"] as Vector2i).y > 0 or fighters.shows(w["callsign"]))
	_ordered = not busy.is_empty()
	return busy


## Carries out a comms entry's payload (`station:command[:arg[:count]]`). Returns `{ok, lines}`.
func run_payload(payload: String) -> Dictionary:
	var parts: PackedStringArray = payload.trim_prefix(PAYLOAD_PREFIX).split(":")
	return run(StringName(parts[0]), parts[1] if parts.size() > 1 else "", PackedStringArray(), int(parts[2]) if parts.size() > 2 else 0)


## Carries out `command` (`COMMANDS`) with `arg` (a wing or `all` for launch; `on`/`off` for the toggles, else it flips) and has
## Control answer. Returns `{ok, lines}`: what Control said. `names`: the callsigns a wing that was sent home launches again with
## (`WingChange`), none for a whole new wing. `count`: how many of the player's own wing launch, 0 for all that are left.
func run(command: StringName, arg: String = "", names: PackedStringArray = PackedStringArray(), count: int = 0) -> Dictionary:
	if station() == null:
		return {"ok": false, "lines": PackedStringArray(["no station in this scenario"])}
	var said := PackedStringArray()
	var ok: bool = true
	match command:
		&"launch" when services.own_ship != null and services.own_ship.launches.refuses_station(arg.to_lower()):
			return {"ok": false, "lines": PackedStringArray(["the player is jumping: no launch"])}
		&"launch":
			var before: int = services.launches.launches.size() if services.launches != null else 0
			ok = _launch(arg.to_lower(), said, names) if own_wing().is_empty() or arg.to_lower() != own_wing() else _launch_own(said, names, count)
			for launch: Dictionary in services.launches.launches.slice(before) if ok else ([] as Array[Dictionary]):
				launch["ordered"] = true  # the player's, whoever leads it
		&"recall":
			fighters.send_all_home()
			var n: int = services.docking.recall_all() if services.docking != null else 0
			ok = n > 0
			said.append(_text("recall" if ok else "recall_none"))
		&"grid":
			var grid: StationGrid = _grid()
			ok = grid != null
			if ok:
				var on: bool = _flip(arg, grid.is_on())
				grid.set_on(on)
				said.append(_text("grid_on" if on else "grid_off"))
		&"support":
			ok = _support(_flip(arg, support_on), said)
		&"fighters":
			var answer: Dictionary = fighters.ask(arg.to_lower())
			ok = answer["ok"]
			said.append(_none_ready(arg.to_lower()) if answer["line"] == "none_ready" else _text(answer["line"], {"WING": arg.capitalize()}))
		&"shelter":
			ok = services.traffic != null
			if ok:
				var on: bool = _flip(arg, services.traffic.sheltering)
				services.traffic.set_shelter(on)
				said.append(_text("shelter_on" if on else "shelter_off"))
		&"sitrep":
			_sitrep(said)
		&"repairs":
			var answer: StringName = services.repairs.ask()
			ok = StationRepairs.YES.has(answer)
			said.append(_text(String(answer)))
		_:
			return {"ok": false, "lines": PackedStringArray(["no station command '%s' (%s)" % [command, ", ".join(COMMANDS)]])}
	_ordered = _ordered or (ok and command in [&"launch", &"recall", &"fighters"])
	for text: String in said:
		_say(&"station_cmd", SPEAKER, text)
	given += 1
	return {"ok": ok, "lines": said}


# Launch those of one wing, or of every wing, that are ready; Control says which went or why not.
func _launch(wing: String, said: PackedStringArray, names: PackedStringArray) -> bool:
	var launches: LaunchDirector = services.launches
	if launches == null:
		said.append(_text("launch_refused", {"WING": wing.capitalize()}))
		return false
	if wing == LAUNCH_ALL:
		var went := PackedStringArray()
		for w: String in LaunchDirector.WINGS:
			if launches.wings.left(w) > 0 and launches.launch_wing(w).is_empty():
				went.append(w.capitalize())
		if went.is_empty():
			said.append(_text("launch_none"))
			return false
		said.append(_text("launch_all", {"WINGS": ", ".join(went) + (" Wings" if went.size() > 1 else " Wing")}))
		return true
	if not LaunchDirector.WINGS.has(wing):
		said.append(_text("launch_refused", {"WING": wing.capitalize()}))
		return false
	if launches.is_launching(wing):
		said.append(_text("launch_bay", {"WING": wing.capitalize()}))
		return false
	var left: int = launches.wings.left(wing)
	if left <= 0:
		said.append(_none_ready(wing))
		return false
	if not launches.launch_wing(wing, names.size() if not names.is_empty() else LaunchDirector.WING_SIZE, [], false, names).is_empty():
		said.append(_text("launch_refused", {"WING": wing.capitalize()}))
		return false
	said.append(_text("launch" if left >= LaunchDirector.WING_SIZE or not names.is_empty() else "launch_rest", {"WING": wing.capitalize()}))
	return true


## The player jumps: those of `wings` that have not left their bays stay aboard.
func cancel_launch(wings: Array) -> void:
	var names := PackedStringArray(wings.map(func(w: String) -> String: return w.capitalize()))
	_say(&"station_cmd", SPEAKER, _text("launch_jump", {"WINGS": ", ".join(names) + (" Wings" if names.size() > 1 else " Wing")}))


## Control says `key` of `wings`, unasked.
func report(key: String, wings: Array[String]) -> void:
	var names := PackedStringArray(wings.map(func(w: String) -> String: return w.capitalize()))
	_say(&"station_call", SPEAKER, _text(key, {"WINGS": ", ".join(names) + (" Wings" if names.size() > 1 else " Wing")}))


# Why nobody of `wing` can launch now: they are all out, or the ones that came home are not aboard and armed yet.
func _none_ready(wing: String) -> String:
	var where: Dictionary[String, int] = services.launches.wings.tally(wing)
	return _text("launch_soon" if where["docking"] + where["arming"] > 0 else "launch_flying", {"WING": wing.capitalize()})


# Launch `count` of the wing the player leads (0: all that are left), or those called `names`; they form up on the player. Control says who
# goes, or why nobody does.
func _launch_own(said: PackedStringArray, names: PackedStringArray, count: int) -> bool:
	var launches: LaunchDirector = services.launches
	var led: Wing = services.wings.player_wing()
	var wing: String = own_wing()
	var word: Dictionary = {"WING": wing.capitalize()}
	if launches.is_launching(wing):
		said.append(_text("launch_bay", word))
		return false
	var left: int = launches.wings.left(wing)
	if left <= 0:
		said.append(_none_ready(wing))
		return false
	var whole: bool = not led.members().any(WingDirector.is_in_play)
	var asked: int = names.size() if not names.is_empty() else (count if count > 0 else left)
	if whole:
		led.order = AiContext.Order.FORM_ON_ME
	if not launches.launch_wing(wing, mini(asked, left), [], false, names).is_empty():
		said.append(_text("launch_refused", word))
		return false
	var numbers: Array[int] = []
	for callsign: String in (launches.launches[-1]["ships"] as Dictionary):
		numbers.append(int(Livery.parse_name(callsign)[1]))
	numbers.sort()
	if asked > left:
		said.append(_text("launch_fewer", word))
	elif asked == left or not names.is_empty():
		said.append(_text("launch" if whole else "launch_rest_own", word))
	else:
		said.append(_text("launch_some", {"SHIPS": "%s %s" % [wing.capitalize(), _listed(numbers)]}))
	return true


# "2", "2 and 3", "2, 3, and 5", and "2 through 6" for more than three in a row.
static func _listed(numbers: Array[int]) -> String:
	var words: Array = numbers.map(func(n: int) -> String: return str(n))
	if numbers.size() > 3 and numbers[-1] - numbers[0] == numbers.size() - 1:
		return "%s through %s" % [words[0], words[-1]]
	if words.size() < 3:
		return " and ".join(words)
	return "%s, and %s" % [", ".join(words.slice(0, -1)), words[-1]]


func _support(on: bool, said: PackedStringArray) -> bool:
	var grid: StationGrid = _grid()
	if grid == null:
		return false
	if on and not grid.is_on():
		said.append(_text("support_grid_off"))
		return false
	support_on = on
	grid.set_cover(services.ship if on and services.player_alive else null, cover_radius_m if on else 0.0)
	said.append(_text("support_on" if on else "support_off"))
	return true


func _sitrep(said: PackedStringArray) -> void:
	var s: Station = station()
	var hurt := PackedStringArray()
	if s.sections != null:
		for i: int in s.sections.count():
			if not s.sections.is_whole(i):
				hurt.append("%s %d%%" % [str(s.sections.sections[i].get("name", "?")), roundi(s.sections.fraction(i) * 100.0)])
	said.append(_text("sitrep_sections", {"SECTIONS": ", ".join(hurt) if not hurt.is_empty() else "all sections intact"}))
	if services.launches != null:
		var wings := PackedStringArray()
		for w: String in LaunchDirector.WINGS:
			wings.append(wing_report(w, services.launches.wings.tally(w)))
		for i: int in range(0, wings.size(), WINGS_A_LINE):
			said.append(" ".join(wings.slice(i, i + WINGS_A_LINE)))
	said.append(_text("sitrep_raiders", {"RAIDERS": raiders_near(), "KM": roundi(raider_scan_km)}))
	var grid: StationGrid = _grid()
	var state: String = "offline"
	if grid != null and grid.is_on() and not grid.is_up():
		state = "online, standing by"  # stowed until a hostile comes near (Q172)
	elif grid != null and grid.is_on():
		state = "online, " + ("weapons free" if not grid.free_sides().is_empty() else "holding fire")
		if grid.health != null and grid.health.out_count() > 0:
			state += ", %d mounts out" % grid.health.out_count()
		if support_on:
			state += ", covering you"
	said.append(_text("sitrep_grid", {"GRID": state}))


## What the sitrep says of `wing` (`LaunchWings.tally`): "Alpha: 3 out, 9 ready.", with those docking or being armed when there are any.
static func wing_report(wing: String, where: Dictionary[String, int]) -> String:
	var parts := PackedStringArray()
	for state: String in where:
		if where[state] > 0 or state == "out" or state == "ready":
			parts.append("%d %s" % [where[state], state])
	return "%s: %s." % [wing.capitalize(), ", ".join(parts)]


## Hostile ships within `raider_scan_km` of the station, as the station's alert counts them (`StationAlert.hostiles_within`).
func raiders_near() -> int:
	var grid: StationGrid = _grid()
	return grid.alert.hostiles_within(raider_scan_km * 1000.0) if grid != null and grid.alert != null else 0


## Whether the station's defense grid is on (it stands down until the alert all the same).
func grid_on() -> bool:
	return _grid() != null and _grid().is_on()


## Switches the station's defense grid without a word from Control (a mission's script). Whether there is one.
func set_grid(on: bool) -> bool:
	if _grid() == null:
		return false
	_grid().set_on(on)
	return true


func _grid() -> StationGrid:
	var s: Station = station()
	return s.grid if s != null and s.grid != null and is_instance_valid(s.grid) else null


func _load_data() -> void:
	var data: Dictionary = _read_data(DATA_PATH, "StationCommands")
	cover_radius_m = float(data.get("cover_radius_m", cover_radius_m))
	raider_scan_km = float(data.get("raider_scan_km", raider_scan_km))
	lines = data.get("lines", {})
	fighters.load_data(data.get("fighters", {}))


# --- console -----------------------------------------------------------------------------------------------------


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"targeted": {"get": func() -> bool: return targeted(), "doc": "Babylon 5 is the selected target: the comms menu shows its commands"},
		&"support": {"get": func() -> bool: return support_on, "doc": "Covering fire round the player is on"},
		&"fighters": {"get": func() -> String: return ", ".join(fighters.wings_with()) if not fighters.wings_with().is_empty() else "none", "doc": "The wings that fly with the player"},
		&"cover_radius_m": {"get": func() -> float: return cover_radius_m, "unit": "m", "doc": "How near the player covering fire reaches"},
		&"given": {"get": func() -> int: return given, "doc": "Station commands carried out"},
		&"last_line": {"get": func() -> String: return last_line if not last_line.is_empty() else "none", "doc": "Control's last answer"},
		&"raiders_near": {"get": func() -> int: return raiders_near(), "doc": "Hostile ships within the sitrep's reach of the station"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"stationcmd",
			"Babylon 5's commands (M8-T34), as the comms menu gives them with the station targeted: launch <alpha|beta|delta|zeta|all> [how many of your own wing], "
			+ "recall, grid [on|off], support [on|off], fighters <beta|delta|zeta> (again: send it home), shelter [on|off], sitrep, repairs (the capital you fly comes alongside for repairs, or calls them off) (a toggle without on/off flips)",
			[ConsoleArg.enum_required(&"command", COMMANDS), ConsoleArg.string_optional(&"arg", ""),
			ConsoleArg.int_optional(&"count", 0, 0.0, LaunchDirector.WING_SIZE)]), _cmd, self)


func _cmd(args: Dictionary) -> ConsoleResult:
	var command := StringName(args[&"command"])
	var arg: String = String(args[&"arg"]).strip_edges()
	if command == &"launch" and arg.is_empty():
		return ConsoleResult.failure("stationcmd launch <%s|all>" % "|".join(LaunchDirector.WINGS))
	var result: Dictionary = run(command, arg, PackedStringArray(), int(args[&"count"]))
	var text: String = "; ".join(result["lines"] as PackedStringArray)
	return ConsoleResult.line("CONTROL: " + text) if bool(result["ok"]) else ConsoleResult.failure("CONTROL: " + text)
