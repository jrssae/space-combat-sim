class_name CargoPodFleet
extends Node
## The station's cargo pods (M7-T34; T30's ferry, flown by maintenance bots until then): the craft that carry every freighter's
## cargo between its hull and the cargo bay (`FreighterCargo`, `CargoFerryJob`), and the ambient cargo scene (`pods cargo`, a
## Saturn 3 with pods shuttling, T11). They launch from the cargo bay's back wall and land in it, and hang from the station's frame.
##
## **Fighting near them** stops them (T30's habit): a hit within reach, a hostile ship within reach, or the grid going weapons free
## (every pod, for the quiet), so a pod out goes home and the blocks wait until the quiet has held, then carry on. They keep their
## own log of it (M10-T101, Q131): the crew's log also places every grid shot at its gun, and the two heavy cannons and an
## interceptor battery stand 80 to 110 m from the cargo bay with 6 km of reach, so a fight anywhere off the bow kept the pods in
## and the all clear never came. `pods hide` holds them all in.
##
## **Capacity**: the bay has `CAPACITY` cargo pods; every craft out or in counts (the freighters' convoys and the cargo scene's).
##
## Console: provider and command `pods`.

const PROVIDER: StringName = &"pods"
const ACTIONS: Array[StringName] = [&"info", &"hide", &"show", &"cargo"]
## How often the alarms are asked, s (as the crew's).
const POLL_S: float = 0.25
## Babylon 5's cargo pods (Q131: a convoy of up to 8 for one freighter).
const CAPACITY: int = 8
## Hits and hostile ships this far from the bay can be within an alarm's reach of a pod working a freighter, m.
const HEED_M: float = 3000.0

var pods: Array[CargoPodCraft] = []
## The cargo scene (a Saturn 3 and its shuttling pods), null in a bare fleet.
var cargo: CargoPodScene = null
## The log of fighting the pods heed, in `origin`'s frame (their own, M10-T101).
var alert := BotAlert.new()
## The station (or any node whose frame the alert's points are in).
var origin: Node3D = null
var station: Station = null
## `pods hide`: every pod goes in and stays in until `pods show`.
var held_in: bool = false
## Where the craft's model is read from.
var asset_root: String = ShipSpec.ASSET_ROOT

var _crew: BotFleet = null
var _now_s: float = 0.0
var _poll_s: float = 0.0
var _alarmed := PackedByteArray()
var _frame_parent: Node3D = null
var _made: int = 0
var _free_seen: int = 0
var _hooked: bool = false


## The station's pods, on its frame, heeding its crew's alarms (if it has a crew).
func build(p_station: Station) -> void:
	station = p_station
	build_on(p_station, p_station.frame_piece, p_station.bots)
	cargo = CargoPodScene.new()
	cargo.name = "Cargo"
	cargo.fleet = self
	cargo.station = p_station
	add_child(cargo)


## Pods on `frame_parent` (in `p_origin`'s frame), on `crew`'s clock when there is one. For tests and `build`.
func build_on(p_origin: Node3D, frame_parent: Node3D, crew: BotFleet = null) -> void:
	name = "CargoPods"
	origin = p_origin
	_frame_parent = frame_parent
	_crew = crew


func _ready() -> void:
	_register_console()
	_hook_combat()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _physics_process(delta: float) -> void:
	_now_s += delta
	_poll_s += delta
	if _poll_s >= POLL_S:
		_poll_s = 0.0
		_refresh_alarms()
	var home: Array[CargoPodCraft] = []
	for i: int in pods.size():
		pods[i].advance(delta, held_in or _alarmed[i] != 0)
		if pods[i].motion.retire and pods[i].motion.phase == CargoPodMotion.Phase.HIDDEN:
			home.append(pods[i])
	# A finished job's crew is taken off once it is back inside the wall.
	for craft: CargoPodCraft in home:
		remove_pod(craft)


## Cargo pods the bay could still send out (none below zero).
func free_capacity() -> int:
	return maxi(CAPACITY - pods.size(), 0)


## A shot or hit at `point` (World frame) now: the pods near it go home.
func note_combat_at(point: Vector3) -> void:
	alert.note(origin.to_local(point), now_s())


## Fighting on the station that has no place of its own: every pod goes in.
func note_combat_everywhere() -> void:
	alert.note_everywhere(now_s())


## The alarm log's clock, s (the crew's when the log is the crew's).
func now_s() -> float:
	return _crew.now_s() if _crew != null and is_instance_valid(_crew) else _now_s


## Adds a cargo pod flying `motion` on the frame; the craft.
func add_pod(motion: CargoPodMotion) -> CargoPodCraft:
	var craft := CargoPodCraft.new()
	_made += 1
	craft.setup("CargoPod%d" % _made, motion, asset_root)
	_frame_parent.add_child(craft)
	pods.append(craft)
	_alarmed.resize(pods.size())
	return craft


## Takes one pod away (a freighter's crew when its cargo is done).
func remove_pod(craft: CargoPodCraft) -> void:
	var i: int = pods.find(craft)
	if i < 0:
		return
	pods.remove_at(i)
	_alarmed.remove_at(i)
	if is_instance_valid(craft):
		craft.get_parent().remove_child(craft)
		craft.free()


