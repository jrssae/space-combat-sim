class_name CargoPodFleet
extends Node
## The station's cargo pods (M7-T34; T30's ferry, flown by maintenance bots until then): the craft that carry every freighter's
## cargo between its hull and the cargo bay (`FreighterCargo`, `CargoFerryJob`), and the ambient cargo scene (`pods cargo`, a
## Saturn 3 with pods shuttling, T11). They launch from the cargo bay's back wall and land in it, and hang from the station's frame.
##
## **Raiders** hold them up (M10-T101, Q134; `CargoRaidWatch`): while a hostile ship has the cargo bay, a pod or a freighter being
## worked within its own weapons' reach, every pod out goes home and the blocks wait; `CargoRaidWatch.RESUME_S` after the last one
## is out of reach or dead, they carry on. The station's guns firing and the grid going weapons free hold nothing by themselves
## (Q131: the heavy cannons beside the bay reach 6 km, so a fight off the bow kept the pods in for good). `pods hide` holds them in.
##
## **Capacity**: the bay has `CAPACITY` cargo pods; every craft out or in counts (the freighters' convoys and the cargo scene's).
##
## **The cargo bay's doors** (the reference station's, `StationCargoDoors`): every pod heeds them each tick (`CargoDoorGate`), its
## job's or not (a convoy's crew flying home after the job, the cargo scene's pods).
##
## Console: provider and command `pods`.

const PROVIDER: StringName = &"pods"
const ACTIONS: Array[StringName] = [&"info", &"hide", &"show", &"cargo"]
## How often the alarms are asked, s (as the crew's).
const POLL_S: float = 0.25
## Babylon 5's cargo pods (Q131: a convoy of up to 8 for one freighter).
const CAPACITY: int = 8

var pods: Array[CargoPodCraft] = []
## The cargo bay's doors, null where the bay has none (or in a bare fleet).
var gate: CargoDoorGate = null
## The cargo scene (a Saturn 3 and its shuttling pods), null in a bare fleet.
var cargo: CargoPodScene = null
## When raiders hold them up (M10-T101, Q134).
var raid := CargoRaidWatch.new()
## The station (or any node whose frame the pods fly in).
var origin: Node3D = null
var station: Station = null
## `pods hide`: every pod goes in and stays in until `pods show`.
var held_in: bool = false
## Where the craft's model is read from.
var asset_root: String = ShipSpec.ASSET_ROOT

var _crew: BotFleet = null
var _now_s: float = 0.0
var _poll_s: float = 0.0
# Raiders hold every pod up now.
var _raided: bool = false
var _frame_parent: Node3D = null
var _made: int = 0
var _visits: int = 0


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


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _physics_process(delta: float) -> void:
	_now_s += delta
	_poll_s += delta
	if _poll_s >= POLL_S:
		_poll_s = 0.0
		_refresh_alarms()
	if gate == null and station != null and station.cargo_doors != null:
		gate = station.cargo_doors.gate
	if gate != null:
		var crafts: Array[CargoPodMotion] = []
		for craft: CargoPodCraft in pods:
			crafts.append(craft.motion)
		gate.report(self, gate.rule_crafts(crafts))
	var home: Array[CargoPodCraft] = []
	for i: int in pods.size():
		pods[i].advance(delta, held_in or _raided)
		if pods[i].motion.retire and pods[i].motion.phase == CargoPodMotion.Phase.HIDDEN:
			home.append(pods[i])
	# A finished job's crew is taken off once it is back inside the wall.
	for craft: CargoPodCraft in home:
		remove_pod(craft)


## Cargo pods the bay could still send out (none below zero).
func free_capacity() -> int:
	return maxi(CAPACITY - pods.size(), 0)


## A raider has the pods' work within its reach now (tests; the fleet's own poll finds them in play): every pod goes in.
func note_raider() -> void:
	raid.note(now_s())
	_raided = true


