class_name VortexCover
extends RefCounted
## The ships that wait inside a jump point or a gate until it lets them out (`VortexTransits`): for everybody else they are not there yet.
## No radar, brain, turret or pilot finds one, no shot or ram reaches it (the core's shelter, as for a ship inside a station), and it fires
## nothing, raises no beam and launches no craft itself, whoever flies it. It ends the moment the ship comes out of the ring.

static var _hidden: Dictionary[int, bool] = {}  # by instance id


static func hide(body: Node) -> void:
	var id: int = body.get_instance_id()
	if not _hidden.has(id):
		_hidden[id] = true
		_changed(id, true)


## By id: the body may be gone by now.
static func show(id: int) -> void:
	if _hidden.erase(id):
		_changed(id, false)


static func hides(body: Object) -> bool:
	return not _hidden.is_empty() and body != null and _hidden.has(body.get_instance_id())


# The core and the ship's mounts are told; each mount's `refresh` asks `hides`.
static func _changed(id: int, hidden: bool) -> void:
	SimCore.set_sheltered(id, hidden)
	var ship := instance_from_id(id) as CapitalShip
	if ship == null or not ship.is_inside_tree():
		return
	var guns: CapitalGuns = CapitalGuns.of(ship.world)
	if guns != null:
		guns.refresh(ship)
	var beams: CapitalBeams = CapitalBeams.of(ship.world)
	if beams != null:
		beams.refresh(ship)
	var mines: MineLayers = MineLayers.of(ship.world)
	if mines != null:
		mines.refresh(ship)
	if hidden and ship.gather != null:
		ship.gather.drop()
