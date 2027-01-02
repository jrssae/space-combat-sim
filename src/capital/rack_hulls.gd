class_name RackHulls
extends RefCounted
## The few real warships behind a carrier's racks (`WarshipRacks`): as many as may be out at once are built once the carrier has come into play,
## and wait hidden and out of play between two sorties, since building a capital during a fight would be felt. All at once would be felt as
## well: they are built one after the other (`want`, `work`), and a wing that is sent before its hulls are there drops once they are. They are the ship catalog's
## own hulls, no lesser kind: out, each has its sections, its weapons and its captain. One that is destroyed serves again for the next off
## the racks once its blast is over, and a launch waits for that (`can_send`). One that drifts disabled is a wreck for good, and another
## is built in its place in a calm moment (`make_up`) or, with none left to wait for, when it is needed.

## A destroyed hull serves again this much later, s: its blast and its wreckage are done with it.
const SPENT_S: float = 30.0
## One that is still in sight this long after its end is not waited for any more, s.
const GIVEN_UP_S: float = 60.0
## Ticks between two steps of the building; a hull takes two, one to make it and one to bring it into the world. The first of all takes longer,
## for what is loaded and worked out once for its kind: it has more steps, so far apart that no frame that catches up runs two.
const STEP_TICKS: int = 4
const FIRST_STEP_TICKS: int = 12
## Between two hulls made up for lost ones, s.
const MAKE_UP_S: float = 5.0

## The names of hulls that are made and not in any world yet, where nobody else would find them taken.
static var _names_coming: Dictionary = {}

## Hulls built so far.
var built: int = 0

var _carrier: CapitalShip = null
var _type: StringName = &""
var _on_lost: Callable = Callable()  # func(hull: CapitalShip)
var _ready: Array[CapitalShip] = []
var _spent: Array[Dictionary] = []  # destroyed ones: {hull, at_s}
var _quiet_s: float = 0.0
var _wanted: int = 0  # so many are to wait here; fewer once one has gone
var _coming: CapitalShip = null  # made, not in the world yet
var _rest_ticks: int = FIRST_STEP_TICKS
var _fails: bool = false  # the kind cannot be built: nobody waits for one
var _has_meshes: bool = false  # the kind's are loaded
var _is_known: bool = false  # what its captain has to know of the kind is worked out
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


## Builds hulls until `count` wait, now.
func prepare(count: int) -> void:
	while _ready.size() < count:
		var hull: CapitalShip = _build()
		if hull == null:
			return
		_ready.append(hull)


## `count` are to wait here: `work` builds those that are missing.
func want(count: int) -> void:
	_wanted = maxi(_wanted, count)


## Whether hulls are still being built.
func is_working() -> bool:
	return _ready.size() < _wanted


## One tick of the building.
func work() -> void:
	_rest_ticks -= 1
	if not is_working() or _rest_ticks > 0:
		return
	_rest_ticks = STEP_TICKS if built > 0 else FIRST_STEP_TICKS
	if not _has_meshes:
		_has_meshes = true
		_load_meshes(_type)
		return
	if _coming == null:
		_coming = _create()
		if _coming == null:
			_fails = true
			_wanted = 0
		return
	if not _is_known:
		_is_known = true
		CapitalBrainSpec.mounts(_coming)
		CapitalBrainSpec.points(_coming)
		return
	var hull: CapitalShip = _build()
	if hull != null:
		_ready.append(hull)


## `passed_s` more: with nothing hostile near `racks` and nobody on the way out or in, a hull is built for each that is lost for good, one
## at a time.
func make_up(racks: WarshipRacks, passed_s: float) -> void:
	_quiet_s = _quiet_s + passed_s if racks.threat == Vector2i.ZERO and not racks.jumping and racks.busy_count() == 0 else 0.0
	if _quiet_s >= MAKE_UP_S and missing(racks) > 0:
		_quiet_s = 0.0
		want(_ready.size() + 1)


## How many hulls fewer there are, out and waiting, than `racks` may have out at once. One destroyed a short while ago serves again.
func missing(racks: WarshipRacks) -> int:
	if not racks.has_power() or _carrier.is_hulk():
		return 0
	return mini(racks.out_most, racks.left()) - racks.out_count() - maxi(_ready.size(), _wanted) - _spent.size()


## Whether `count` can go now, together: so many hulls wait. What is missing is built, unless one that was destroyed is about to serve again:
## those that are there do not wait for it.
func can_send(count: int = 1) -> bool:
	if _ready.size() < count:
		_take_spent()
	if _ready.size() >= count or _fails:
		return true
	if not is_working() and _spent.any(func(e: Dictionary) -> bool: return SimClock.now() - float(e["at_s"]) < GIVEN_UP_S):
		return not _ready.is_empty()
	want(count)
	return false


## One into play at `xform` (World) with `velocity`, whole, on its carrier's side; null when none can be built.
func bring_in(xform: Transform3D, velocity: Vector3) -> CapitalShip:
	if _ready.is_empty():
		_take_spent()
	prepare(1)
	if _ready.is_empty():
		return null
	var hull: CapitalShip = _ready.pop_back()
	_wanted = maxi(_wanted - 1, 0)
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
	if is_instance_valid(_coming):
		_names_coming.erase(ShipNames.bare_name(_coming.targetable.display_name))
		_coming.free()
	_coming = null
	_wanted = 0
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


func _create() -> CapitalShip:
	if WorldFrame.of(_carrier) == null or not _carrier.is_inside_tree():
		return null
	var made: CapitalShip = CapitalShip.create(_type, _carrier.faction, _free_name(), Vector3.ZERO)
	if made != null:
		_names_coming[ShipNames.bare_name(made.targetable.display_name)] = true
	return made


# The hull that is coming, or a new one, into the world and out of play.
func _build() -> CapitalShip:
	var hull: CapitalShip = _coming if _coming != null else _create()
	_coming = null
	if hull != null:
		_names_coming.erase(ShipNames.bare_name(hull.targetable.display_name))
	var world: WorldFrame = WorldFrame.of(_carrier)
	if hull == null or world == null or not _carrier.is_inside_tree():
		if hull != null:
			hull.free()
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


static func _load_meshes(type: StringName) -> void:
	var asset: String = ShipCatalog.entry_text(type, "asset")
	var mesh: Dictionary = ((MeshAssets.read_manifest(asset).get("pieces", {}) as Dictionary).get(CapitalSections.HULL, {}) as Dictionary).get("mesh", {})
	for entry: Dictionary in [mesh] + (mesh.get("lods", []) as Array):
		MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join(asset), entry)


# A name of its type's pool, else the type's with the first number free.
func _free_name() -> String:
	var taken: Dictionary = ShipNames.names_in_play(_carrier.get_tree()).merged(_names_coming)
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
