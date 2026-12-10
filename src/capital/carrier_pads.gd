class_name CarrierPads
extends RefCounted
## The pads of a carrier's dock: which fighter sits on which cradle, and the one multimesh that draws them. The dock decides
## when a ship docks or launches and writes `on_cradle` itself; this holds the state and the pad-side clean-up, and calls
## nothing up. It reads the cradle table (a shared data object), never the dock.

## Per cradle, the ship docked on it (null: none).
var on_cradle: Array[Ship] = []
## The point of a fighter that meets the pad.
var rest: Vector3 = Vector3.ZERO
var cradles: CarrierCradles = CarrierCradles.new()
var _multimesh: MultiMesh = null


## Takes the hull's cradles and clears every pad.
func setup(p_cradles: CarrierCradles) -> void:
	cradles = p_cradles
	on_cradle.resize(cradles.count())
	on_cradle.fill(null)


## Makes the multimesh that draws the docked fighters and returns the node that shows it (null when the fighter's mesh is
## missing). Every instance starts hidden.
func build() -> MultiMeshInstance3D:
	var mesh: Mesh = MeshAssets.for_asset(CarrierDock.FIGHTER_ASSET)
	var bounds: AABB = mesh.get_aabb() if mesh != null else AABB(Vector3(-8.5, -0.8, -4.3), Vector3(17.0, 2.0, 7.2))
	rest = CarrierCradles.rest_point(bounds, CarrierDock.DOCK_GAP_M)
	if mesh == null:
		return null
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.mesh = mesh
	_multimesh.instance_count = cradles.count()
	var shown := MultiMeshInstance3D.new()
	shown.name = "Docked"
	shown.multimesh = _multimesh
	for i: int in cradles.count():
		show_pad(i, false)
	return shown


func is_docked(ship: Ship) -> bool:
	return ship != null and on_cradle.has(ship)


## The cradle `ship` sits on, -1 when none.
func index_of(ship: Ship) -> int:
	return on_cradle.find(ship)


## Draws or hides the docked fighter on cradle `index`.
func show_pad(index: int, shown: bool) -> void:
	if _multimesh == null:
		return
	var xform: Transform3D = cradles.docked_transform(index, rest)
	MultiMeshUpload.set_instance_transform(_multimesh, index,
			xform if shown else Transform3D(Basis.from_scale(Vector3.ZERO), xform.origin))


## Takes the craft docked on cradle `index` off it, still out of play, and frees the cradle. Null when none sits there.
func take_from(index: int) -> Ship:
	var ship: Ship = on_cradle[index] if index >= 0 and index < on_cradle.size() else null
	if ship == null:
		return null
	on_cradle[index] = null
	cradles.set_state(index, CarrierCradles.State.FREE)
	show_pad(index, false)
	if is_instance_valid(ship) and ship.has_meta(CarrierDock.DOCKED_META):
		ship.remove_meta(CarrierDock.DOCKED_META)
		release_pilot(ship)
	return ship if is_instance_valid(ship) else null


## Takes every docked fighter off its cradle and returns them, still out of play.
func take_docked() -> Array[Ship]:
	var out: Array[Ship] = []
	for i: int in cradles.count():
		var ship: Ship = on_cradle[i]
		if ship != null:
			if is_instance_valid(ship) and ship.has_meta(CarrierDock.DOCKED_META):
				ship.remove_meta(CarrierDock.DOCKED_META)
				release_pilot(ship)
				out.append(ship)
			on_cradle[i] = null
			cradles.set_state(i, CarrierCradles.State.FREE)
			show_pad(i, false)
	return out


## The carrier died: every docked fighter comes back into play where it sat, and `on_lost` is called for each one.
func lose_all(body: RigidBody3D, on_lost: Callable) -> void:
	for i: int in cradles.count():
		var ship: Ship = on_cradle[i]
		on_cradle[i] = null
		cradles.set_state(i, CarrierCradles.State.FREE)
		show_pad(i, false)
		if ship == null or not is_instance_valid(ship) or not ship.has_meta(CarrierDock.DOCKED_META):
			continue
		ship.remove_meta(CarrierDock.DOCKED_META)
		ShiftableRegistry.set_out(ship, WorldFrame.PARKED_META, false)
		ship.process_mode = Node.PROCESS_MODE_INHERIT
		ship.visible = true
		ship.reset_to(body.global_transform * cradles.docked_transform(i, rest))
		ship.linear_velocity = body.linear_velocity
		release_pilot(ship)
		on_lost.call(ship)


static func release_pilot(ship: Ship) -> void:
	var driver: AiPilotDriver = driver_of(ship)
	if driver != null:
		driver.in_passage = false


static func driver_of(ship: Node) -> AiPilotDriver:
	for child: Node in ship.get_children():
		if child is AiPilotDriver:
			return child as AiPilotDriver
	return null
