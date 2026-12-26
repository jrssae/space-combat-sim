class_name ShipDockPorts
extends RefCounted
## A hull's docking collars (M10-T53, Q84) and where a craft lies when its own lock is mated with one. Pure: read from the
## hull's `hardpoints.json` `docking_ports` (`position`, `out`, `up`, in its body frame) and the craft's own port (the crew
## shuttle's stern hatch). A craft without a port cannot mate (the Kestrel only lands in bays, Q93).
##
## Stage 2's bay: the berths of a bay that takes visitors (`visitors` in its `bays` entry: the Asimov's shuttle bay) are
## places too, listed after the collars. A berth's `position` is its point on the deck, its `out` its lane out of the mouth;
## a craft rests on it nose out, on its own rest point, and needs no lock, only to be a craft the berth takes. Where a bay's
## berths give the place of a craft's middle (`BayBerths.are_middles`), its middle comes to rest there. A berth for visitors alone
## (`BayBerths.is_visitors`) takes any craft that fits the bay's mouth (`BayMouthFit`): it hangs there at the height it flew in at,
## its stern over the place. A berth's lane may turn on its way out (`bends`, `LaneBend`).

## How far ahead of its mouth a bay is targeted, m.
const NAV_OUT_M: float = 30.0
## The name that asks for a ship's bay rather than one berth of it.
const BAY: String = "bay"

var names: PackedStringArray = PackedStringArray()
var positions: PackedVector3Array = PackedVector3Array()
var outs: PackedVector3Array = PackedVector3Array()
var ups: PackedVector3Array = PackedVector3Array()
## Per place: the hangar's cradle a berth is (-1: a collar), the craft it takes (none: any craft with a lock) and its bay.
var cradles: PackedInt32Array = PackedInt32Array()
var crafts: Array[PackedStringArray] = []
var bays: PackedStringArray = PackedStringArray()
var middles: Array[bool] = []
## Where a berth's lane turns, null for a straight one and for a collar's.
var bends: Array[LaneBend] = []
## Per place: whether a craft that lies along the hull may mate there, its lock on its back or belly (`across` in the port's entry).
var across: Array[bool] = []
## The mouth a visitors' berth lies behind, null for every other place.
var mouths: Array[BayMouthFit] = []
## Where the player targets the visitors' bay, the hull's frame: ahead of its mouth, where its lane turns if it does.
var bay_at: Vector3 = Vector3.ZERO

static var _across_types: Dictionary[String, bool] = {}


## The collars of a hull's `hardpoints`; none when it has no `docking_ports`.
static func of(hardpoints: Dictionary) -> ShipDockPorts:
	var found := ShipDockPorts.new()
	var raw: Variant = hardpoints.get("docking_ports", [])
	for entry: Variant in raw if raw is Array else []:
		var port: Dictionary = port_of(entry)
		if port.is_empty():
			continue
		found.names.append(str((entry as Dictionary).get("name", "port_%d" % found.names.size())))
		found.positions.append(port["position"])
		found.outs.append(port["out"])
		found.ups.append(port["up"])
		found.cradles.append(-1)
		found.crafts.append(PackedStringArray())
		found.bays.append("")
		found.middles.append(false)
		found.bends.append(null)
		found.across.append(bool((entry as Dictionary).get("across", false)))
		found.mouths.append(null)
	return found


## Adds the berths of the hull's bays that take visitors: `berths` are the hull's cradles (`BayBerths.of`, the hangar's own).
func add_berths(hardpoints: Dictionary, berths: CarrierCradles) -> void:
	var open: Dictionary = {}
	for raw: Variant in hardpoints.get("bays", []) if hardpoints.get("bays") is Array else []:
		if raw is Dictionary and bool((raw as Dictionary).get("visitors", false)):
			open[str((raw as Dictionary).get("name", ""))] = raw
	for i: int in berths.count():
		if not open.has(berths.bays[i]):
			continue
		if bay_count() == 0:
			var bay: Dictionary = open[berths.bays[i]]
			var turn: LaneBend = LaneBend.of_bay(bay, 0.0)
			bay_at = BayBerths.middle_of_mouth(bay) + (_vec(bay.get("forward")) as Vector3).normalized() * (NAV_OUT_M if turn == null else turn.corner_m)
		names.append(berths.names[i])
		positions.append(berths.positions[i])
		outs.append(berths.out_axes[i])
		ups.append(berths.bases[i].y)
		cradles.append(i)
		crafts.append(berths.crafts[i])
		bays.append(berths.bays[i])
		bends.append(berths.bend_of(i))
		middles.append(BayBerths.are_middles(open[berths.bays[i]]))
		across.append(false)
		mouths.append(BayMouthFit.of_bay(open[berths.bays[i]]) if BayBerths.is_visitors(open[berths.bays[i]], berths.lanes[i]) else null)


