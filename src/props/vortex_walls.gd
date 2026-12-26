class_name VortexWalls
extends Node
## A standing jump vortex's wall destroys the ship that flies through it, from inside or outside, the player's as well as a computer
## pilot's, at a gate as at a ship's own point. One per World, awake while a vortex is open.
##
## The core finds the ships (`vortex_walls.rs`: each one's way since the last tick against the wall as it is drawn, so a fast ship cannot
## skip it and a wall that opens or folds over a ship does not count; forming and closing have their own rule, `VortexHazard`). This node
## hands it the walls and lets off who passes properly: a ship in its passage (`VortexTransits`), one the jump's autopilot flies
## (`let_pass`), and a computer pilot still on its way in, whose vortex it is (counted, `let_off`). A docked craft is out of play.

const NODE_NAME: StringName = &"VortexWalls"
const NATIVE_CLASS: StringName = &"ScsVortexWalls"
## Right after the core has read this tick's ships (`SimCore.PRIORITY`).
const PRIORITY: int = SimCore.PRIORITY + 1
## The wall's profile goes over in this many steps from the axis to the rim.
const PROFILE_STEPS: int = 32
## A hull bigger than this (its bounding radius, m) is followed at its bow and stern too; they are listed this often, ticks.
const LONG_M: float = 40.0
const LONG_EVERY: int = 30

## Ships destroyed by a wall, and computer pilots let off on their way in, so far (readouts).
var kills: int = 0
var let_off: int = 0
## The names of the last ships a wall destroyed (readout, tests).
var lost: PackedStringArray = PackedStringArray()

var _native: Object = null
var _passes: Dictionary[int, int] = {}  # body id -> the last physics frame its jump's autopilot flew it
var _profiles: Dictionary[int, Array] = {}  # vortex id -> [shown, depth, opening, its wall's depths]
var _ticks: int = 0


## The walls of the World `node` is in, made on first use and woken (null outside a World).
static func wake(node: Node) -> VortexWalls:
	var at: Node = node
	while at != null and not (at is WorldFrame):
		at = at.get_parent()
	if at == null:
		return null
	var found := at.get_node_or_null(NodePath(NODE_NAME)) as VortexWalls
	if found == null:
		found = VortexWalls.new()
		found.name = NODE_NAME
		at.add_child(found)
	found.set_physics_process(true)
	return found


static func of(world: Node) -> VortexWalls:
	return world.get_node_or_null(NodePath(NODE_NAME)) as VortexWalls if world != null else null


## A jump's autopilot flies `body` this tick: no wall of a vortex stops it (asked again every tick).
static func let_pass(world: Node, body: Node) -> void:
	var walls: VortexWalls = of(world)
	if walls != null and body != null:
		walls._passes[body.get_instance_id()] = Engine.get_physics_frames()


func _ready() -> void:
	process_physics_priority = PRIORITY
	_native = NativeLib.instantiate(NATIVE_CLASS)
	DebugConsole.registry.register_provider(&"vortex_walls", ConsoleVars.new({
		&"kills": {"get": func() -> int: return kills, "doc": "Ships destroyed as they flew through a jump vortex's wall"},
		&"let_off": {"get": func() -> int: return let_off, "doc": "Computer pilots that touched their own vortex's wall on their way in"},
		&"last": {"get": func() -> String: return lost[-1] if not lost.is_empty() else "", "doc": "The last ship a wall destroyed"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _physics_process(delta: float) -> void:
	var standing: Array[JumpVortex] = []
	var active: int = 0
	_native.clear()
	for node: Node in get_tree().get_nodes_in_group(JumpVortex.GROUP):
		var vortex := node as JumpVortex
		if vortex == null or not vortex.is_active() or not vortex.is_inside_tree() or vortex.fit == null:
			continue
		active += 1
		if vortex.stands():
			_add(vortex)
			standing.append(vortex)
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim != null and sim.ensure_synced():
		if _ticks % LONG_EVERY == 0 and not standing.is_empty():
			_list_long(sim)
		_ticks += 1
		var hits: PackedInt64Array = _native.step(sim.core, delta)
		for k: int in range(0, hits.size(), 2):
			_strike(standing[hits[k]], instance_from_id(hits[k + 1]) as RigidBody3D)
	if active == 0:
		_passes.clear()
		_profiles.clear()
		_ticks = 0
		set_physics_process(false)  # asleep until the next vortex opens


func _add(vortex: JumpVortex) -> void:
	var shape: VortexShape = vortex.shape()
	var known: Array = _profiles.get(vortex.get_instance_id(), [])
	if known.is_empty() or known[0] != shape.shown or known[1] != shape.depth_m or known[2] != shape.opening:
		var depths := PackedFloat64Array()
		for k: int in PROFILE_STEPS + 1:
			depths.append(shape.wall_m(minf(shape.shown * k / PROFILE_STEPS, shape.shown - 1e-6)))
		known = [shape.shown, shape.depth_m, shape.opening, depths]
		_profiles[vortex.get_instance_id()] = known
	var world := get_parent() as WorldFrame
	_native.add(vortex.get_instance_id(), vortex.true_frame().orthonormalized(), vortex.fit.semi_axes(), shape.shown,
			world.rest_velocity() if world != null else Vector3.ZERO, known[3])


# The big hulls in play and how far each reaches from its middle along its keel.
func _list_long(sim: SimCore) -> void:
	var columns: Array = sim.core.hull_columns()
	var bodies: PackedInt64Array = columns[0]
	var radii: PackedFloat64Array = PackedFloat64Array(columns[5])
	var long := PackedInt64Array()
	var reaches := PackedFloat64Array()
	for k: int in bodies.size():
		var body := instance_from_id(bodies[k]) as RigidBody3D if radii[k] > LONG_M else null
		if body == null:
			continue
		var bounds: AABB = Damageable.of(body).ram_bounds
		long.append(bodies[k])
		reaches.append((body as CapitalBody).half_extents().z if body is CapitalBody else 0.5 * bounds.size.z)
	_native.set_long(long, reaches)


# `body` flew through `vortex`'s wall.
func _strike(vortex: JumpVortex, body: RigidBody3D) -> void:
	if body == null or not body.is_inside_tree() or _passes.get(body.get_instance_id(), -10) >= Engine.get_physics_frames() - 2:
		return
	var transits: VortexTransits = VortexTransits.for_node(vortex)
	if transits != null and transits.is_passing(body):
		return
	if vortex.awaits(body) and is_computer_flown(body):
		let_off += 1
		return
	var damageable: Damageable = Damageable.of(body)
	if damageable != null and damageable.kill(HitInfo.CAUSE_VORTEX):
		kills += 1
		lost.append(String(body.name))


## Whether no player flies `body`: a fighter with a pilot of its own, or a capital with nobody in its seat.
static func is_computer_flown(body: Node) -> bool:
	if body is CapitalBody:
		return not body is CapitalShip or (body as CapitalShip).pilot == null
	for child: Node in body.get_children():
		if child is AiPilotDriver and (child as AiPilotDriver).brain != null:
			return true
	return false
