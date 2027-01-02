class_name RackWings
extends RefCounted
## The wings of the warships on a carrier's racks (`WarshipRacks`): a row of recesses across the belly each, the front row first (`wings` of
## the hull's entry in `carrier_launch`), or all of them one wing where the entry names none that fit its racks. Each has its own order, as a
## hangar's wings have. A wing leaves its row together, and the next row follows.

const Order = CarrierWing.Order
const ALL: int = -1
## Racks within this of each other along the hull are one row, m.
const ROW_M: float = 60.0

## In formation the wings stand in pairs, one on each flank, each a line abreast that begins this far out from the hull's side and runs
## on outward; this far under the keel, and a pair this far behind the last, m.
const ASIDE_M: float = 250.0
const APART_M: float = 350.0
const BELOW_M: float = 800.0
const PAIR_M: float = 500.0
const NO_RACK: String = "NO RACK LEFT"

var list: Array[RackWing] = []

var _racks: WarshipRacks = null


func _init(racks: WarshipRacks, sizes: Array) -> void:
	_racks = racks
	var at: PackedVector3Array = racks.cradles.positions
	var front_first: Array = range(racks.cradles.count())
	front_first.sort_custom(func(a: int, b: int) -> bool:
		return at[a].z < at[b].z if absf(at[a].z - at[b].z) > ROW_M else at[a].x < at[b].x)
	var all: int = sizes.reduce(func(n: int, size: Variant) -> int: return n + int(size), 0)
	for size: Variant in sizes if all == front_first.size() else [front_first.size()]:
		var w := RackWing.new()
		w.index = list.size()
		for k: int in int(size):
			w.racks.append(front_first.pop_front())
		list.append(w)


## Where the ship of each rack stands in formation beside `hull`, the carrier's box in its own frame: the first wing to port, the
## second to starboard, and so on aft. Beside its keel, below it and near its middle the hull sweeps over none of them as it pitches, yaws or
## rolls. Nobody crosses another on the way there.
func flank_places(hull: AABB) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(_racks.cradles.count())
	var pairs: int = ceili(0.5 * list.size())
	for w: RackWing in list:
		var port: bool = w.index % 2 == 0
		for k: int in w.racks.size():
			var x: float = 0.5 * hull.size.x + ASIDE_M + APART_M * float(w.racks.size() - 1 - k if port else k)
			out[w.racks[k]] = Vector3(-x if port else x, hull.position.y - BELOW_M, PAIR_M * (float(pair_of(w)) - 0.5 * float(pairs - 1)))
	return out


## Which pair from the front `w` stands in.
func pair_of(w: RackWing) -> int:
	return floori(0.5 * w.index)


## The wing `hull` flies with.
func of(hull: CapitalShip) -> RackWing:
	return list[clampi(_racks.wing_of(hull), 0, list.size() - 1)]


func of_rack(rack: int) -> RackWing:
	for w: RackWing in list:
		if w.racks.has(rack):
			return w
	return list[0]


func aboard(w: RackWing) -> int:
	var n: int = 0
	for rack: int in w.racks:
		n += 1 if _racks.cradles.states[rack] == CarrierCradles.State.DOCKED else 0
	return n


func ships(w: RackWing) -> Array[CapitalShip]:
	return _racks.craft_out().filter(func(hull: CapitalShip) -> bool: return of(hull) == w)


func out(w: RackWing) -> int:
	return ships(w).size()


## How many of `w` are on their way home from a recall. One whose rack is lost, with no other free, is not.
func returning(w: RackWing) -> int:
	return ships(w).filter(_racks.is_bound_home).size() if w.order == Order.RECALL else 0


func waiting() -> int:
	return list.reduce(func(n: int, w: RackWing) -> int: return n + w.waiting, 0)


## None waits any more but `count` of the first wing.
func set_waiting(count: int) -> void:
	for w: RackWing in list:
		w.waiting = count if w.index == 0 else 0


## The order of the first wing that is out, else of the first.
func order() -> Order:
	for w: RackWing in list:
		if w.waiting > 0 or out(w) > 0:
			return w.order
	return list[0].order


func set_order(wanted: Order) -> void:
	for w: RackWing in list:
		w.order = wanted


## Wings with ships out or about to be.
func flying() -> int:
	return list.filter(func(w: RackWing) -> bool: return w.waiting > 0 or out(w) > 0).size()


## The wing that drops next, null for none.
func next() -> RackWing:
	for w: RackWing in list:
		if w.waiting > 0:
			return w
	return null


## The wing a captain sends next, whole: the one with the most aboard of those with nobody out, the front one of equals; null for none.
func due() -> RackWing:
	var best: RackWing = null
	for w: RackWing in list:
		if w.waiting == 0 and aboard(w) > 0 and (best == null or aboard(w) > aboard(best)) and out(w) == 0:
			best = w
	return best


## `count` more of wing `index` (`ALL`: of all, front first; -1: as many as it has) drop, no more than `room` in all. Returns how many.
func launch(count: int, index: int, room: int) -> int:
	var going: int = 0
	for w: RackWing in list:
		if index != ALL and w.index != index:
			continue
		var n: int = mini(aboard(w) - w.waiting, room - going)
		n = maxi(mini(n, count - going) if count >= 0 else n, 0)
		if n == 0:
			continue
		if w.order == Order.RECALL or (not _racks.auto and w.waiting + out(w) == 0):
			w.order = _racks.default_order()
		w.waiting += n
		going += n
	return going


## Those an order to wing `index` reaches: that one; of `ALL` those out, or every one there is when none is.
func chosen(index: int) -> Array[RackWing]:
	if index != ALL:
		return list.slice(index, index + 1) if index >= 0 else ([] as Array[RackWing])
	var left: Array[RackWing] = list.filter(func(w: RackWing) -> bool: return aboard(w) + out(w) > 0)
	var away: Array[RackWing] = left.filter(func(w: RackWing) -> bool: return w.waiting > 0 or out(w) > 0)
	return left if away.is_empty() else away


func callsign(w: RackWing) -> String:
	return _racks.callsign(w.index)


## How wing `w` stands: `CarrierWings.state`'s keys with `WingPage.states`' own.
func state(w: RackWing) -> Dictionary:
	var hulls: Array[CapitalShip] = ships(w)
	var leaving: int = hulls.filter(_racks.is_leaving).size()
	var marker: Targetable = w.target()
	var hang: int = aboard(w)
	var now: Dictionary = {"callsign": callsign(w), "order": CarrierWing.WORDS[w.order] if hulls.size() + w.waiting > 0 else &"",
			"target": marker.display_name if marker != null else "", "waiting": false, "left": hang + hulls.size(), "aboard": hang - w.waiting,
			"launching": w.waiting + leaving, "out": hulls.size() - leaving, "lost": w.lost, "resting": 0,
			"ready": clampi(_racks.room(), 0, hang - w.waiting), "index": w.index, "full": w.racks.size(),
			"recalled": w.recall.reading(returning(w)), "stuck": NO_RACK if not hulls.is_empty() and _racks.cradles.count_in(CarrierCradles.State.LOST) == _racks.cradles.count() else ""}
	if w.order == Order.FORM_UP:
		now["formed"] = _racks.formed(hulls)
	return now


## The index of the wing named by `word`: its number or its callsign. -2 for none.
func find(word: String) -> int:
	for w: RackWing in list:
		if word == str(w.index) or word == callsign(w).to_lower():
			return w.index
	return -2
