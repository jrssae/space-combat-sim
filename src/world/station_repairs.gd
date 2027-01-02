class_name StationRepairs
extends Node
## Babylon 5 repairs a capital ship alongside, the big ships' way of what the docking bay does for small ones. Main's child; asked for
## in the comms menu (`StationCommands`), and Control says each turn of it. An allied capital near the station is repaired the same way,
## asked for in her own menu (`CapitalOrders`): she comes and holds still by herself (`RepairHelm`). One ship at a time.
##
## - **The way there:** a marked place beside the docking bay (`RepairBerth`), selected as the pilot's target, with the distance at the
##   top of the HUD. The pilot has the helm, or near the place hands it to an
##   autopilot (`RepairAutopilot`). To a ship with no engine left the crews come where she lies.
## - **The work** (`CapitalRepair`) begins once the ship lies still there: tenders and bots (`RepairCrew`) fly out and mend her place by
##   place, and it takes as long as the ship is badly off. The HUD shows its share.
## - **The end:** the ship is whole and full, or an enemy came near or hit her (asked for again once the threat is over), or she left,
##   or it was called off. What was done by then stays.
##
## Console: `stationcmd repairs`, provider `station_repairs`.

enum State { NONE, COMING, WORKING }

const DATA_PATH: String = "res://data/station/repairs.json"
const PROVIDER: StringName = &"station_repairs"
## The answers that are no refusal.
const YES: Array[StringName] = [&"repairs_come", &"repairs_here", &"repairs_off"]
const MARK: String = "REPAIR BERTH"
## The place is marked from this far, m.
const MARK_RANGE_M: float = 60000.0
## Enemies and a free place are looked for this often, s.
const LOOK_S: float = 0.5
## The cargo bay's doors open for the crews once the ship is this near her place, m.
const DOORS_M: float = 1000.0
## A ship with no engine left is repaired where she lies when that is so clear of the station, m.
const CLEAR_M: float = 150.0
## The berths are this near the docking bay's mouth, m.
const NEAR_M: float = 4000.0
## In the last share of the time, and after it, the work goes on at its fastest pace: all of it in so long, s.
const CATCH_UP: float = 0.03
const FASTEST_S: float = 12.0

var services: GameServices = null
var rule: Dictionary = {}
var state: State = State.NONE
## The ship repaired, its work from the moment it lies still, and its place, the station's frame.
var ship: CapitalShip = null
var work: CapitalRepair = null
var berth: Vector3 = Vector3.ZERO
var mark: NavPoint = null
## Who steers her, null for the ship the player flies.
var helm: RepairHelm = null
## Brings the player's ship in when the pilot asks for it, and holds her there.
var autopilot: RepairAutopilot = null
## Who works on her, and those of earlier repairs still on their way home.
var crew: RepairCrew = null
var leaving: Array[RepairCrew] = []
## How the last one ended: a key of Control's lines.
var ended: StringName = &""
## Seconds since the crews were sent.
var worked_s: float = 0.0

var _look_in_s: float = 0.0
var _off_s: float = 0.0
var _hit: bool = false