## The seed of the next freighter's crew (`CargoCrewHand`): the session's and how many came before it, so every visit differs and a
## session played again is the same.
func next_crew_seed() -> int:
	_visits += 1
	var services: GameServices = station.services if station != null else null
	return hash([services.scenario_seed if services != null else 0, "cargo crew", _visits])


## Whether raiders hold the pods up now.
func raided() -> bool:
	return _raided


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
	return craft


## Takes one pod away (a freighter's crew when its cargo is done).
func remove_pod(craft: CargoPodCraft) -> void:
	var i: int = pods.find(craft)
	if i < 0:
		return
	pods.remove_at(i)
	if is_instance_valid(craft):
		craft.get_parent().remove_child(craft)
		craft.free()


## Takes every pod away.
func clear() -> void:
	for craft: CargoPodCraft in pods:
		craft.get_parent().remove_child(craft)
		craft.free()
	pods.clear()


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
	if not pods.is_empty():
		_watch_raiders()
	_raided = raid.held(now_s())


# Hostile fighters and warships with the bay, a pod or a freighter being worked (where its blocks sit) within their weapons' reach.
func _watch_raiders() -> void:
	if station == null or not is_instance_valid(station) or station.services == null or station.services.ships == null:
		return
	var side: StringName = station.grid.faction if station.grid != null else Factions.EARTH_ALLIANCE
	var guarded := PackedVector3Array()
	if station.cargo_bay != null:
		guarded.append(origin.to_local(station.cargo_bay.global_position))
	for craft: CargoPodCraft in pods:
		guarded.append(craft.motion.position)
		if craft.motion.pod != null:
			guarded.append(craft.motion.pod.trip.pose_at(0.0).origin)
	for c: Combatant in station.services.ships.alive():
		if not is_instance_valid(c.ship) or not c.ship.is_inside_tree() or not Factions.is_hostile(c.faction, side) \
				or SimCore.spares(side, c.ship.get_instance_id()):
			continue
		if CargoRaidWatch.threatens(origin.to_local(c.ship.global_position), CargoRaidWatch.reach_of_ship(c), guarded):
			raid.note(now_s())
			return
	for node: Node in get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var warship := node as CapitalShip
		if warship == null or not Factions.is_hostile(warship.faction, side):
			continue
		if CargoRaidWatch.threatens(origin.to_local(warship.global_position), CargoRaidWatch.reach_of_capital(warship), guarded):
			raid.note(now_s())
			return


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"count": {"get": func() -> int: return pods.size(), "type": TYPE_INT,
				"doc": "Cargo pods out of or in the cargo bay now (each freighter's crew and the cargo scene's)"},
		&"hidden": {"get": hidden_count, "type": TYPE_INT, "doc": "Cargo pods inside the cargo bay's wall"},
		&"held": {"get": func() -> bool: return held_in, "type": TYPE_BOOL, "doc": "pods hide holds them inside until pods show"},
		&"scene": {"get": func() -> String: return "%d pods in the cargo scene%s" % [cargo.own_pods.size() if cargo != null else 0,
				", %s at its hold point" % cargo.freighter.display_name if cargo != null and cargo.freighter != null else ""],
				"doc": "The cargo scene (pods cargo): its pods, and whether the Saturn 3 is at the hold point"},
		&"jobs": {"get": _jobs_text, "doc": "Each pod: what it is doing, and its arms (reach 0..1, jaws 1 open to 0 shut)"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"The station's cargo pods (M7-T34), which carry every freighter's cargo between it and the cargo bay (traffic freighter): "
			+ "info (each pod's phase and arms), hide (every pod goes home and stays), show (they go out again), "
			+ "cargo [n|off|view|bayview] (a Saturn 3 backed in at the cargo bay's hold point and n cargo pods, default 5, shuttling "
			+ "between it and the bay; off removes them; view and bayview put the player where they can be seen)",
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
			raid.clear()
			_raided = false
			return ConsoleResult.line("cargo pods free to go out again")
		&"cargo":
			if cargo == null:
				return ConsoleResult.failure("pods cargo: no station in play")
			return cargo.command(a)
	return ConsoleResult.line(_jobs_text())