## Takes every pod away.
func clear() -> void:
	for craft: CargoPodCraft in pods:
		craft.get_parent().remove_child(craft)
		craft.free()
	pods.clear()
	_alarmed.clear()


## The node the pods (and the blocks they carry) hang from: the station's frame.
func frame_parent() -> Node3D:
	return _frame_parent


## Pods inside the cargo bay's wall now.
func hidden_count() -> int:
	var count: int = 0
	for craft: CargoPodCraft in pods:
		count += 0 if craft.motion.is_visible() else 1
	return count


func _refresh_alarms() -> void:
	_watch_grid()
	if not pods.is_empty():
		_watch_station()
	for i: int in pods.size():
		var here: Vector3 = origin.to_local(pods[i].global_position) if pods[i].is_inside_tree() else Vector3.ZERO
		_alarmed[i] = 1 if alert.is_alarmed(here, now_s()) else 0


# Hits near the bay (the hit resolver's) are fighting the pods heed.
func _hook_combat() -> void:
	if _hooked or station == null or station.main == null:
		return
	var resolver := station.main.get_node_or_null(^"Combat/HitResolver") as HitResolver
	if resolver != null:
		resolver.hit_resolved.connect(_on_hit)
		_hooked = true


func _on_hit(info: HitInfo) -> void:
	if station != null and station.cargo_bay != null and info.point.distance_to(station.cargo_bay.global_position) <= HEED_M:
		note_combat_at(info.point)


# The grid's latch going weapons free: every pod, for the quiet (watched with no pod out too, so an old latch alarms no later pod).
func _watch_grid() -> void:
	if station == null or not is_instance_valid(station) or station.grid == null:
		return
	var free: int = station.grid.free_sides().size()
	if free > _free_seen:
		note_combat_everywhere()
	_free_seen = free


# Hostile ships near the bay (each where it is): a threat near is a fight near.
func _watch_station() -> void:
	if station == null or not is_instance_valid(station):
		return
	_hook_combat()
	if station.main == null or station.main.ships == null or station.cargo_bay == null:
		return
	var side: StringName = station.grid.faction if station.grid != null else Factions.EARTH_ALLIANCE
	var bay: Vector3 = station.cargo_bay.global_position
	for c: Combatant in station.main.ships.alive():
		if not is_instance_valid(c.ship) or not c.ship.is_inside_tree() or not Factions.is_hostile(c.faction, side):
			continue
		if c.ship.global_position.distance_to(bay) <= HEED_M:
			note_combat_at(c.ship.global_position)


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"count": {"get": func() -> int: return pods.size(), "type": TYPE_INT, "doc": "Cargo pods out of or in the cargo bay now (each freighter's crew and the cargo scene's)"},
		&"hidden": {"get": hidden_count, "type": TYPE_INT, "doc": "Cargo pods inside the cargo bay's wall"},
		&"held": {"get": func() -> bool: return held_in, "type": TYPE_BOOL, "doc": "pods hide holds them inside until pods show"},
		&"scene": {"get": func() -> String: return "%d pods in the cargo scene%s" % [cargo.own_pods.size() if cargo != null else 0,
				", %s at its hold point" % cargo.freighter.display_name if cargo != null and cargo.freighter != null else ""],
				"doc": "The cargo scene (pods cargo): its pods, and whether the Saturn 3 is at the hold point"},
		&"jobs": {"get": _jobs_text, "doc": "Each pod: what it is doing, and its arms (reach 0..1, jaws 1 open to 0 shut)"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"The station's cargo pods (M7-T34), which carry every freighter's cargo between it and the cargo bay (traffic freighter): info (each pod's phase and arms), hide (every pod goes home and stays), show (they go out again), cargo [n|off|view|bayview] (a Saturn 3 backed in at the cargo bay's hold point and n cargo pods, default 5, shuttling between it and the bay; off removes them; view and bayview put the player where they can be seen)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info"), ConsoleArg.string_optional(&"a")]), _cmd_pods, self)


func _jobs_text() -> String:
	var parts := PackedStringArray()
	for craft: CargoPodCraft in pods:
		var m: CargoPodMotion = craft.motion
		parts.append("%s %s (reach %.2f, jaws %.2f)" % [craft.name, m.phase_name(), m.extend, m.jaw_open])
	return "%d pods (%d inside the wall)%s" % [pods.size(), hidden_count(), (": " + "; ".join(parts)) if not parts.is_empty() else ""]


func _cmd_pods(args: Dictionary) -> ConsoleResult:
	var a: String = str(args[&"a"]) if args[&"a"] != null else ""
	match StringName(args[&"action"]):
		&"hide":
			held_in = true
			return ConsoleResult.line("cargo pods going home")
		&"show":
			held_in = false
			if _crew == null:
				alert.clear()
			return ConsoleResult.line("cargo pods free to go out again")
		&"cargo":
			if cargo == null:
				return ConsoleResult.failure("pods cargo: no station in play")
			return cargo.command(a)
	return ConsoleResult.line(_jobs_text())
