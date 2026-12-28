class_name OwnJumpEscort
extends RefCounted
## The allied warships that follow the player's ship through its own jump point (`OwnJumpCall`): out of play while it is away, and out of
## the arrival beside it on the lanes they went in on, their fighters aboard. One that was retreating does not come back with it.

## Called off, they are put back this far before the point, m.
const BEFORE_M: float = JumpShare.GATHER_M

var away: Array[CapitalShip] = []

var _lanes: Dictionary[CapitalShip, Vector3] = {}  # x and y across the mouth, z how much later than the first, s
var _arriving: Array[CapitalShip] = []
var _ship: CapitalShip = null
var _brains: CapitalBrains = null


func begin(ship: CapitalShip, brains: CapitalBrains) -> void:
	_ship = ship
	_brains = brains
	if not brains.withdrew.is_connected(_on_withdrew):
		brains.withdrew.connect(_on_withdrew)


## Nobody goes away with the ship any more; those coming out still do.
func end() -> void:
	if _brains != null and is_instance_valid(_brains) and _brains.withdrew.is_connected(_on_withdrew):
		_brains.withdrew.disconnect(_on_withdrew)
	_brains = null
	_ship = null


## Brings them out of `point` abreast of the player's ship, their middles `ahead_m` before the mouth, at `velocity` (World).
func bring_out(point: JumpVortex, ahead_m: float, velocity: Vector3) -> void:
	_drop_lost()
	if _brains == null:
		return
	_brains.calls.gone(_ship)  # it is through: nobody answers its call any more
	if away.is_empty():
		return
	point.limit_s = JumpRun.hold_most_s(_ship)
	point.waits_for_opener = true  # until the last of them is out
	var transits: VortexTransits = VortexTransits.for_node(point)
	for ship: CapitalShip in away:
		_place(ship, point, ahead_m, velocity)
		ship.set_course(-point.true_frame().basis.z, velocity)
		transits.begin_arrival(ship, point, ship.global_position, velocity, true, false, _lanes[ship].z)
		CarrierReturn.come_in(ship, point)
		_arriving.append(ship)
	away.clear()


## The jump is off: they are back before `point` (null: where they went).
func put_back(point: JumpVortex, rest: Vector3) -> void:
	_drop_lost()
	for ship: CapitalShip in away:
		_place(ship, point, BEFORE_M, rest)
		CarrierReturn.let_launch(ship)
	away.clear()


## Those out of their funnel have their helms and their fighters again.
func step() -> void:
	for ship: Variant in _arriving.duplicate():
		if not is_instance_valid(ship) or JumpCapability.is_destroyed(ship as Node):
			_arriving.erase(ship)
			continue
		var out := ship as CapitalShip
		var transits: VortexTransits = VortexTransits.of(out.get_parent())
		if transits == null or not transits.is_passing(out):
			_arriving.erase(ship)
			out.tier_exempt = false
			out.release_helm()
			CarrierReturn.let_launch(out)


func _place(ship: CapitalShip, point: JumpVortex, ahead_m: float, velocity: Vector3) -> void:
	_brains.stay(ship)  # while it is out of play: it wants out no more
	var at: Transform3D = ship.global_transform
	if is_instance_valid(point):
		var frame: Transform3D = point.true_frame()
		at = Transform3D(Basis.looking_at(-frame.basis.z, frame.basis.y), frame * Vector3(_lanes[ship].x, _lanes[ship].y, -ahead_m))
	CapitalComeback.into_play(ship, at, velocity)


func _drop_lost() -> void:
	away = away.filter(func(ship: Variant) -> bool: return is_instance_valid(ship) and not JumpCapability.is_destroyed(ship as Node))


func _on_withdrew(ship: CapitalShip, _via: StringName) -> void:
	var party: JumpParty = _brains.party_of(_ship)
	var share: JumpShare = party.share_of(_ship) if party != null else null
	if share != null and share.through.has(ship) and _brains.calls.leader_of(ship) == _ship:
		_lanes[ship] = share.through[ship]
		away.append(ship)
