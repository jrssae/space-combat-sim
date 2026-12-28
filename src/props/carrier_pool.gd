class_name CarrierPool
extends RefCounted
## The pooled carriers of one World: built at load, hidden and out of play; a run takes one and gives it back. The carrier
## class a faction's raids come behind is data-driven by `FACTION_CLASSES`. Every class is a capital ship of its own (`HULLS`),
## flown by its native helm; one that cannot be built is an error, and its raid has no carrier.

const STRIKE_CARRIER: StringName = &"strike_carrier"
const DEFAULT_CLASS: StringName = STRIKE_CARRIER
## The classes a raid may ask for, and each one's catalogue type (its `capital_class` is the class).
const HULLS: Dictionary = {STRIKE_CARRIER: &"raider_strike_carrier"}
## The class each faction's raids come behind when their data names none.
const FACTION_CLASSES: Dictionary = {Factions.RAIDERS: STRIKE_CARRIER}
## A fighter riding in on a cradle, not launched yet: still to come for whoever counts a raid's ships (a mission's triggers).
const RIDING_META: StringName = &"_scs_riding_in"

var world: WorldFrame = null
## The node the carriers are spawned under; it also says where they wait and whether the scene is running.
var owner_node: Node3D = null
## Callables bound to each carrier at `prepare`: `launched`, `hit` and `beamed`.
var hooks: Dictionary = {}

var _all: Array[CapitalBody] = []
var _parked: Array[CapitalBody] = []
var _pool_names: Dictionary = {}  # each carrier's own name, given back when a raid's name for it ends


## Builds carriers of `cls` (hidden, out of play) until there are `count` of them. Call at load: nothing is made in play.
func prepare(count: int, cls: StringName = DEFAULT_CLASS) -> void:
	if world == null:
		return
	var have: int = 0
	for cap: CapitalBody in _all:
		have += 1 if cap.carrier_class() == cls else 0
	for i: int in range(have, count):
		var cap: CapitalBody = _build(cls, "%s CARRIER %d" % [String(cls).to_upper(), _all.size() + 1])
		if cap == null:
			return
		adopt(cap)


## Takes a capital that is in no scene yet into the pool, hidden and out of play until a raid takes it.
func adopt(cap: CapitalBody) -> void:
	cap.world = world
	cap.tier_exempt = true
	world.spawn(cap, world.to_universe(owner_node.global_position), Basis.IDENTITY, owner_node)
	_park(cap)
	_all.append(cap)
	_parked.append(cap)
	_pool_names[cap] = cap.targetable.display_name
	if cap.pads != null:
		cap.pads.launched.connect(hooks["launched"] as Callable)
		cap.damageable.damaged.connect((hooks["hit"] as Callable).bind(cap))
		cap.damageable.hits_landed.connect((hooks["beamed"] as Callable).bind(cap))


## The classes a raid may ask for.
static func classes() -> Array:
	return HULLS.keys()


# A carrier of `cls`, or null with an error when there is no such class or its hull cannot be built.
static func _build(cls: StringName, display_name: String) -> CapitalBody:
	if not HULLS.has(cls):
		push_error("CarrierPool: no carrier class '%s'; the classes are %s" % [cls, ", ".join(PackedStringArray(classes()))])
		return null
	var ship: CapitalShip = CapitalShip.create(HULLS[cls], Factions.NEUTRAL, display_name, Vector3.ZERO)
	if ship == null:
		push_error("CarrierPool: %s could not be built, so raids behind a %s have no carrier; is it generated (scripts/gen_assets.sh)?" % [
				HULLS[cls], cls])
		return null
	ship.targetable.class_label = String(cls).capitalize().to_upper()  # a raid's carrier is marked by its class
	var complement: CarrierComplement = CarrierComplement.of(ship)
	if complement != null:
		complement.enabled = false  # a raid brings its own fighters
	return ship


## The class `faction`'s raids come behind: its own in `FACTION_CLASSES`, else the default.
static func class_for(faction: StringName) -> StringName:
	return FACTION_CLASSES.get(faction, DEFAULT_CLASS)


## Makes sure a carrier of `cls` is free, building one when none is (a hitch: for the console and tests, never in play).
func ensure_free(cls: StringName) -> void:
	for cap: CapitalBody in _parked:
		if is_instance_valid(cap) and cap.carrier_class() == cls:
			return
	var have: int = 0
	for cap: CapitalBody in _all:
		have += 1 if cap.carrier_class() == cls else 0
	prepare(have + 1, cls)


## Carriers built, and free now.
func size() -> int:
	return _all.size()


func free_count() -> int:
	return _parked.size()


# A free carrier, of `cls` when one is free, else any; null when every one is out.
func take(cls: StringName) -> CapitalBody:
	var chosen: CapitalBody = null
	for cap: CapitalBody in _parked:
		if is_instance_valid(cap) and (chosen == null or (cap.carrier_class() == cls and chosen.carrier_class() != cls)):
			chosen = cap
	if chosen != null:
		_parked.erase(chosen)
	return chosen


# Into play for `faction` at `xform` (World-local), whole, cruising at `velocity`.
func unpark(cap: CapitalBody, faction: StringName, xform: Transform3D, velocity: Vector3) -> void:
	ShiftableRegistry.set_out(cap, WorldFrame.PARKED_META, false)
	cap.set_faction(faction)
	cap.damageable.restore()
	cap.process_mode = Node.PROCESS_MODE_INHERIT
	cap.visible = true
	cap.global_transform = xform
	cap.linear_velocity = velocity
	cap.angular_velocity = Vector3.ZERO
	cap.enter_play()
	cap.set_course(Vector3.ZERO, velocity)  # the raid has the helm from here
	cap.jump_drive.charge()  # the jump in is the one that empties it
	cap.reset_physics_interpolation()
	ShipPool.renew(cap.targetable)
	var destruction: DestructionDirector = DestructionDirector.current()
	if destruction != null:
		destruction.watch_capital(cap)  # its death is drawn and takes it out of play


# Out of play (hidden, out of Jolt and the rebase) until a run takes it again.
func _park(cap: CapitalBody) -> void:
	cap.stow()
	cap.linear_velocity = Vector3.ZERO
	ShiftableRegistry.set_out(cap, WorldFrame.PARKED_META, true)


func give_back(cap: CapitalBody) -> void:
	if cap == null or not is_instance_valid(cap) or _parked.has(cap):
		return
	var transits: VortexTransits = VortexTransits.of(world)
	if transits != null:
		transits.cancel(cap)
	if cap.pads != null:  # the fighters on its cradles left with it: back to their pool
		var ships: ShipPool = ShipPool.for_tree(owner_node.get_tree()) if owner_node.is_inside_tree() else null
		for ship: Ship in cap.pads.reset():
			if ship.has_meta(RIDING_META):
				ship.remove_meta(RIDING_META)
			var combatant: Combatant = ships.combatant_of(ship) if ships != null else null
			if combatant != null:
				ships.release(combatant)
	var guns: CapitalGuns = CapitalGuns.of(world)
	if guns != null:
		guns.lose_far_rounds_at(cap)
	if _pool_names.has(cap):
		cap.targetable.display_name = _pool_names[cap]
	_park(cap)
	_parked.append(cap)
