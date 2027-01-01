class_name RackHulls
extends RefCounted
## The few real warships behind a carrier's racks (`WarshipRacks`): as many as may be out at once are built when the carrier comes into play,
## and wait hidden and out of play between two sorties, since building a capital during a fight would be felt. They are the ship catalog's
## own hulls, no lesser kind: out, each has its sections, its weapons and its captain. One that is destroyed serves again for the next off
## the racks once its blast is over, and a launch waits for that (`can_send`). One that drifts disabled is a wreck for good, and another
## is built in its place in a calm moment (`make_up`) or, with none left to wait for, when it is needed.

## A destroyed hull serves again this much later, s: its blast and its wreckage are done with it.
const SPENT_S: float = 30.0
## One that is still in sight this long after its end is not waited for any more, s.
const GIVEN_UP_S: float = 60.0
## Between two hulls made up for lost ones, s.
const MAKE_UP_S: float = 5.0

## Hulls built so far.
var built: int = 0

var _carrier: CapitalShip = null
var _type: StringName = &""
var _on_lost: Callable = Callable()  # func(hull: CapitalShip)
var _ready: Array[CapitalShip] = []
var _spent: Array[Dictionary] = []  # destroyed ones: {hull, at_s}
var _quiet_s: float = 0.0
var _links: Dictionary[CapitalShip, Callable] = {}


func _init(carrier: CapitalShip, type: StringName, on_lost: Callable) -> void:
	_carrier = carrier
	_type = type
	_on_lost = on_lost


## The drawn hull's box of a capital type, its own frame.
static func box_of(type: StringName) -> AABB:
	var piece: Dictionary = (MeshAssets.read_manifest(ShipCatalog.entry_text(type, "asset")).get("pieces", {}) as Dictionary).get(CapitalSections.HULL, {})
	var lo: Array = piece.get("aabb_min", [0.0, 0.0, 0.0])
	var hi: Array = piece.get("aabb_max", [0.0, 0.0, 0.0])
	var from := Vector3(float(lo[0]), float(lo[1]), float(lo[2]))
	return AABB(from, Vector3(float(hi[0]), float(hi[1]), float(hi[2])) - from)


## Builds hulls until `count` wait.
func prepare(count: int) -> void:
	while _ready.size() < count:
		var hull: CapitalShip = _build()
		if hull == null:
			return
		_ready.append(hull)


## `passed_s` more: with nothing hostile near `racks` and nobody on the way out or in, a hull is built for each that is lost for good, one
## at a time.
func make_up(racks: WarshipRacks, passed_s: float) -> void:
	_quiet_s = _quiet_s + passed_s if racks.threat == Vector2i.ZERO and not racks.jumping and racks.busy_count() == 0 else 0.0
	if _quiet_s >= MAKE_UP_S and missing(racks) > 0:
		_quiet_s = 0.0
		prepare(_ready.size() + 1)


## How many hulls fewer there are, out and waiting, than `racks` may have out at once. One destroyed a short while ago serves again.
func missing(racks: WarshipRacks) -> int:
	if not racks.has_power() or _carrier.is_hulk():
		return 0
	return mini(racks.out_most, racks.left()) - racks.out_count() - _ready.size() - _spent.size()


## Whether one can go now: a hull waits, or none is about to and one must be built, which would be felt in a fight.
func can_send() -> bool:
	if _ready.is_empty():
		_take_spent()
	return not _ready.is_empty() or not _spent.any(func(e: Dictionary) -> bool: return SimClock.now() - float(e["at_s"]) < GIVEN_UP_S)


