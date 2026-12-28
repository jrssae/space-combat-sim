class_name FreighterCargo
extends Node3D
## A Saturn's cargo (its pods, or a tanker's tanks) carried between it and the station's cargo bay by the station's cargo pods
## (M7-T34; maintenance bots in M7-T30; T10's `FreighterPods` flew the pods in by themselves). The Saturn's hull is one mesh, so while its cargo is off its hull is
## hidden and its break-up chunks stand in: the parts that are not cargo ride the ship, and each pod is a node of its own, on the
## ship while it sits on the hull and in the station's frame while the cargo pods carry it (`CargoFerryJob`). Unloading leaves the
## Saturn without its pods (`restore` when it goes back to its pool); loading puts the hull back once the last pod is on.
## The job is `finished` as its last block is on the hull or in the bay (M10-T101): the crew still out fly home on their own.
## Only the blocks named are carried (the rest stay as they are: a partly loaded ship, Q131), and an `abort` keeps the blocks
## already carried while a block in a pod's grip goes back where it came from (`returned` once all are back; nothing finishes).
## A hull with removable pods (`CargoPods`, the Bokmai) keeps its hull drawn: its pods are the blocks, each sliding off its spindle
## before the cargo pods take it (M10-T97, Q131), and its look and mass follow `CargoPods.set_count` when the work is done.
##
## Ambient: the pods have no body, target or row, and the freighter's mass and hit volumes follow the blocks on it, one by one
## (`CargoHull`, `CargoPods`). A few nodes for a few minutes, so this is GDScript (`CLAUDE.md`'s split). Runs after the cargo pods each tick, so a block and its pods move together.

const NODE_NAME: String = "FreighterCargo"
## After the cargo pods' fleet in the physics tick.
const PRIORITY: int = 50
## After an abort, a ship this far off the hold point has its blocks on their way back put on at once, m.
const LEFT_HOLD_M: float = 10.0

signal pod_done(pod_name: String)
signal finished
signal returned

var ship: Ship = null
var job: CargoFerryJob = null
var loading: bool = false
## The crew's craft in the station's cargo pod fleet while the job runs.
var crew_pods: Array[CargoPodCraft] = []
var fleet: CargoPodFleet = null
var restored: bool = false
## Aborted: the blocks in a grip go back, then the job is over without finishing.
var aborted: bool = false
## The cargo blocks on the ship as the job began (by name).
var on_at_start := PackedStringArray()

var _riding: Array[MeshInstance3D] = []
# name -> {node, offset}
var _pods: Dictionary = {}
var _frame: Node3D = null
# The job's end is told once; an unload stays on the hull's node until the traffic lets the freighter go.
var _told_finished: bool = false
# The station whose frame the plan is in.
var _station: Station = null


## Whether a break-up chunk is cargo the cargo pods carry.
static func is_cargo(chunk_name: String) -> bool:
	return chunk_name.begins_with("pod") or chunk_name.begins_with("tank")


## The freighter's break-up chunks as boxes in its own frame, `{name, box, mesh, offset}` (only those with a mesh), then any
## removable pods, each with the way it slides off its spindle and how far (`slide`, `slide_m`).
static func chunk_boxes(freighter: Ship) -> Array[Dictionary]:
	return chunk_boxes_of(freighter.spec.asset_id, freighter.get_hardpoints())


