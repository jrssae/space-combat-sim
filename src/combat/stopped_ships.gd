class_name StoppedShips
extends CommsOrders
## What becomes of a civilian ship whose engines raiders have shot out: the one place for that rule. It says so once on the
## comms, by what is true of it (its engines out, or a wreck), and shows as disabled. With raiders near it for `lost_after_s` it counts as lost, in missions as a destroyed ship
## does; with none near for `freed_after_s` before that it is free and its crew gets the drive going again, weaker, which it says too. One
## that a tender mends thanks him and goes on. A ship counted lost has lost its crew: it drifts for good, but it can be mended, and then
## towed to Babylon 5 (`TenderGrapple`), where the station takes in a hull that fits its bay. In free flight it leaves the scene once the
## player is far from it. Near and far ships alike. Main's child; the numbers and lines are data.
##
## Console: provider `stopped`, command `stop_ship`.

## A stopped ship was not freed in time: it counts as lost.
signal ship_lost(body: Node3D)
## A stopped ship calls for help, in the player's hearing.
signal calls_out(marker: Targetable)
## A ship whose crew is lost has been mended; and has been towed to Babylon 5, which `takes_in` it or leaves it lying beside.
signal mended(marker: Targetable)
signal brought_home(marker: Targetable, takes_in: bool)

const PATH: String = "res://data/encounters/stopped_ships.json"
const CHECK_S: float = 0.5
const LOST_META: StringName = &"counts_as_lost"
## On a lost ship that is mended, and while a tender has it in tow.
const MENDED_META: StringName = &"mended_wreck"
const TOWED_META: StringName = &"in_tow"
## A mended one is still there this far from the player, m: he may come back for it.
const MENDED_FAR_M: float = 60000.0

## The data file's numbers.
var rules: Dictionary = {}

var _check_in_s: float = 0.0
var _entries: Dictionary[int, Entry] = {}  # by body id


## A ship that was stopped on this flight.
class Entry extends RefCounted:
	var stopped: bool = false
	var held_s: float = 0.0
	var alone_s: float = 0.0
	var said: bool = false
	var lost: bool = false
	var lost_at_s: float = 0.0
	var towed: bool = false
	var home: bool = false


## Whether civilian ship `body` cannot move: its engines are out, or it is a hulk.
static func cannot_move(body: Node) -> bool:
	if body is Ship:
		return (body as Ship).adrift
	var cap := body as CapitalShip
	return cap != null and cap.civilian and (cap.is_hulk() or cap.damage.engine_share() <= 0.0 or cap.drive.has_no_helm())


## Whether ship `body` counts as lost though it still lies there: raiders held it too long.
static func is_given_up(body: Node) -> bool:
	return body.has_meta(LOST_META)


## Whether a tender can tow ship `body`: she is mended and her crew is lost. One with her crew aboard is theirs to fly.
static func can_be_towed(body: Node) -> bool:
	return body != null and body.has_meta(MENDED_META) and is_given_up(body)


static func set_towed(body: Node, on: bool) -> void:
	if on:
		body.set_meta(TOWED_META, true)
	elif body.has_meta(TOWED_META):
		body.remove_meta(TOWED_META)


## What the pilot reads of ship `body`'s state, "" for one that flies.
static func word_of(body: Node) -> String:
	if body.has_meta(TOWED_META):
		return "IN TOW"
	if can_be_towed(body):
		return "REPAIRED"
	if not cannot_move(body):
		return ""
	return "ADRIFT" if is_given_up(body) else "DISABLED"


func _init() -> void:
	name = "StoppedShips"
	rules = _read_data(PATH, "StoppedShips")


