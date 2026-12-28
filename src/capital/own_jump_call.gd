class_name OwnJumpCall
extends RefCounted
## The call before the jump of the capital the player flies (`OwnJumpPoint`): its own fighters form up, whatever their orders, and the
## allies that answer (`JumpCalls`) come to their lanes. The point opens once all of them are close, since its drive holds it too
## briefly to wait: for the fighters as long as any carrier waits for its own (`CarrierLeave.wait_s`), for allies `GateJump.FOLLOW_WINDOW_S`.

## The allies that go through behind the ship and come out with it.
var escort := OwnJumpEscort.new()

var _ship: CapitalShip = null
var _leave: CarrierLeave = null
var _brains: CapitalBrains = null
var _since_s: float = 0.0


## `ship` calls its jump; `leave` its fighters, null for a hull without any.
func begin(ship: CapitalShip, leave: CarrierLeave, brains: CapitalBrains) -> void:
	_ship = ship
	_leave = leave
	_brains = brains
	_since_s = SimClock.now()
	if _leave != null:
		_leave.form_up()
	if _brains != null:
		escort.begin(ship, _brains)
		_brains.calls.called(ship, CapitalWithdraw.VIA_OWN_POINT)
		var pieces := WarshipRacks.of(ship) as JoinedPieces
		if pieces != null:
			pieces.follow_out()  # an enemy near them or not


## Whether someone is still on the way who will be waited for.
func is_waiting() -> bool:
	var waited_s: float = SimClock.now() - _since_s
	if _leave != null and waited_s < _leave.wait_s:
		var crew: Vector2i = _leave.count()
		if crew.x < crew.y:
			return true
	var share: JumpShare = _share()
	return share != null and waited_s < GateJump.FOLLOW_WINDOW_S and not share.is_ready(_brains.rest())


## How many allies come along.
func allies() -> int:
	var share: JumpShare = _share()
	return escort.away.size() + (share.lanes.size() if share != null else 0)


## The point is open: those who can still be through in time are sent in.
func opened(point: JumpVortex) -> void:
	var party: JumpParty = _party()
	if party != null:
		party.may_open(_ship, _brains.rest(), true)
		party.opened(_ship, point, _leave)


## Whether an ally is still on its way in.
func is_pending() -> bool:
	var share: JumpShare = _share()
	return share != null and share.is_open() and (not share.lanes.is_empty() or share.point.passing > 0)


## The wait is over, unseen: an ally in the funnel is through, one outside stays; with `near_too` those that would have made it are too.
func settle(near_too: bool) -> void:
	var share: JumpShare = _share()
	if share == null or share.point == null:
		return
	var slow: Array[CapitalShip] = share.slow(_brains.rest())
	var transits: VortexTransits = VortexTransits.for_node(share.point)
	for ship: CapitalShip in share.lanes.keys():
		if near_too and not slow.has(ship) or transits.is_passing(ship):
			share.through[ship] = Vector3(share.lanes[ship].x, share.lanes[ship].y, share.after_s[ship])
			_brains.put_through(ship)
		else:
			share.point.let_off(ship)
			_brains.stay(ship)
	for ship: CapitalShip in share.through.keys():
		if is_instance_valid(ship) and ship.visible:
			_brains.put_through(ship)


## The jump is over, or off: nobody follows any more.
func end() -> void:
	if _brains != null and is_instance_valid(_ship):
		_brains.calls.over(_ship)
	escort.end()
	_brains = null
	_leave = null
	_ship = null


func _party() -> JumpParty:
	return _brains.party_of(_ship) if _brains != null and is_instance_valid(_ship) else null


func _share() -> JumpShare:
	var party: JumpParty = _party()
	return party.share_of(_ship) if party != null else null