## One into play at `xform` (World) with `velocity`, whole, on its carrier's side; null when none can be built.
func bring_in(xform: Transform3D, velocity: Vector3) -> CapitalShip:
	if _ready.is_empty():
		_take_spent()
	prepare(1)
	if _ready.is_empty():
		return null
	var hull: CapitalShip = _ready.pop_back()
	ShiftableRegistry.set_out(hull, WorldFrame.PARKED_META, false)
	hull.set_faction(_carrier.faction)
	hull.damageable.restore()
	hull.process_mode = Node.PROCESS_MODE_INHERIT
	hull.visible = true
	hull.tier_exempt = true  # its carrier's while out: parked far from the player it could not come home
	hull.global_transform = xform
	hull.linear_velocity = velocity
	hull.angular_velocity = Vector3.ZERO
	hull.enter_play()
	hull.set_course(Vector3.ZERO, velocity, true)
	hull.reset_physics_interpolation()
	return hull


## `hull` is on its rack: out of play until the next sortie.
func put_away(hull: CapitalShip) -> void:
	stow(hull)
	_ready.append(hull)


## `hull` was destroyed or drifts disabled.
func spend(hull: CapitalShip) -> void:
	if JumpCapability.is_destroyed(hull):
		_spent.append({"hull": hull, "at_s": SimClock.now()})
	else:
		let_go(hull)


## `hull` is the carrier's no more: a ship of its own.
func let_go(hull: CapitalShip) -> void:
	hull.tier_exempt = false
	if hull.has_meta(JumpCalls.META):
		hull.remove_meta(JumpCalls.META)
	var link: Callable = _links.get(hull, Callable())
	_links.erase(hull)
	if link.is_valid():
		hull.damageable.destroyed.disconnect(link)
		hull.ship_disabled.disconnect(link)


## The carrier is gone for good: those that wait go with it.
func clear() -> void:
	for hull: Variant in _ready + _spent.map(func(e: Dictionary) -> Variant: return e["hull"]):
		if is_instance_valid(hull) and not (hull as CapitalShip).is_queued_for_deletion():
			(hull as CapitalShip).queue_free()
	_ready.clear()
	_spent.clear()


func _take_spent() -> void:
	_spent = _spent.filter(func(e: Dictionary) -> bool: return is_instance_valid(e["hull"]))
	for entry: Dictionary in _spent:
		var hull: Variant = entry["hull"]
		if not (hull as CapitalShip).visible and SimClock.now() - float(entry["at_s"]) >= SPENT_S:
			_spent.erase(entry)
			stow(hull as CapitalShip)
			_ready.append(hull as CapitalShip)
			ShipPool.renew((hull as CapitalShip).targetable)  # one that came home is still the same ship, this is not
			return


func _build() -> CapitalShip:
	var world: WorldFrame = WorldFrame.of(_carrier)
	if world == null or not _carrier.is_inside_tree():
		return null
	var hull: CapitalShip = CapitalShip.create(_type, _carrier.faction, _free_name(), Vector3.ZERO)
	if hull == null:
		return null
	built += 1
	hull.tier_exempt = true
	world.spawn(hull, world.to_universe(_carrier.global_position), Basis.IDENTITY, _carrier.get_parent() as Node3D)
	stow(hull)
	JumpCalls.tell(hull, false)  # it leaves with its carrier, not after whoever calls
	var link: Callable = func(_info: HitInfo = null) -> void: _on_lost.call(hull)
	_links[hull] = link
	hull.damageable.destroyed.connect(link)
	hull.ship_disabled.connect(link)
	return hull


# A name of its type's pool, else the type's with the first number free.
func _free_name() -> String:
	var taken: Dictionary = ShipNames.names_in_play(_carrier.get_tree())
	var found: String = ShipNames.free_name(_type, _carrier.faction, hash([_carrier.targetable.display_name, built]), taken)
	var base: String = ShipCatalog.entry_text(_type, "name").to_upper()
	var n: int = 1
	while found.is_empty():
		if not taken.has("%s %d" % [base, n]):
			found = "%s %d" % [base, n]
		n += 1
	return found


## `hull` is out of play, and out of sight.
static func stow(hull: CapitalShip) -> void:
	hull.stow()
	hull.linear_velocity = Vector3.ZERO
	hull.angular_velocity = Vector3.ZERO
	ShiftableRegistry.set_out(hull, WorldFrame.PARKED_META, true)
