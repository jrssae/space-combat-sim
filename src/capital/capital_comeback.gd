class_name CapitalComeback
extends RefCounted
## A computer-flown capital that withdrew because of its damage comes back to its allies' fight (Q308): after a repair, or once it
## has healed above half its hull while they still fight. `CapitalRecovery` asks twice a second.
##
## - **Still on its way out** it turns back, unless its own point is open already or it is in a funnel: then it goes, and comes back.
## - **Gone**, it heals on out of play; ready again, it opens its own point behind the ally that fights, its bow to the enemy, clear of
##   every big hull. Only a ship that opens its own points comes back, once its drive is charged,
##   or one that fades (`PhaseTransit`), which appears there. After a repair with no fight left
##   it comes out where it went.
##
## An ally that answered the player's jump call through a point of its own (`JumpCalls`) comes out behind the player's ship the same way,
## once its drive is charged again. Any other ship that left on orders stays away, and so does one that opens no point of its own. A carrier has the fighters that got away with
## it (`CarrierReturn`).

## A hull above this share is fit to fight again (its reactor and engines must do as well: `fit`).
const ABOVE: float = 0.5
## An ally fights while an enemy is this near it, m.
const FIGHT_M: float = 20000.0
## It comes out this far behind the ally, m, and this far at least from any big hull past the mouth of its point.
const BEHIND_M: float = 6000.0
const ROOM_M: float = 1500.0
## A hull with a radius above this is a big one, m.
const BIG_M: float = 50.0
## The places tried round the ally, this far apart.
const PLACES: int = 8

## Ships that turned back, and that came back out of a point, so far (readouts).
var turned_back: int = 0
var came_back: int = 0

var _recovery: CapitalRecovery = null
var _away: Dictionary[Variant, bool] = {}  # the ships gone, and whether each was repaired since (`Variant`: it lets go of a freed one)
var _after: Dictionary[Variant, Variant] = {}  # the ships gone after the one the player flies, and that ship
var _arriving: Array[CapitalShip] = []  # on their way out of their points
var _pool: JumpPointPool = null


func _init(p_recovery: CapitalRecovery) -> void:
	_recovery = p_recovery


## `ship` went through its exit; `leaving` when its damage sent it out.
func went(ship: CapitalShip, leaving: bool) -> void:
	if leaving:
		_away[ship] = false


## `ship` went through its own point because `leader`, which the player flies, called: it comes out behind it again.
func went_after(ship: CapitalShip, leader: CapitalShip) -> void:
	_after[ship] = leader


## `ship` was made whole again.
func repaired(ship: CapitalShip) -> void:
	if _away.has(ship):
		_away[ship] = true


func forget(ship: CapitalShip) -> void:
	_away.erase(ship)
	_after.erase(ship)


## The ships out of play that may come back.
func away() -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	out.assign(_away.keys())
	return out


## Looks at every ship that is leaving among `healers`, and at every one that is gone.
func step(healers: Array[CapitalShip]) -> void:
	_let_launch()
	var brains: CapitalBrains = CapitalBrains.of(_recovery.get_parent())
	for ship: CapitalShip in healers:
		if not _away.has(ship) and ship.is_visible_in_tree() and brains != null \
				and bool(brains.brain_state(ship).get("leaving", false)) and fit(ship) and not fight_of(ship).is_empty() and brains.stay(ship):
			turned_back += 1
	_follow()
	for ship: Variant in _away.keys():
		if not is_instance_valid(ship) or JumpCapability.is_destroyed(ship as Node):
			_away.erase(ship)
			continue
		var gone := ship as CapitalShip
		if not _away[gone] and not fit(gone):
			continue
		var fight: PackedVector3Array = fight_of(gone)
		if (_away[gone] or not fight.is_empty()) and _return(gone, fight):
			_away.erase(gone)
			came_back += 1


# Brings those that went after the player's ship out behind it, once it is out of its own funnel.
func _follow() -> void:
	var transits: VortexTransits = VortexTransits.of(_recovery.get_parent())
	for ship: Variant in _after.keys():
		var leader: Variant = _after[ship]
		if not is_instance_valid(ship) or JumpCapability.is_destroyed(ship as Node):
			_after.erase(ship)
			continue
		if not is_instance_valid(leader) or JumpCapability.is_destroyed(leader as Node):
			_after.erase(ship)
			_away[ship as CapitalShip] = true  # nobody to come out behind: it comes back by itself
			continue
		var ahead := leader as CapitalShip
		if not ahead.is_visible_in_tree() or transits != null and transits.is_passing(ahead):
			continue
		var at: Vector3 = ahead.global_position
		if _return(ship as CapitalShip, PackedVector3Array([at, at - ahead.global_basis.z * FIGHT_M])):
			_after.erase(ship)
			came_back += 1


## Whether `ship` is fit to fight again: its hull above half, and nothing else that would send it out at once.
static func fit(ship: CapitalShip) -> bool:
	if ship.is_hulk() or ship.damageable.hull.fraction() <= ABOVE:
		return false
	if not CapitalData.fades(ship.type_id) and CapitalRetreat.least(SinkingClock.margins(ship)) <= CapitalRetreat.rule("hurt_share"):
		return false  # its bridge, say, is as bad as when its captain broke off
	var status: Array = CapitalBrainSpec.status(ship)
	var least: float = float(CapitalData.table("capital_brain").get("withdraw_reactor", 0.5))
	return float(status[0]) >= least and (int(status[1]) > 0 or int(status[2]) == 0) and not CapitalBrainSpec.is_disarmed(ship)