func _ready() -> void:
	_setup_comms()
	services.ships.acquired.connect(func(c: Combatant) -> void:
		_entries.erase(c.ship.get_instance_id())
		_set_crew_lost(c.ship, false))
	DebugConsole.registry.register_provider(&"stopped", ConsoleVars.new({
		&"adrift": {"get": func() -> int: return _count(func(e: Entry) -> bool: return e.stopped),
				"doc": "Civilian ships that cannot move now"},
		&"lost": {"get": func() -> int: return _count(func(e: Entry) -> bool: return e.lost),
				"doc": "Of those in play, the ships that raiders held too long"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"stop_ship",
			"Does to the selected civilian ship what raiders do: shoots out her engines (disable), or that and her crew is lost (lose)",
			[ConsoleArg.enum_optional(&"how", [&"disable", &"lose"] as Array[StringName], &"disable")] as Array[ConsoleArg]), _cmd_stop_ship, self)


func _cmd_stop_ship(args: Dictionary) -> ConsoleResult:
	var marker := instance_from_id(services.ship.targeting.selected_id()) as Targetable
	var body: Node3D = marker.get_parent() as Node3D if marker != null else null
	var cap := body as CapitalShip
	var c: Combatant = services.ships.combatant_of(body) if body is Ship else null
	if (cap == null or not cap.civilian) and (c == null or c.parts == null):
		return ConsoleResult.failure("select a civilian ship first")
	if cap != null:
		for engine: String in cap.damage.engines:
			cap.damage.hit_part("engine:" + engine, cap.damage.engines[engine].max_hp)
	else:
		c.parts.engine_hp = 0.0
		c.parts.tell()
	check(CHECK_S)
	if StringName(args[&"how"]) == &"lose" and _entries.has(body.get_instance_id()):
		_lose(body)
	return ConsoleResult.line("%s: %s" % [marker.display_name, word_of(body)])


## Whether `body` counts as lost, as a destroyed ship does.
func is_lost(body: Node) -> bool:
	return body != null and _entries.has(body.get_instance_id()) and _entries[body.get_instance_id()].lost


func _physics_process(delta: float) -> void:
	super(delta)
	_check_in_s -= delta
	if _check_in_s <= 0.0:
		_check_in_s += CHECK_S
		check(CHECK_S)


## Looks at every civilian ship in play, `elapsed_s` after the last look.
func check(elapsed_s: float) -> void:
	_forget_the_gone()
	var raiders := PackedVector3Array()
	var stopped: Array[Combatant] = []
	for c: Combatant in services.ships.alive():
		if c.faction == Factions.RAIDERS:
			raiders.append(TierDirector.flying_position(c.ship))
		elif c.ship.adrift or is_given_up(c.ship):
			stopped.append(c)
		else:
			_goes_on(c.ship, c.display_name, c.faction)
	var liners: Array[CapitalShip] = []
	var flight: CapitalFlight = CapitalFlight.of(services.world)
	for cap: CapitalShip in (flight.ships() if flight != null else [] as Array[CapitalShip]):
		if not cap.is_inside_tree() or JumpCapability.is_destroyed(cap) or not cap.visible and not cap.has_meta(TierDirector.TIER_META):
			continue
		if cap.faction == Factions.RAIDERS and not cap.is_hulk():
			raiders.append(TierDirector.flying_position(cap))
		elif cannot_move(cap) or is_given_up(cap):
			liners.append(cap)
		else:
			_goes_on(cap, cap.targetable.display_name, cap.faction)
	for c: Combatant in stopped:
		if _held(c.ship, c.display_name, c.faction, raiders, elapsed_s):
			c.parts.mend_engines(rules["engines_back"])
			_call(c.ship, c.display_name, c.faction, "under_way_lines")
		_look_after(c.ship)
	_take_away(stopped)
	for cap: CapitalShip in liners:
		if _held(cap, cap.targetable.display_name, cap.faction, raiders, elapsed_s) and not cap.is_hulk():
			cap.damage.mend_engines(rules["engines_back"])
			_call(cap, cap.targetable.display_name, cap.faction, "under_way_lines")
		_look_after(cap)


# A ship that was stopped and moves, though its crew did not mend it: somebody else did, and she thanks him.
func _goes_on(body: Node3D, ship_name: String, faction: StringName) -> void:
	var entry: Entry = _entries.get(body.get_instance_id())
	if entry != null and entry.stopped:
		entry.stopped = false
		_call(body, ship_name, faction, "mended_lines")


# A lost ship: whether she is mended, and whether her tow has come to its end.
func _look_after(body: Node3D) -> void:
	if not is_given_up(body):
		return
	var cap := body as CapitalShip
	var c: Combatant = services.ships.combatant_of(body) if body is Ship else null
	var whole: bool = EngineMending.all_run(cap) if cap != null else c != null and not c.parts.is_adrift()
	var entry: Entry = _entries[body.get_instance_id()]
	if not whole:
		body.remove_meta(MENDED_META)
		return
	if not body.has_meta(MENDED_META):
		body.set_meta(MENDED_META, true)
		mended.emit(Targetable.of(body))
	entry.towed = entry.towed or body.has_meta(TOWED_META)
	var station: Station = services.docking.station() if services.docking != null else null
	if not entry.towed or station == null or not station.has_power():
		return
	var takes_in: bool = c != null and services.encounter_director != null and DockingBayFit.fits(services.ships.type_of(c))
	if not entry.home:
		var at: Vector3 = body.global_position
		var speed: float = ((body as RigidBody3D).linear_velocity - services.world.rest_velocity()).length()
		if at.distance_to(station.nearest_hull(at)) <= float(rules["home_m"]) and speed <= float(rules["home_mps"]):
			entry.home = true
			brought_home.emit(Targetable.of(body), takes_in)
	elif takes_in and not body.has_meta(TOWED_META):
		_take_in(c, station)


# The station's own people fly her into the bay; if they cannot yet, she waits.
func _take_in(c: Combatant, station: Station) -> void:
	c.home = station.home_id
	c.parts.crew_lost = false
	if services.docking.start_wingman(c, DockVisit.WHY_RECALL).is_empty():
		_entries.erase(c.ship.get_instance_id())
		_set_crew_lost(c.ship, false)
	else:
		c.parts.crew_lost = true


# Raiders have held stopped ship `body` too long.
func _lose(body: Node3D) -> void:
	var entry: Entry = _entries[body.get_instance_id()]
	if not entry.lost:
		entry.lost = true
		entry.lost_at_s = SimClock.now()
		_set_crew_lost(body, true)
		ship_lost.emit(body)


func _set_crew_lost(body: Node3D, on: bool) -> void:
	if on:
		body.set_meta(LOST_META, true)
	else:
		for meta: StringName in [LOST_META, MENDED_META, TOWED_META]:
			body.remove_meta(meta)
	var c: Combatant = services.ships.combatant_of(body) if body is Ship else null
	if body is CapitalShip:
		(body as CapitalShip).drive.set_crew_lost(on, (body as CapitalShip).damage)
	elif c != null and c.parts != null:
		c.parts.crew_lost = on


# In free flight those of `stopped` that count as lost go back to their pools: once the player is far from them, and the oldest of too many as
# soon as he is not beside it.
func _take_away(stopped: Array[Combatant]) -> void:
	if services.encounter_director == null:
		return
	var lying: Array[Combatant] = stopped.filter(func(c: Combatant) -> bool: return is_lost(c.ship))
	lying.sort_custom(func(a: Combatant, b: Combatant) -> bool:
		return _entries[a.ship.get_instance_id()].lost_at_s < _entries[b.ship.get_instance_id()].lost_at_s)
	var too_many: int = lying.filter(func(c: Combatant) -> bool: return not can_be_towed(c.ship)).size() - int(rules["kept_most"])
	for c: Combatant in lying:
		var away: float = TierDirector.flying_position(c.ship).distance_to(services.ship.global_position)
		if can_be_towed(c.ship) and away <= MENDED_FAR_M:
			continue
		if away > float(rules["far_m"]) or too_many > 0 and away > float(rules["aside_m"]):
			too_many -= 1
			c.ship.tier_exempt = false
			c.targetable.broadcast_range_m = 0.0
			services.ships.release(c)
			services.audio.reallocate_engines()


# A capital destroyed or taken away is no ship of this flight any more. A small craft's body stays in the pool, and is new when it
# comes out of it.
func _forget_the_gone() -> void:
	for id: int in _entries.keys():
		var body: Object = instance_from_id(id) if is_instance_id_valid(id) else null
		var cap := body as CapitalShip
		if body == null or (cap != null and (cap.is_queued_for_deletion() or JumpCapability.is_destroyed(cap))):
			_entries.erase(id)
			_forget_speaker(StringName("stopped_%d" % id))


## Who speaks for `body` on the radio.
static func speaker_of(body: Node) -> StringName:
	return StringName("stopped_%d" % body.get_instance_id())


# One look at stopped ship `body`. True once it is free and gets under way.
func _held(body: Node3D, ship_name: String, faction: StringName, raiders: PackedVector3Array, elapsed_s: float) -> bool:
	var id: int = body.get_instance_id()
	var entry: Entry = _entries.get(id)
	if entry == null:
		entry = Entry.new()
		_entries[id] = entry
	if not entry.stopped:
		entry.stopped = true
		entry.held_s = 0.0
		entry.alone_s = 0.0
	var at: Vector3 = TierDirector.flying_position(body)
	if not entry.said:
		entry.said = true
		if _call(body, ship_name, faction, "wreck_lines" if body is CapitalShip and (body as CapitalShip).is_hulk() else "lines"):
			calls_out.emit(Targetable.of(body))
	if entry.lost:
		return false
	var near_sq: float = float(rules["near_m"]) ** 2
	for raider: Vector3 in raiders:
		if raider.distance_squared_to(at) <= near_sq:
			entry.held_s += elapsed_s
			entry.alone_s = 0.0
			if entry.held_s >= float(rules["lost_after_s"]):
				_lose(body)
			return false
	entry.held_s = 0.0
	entry.alone_s += elapsed_s
	entry.stopped = entry.alone_s < float(rules["freed_after_s"])
	return not entry.stopped


# The ship says one of `lines` (their key in the file), when the player is near enough to hear. Whether he is.
func _call(body: Node3D, ship_name: String, faction: StringName, lines: String) -> bool:
	if services.ship == null or not is_instance_valid(services.ship) \
			or services.ship.global_position.distance_to(TierDirector.flying_position(body)) > float(rules["heard_m"]):
		return false
	var said: Array = rules[lines]
	var speaker: StringName = speaker_of(body)
	_ensure_speaker(speaker, ship_name, ship_name.to_upper(), faction)
	_say(&"ship_stopped", speaker, Sentences.fill(str(said[posmod(hash(ship_name), said.size())]), {"NAME": ship_name}))
	return true


func _count(wanted: Callable) -> int:
	return _entries.values().filter(wanted).size()