## The same for the hull `asset_id` (its hardpoints read from its asset when not given).
static func chunk_boxes_of(asset_id: String, hardpoints: Hardpoints = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dir: String = ShipSpec.ASSET_ROOT.path_join(asset_id)
	if hardpoints == null:
		hardpoints = Hardpoints.load_file(dir.path_join("hardpoints.json"))
	if hardpoints == null:
		return out
	for entry: Dictionary in hardpoints.chunks:
		var mesh: Mesh = MeshAssets.chunk_mesh(dir, String(entry.get("mesh", ""))) if entry.has("mesh") else null
		if mesh == null:
			continue
		var offset: Vector3 = entry.get("offset", Vector3.ZERO)
		var box: AABB = mesh.get_aabb()
		out.append({"name": String(entry.get("name", "")), "box": AABB(box.position + offset, box.size), "mesh": mesh, "offset": offset})
	out.append_array(_pod_boxes(asset_id, dir, hardpoints))
	return out


# A hull's removable pods as cargo blocks, innermost first: each mount's pod model where it sits (mounts are upright, so the offset
# places it) and how it comes off its spindle.
static func _pod_boxes(asset_id: String, dir: String, hardpoints: Hardpoints) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if hardpoints.cargo_pods.is_empty():
		return out
	var file: String = String((MeshAssets.read_manifest(asset_id).get("pod", {}).get("mesh", {}) as Dictionary).get("file", ""))
	var mesh: Mesh = MeshAssets.chunk_mesh(dir, file) if not file.is_empty() else null
	if mesh == null:
		return out
	for mount: Dictionary in hardpoints.cargo_pods.slice(0, CargoPods.MAX_PODS):
		var offset: Vector3 = mount["position"]
		var box: AABB = (mount["transform"] as Transform3D) * mesh.get_aabb()
		out.append({"name": String(mount["name"]), "box": box, "mesh": mesh, "offset": offset, "slide": mount["slide"],
				"slide_m": float(mount["slide_m"])})
	return out


## The names of `freighter`'s cargo blocks (its pods or tanks), from its hardpoints; none on a hull that hides guns in them (`GunPods`).
static func cargo_names(freighter: Node) -> PackedStringArray:
	var hardpoints: Hardpoints = (freighter as Ship).get_hardpoints() if freighter is Ship and is_instance_valid(freighter) else null
	return PackedStringArray() if hardpoints == null or hides_guns(hardpoints) else block_names(hardpoints)


## Whether a hull's cargo pods hold turrets: they are no cargo then, and stay on it.
static func hides_guns(hardpoints: Hardpoints) -> bool:
	return hardpoints.turrets.any(func(t: Dictionary) -> bool: return is_cargo(String(t.get("chunk", ""))))


## The names of the pods or tanks a hull is built with, cargo or not.
static func block_names(hardpoints: Hardpoints) -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in hardpoints.chunks:
		var chunk_name: String = String(entry.get("name", ""))
		if is_cargo(chunk_name) and entry.has("mesh"):
			out.append(chunk_name)
	for mount: Dictionary in hardpoints.cargo_pods.slice(0, CargoPods.MAX_PODS):
		out.append(String(mount["name"]))
	return out


## Takes `freighter`'s cargo off its hull for the cargo pods: its pods sit on it (`aboard`, to unload) or are in the bay (to load). Null
## for a hull without cargo chunks.
static func attach(freighter: Ship, aboard: bool) -> FreighterCargo:
	return attach_blocks(freighter, cargo_names(freighter) if aboard else PackedStringArray(), not aboard)


## The same with the blocks named in `on` on the ship and the rest in the bay (M10-T101: a partly loaded ship); `p_loading` says
## which way the pods will carry.
static func attach_blocks(freighter: Ship, on: PackedStringArray, p_loading: bool) -> FreighterCargo:
	var cargo := FreighterCargo.new()
	cargo.name = NODE_NAME
	cargo.ship = freighter
	cargo.loading = p_loading
	cargo.on_at_start = on.duplicate()
	cargo.process_physics_priority = PRIORITY
	var pods: CargoPods = CargoPods.of(freighter)
	for entry: Dictionary in chunk_boxes(freighter):
		if pods != null and not is_cargo(String(entry["name"])):
			continue  # the hull stays drawn: no stand-ins
		var instance := MeshInstance3D.new()
		instance.name = String(entry["name"]).to_pascal_case()
		instance.mesh = entry["mesh"]
		instance.position = entry["offset"]
		instance.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
		cargo.add_child(instance)
		if is_cargo(String(entry["name"])):
			var aboard: bool = on.has(String(entry["name"]))
			instance.visible = aboard
			cargo._pods[String(entry["name"])] = {"node": instance, "offset": entry["offset"], "aboard": aboard, "told": false}
		else:
			cargo._riding.append(instance)
	if cargo._pods.is_empty():
		cargo.free()
		return null
	freighter.add_child(cargo)
	if pods != null:
		pods.set_drawn(false)
	else:
		freighter.hull.visible = false
		CargoHull.set_aboard(freighter, on)
	return cargo


## Shows `ship`'s cargo state on its hull (M10-T101): loaded as built, empty without its cargo blocks, as a freighter that unloaded
## leaves the bay. Any cargo work on it ends.
static func show_state(ship: Ship, loaded: bool) -> void:
	show_blocks(ship, cargo_names(ship) if loaded else PackedStringArray())


## The same block by block (Q131): the hull as built with every block on, else the blocks named in `on` and none of the others.
static func show_blocks(ship: Ship, on: PackedStringArray) -> void:
	for child: Node in ship.get_children():
		if child is FreighterCargo and not (child as FreighterCargo).restored:
			(child as FreighterCargo).restore()
	var pods: CargoPods = CargoPods.of(ship)
	if pods != null:
		pods.set_count(_mounted(pods, on))
		return
	var all: PackedStringArray = cargo_names(ship)
	if all.is_empty():
		return  # no cargo hull, or one whose hardpoints are not read yet: it flies by its spec
	_show_only(ship, all, on)


## Draws a hull whose pods hide guns with those named in `on` alone: the others are shot off.
static func show_gun_pods(ship: Ship, on: PackedStringArray) -> void:
	for child: Node in ship.get_children():
		if child is FreighterCargo and not (child as FreighterCargo).restored:
			(child as FreighterCargo).restore()
	_show_only(ship, block_names(ship.get_hardpoints()), on)


static func _show_only(ship: Ship, all: PackedStringArray, on: PackedStringArray) -> void:
	CargoHull.set_aboard(ship, on)
	for block: String in all:
		if not on.has(block):
			attach_blocks(ship, on, true)
			return


## Sends the station's cargo pods to carry the cargo, the Saturn where it is now (or, `early`, still on its way to the hold point:
## the pods go out now and `berth` plans again from where it stops): the blocks named in `only`, or every block still to go. ""
## or why not (no pods, no plan).
func start(station: Station, early: bool = false, only: PackedStringArray = PackedStringArray()) -> String:
	if station == null or station.cargo_pods == null:
		return "the station has no cargo pods"
	fleet = station.cargo_pods
	_station = station
	if only.is_empty():
		for block: String in _pods.keys():
			if bool(_pods[block]["aboard"]) != loading:
				only.append(block)
	_frame = fleet.frame_parent()
	var boxes: Array[Dictionary] = chunk_boxes(ship)
	var collision: Array[Dictionary] = Hardpoints.load_collision_only(
			ShipSpec.ASSET_ROOT.path_join(ship.spec.asset_id).path_join("hardpoints.json"))
	# The station's own frame: its frame piece is drawn closer than it is while the station is far off.
	var plan: CargoFerryPlan = CargoFerryPlan.for_freighter(station.hardpoints.cargo_bay, boxes, collision,
			null if early else station.to_local(ship.global_position))
	if not plan.valid:
		return plan.error
	job = CargoFerryJob.create(plan, loading, only, fleet.free_capacity(), fleet.next_crew_seed())
	job.gate = station.cargo_doors.gate if station.cargo_doors != null else null
	_told_finished = false
	if early:
		for pod: FerryPod in job.pods:
			pod.berthed = false
	for m: CargoPodMotion in job.crew:
		crew_pods.append(fleet.add_pod(m))
	return ""


## Calls the work off (M10-T101, Q131): the blocks carried stay, a block in a grip goes back where it came from. The blocks on the
## ship once all is settled, by name.
func abort() -> PackedStringArray:
	if job != null and not _told_finished:
		aborted = true
		job.abort()
	return blocks_on()


## The blocks on the ship by name: as the job began, with those carried so far moved (a block going back counts where it came from).
func blocks_on() -> PackedStringArray:
	var out: PackedStringArray = on_at_start.duplicate()
	if job == null:
		return out
	for block: String in job.delivered_names():
		if loading and not out.has(block):
			out.append(block)
		elif not loading and out.has(block):
			out.remove_at(out.find(block))
	return out


## The freighter is at its hold point: the job is planned again from exactly where it stopped, and the pods may move.
func berth(station: Station) -> void:
	if job == null:
		return
	var boxes: Array[Dictionary] = chunk_boxes(ship)
	var collision: Array[Dictionary] = Hardpoints.load_collision_only(
			ShipSpec.ASSET_ROOT.path_join(ship.spec.asset_id).path_join("hardpoints.json"))
	var plan: CargoFerryPlan = CargoFerryPlan.for_freighter(station.hardpoints.cargo_bay, boxes, collision,
			station.to_local(ship.global_position))
	if plan.valid:
		job.replan(plan)
	job.berth()


## Pods carried all the way so far, and in all.
func pods_done() -> int:
	return job.pods_done() if job != null else 0


func pod_count() -> int:
	return _pods.size()


func busy() -> bool:
	return job != null and not _told_finished


## Whether a fight holds the cargo pods' work up (the work's clock waits meanwhile).
func held_up() -> bool:
	return busy() and not aborted and job.held_up()


## Whether raiders hold the station's cargo pods up now (Q134).
func raided() -> bool:
	return busy() and fleet != null and is_instance_valid(fleet) and fleet.raided()


func _physics_process(delta: float) -> void:
	if job == null or restored or _told_finished:
		return
	# The convoy grows as the station's pods come free.
	while fleet != null and is_instance_valid(fleet) and job.crew.size() < job.crafts_wanted() and fleet.free_capacity() > 0:
		crew_pods.append(fleet.add_pod(job.add_craft()))
	if aborted and _left_hold():
		job.ship_left()
	for pod: FerryPod in job.pods:
		_place(pod)
	var all_done: bool = job.update(delta) or job.cargo_done()
	for pod: FerryPod in job.pods:
		var entry: Dictionary = _pods[pod.trip.pod_name]
		if pod.delivered() and not bool(entry["told"]):
			entry["told"] = true
			pod_done.emit(pod.trip.pod_name)
	if all_done and not _told_finished:
		for pod: FerryPod in job.pods:
			_place(pod)
		_told_finished = true
		job.leave_doors()  # the crew still out heed the doors through their fleet
		_remove_crew(true)
		if aborted:
			returned.emit()
		else:
			finished.emit()
		if _all_aboard():
			restore()  # every block is on: the hull is whole again


# After an abort: the ship has moved off the hold point the plan was made at (the pilot flies off, or a freighter leaves).
func _left_hold() -> bool:
	if _station == null or not is_instance_valid(_station) or not is_instance_valid(ship):
		return true
	return _station.to_local(ship.global_position).distance_to(job.plan.hold) > LEFT_HOLD_M


func _all_aboard() -> bool:
	if _pods.is_empty():
		return false
	for entry: Dictionary in _pods.values():
		if not bool(entry["aboard"]):
			return false
	return true


# A pod on the hull rides the ship; one being carried is in the station's frame where the trip puts it.
func _place(pod: FerryPod) -> void:
	var entry: Dictionary = _pods[pod.trip.pod_name]
	var node: MeshInstance3D = entry["node"]
	var aboard: bool = pod.aboard()
	if aboard != bool(entry["aboard"]):
		entry["aboard"] = aboard
		_follow_blocks()
	if aboard:
		if node.get_parent() != self:
			node.reparent(self, false)
			node.transform = Transform3D(Basis.IDENTITY, entry["offset"])
			node.reset_physics_interpolation()
		return
	var fresh: bool = node.get_parent() != _frame
	if fresh:
		node.reparent(_frame, false)
	node.transform = pod.pose()
	if fresh:
		node.reset_physics_interpolation()
	node.visible = not pod.inside_wall()


func _process(_delta: float) -> void:
	if restored:
		return
	# The ship's own LOD switch shows the hull again when it comes back from a far dot: the stand-ins follow it.
	var far: bool = ship.is_far_dot()
	ship.hull.visible = CargoPods.of(ship) != null and not far
	for part: MeshInstance3D in _riding:
		part.visible = not far
	for entry: Dictionary in _pods.values():
		var node: MeshInstance3D = entry["node"]
		if node.get_parent() == self:
			node.visible = bool(entry["aboard"]) and not far


## Puts the hull back and removes the stand-ins, the blocks and the cargo pods still out.
func restore() -> void:
	_remove_crew()
	if job != null:
		job.leave_doors()
	for entry: Dictionary in _pods.values():
		var node: Node = entry["node"]
		if is_instance_valid(node) and node.get_parent() != self:
			node.queue_free()
	if is_instance_valid(ship):
		ship.hull.visible = not ship.is_far_dot()
		var pods: CargoPods = CargoPods.of(ship)
		if pods != null:
			var on := PackedStringArray()
			for block: String in _pods.keys():
				if bool(_pods[block]["aboard"]):
					on.append(block)
			pods.set_count(_mounted(pods, on))
			pods.set_drawn(true)
		else:
			CargoHull.set_aboard(ship, block_names(ship.get_hardpoints()))  # the hull drawn whole weighs what it does full
	restored = true
	queue_free()


# How many of a pod hull's mounts the blocks named fill: first in, last out keeps them the innermost.
static func _mounted(pods: CargoPods, on: PackedStringArray) -> int:
	var n: int = 0
	for mount: String in pods.mount_names():
		if not on.has(mount):
			break
		n += 1
	return n


# The ship is lighter and smaller by every block lifted off it, and has it all back with every one set on it.
func _follow_blocks() -> void:
	var on := PackedStringArray()
	for block: String in _pods:
		if bool(_pods[block]["aboard"]):
			on.append(block)
	var pods: CargoPods = CargoPods.of(ship)
	if pods == null:
		CargoHull.set_aboard(ship, on)
	elif pods.count != _mounted(pods, on):
		pods.set_count(_mounted(pods, on))


# Takes the crew off the fleet, or (`send_home`, the job done) lets those still out fly home first.
func _remove_crew(send_home: bool = false) -> void:
	if fleet != null and is_instance_valid(fleet):
		for craft: CargoPodCraft in crew_pods:
			if not is_instance_valid(craft):
				continue
			if send_home and craft.motion.phase != CargoPodMotion.Phase.HIDDEN and not craft.motion.idle:
				craft.motion.retire = true
			else:
				fleet.remove_pod(craft)
	crew_pods.clear()