## One port as `{position, out, up}` (unit directions, `up` square to `out`), empty when the entry is not one.
static func port_of(entry: Variant) -> Dictionary:
	if not (entry is Dictionary):
		return {}
	var at: Variant = _vec((entry as Dictionary).get("position"))
	var out: Variant = _vec((entry as Dictionary).get("out"))
	if at == null or out == null or (out as Vector3).is_zero_approx():
		return {}
	var out_unit: Vector3 = (out as Vector3).normalized()
	var up: Variant = _vec((entry as Dictionary).get("up"))
	var up_raw: Vector3 = up if up != null else Vector3.UP
	var up_square: Vector3 = up_raw - out_unit * up_raw.dot(out_unit)
	if up_square.length() < 1e-4:
		up_square = out_unit.cross(Vector3.RIGHT) if absf(out_unit.x) < 0.9 else out_unit.cross(Vector3.UP)
	return {"position": at, "out": out_unit, "up": up_square.normalized()}


## A craft's own lock from its `hardpoints.json` (its first `docking_ports` entry), empty when it has none.
static func craft_port(craft_hardpoints: Dictionary) -> Dictionary:
	var raw: Variant = craft_hardpoints.get("docking_ports", [])
	for entry: Variant in raw if raw is Array else []:
		var port: Dictionary = port_of(entry)
		if not port.is_empty():
			return port
	return {}


func count() -> int:
	return names.size()


func is_berth(index: int) -> bool:
	return cradles[index] >= 0


func collar_count() -> int:
	return cradles.count(-1)


func bay_count() -> int:
	return count() - collar_count()


## The bay the player targets as the ship's (`bay_at`): the first that takes visitors, "" without one.
func bay_name() -> String:
	for i: int in count():
		if is_berth(i):
			return bays[i]
	return ""


## Whether place `index` is a berth for visitors alone.
func is_visitors(index: int) -> bool:
	return mouths[index] != null


## Whether a craft of `type` lies across a collar's axis when mated: its lock is on its back, belly or flank, not at an end.
static func lies_across(type: String) -> bool:
	if not _across_types.has(type):
		var spec: ShipSpec = ShipCatalog.spec_for(StringName(type)) if ShipCatalog.data().has(StringName(type)) else null
		var loaded: Hardpoints = Hardpoints.load_file(spec.hardpoints_path()) if spec != null else null
		var lock: Dictionary = craft_port(loaded.raw) if loaded != null and loaded.valid else {}
		_across_types[type] = not lock.is_empty() and absf((lock["out"] as Vector3).z) < 0.5
	return _across_types[type]


## Whether a craft of `type` mates with a collar here: it has a lock, and a collar takes it. Any other goes to a berth.
func mates(type: String, has_lock: bool) -> bool:
	for i: int in count():
		if not is_berth(i) and takes(i, type, has_lock):
			return true
	return false


## Whether place `index` takes a craft of `type`: a collar any craft with a lock of its own (one that lies across it only where there is
## room), a berth the craft it is for, a visitors' berth any that fits the mouth.
func takes(index: int, type: String, has_lock: bool) -> bool:
	if is_visitors(index):
		return mouths[index].fits(type)
	return crafts[index].has(type) if is_berth(index) else has_lock and (across[index] or not lies_across(type))


## The berth for a craft of `type`: the first of its own that is not `taken`, else the visitors', else its own. -1 when no bay here
## takes it.
func berth_for(type: String, taken: Array[bool] = []) -> int:
	var own: int = -1
	var visitors: int = -1
	for i: int in count():
		if not is_berth(i) or not takes(i, type, false):
			continue
		if is_visitors(i):
			visitors = i if visitors < 0 else visitors
		elif i >= taken.size() or not taken[i]:
			return i
		elif own < 0:
			own = i
	return visitors if visitors >= 0 else own