## Where `ship`'s side still fights: an ally's place and its nearest enemy's, World; empty when nowhere.
func fight_of(ship: CapitalShip) -> PackedVector3Array:
	var sim: SimCore = SimCore.for_tree(_recovery.get_tree())
	if sim == null or sim.core == null:
		return PackedVector3Array()
	sim.turrets.refresh_relations()
	return sim.core.ally_and_foe((sim.core.factions() as Array).find(ship.faction), FIGHT_M)


# Brings `ship` out of its own point near `fight`; false while it cannot.
func _return(ship: CapitalShip, fight: PackedVector3Array) -> bool:
	var world := _recovery.get_parent() as WorldFrame
	var fades: bool = CapitalData.fades(ship.type_id)
	if world == null or not fades and not (ship.can_open_jump_point() and ship.jump_drive.is_ready(SimClock.now())):
		return false
	var ahead: Vector3 = -ship.global_basis.z
	var place: Variant = ship.global_position
	if not fight.is_empty():
		ahead = (fight[1] - fight[0]).normalized() if fight[0].distance_to(fight[1]) > 1.0 else ahead
		place = place_near(ship, fight[0], ahead)
	else:
		place = ship.global_position + JumpFields.room_for(ship, ship.global_position, ahead)
		if not _is_clear(ship, place as Vector3):
			return false
	if place == null:
		return false
	var up: Vector3 = Vector3.UP if absf(ahead.dot(Vector3.UP)) < 0.99 else Vector3.BACK
	var velocity: Vector3 = world.rest_velocity() + ahead * JumpPassageRules.SETTLE_MPS
	var brains: CapitalBrains = CapitalBrains.of(world)
	if brains != null:
		brains.stay(ship)  # while it is out of play: nothing it had booked binds it any more
	into_play(ship, Transform3D(Basis.looking_at(ahead, up), place as Vector3), velocity)
	if fades:
		CarrierReturn.come_in(ship, null)
		CarrierReturn.let_launch(ship)  # its bays wait until it is whole
		PhaseTransit.attach(world).arrive(ship)
		return true
	var point: JumpVortex = _points(world).open_for(world.to_universe(place as Vector3), ahead, ship.widest_m(),
			JumpVortex.Direction.ARRIVAL, false, ship)
	if point != null:
		VortexTransits.attach(world).begin_arrival(ship, point, ship.global_position, velocity, false, false, 0.0, not fight.is_empty())
	CarrierReturn.come_in(ship, point)
	_arriving.append(ship)
	return true


## `ship`, gone through its exit, is in play again at `at`, flying at `velocity` (World).
static func into_play(ship: CapitalShip, at: Transform3D, velocity: Vector3) -> void:
	ship.process_mode = Node.PROCESS_MODE_INHERIT
	ship.visible = true
	ship.global_transform = at
	ship.linear_velocity = velocity
	ship.angular_velocity = Vector3.ZERO
	ship.cruise_velocity = velocity
	ship.enter_play()
	ship.reset_physics_interpolation()


# The carriers that are out of their funnels may launch.
func _let_launch() -> void:
	var transits: VortexTransits = VortexTransits.of(_recovery.get_parent())
	for ship: Variant in _arriving.duplicate():
		if not is_instance_valid(ship):
			_arriving.erase(ship)
		elif transits == null or not transits.is_passing(ship as CapitalShip):
			_arriving.erase(ship)
			if CapitalBrains.of(_recovery.get_parent()).leave_of(ship as CapitalShip) == null:  # not on its way out again
				CarrierReturn.let_launch(ship as CapitalShip)


## A place for `ship` behind the ally at `ally`, which faces `ahead`, clear of every big hull and asteroid field; null when none is.
func place_near(ship: CapitalShip, ally: Vector3, ahead: Vector3) -> Variant:
	var side: Vector3 = ahead.cross(Vector3.UP if absf(ahead.dot(Vector3.UP)) < 0.99 else Vector3.BACK).normalized()
	for k: int in PLACES:
		# Straight behind first, then ever wider to both sides.
		var turn: float = (1.0 if k % 2 == 1 else -1.0) * ceilf(0.5 * k) * PI / PLACES
		var at: Vector3 = ally - ahead.rotated(side.cross(ahead).normalized(), turn) * (BEHIND_M + ship.length_m())
		at += JumpFields.room_for(ship, at, ahead)
		if _is_clear(ship, at):
			return at
	return null


# Whether no big hull lies where `ship`'s point would open round `at`.
func _is_clear(ship: CapitalShip, at: Vector3) -> bool:
	var room: float = maxf(ship.widest_m(), ship.length_m()) + ROOM_M
	for node: Node in _recovery.get_tree().get_nodes_in_group(Damageable.GROUP):
		var hull := node as Damageable
		if hull == null or hull.bounding_radius < BIG_M or hull.body() == null or hull.body() == ship or not hull.body().is_visible_in_tree() \
				and not hull.body().has_meta(TierDirector.TIER_META):
			continue
		if TierDirector.flying_position(hull.body()).distance_to(at) < room + hull.bounding_radius:
			return false
	return true


func _points(world: WorldFrame) -> JumpPointPool:
	if _pool == null or not is_instance_valid(_pool):
		_pool = JumpPointPool.new()
		_pool.name = "CapitalComebackPoints"
		_pool.world = world
		world.add_child(_pool)
		_pool.prepare(1)
	return _pool