func _ready() -> void:
	name = "StationRepairs"
	rule = JsonFile.load_checked(DATA_PATH)["data"]
	autopilot = RepairAutopilot.new(services, self)
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"state": {"get": func() -> String: return String(State.find_key(state)).to_lower(), "doc": "Babylon 5's repairs alongside: none, coming (the ship is on her way to the place), working"},
		&"ship": {"get": func() -> String: return String(ship.name) if is_instance_valid(ship) else "none", "doc": "The ship repaired"},
		&"progress": {"get": func() -> float: return work.progress() if work != null else 0.0, "doc": "The share of the work done, 0 to 1"},
		&"left_m": {"get": distance_m, "unit": "m", "doc": "How far the ship is from her place"},
		&"worked_s": {"get": func() -> float: return worked_s, "unit": "s", "doc": "Time since the crews were sent"},
		&"crew": {"get": func() -> int: return craft_out().size(), "doc": "Tenders and maintenance bots out for it, those on their way home too"},
		&"welding": {"get": func() -> int: return crew.working() if crew != null else 0, "doc": "How many of them work on the hull now"},
		&"autopilot": {"get": func() -> bool: return autopilot.flies(), "doc": "The autopilot brings the player's ship to the place, or holds her there"},
		&"ended": {"get": func() -> String: return String(ended) if ended != &"" else "none", "doc": "How the last repairs ended: repairs_done, repairs_aborted, repairs_left, repairs_off, repairs_stuck"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func is_on() -> bool:
	return state != State.NONE


## The comms menu's entry for the ship the player flies, {} in any other than a capital.
func entry() -> Dictionary:
	var own: CapitalShip = _flown()
	return {} if own == null or own.is_hulk() else {"label": "REPAIRS", "sub": "call off" if is_for(own) else "alongside", "payload": StationCommands.PAYLOAD_PREFIX + "repairs"}


## The entry on the page of the allied capital `cap`, none when she is not served.
func offers(cap: CapitalShip) -> Array[Dictionary]:
	return [{"label": "REPAIRS", "sub": "call off" if is_for(cap) else "at Babylon 5", "payload": CapitalOrders.PAYLOAD_PREFIX + "repairs"}] if serves(cap) else []


## Whether the allied capital `cap` may be sent alongside (or called off again): damaged, or short of rounds or fighters, and near the station.
func serves(cap: CapitalShip) -> bool:
	if is_for(cap):
		return true
	var s: Station = _station()
	return s != null and cap != _flown() and not cap.is_hulk() and cap.global_position.distance_to(s.global_position) < float(rule["call_km"]) * 1000.0 \
			and CapitalRepair.make(cap).is_needed()


func is_for(cap: CapitalShip) -> bool:
	return is_on() and ship == cap


## The request from the menu or the console, for the ship the player flies: it begins, or calls off what is on. The key of Control's answer.
func ask() -> StringName:
	return ask_for(_flown())


## The request for `asked`, the player's own ship or an allied capital.
func ask_for(asked: CapitalShip) -> StringName:
	if asked != null and is_for(asked):
		_end(&"repairs_off", false)
		return &"repairs_off"
	return _begin(asked)


## The request for the allied capital `cap`: the key of her captain's answer, "" when Control refused it on the air.
func order(cap: CapitalShip) -> String:
	var answer: StringName = ask_for(cap)
	if YES.has(answer):
		return "repairs" if answer == &"repairs_come" else String(answer)
	say(answer, cap)
	return ""


## The line at the top of the HUD, "" for none.
func hud_line() -> String:
	if not is_on() or not is_instance_valid(ship):
		return ""
	var left: float = distance_m()
	var far: String = "%.1f KM" % (left / 1000.0) if left >= 1000.0 else "%d M" % roundi(left)
	if helm != null:
		var called: String = ship.targetable.display_name.to_upper()
		return "%s: REPAIRS %d%%" % [called, floori(work.progress() * 100.0)] if state == State.WORKING else "%s: REPAIR BERTH IN %s" % [called, far]
	if not autopilot.notice.is_empty():
		return autopilot.notice
	if state == State.WORKING:
		if work.progress() > 0.0:
			return "REPAIRS %d%%" % floori(work.progress() * 100.0)
		return "REPAIR CREWS ON THEIR WAY" if autopilot.flies() else "HOLD STILL FOR THE REPAIR CREWS"
	if autopilot.flies():
		return "REPAIR BERTH: %s" % far
	if left > float(rule["autopilot_m"]):
		return "REPAIR BERTH: %s, AUTOPILOT FROM %d KM" % [far, roundi(float(rule["autopilot_m"]) / 1000.0)]
	return "ALONGSIDE: STOP HERE" if left <= float(rule["arrive_m"]) else "REPAIR BERTH: %s, STOP THERE" % far


## How far the ship's middle is from her place, m.
func distance_m() -> float:
	var s: Station = _station()
	return ship.global_position.distance_to(s.global_transform * berth) if s != null and is_instance_valid(ship) else 0.0


func _physics_process(delta: float) -> void:
	_go_on(delta)
	autopilot.step(delta)


func _go_on(delta: float) -> void:
	for gone: RepairCrew in leaving.duplicate():
		if _station() == null or gone.is_home():
			gone.clear()
			leaving.erase(gone)
		else:
			gone.step(delta, 0.0)
	if not is_on():
		return
	var why: StringName = _why_over(delta)
	if why != &"":
		_end(why)
		return
	if state == State.COMING:
		if distance_m() <= DOORS_M:
			RepairCrew.open_doors(_station(), self)
		if distance_m() <= float(rule["arrive_m"]) and _speed() <= float(rule["stop_mps"]) and _turn() <= deg_to_rad(float(rule["stop_deg_s"])):
			_arrived()
		return
	worked_s += delta
	crew.step(delta, _pace() * delta)
	if work.work_left() <= 0.0:
		work.finish()
		_end(&"repairs_done")


# How much work a second ends it in time.
func _pace() -> float:
	var most: float = work.work_all() / FASTEST_S
	var left_s: float = due_s() - worked_s
	return minf(work.work_left() / left_s, most) if left_s > CATCH_UP * due_s() else most


## How long the work on this ship takes, s: longer for one that lies so far out that the crews' flight alone takes long.
func due_s() -> float:
	var far_m: float = berth.distance_to(services.docking.lane.plan.mouth) - NEAR_M
	return lerpf(float(rule["least_s"]), float(rule["most_s"]), work.severity) + maxf(far_m, 0.0) / RepairCrew.OPEN_MPS


func _begin(asked: CapitalShip) -> StringName:
	if asked == null or _station() == null or not _station().has_power():
		return &"repairs_refused"
	if is_on():
		return &"repairs_busy"
	if _threat():
		return &"repairs_threat"
	if not CapitalRepair.make(asked).is_needed():
		return &"repairs_whole"
	var adrift: bool = is_adrift(asked)
	if adrift and not _crews_reach(asked):
		return &"repairs_stuck"
	var at: Variant = _place_of(asked) if adrift else _free_place(asked)
	if at == null:
		return &"repairs_taken"
	ship = asked
	berth = at
	state = State.COMING
	ended = &""
	worked_s = 0.0
	_off_s = 0.0
	_hit = false
	ship.damageable.damaged.connect(_on_hit)
	mark = NavPoint.make(MARK, null, MARK_RANGE_M)
	mark.class_text = "Your place alongside"
	mark.position = berth
	_station().add_child(mark)
	if ship == _flown():
		services.ship.targeting.select_id(mark.targetable.get_instance_id())
	else:
		helm = RepairHelm.take(ship, services.world, float(rule["cruise_mps"]))
	return &"repairs_here" if adrift else &"repairs_come"


## Whether `cap` has lost her last engine; a hull that is its own drive has none to lose.
static func is_adrift(cap: CapitalShip) -> bool:
	return not cap.damage.own_drive and cap.damage.live_engines().is_empty()


# Where a ship with no engine left lies, the station's frame: the crews come to her there.
func _place_of(asked: CapitalShip) -> Vector3:
	return _station().global_transform.affine_inverse() * asked.global_position


func _crews_reach(asked: CapitalShip) -> bool:
	var clear_m: float = _station().nearest_hull(asked.global_position).distance_to(asked.global_position) - asked.half_extents().length()
	return _place_of(asked).length() < float(rule["crews_km"]) * 1000.0 and clear_m > CLEAR_M \
			and (asked.linear_velocity - services.world.anchored_velocity()).length() <= float(rule["stop_mps"])


func _arrived() -> void:
	state = State.WORKING
	work = CapitalRepair.make(ship)
	crew = RepairCrew.make(services, _station(), work, services.docking.tuning.boxes)
	_say(&"repairs_begin")


# Why it is over now, &"" while it goes on.
func _why_over(delta: float) -> StringName:
	if not is_instance_valid(ship) or not ship.is_inside_tree() or ship.is_hulk() or ship.damageable.hull.destroyed \
			or helm == null and ship != _flown():
		return &"repairs_gone"
	if _station() == null or not _station().has_power():
		return &"repairs_gone"
	_look_in_s -= delta
	if _look_in_s <= 0.0:
		_look_in_s = LOOK_S
		_hit = _hit or _threat()
	if _hit:
		return &"repairs_aborted"
	if helm != null and not helm.steer(_station().global_transform, berth, delta):
		return &"repairs_off"  # she has another order by now
	if helm != null and state == State.COMING and helm.is_stuck():
		return &"repairs_stuck"
	if state == State.WORKING:
		var off: bool = distance_m() > float(rule["leave_m"]) or _speed() > float(rule["leave_mps"]) or _turn() > deg_to_rad(float(rule["leave_deg_s"]))
		_off_s = _off_s + delta if off else 0.0
		if _off_s >= float(rule["leave_s"]):
			return &"repairs_left"
	return &""


func _end(why: StringName, says: bool = true) -> void:
	autopilot.end()
	state = State.NONE
	ended = why
	if is_instance_valid(ship) and ship.damageable.damaged.is_connected(_on_hit):
		ship.damageable.damaged.disconnect(_on_hit)
	if is_instance_valid(mark):
		mark.queue_free()
	mark = null
	if crew != null:
		if why == &"repairs_gone":
			crew.lose_ship()
		else:
			crew.recall()
		leaving.append(crew)
		crew = null
	if says and why != &"repairs_gone":
		_say(why)
	if helm != null:
		helm.let_go()
		helm = null
	ship = null


# Every craft out now.
func craft_out() -> Array[RepairCraft]:
	var out: Array[RepairCraft] = []
	for each: RepairCrew in leaving + ([crew] as Array[RepairCrew] if crew != null else [] as Array[RepairCrew]):
		out.append_array(each.craft.filter(func(c: RepairCraft) -> bool: return is_instance_valid(c) and c.visible))
	return out


## Control's line `key`, in its words for another's ship when it is about `about` (or the one repaired now) and not the player's own.
func say(key: StringName, about: CapitalShip = null) -> void:
	services.station_commands.tell(StringName(String(key).replace("repairs_", "repairs_ship_")), {"SHIP": about.targetable.display_name})


func _say(key: StringName) -> void:
	if helm != null:
		say(key, ship)
	else:
		services.station_commands.tell(key)


func _on_hit(info: HitInfo, applied: float) -> void:
	_hit = _hit or applied > 0.0 and info.shooter_id != 0 and _is_enemy(info.shooter_id)


func _is_enemy(body_id: int) -> bool:
	var body := instance_from_id(body_id) as Node3D if is_instance_id_valid(body_id) else null
	var marker: Targetable = Targetable.of(body) if body != null else null
	return marker != null and Factions.is_hostile(services.combatant.faction, marker.faction)


func _threat() -> bool:
	var s: Station = _station()
	return s != null and s.grid != null and s.grid.alert != null and s.grid.alert.hostiles_within(float(rule["threat_km"]) * 1000.0) > 0


func _flown() -> CapitalShip:
	return services.own_ship.flown() if services != null and services.own_ship != null and services.player_alive else null


func _station() -> Station:
	return services.station_commands.station() if services != null and services.station_commands != null else null


func _speed() -> float:
	return (ship.linear_velocity - services.world.anchored_velocity()).length()


func _turn() -> float:
	return ship.angular_velocity.length()


# The place for `asked` that no other big ship lies at, and no liner is due at; null with none.
func _free_place(asked: CapitalShip) -> Variant:
	var lane: DockingLane = services.docking.lane
	if not lane.ready_plan().is_empty():
		return null
	var s: Station = _station()
	var others: Array[Array] = []
	for node: Node in get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var other := node as CapitalShip
		if other != null and other != asked and other.is_inside_tree():
			others.append([s.global_transform.affine_inverse() * TierDirector.flying_position(other), other.half_extents().length()])
	var liners: StandoffArea = StandoffArea.station()
	for spot: Vector3 in liners.spots:
		others.append([spot, liners.room_m])
	var sides: Array[float] = [1.0, -1.0]
	if asked != _flown():  # she comes by herself: not across the docking lane
		sides = [1.0 if (_place_of(asked) - lane.plan.mouth).dot(lane.axis().cross(Vector3.UP)) >= 0.0 else -1.0]
	return RepairBerth.free_place(lane.plan.mouth, lane.axis(), asked.half_extents().length(), others, rule["berth"], sides)
