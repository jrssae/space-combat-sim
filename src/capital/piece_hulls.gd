class_name PieceHulls
extends RackHulls
## The ships a hull comes apart into (`JoinedPieces`): one for each piece, built with it and out of play while they are joined. A piece
## that was destroyed serves again only after the whole ship is repaired; one that went its own way is built anew then.

var _types: Array[StringName] = []
var _letters := PackedStringArray()
var _pieces: Array[CapitalShip] = []  # by piece; null for one that is not built
var _next: int = 0
var _building: bool = false


## `types` and the letters they are told apart by, in the order of the ship's pieces.
func _init(carrier: CapitalShip, types: Array[StringName], letters: PackedStringArray, on_lost: Callable) -> void:
	super(carrier, types[0], on_lost)
	_types = types
	_letters = letters
	_pieces.resize(types.size())


func prepare(_count: int) -> void:
	for index: int in _pieces.size():
		if _pieces[index] == null:
			_make(index)


## All of them are to be there, one after the other (`work`). One that is called before that is built at once.
func want(_count: int) -> void:
	_building = true


func is_working() -> bool:
	return _building


func work() -> void:
	_rest_ticks -= 1
	if not _building or _rest_ticks > 0:
		return
	_rest_ticks = FIRST_STEP_TICKS
	if _coming != null:
		_make(_next)
		return
	_building = _pieces.has(null)
	if _building:
		_next = _pieces.find(null)
		_type = _types[_next]
		_coming = _create()
		_building = _coming != null


## Each goes by itself, and none waits for another's place.
func can_send(_count: int = 1) -> bool:
	return not _spent.any(func(e: Dictionary) -> bool: return SimClock.now() - float(e["at_s"]) < GIVEN_UP_S)


## Piece `index` into play at `xform` (World) with `velocity`, whole; null when it cannot be built.
func bring_in_piece(index: int, xform: Transform3D, velocity: Vector3) -> CapitalShip:
	if _pieces[index] != null and _pieces[index].visible:  # its wreck is still there
		_spent.append({"hull": _pieces[index], "at_s": SimClock.now()})
		_pieces[index] = null
	if _pieces[index] == null:
		_make(index)
	if _pieces[index] == null:
		return null
	_ready.append(_pieces[index])
	return bring_in(xform, velocity)


func index_of(hull: CapitalShip) -> int:
	return _pieces.find(hull)


func put_away(hull: CapitalShip) -> void:
	stow(hull)


func spend(hull: CapitalShip) -> void:
	if not JumpCapability.is_destroyed(hull):
		let_go(hull)


func let_go(hull: CapitalShip) -> void:
	super.let_go(hull)
	if index_of(hull) >= 0:
		_pieces[index_of(hull)] = null


func clear() -> void:
	for hull: Variant in _pieces:
		if is_instance_valid(hull) and not (hull as CapitalShip).is_queued_for_deletion():
			(hull as CapitalShip).queue_free()
	_pieces.fill(null)
	super.clear()


func _take_spent() -> void:
	pass  # a piece that is lost is lost


# Two pieces of one ship never ram each other, as neither rams the ship: they leave its side together.
func _make(index: int) -> void:
	if _coming != null and _next != index:
		_make(_next)
	_next = index
	_type = _types[index]
	_pieces[index] = _build()
	if _pieces[index] == null:
		return
	for other: CapitalShip in _pieces:
		if other != null and other != _pieces[index]:
			_pieces[index].add_collision_exception_with(other)


func _free_name() -> String:
	return "%s %s" % [_carrier.targetable.display_name, _letters[_next]]