## The place that is not `taken` for a craft of `type`, the nearest to `local`: a collar when it mates with one, else a berth, the
## visitors' last. -1 when there is none.
func place_for(type: String, has_lock: bool, local: Vector3, taken: Array[bool]) -> int:
	var by_lock: bool = mates(type, has_lock)
	for visitors: bool in [false, true]:
		var shut: Array[bool] = []
		for i: int in count():
			shut.append(taken[i] or is_visitors(i) != visitors or is_berth(i) == by_lock or not takes(i, type, has_lock))
		var place: int = nearest_free(local, shut)
		if place >= 0:
			return place
	return -1


## Whether a bay here has a berth for visitors.
func has_visitors_berth() -> bool:
	return mouths.any(func(mouth: BayMouthFit) -> bool: return mouth != null)


## The collar called `port_name`, -1 when there is none.
func index_of(port_name: String) -> int:
	return names.find(port_name)


## The craft's pose in the hull's frame when its lock `craft` faces collar `index` with `gap_m` between them: the two `out`s
## opposed, the craft's up along the collar's. On a berth it rests nose out with its `rest` point on the deck, or its `middle` on
## the place; a visitor (`type`) hangs over it at its own height, its stern ahead of it.
func mate(index: int, craft: Dictionary, gap_m: float = 0.0) -> Transform3D:
	if is_berth(index):
		var nose_out: Basis = Hardpoints.look_basis(outs[index], ups[index])
		if is_visitors(index):
			var fit: Dictionary = mouths[index].of_craft(str(craft.get("type", "")))
			return Transform3D(nose_out, positions[index] + ups[index] * float(fit["height_m"]) + outs[index] * float(fit["aft_m"]))
		return Transform3D(nose_out, positions[index] - nose_out * (craft.get("middle" if middles[index] else "rest", Vector3.ZERO) as Vector3))
	var hull_frame: Basis = _frame(-outs[index], ups[index])
	var craft_frame: Basis = _frame(craft["out"], craft["up"])
	var basis: Basis = hull_frame * craft_frame.transposed()
	return Transform3D(basis, positions[index] + outs[index] * gap_m - basis * (craft["position"] as Vector3))


## Where the craft's origin is when it stands `out_m` out of its mated place on the collar's axis (the lane it backs down).
func lane_point(index: int, craft: Dictionary, gap_m: float, out_m: float) -> Vector3:
	return mate(index, craft, gap_m).origin + lane_at(index, out_m).origin


## The place `out_m` out on the lane of place `index` against the mated place, and the turn of the lane there.
func lane_at(index: int, out_m: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, outs[index] * out_m) if bends[index] == null else bends[index].at(outs[index], out_m)


## How far out along the lane of place `index` a craft stands, m, whose origin is `rel` from its mated place in the World, where the
## hull lies in `hull`.
func along_of(index: int, rel: Vector3, hull: Basis) -> float:
	return rel.dot(hull * outs[index]) if bends[index] == null else bends[index].along(outs[index], hull.inverse() * rel)


## The way the lane of place `index` runs where craft join it.
func far_out(index: int) -> Vector3:
	return outs[index] if bends[index] == null else bends[index].way


## The free collar nearest to `local` (the hull's frame); `taken[i]` marks the ones in use. -1 when none is free.
func nearest_free(local: Vector3, taken: Array[bool]) -> int:
	var best: int = -1
	var best_d: float = INF
	for i: int in count():
		if i < taken.size() and taken[i]:
			continue
		var d: float = local.distance_squared_to(positions[i])
		if d < best_d:
			best_d = d
			best = i
	return best


## What of `craft` meets a place: its lock's keys (none without one), `rest`, the point that stands on a berth's deck, `middle`,
## the middle of its box, and `type`, its hull.
static func points_of(craft: Ship) -> Dictionary:
	var points: Dictionary = ShipDock.lock_of(craft).duplicate()
	var mesh: Mesh = craft.hull_mesh() if craft != null else null
	points["type"] = craft.spec.asset_id if craft != null and craft.spec != null else ""
	points["middle"] = mesh.get_aabb().get_center() if mesh != null else Vector3.ZERO
	points["rest"] = CarrierCradles.rest_point(mesh.get_aabb(), CarrierDock.DOCK_GAP_M) if mesh != null else Vector3.ZERO
	return points


# A right-handed frame whose z is `along` and whose y is `up` (already square to it).
static func _frame(along: Vector3, up: Vector3) -> Basis:
	return Basis(up.cross(along).normalized(), up, along)


static func _vec(value: Variant) -> Variant:
	if value is Array and (value as Array).size() == 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return null
