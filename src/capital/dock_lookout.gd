class_name DockLookout
extends RefCounted
## What a carrier's dock sees of the big hulls and wrecks round it (`ScsDockRows`, native/src/dock_watch.rs). A launch whose way out is met
## waits, in its queue, or on its bay's floor if it is up there already, until the lane is clear; one past the mouth is its pilot's at
## once. A bay's launches turn out of its lane by several ways in turn: only a lane that none of them leaves clear is blocked, so that a
## carrier in a fight goes on launching past a hull that is merely near. A craft coming home is steered off what it would fly into, and
## while its lane in is met it is not cleared in, or breaks off (`HangarTraffic.break_off`) and asks again.

## What a craft not out yet counts as, m: no fighter or shuttle is bigger.
const CRAFT_RADIUS_M: float = 12.0
## A launch from the pads that waits asks again this much later, s.
const LOOK_S: float = 0.1

## The bays ("" for the pads) whose next launch waits for a clear lane.
var blocked: Dictionary = {}
## Launches that had to wait so far, for tests and the console.
var waited: int = 0

var _dock: CarrierDock = null
var _rows: ScsDockRows = null  # the dock's
var _probe: ScsDockRows = ScsDockRows.new()  # one row, the launch asked about


func _init(dock: CarrierDock, rows: ScsDockRows) -> void:
	_dock = dock
	_rows = rows


## Whether a launch from cradle `index` now, running out along `way` (the carrier's frame; none for a pad) for `run_out_m` once it has flown
## `straight_m`, meets nothing big.
func is_clear(index: int, way: Vector3 = Vector3.ZERO, run_out_m: float = 0.0, straight_m: float = 0.0) -> bool:
	CarrierPads.put_row(_probe, _dock.cradles, 0, CarrierDock.PHASE_LAUNCH, index, Vector3.ZERO)
	if way != Vector3.ZERO:
		_probe.set_run_out(0, way, run_out_m, straight_m)
	var body: RigidBody3D = _dock.carrier()
	return _probe.way_is_clear(0, _host(), body.get_rid(), body.get_instance_id(), CRAFT_RADIUS_M)


## The first launch of the pads' `queue` whose pad has a clear way out, {} when none has.
func next_pad(queue: Array[Dictionary]) -> Dictionary:
	for entry: Dictionary in queue:
		if is_clear(int(entry["cradle"])):
			tell("", false)
			return entry
	tell("", true)
	return {}


## `bay`'s next launch waits for a clear lane (`waits`), or no longer does.
func tell(bay: String, waits: bool) -> void:
	if waits and not blocked.has(bay):
		waited += 1
		blocked[bay] = true
	elif not waits:
		blocked.erase(bay)


## Whether launches wait and every bay that has one waits for a clear lane.
func is_waiting() -> bool:
	return not blocked.is_empty() and _dock.traffic.tickets.all(func(ticket: TrafficTicket) -> bool:
		return ticket.kind != TrafficTicket.OUT or ticket.entries.all(func(entry: Dictionary) -> bool: return blocked.has(str(entry.get("bay", "")))))


## One tick of the craft of `keys`, on their engines on their way home or out: each is steered to the velocity the rows ask of it (`vel`),
## or out of the way of what big thing that would take it into, its nose near that velocity along `noses`. The holds of those coming home
## learn whether their way in is met (`barred`), and the launches under way are looked along.
func fly_home(delta: float, keys: PackedInt64Array, vel: PackedVector3Array, noses: PackedVector3Array, motion: HangarMotion) -> void:
	var body: RigidBody3D = _dock.carrier()
	for i: int in keys.size():
		var entry: Dictionary = _dock.held_entry(keys[i])
		if is_instance_valid(entry.get("ship")):  # before it is read: a freed craft stops the function
			vel[i] = CarrierPads.frame_velocity(entry["ship"], body, vel[i], motion)
	var out: Array = _rows.watch(_host(), body.get_rid(), body.get_instance_id(), keys, vel, delta)
	var ways: PackedVector3Array = out[0]
	var met: PackedInt64Array = out[1]
	var lined: PackedInt64Array = out[2]
	for i: int in keys.size():
		var entry: Dictionary = _dock.held_entry(keys[i])
		if bool(entry.get("flying", false)) and is_instance_valid(entry["ship"]):
			entry["barred"] = met.has(keys[i])
			CarrierPads.steer(entry["ship"], entry["capability"], ways[i], noses[i], motion.lead(), ways[i] != vel[i], lined.has(keys[i]))


## Whether a craft let go at `at` with `velocity` (World) by `from`, a station or a ship, meets no other big hull and no wreck in the next
## `far_s` s.
static func is_open(tree: SceneTree, from: Node, at: Vector3, velocity: Vector3, far_s: float) -> bool:
	return ScsDockRows.way_is_open(NativeBrains.host(tree) as ScsBrains, from.get_instance_id(), at, velocity, far_s, CRAFT_RADIUS_M)


func _host() -> ScsBrains:
	return NativeBrains.host(_dock.get_tree()) as ScsBrains
