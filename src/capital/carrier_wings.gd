class_name CarrierWings
extends RefCounted
## A capital carrier's fighters as wings that take orders. The hangar (`CapitalHangar.wings`) launches, recovers and counts
## them; this keeps each wing's formation (`CarrierWing`), its order and what its pilots are told.
##
## - **Orders** (`give`), a new one replacing the last at once: ATTACK a target, live for a carrier with a source of them
##   (`target_source`: the player's selection), and defend the ship while there is none; FORM UP in the wing's places round
##   the hull (`CarrierPlaces`); AT WILL, whatever each pilot sees; DEFEND the ship, distances counted from its hull; RECALL.
##   An order that needs fighters out also launches the wing's ready ones aboard, but for forming up. A wing on its way home
##   turns back to a new order, but for the craft already cleared in, which dock.
## - **Without an order** an AI carrier's wing fights at will, and a carrier that flies `by_order` (the player's) has its wings
##   defend it. By order it launches, recalls and refills no wing by itself; a badly hurt fighter still comes home, and rests
##   aboard until its wing is back.
## - **Reach** (`HangarRules`): a wing keeps within 4 km of the hull, one sent at a target within 10 km; past it a fighter comes
##   back to its place. A target beyond that is waited for beside the ship, the order standing.
## - **Places** are dealt by how many wings are out beside the ship and how strong each is, and dealt again when that changes: a wing
##   launches, docks, is sent away or comes back, or loses fighters. A fighter whose place is gone takes the nearest one free.
## - **After a turn** the ship's sides lie elsewhere among its fighters: two wings that would only cross over trade places (`_order`), and
##   every fighter takes the nearest place of its wing.
## - **Losses** close the wing up, and its lowest slot takes a lost lead.
## - A carrier that is gone or dark leads nobody: its wings fight at will.
##
## The pilots fly it in the native brain (`AiContext.carrier_wing`). They are told only when something changed: a wing costs nothing a tick.
## These wings are not the `WingDirector`'s: the player's wing keys, roster, FORM ON ME and gate jump never reach them. Console: `hangar order`.

const Order = CarrierWing.Order
## A fighter this near its place counts as formed up, m.
const FORMED_M: float = 100.0
## Turning faster than the first the ship swings its places away from its fighters, under the second it is steady again, rad/s.
const SWING_RAD_S: float = 0.15
const STEADY_RAD_S: float = 0.03

var hangar: CapitalHangar = null
## The carrier's fighters fly on orders only (the player's ship); else the hangar decides about launches and recalls.
var by_order: bool = false
## `func() -> int`: the hostile's `Targetable` id that an ATTACK follows now, 0 for none (invalid: each order names its own).
var target_source: Callable = Callable()
var list: Array[CarrierWing] = []
## The ship is on its way out: `CarrierLeave` tells the pilots where to fly, not the wings' orders.
var lent: bool = false

var _stands: Array[PackedVector3Array] = []  # by wing: its places round the ship
var _dealt: PackedFloat32Array = PackedFloat32Array()  # what they were dealt for
var _order: Array[int] = []  # the wings' indices in the order they are dealt places: starboard first, then port, above, below
var _seats: Dictionary[int, Vector3] = {}  # fighter's ship instance id -> its own place
var _swung: bool = false  # the ship swung round and is not steady yet
var _led: bool = true  # whether the carrier led its wings when they were last told


func _init(p_hangar: CapitalHangar) -> void:
	hangar = p_hangar
	for k: int in hangar.wing_count():
		var made := CarrierWing.new(k, HangarRules.callsign(hangar.ship.faction, k))
		made.order = default_order()
		list.append(made)
		_order.append(k)


## From now on the carrier's fighters fly on orders only, their targets from `source`.
func fly_by_order(source: Callable) -> void:
	by_order = true
	target_source = source
	hangar.auto = false
	restock()


## The order a wing has until it is given one.
func default_order() -> Order:
	return Order.DEFEND if by_order else Order.AT_WILL


## The stock was filled or emptied: every wing has its share again, what it has out counted in, under no order.
func restock() -> void:
	var left: int = hangar.fighters_aboard()
	for w: CarrierWing in list:
		var share: int = HangarRules.wing_size(hangar.options["wings"], w.index, left + w.crew.size())
		w.strength = share
		w.lost = 0
		w.resting = 0
		left -= maxi(share - w.crew.size(), 0)
		_set_order(w, default_order(), 0)


## Leaves at most `count` fighters aboard; the ship's shuttles stay. For a spawn whose data say how many it carries.
func keep_fighters(count: int) -> void:
	var left: int = count
	for type: Variant in hangar.stock.keys():
		if not HangarCraft.is_fighter(type):
			continue
		var kept: int = mini(int(hangar.stock[type]), left)
		left -= kept
		if kept > 0:
			hangar.stock[type] = kept
		else:
			hangar.stock.erase(type)
	hangar.growth.stocked(count)
	restock()


## Gives wing `index` (-1: every wing) `order`, ATTACK with the target's `Targetable` id where the carrier has no source of
## targets. Returns `{ok, line}`: whether any wing took it, and what to say.
func give(index: int, order: Order, target: int = 0) -> Dictionary:
	if index < -1 or index >= list.size():
		return {"ok": false, "line": "NO SUCH WING"}
	if not hangar.has_power():
		return {"ok": false, "line": "NO POWER"}
	var said := PackedStringArray()
	var ok: bool = false
	for w: CarrierWing in list:
		if index >= 0 and w.index != index:
			continue
		var why: String = _give_one(w, order, target)
		ok = ok or why.is_empty()
		if why.is_empty() or index >= 0:
			said.append("%s: %s" % [w.wing.name.to_upper(), _text_of(w) if why.is_empty() else why])
	_hold_in_play()
	return {"ok": ok, "line": ", ".join(said) if not said.is_empty() else "NO WING CAN"}


## Launches what wing `index` (-1: every wing) has ready aboard, to defend the ship unless it has an order. That calls off a recall:
## those of the wing not cleared in yet turn back. Returns how many.
func launch(index: int = -1) -> int:
	var n: int = 0
	for w: CarrierWing in list:
		if index < 0 or w.index == index:
			if w.order == Order.RECALL and (w.crew.is_empty() or ready_of(w) > 0):
				_give_one(w, default_order(), 0, false)  # it goes out again: its recall is off
			n += _launch_ready(w)
	return n


## How many of wing `w` are on their way home from a recall; of a recall a new threat broke off, those already in a bay's hands, which dock.
func returning_of(w: CarrierWing) -> int:
	var all: bool = w.order == Order.RECALL or hangar.recalling or hangar.launch_held
	return w.crew.size() if all else w.crew.keys().filter(func(key: int) -> bool: return bool(hangar.held_entry(key).get("returning", false))).size()


## How wing `index` stands. `order` is empty while it is all aboard, `target` the live one's name, `waiting` whether that is out of reach,
## `ready` how many a launch sends, `blocked` whether that waits for a clear lane, `recalled` the `RecallCount.reading`, `stuck` why they cannot come home.
func state(index: int) -> Dictionary:
	var w: CarrierWing = list[index]
	var waiting: int = hangar.rules.waiting_of(index)
	var out: int = w.crew.size()
	var left: int = left_of(w)
	return {"callsign": w.wing.name, "order": CarrierWing.WORDS[w.order] if out + waiting > 0 else &"",
			"target": _name_of(w.target_id), "waiting": w.waiting, "left": left, "aboard": maxi(left - out - waiting, 0), "launching": waiting, "out": out,
			"lost": w.lost, "resting": w.resting, "ready": ready_of(w), "blocked": waiting > 0 and hangar.lookout.is_waiting(),
			"recalled": w.recall.reading(returning_of(w)), "stuck": CarrierWing.NO_BAY if out > 0 and hangar.homeward_count() == 0 else ""}


## The fighters wing `w` has left, aboard and out.
func left_of(w: CarrierWing) -> int:
	if by_order:
		return w.strength
	if hangar.wing_is_out(w.index):
		return w.crew.size() + hangar.rules.waiting_of(w.index)
	return HangarRules.wing_size(hangar.options["wings"], w.index, hangar.fighters_aboard())


## Whether `combatant` is out as one of the wings' fighters.
func flies(combatant: Combatant) -> bool:
	return list.any(func(w: CarrierWing) -> bool: return w.crew.has(combatant.ship.get_instance_id()))


## Every wing's order now, for `put_back`.
func orders() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for w: CarrierWing in list:
		out.append({"order": w.order, "target": w.sent_at})
	return out


## The wings fly under `kept` (`orders`) again; nothing is launched for it. One all aboard keeps its own standing.
func put_back(kept: Array[Dictionary]) -> void:
	for w: CarrierWing in list:
		if w.index < kept.size() and not w.crew.is_empty():
			_set_order(w, kept[w.index]["order"] as Order, int(kept[w.index]["target"]))
			if w.order != Order.RECALL:
				for key: int in w.crew:
					if not bool(w.crew[key]["home"]):
						hangar.turn_back(key)
	_hold_in_play()


## How many of the wings' fighters are within `within_m` of their places beside the ship (x), of how many out (y).
func formed_up(within_m: float = FORMED_M) -> Vector2i:
	var count := Vector2i.ZERO
	for w: CarrierWing in list:
		count += Vector2i(formed_of(w, within_m), w.crew.size())
	return count


## How many of wing `w`'s fighters are within `within_m` of their places beside the ship.
func formed_of(w: CarrierWing, within_m: float = FORMED_M) -> int:
	var hull: Transform3D = hangar.carrier().global_transform
	var n: int = 0
	for combatant: Combatant in w.flying():
		var at: Vector3 = hull * place_of(w, combatant)
		n += 1 if combatant.ship.global_position.distance_to(at) <= within_m and not hangar.is_handling(combatant.ship) else 0
	return n


## The place round the ship of wing `w`'s `combatant`, in the carrier's frame.
func place_of(w: CarrierWing, combatant: Combatant) -> Vector3:
	_deal()
	var key: int = combatant.ship.get_instance_id()
	if not _seats.has(key):
		_seat(w)
	return _seats.get(key, Vector3.ZERO)


# --- the hangar tells ------------------------------------------------------------------------------------------------


## Fighter `key` of wing `index` left its cradle: its pilot flies in the wing from the moment it is let go.
func joined(index: int, key: int, combatant: Combatant) -> void:
	var pilot: AiPilot = WingBriefing.pilot_of(combatant)
	if index < 0 or index >= list.size() or pilot == null:
		return
	if pilot.behaviour(&"formation") == null:
		pilot.add_behaviour(AiBehaviour.new(&"formation"))
	WingFit.give_rally(pilot)
	list[index].join(key, combatant)


## Fighter `key` docked, was `lost`, or is the carrier's no more.
func gone(key: int, lost: bool, docked: bool = false) -> void:
	for w: CarrierWing in list:
		if not w.crew.has(key):
			continue
		var entry: Dictionary = w.crew[key]
		w.leave(key)
		_seats.erase(key)
		if docked:
			w.recall.came_in()
			w.resting += 1 if bool(entry["home"]) else 0
			w.relaunch = w.relaunch or (by_order and not bool(entry["home"]) and w.order != Order.RECALL and w.order != Order.FORM_UP and not hangar.jumping)
		else:
			w.lost += 1 if lost else 0
			w.strength = maxi(w.strength - 1, 0)
			var pilot: AiPilot = WingBriefing.pilot_of(entry["combatant"])
			if pilot != null:
				pilot.context.clear_wing()
		if w.crew.is_empty() and hangar.rules.waiting_of(w.index) == 0 and not w.relaunch:
			w.resting = 0
			_set_order(w, default_order(), 0)
	_hold_in_play()


## Whether fighter `key` is to come home by its wing's order.
func called_home(key: int) -> bool:
	for w: CarrierWing in list:
		if w.crew.has(key):
			return w.order == Order.RECALL
	return false


## Fighter `key` is badly hurt and goes home: its wing closes up without it.
func sent_home(key: int) -> void:
	for w: CarrierWing in list:
		if w.crew.has(key) and not bool(w.crew[key]["home"]):
			w.leave(key, true)
			_seats.erase(key)


## The carrier died: nothing is left aboard.
func hull_lost() -> void:
	for w: CarrierWing in list:
		w.strength = w.crew.size()
		w.resting = 0
		w.dirty = true


## Several times a second while anyone is out: targets followed, and the pilots told what changed.
func step() -> void:
	var led: bool = _leads()
	for w: CarrierWing in list:
		if w.relaunch:
			w.relaunch = false
			if w.order != Order.RECALL and not hangar.jumping and not lent:
				_launch_ready(w)
		if w.crew.is_empty() or lent:
			continue
		if w.order == Order.RECALL and not hangar.jumping and hangar.homeward_count() == 0:  # no bay can take them in: they guard the ship instead
			_set_order(w, Order.DEFEND, 0)
		var target: int = _live_target(w)
		var waits: bool = _out_of_reach(target, w.waiting and target == w.target_id)
		if target != w.target_id or waits != w.waiting or led != _led:
			w.target_id = target
			w.waiting = waits
			w.dirty = true
	_led = led
	if not lent:
		_deal()
		_settle()
		for w: CarrierWing in list:
			if w.dirty and not w.crew.is_empty():
				w.dirty = false
				_brief(w, led)
	_hold_in_play()


# --- inside ----------------------------------------------------------------------------------------------------------


# Deals the places again if the wings out are not what they were dealt for: those beside the ship as so many wings, and each sent
# away the place it comes back to, as if it were beside the ship too. Craft still on their way out of a bay count already.
func _deal() -> void:
	var spacing: float = 0.0
	var sizes := PackedInt32Array()
	var away := PackedInt32Array()
	for w: CarrierWing in list:
		spacing = maxf(spacing, w.wing.formation.spacing_m)
		sizes.append(w.flying().size() + hangar.rules.waiting_of(w.index))
		away.append(0 if w.on_the_ship() or w.order == Order.AT_WILL else 1)
	var now := PackedFloat32Array([spacing])
	for k: int in sizes.size():
		now.append(sizes[k] if away[k] == 0 else -sizes[k])
	if now == _dealt:
		return
	_dealt = now
	_stands.resize(list.size())
	var beside: Array[int] = _order.filter(func(k: int) -> bool: return sizes[k] > 0 and away[k] == 0)
	if beside.is_empty():
		_order.sort()  # those that go out next take the first places again
	var dealt: Array[PackedVector3Array] = _dealt_to(beside, sizes, spacing)
	for i: int in beside.size():
		_stands[beside[i]] = dealt[i]
	for k: int in sizes.size():
		if sizes[k] > 0 and away[k] != 0:
			_stands[k] = _dealt_to(beside + ([k] as Array[int]), sizes, spacing)[-1]
	for w: CarrierWing in list:
		w.dirty = w.dirty or not w.crew.is_empty()


# Once the ship has swung round and is steady, nobody changes over who need not: wings on opposite sides of it trade places where that is
# nearer for both together, and every fighter takes the nearest of its wing's places.
func _settle() -> void:
	var rate: float = hangar.carrier().angular_velocity.length()
	if rate > SWING_RAD_S:
		_swung = true
	elif _swung and rate < STEADY_RAD_S:
		_swung = false
		_trade_sides()
		_seats.clear()
		for w: CarrierWing in list:
			w.dirty = w.dirty or not w.crew.is_empty()


# Wings dealt opposite places (`CarrierPlaces.opposite`) take each other's from now on, if they have less far to fly to those.
func _trade_sides() -> void:
	_deal()
	var to_hull: Transform3D = hangar.carrier().global_transform.affine_inverse()
	var beside: Array[int] = _order.filter(func(k: int) -> bool: return not list[k].flying().is_empty() and list[k].on_the_ship())
	for at: int in beside.size():
		var other: int = CarrierPlaces.opposite(beside.size(), at)
		if other <= at:
			continue
		var one: int = beside[at]
		var two: int = beside[other]
		var from_one: Vector3 = to_hull * list[one].middle()
		var from_two: Vector3 = to_hull * list[two].middle()
		var place_one: Vector3 = CarrierPlaces.mean(_stands[one])
		var place_two: Vector3 = CarrierPlaces.mean(_stands[two])
		if from_one.distance_to(place_two) + from_two.distance_to(place_one) < from_one.distance_to(place_one) + from_two.distance_to(place_two):
			var held: int = _order.find(one)
			_order[_order.find(two)] = one
			_order[held] = two
			_dealt.clear()


func _dealt_to(wings: Array[int], sizes: PackedInt32Array, spacing: float) -> Array[PackedVector3Array]:
	var strong := PackedInt32Array()
	for k: int in wings:
		strong.append(sizes[k])
	return CarrierPlaces.deal(hangar.ship.half_extents(), hangar.cradles, strong, spacing)


# Gives each fighter of `w` in formation a place of its own: the one it has while that is still dealt, else the nearest free one, the
# closest pair first.
func _seat(w: CarrierWing) -> void:
	var free: Array = Array(_stands[w.index])
	var without: Array[Combatant] = []
	for combatant: Combatant in w.flying():
		var held: int = free.find(_seats.get(combatant.ship.get_instance_id(), Vector3.INF))
		if held >= 0:
			free.remove_at(held)
		else:
			without.append(combatant)
	var to_hull: Transform3D = hangar.carrier().global_transform.affine_inverse()
	while not without.is_empty() and not free.is_empty():
		var best := Vector2i.ZERO
		var best_m: float = INF
		for i: int in without.size():
			var at: Vector3 = to_hull * without[i].ship.global_position
			for k: int in free.size():
				var m: float = at.distance_squared_to(free[k])
				if m < best_m:
					best = Vector2i(i, k)
					best_m = m
		_seats[without[best.x].ship.get_instance_id()] = free[best.y]
		without.remove_at(best.x)
		free.remove_at(best.y)


# A carrier with fighters beside it, or on orders only, stays in full play until they are aboard; one whose wings fight at will
# may park in the low-attention tier.
func _hold_in_play() -> void:
	hangar.ship.tier_held = list.any(func(w: CarrierWing) -> bool: return not w.crew.is_empty() and (by_order or w.on_the_ship()))


# Gives `w` `order`. Returns why it cannot, or "".
func _give_one(w: CarrierWing, order: Order, target: int, launches: bool = true) -> String:
	if left_of(w) == 0:
		return "LOST"
	var waiting: int = hangar.rules.waiting_of(w.index)
	if (order == Order.FORM_UP or order == Order.RECALL) and w.crew.is_empty() and waiting == 0:
		return "ABOARD"
	if order == Order.RECALL and not w.crew.is_empty():
		if hangar.homeward_count() == 0:
			return CarrierWing.NO_BAY
		w.recall.start(returning_of(w))
	_set_order(w, order, target)
	if order == Order.RECALL:
		hangar.call_off(w.index)
		if w.crew.is_empty():
			_set_order(w, default_order(), 0)
			return ""
		for key: int in w.crew:
			hangar.send_home(key)
		return ""
	if not hangar.jumping:
		hangar.recalling = false
		hangar.calm_for_s = 0.0
	for key: int in w.crew:
		if not bool(w.crew[key]["home"]):
			hangar.turn_back(key)
	if launches and order != Order.FORM_UP:
		_launch_ready(w)
	return ""


func _set_order(w: CarrierWing, order: Order, target: int) -> void:
	w.order = order
	if order != Order.RECALL and not w.crew.is_empty():
		w.recall.call_off()
	w.sent_at = target
	w.target_id = _live_target(w)
	w.waiting = _out_of_reach(w.target_id, false)
	w.dirty = true


# Queues wing `w`'s fighters aboard but the resting ones. An AI carrier's wing goes whole, once, as the hangar counts it.
func _launch_ready(w: CarrierWing) -> int:
	if not by_order:
		return 0 if hangar.wing_is_out(w.index) else hangar.launch_wing(w.index)
	if w.crew.is_empty():
		w.resting = 0
	return hangar.launch_fighters(w.index, ready_of(w))


## The fighters wing `w` has aboard that a launch now would send out: not those already in the queue, nor the hurt ones resting.
func ready_of(w: CarrierWing) -> int:
	if not by_order:
		return 0 if hangar.wing_is_out(w.index) else left_of(w)
	return maxi(w.strength - w.crew.size() - hangar.rules.waiting_of(w.index) - (0 if w.crew.is_empty() else w.resting), 0)


# Whether the carrier can lead its wings: in play and under power.
func _leads() -> bool:
	var hull: Damageable = Damageable.of(hangar.ship)
	return hangar.has_power() and hull != null and hull.is_active() and hangar.ship.targetable != null


# The `Targetable` id wing `w` attacks now, 0 for none in play.
func _live_target(w: CarrierWing) -> int:
	if w.order != Order.ATTACK:
		return 0
	var id: int = int(target_source.call()) if target_source.is_valid() else w.sent_at
	var marker: Targetable = _marker(id)
	var body: Node3D = marker.get_parent() as Node3D if marker != null else null
	var hull: Damageable = Damageable.of(body) if body != null else null
	var far: bool = body != null and body.has_meta(TierDirector.TIER_META)  # flying on in the low-attention tier
	if hull == null or not (hull.is_active() or (far and not hull.hull.destroyed)) \
			or not Factions.is_hostile(hangar.ship.faction, marker.faction_seen_by(hangar.ship.faction)):
		w.sent_at = 0  # a pooled ship comes back under the same id
		return 0
	return id


# Whether target `id` is farther from the hull than a wing sent at one goes; one `waited` for has to come a margin nearer.
func _out_of_reach(id: int, waited: bool) -> bool:
	var reach: Vector2 = HangarRules.reach(hangar.options, true)
	var marker: Targetable = _marker(id)
	return marker != null and reach.x > 0.0 and from_hull(TierDirector.flying_position(marker.get_parent() as Node3D)) > (reach.y if waited else reach.x)


## How far World point `at` is from the carrier's hull (its bounds), m.
func from_hull(at: Vector3) -> float:
	var half: Vector3 = hangar.ship.half_extents()
	var local: Vector3 = hangar.carrier().global_transform.affine_inverse() * at
	return local.distance_to(local.clamp(-half, half))


## The fighter out that is farthest from the hull, m; 0 for none.
func farthest_m() -> float:
	var far_m: float = 0.0
	for w: CarrierWing in list:
		for combatant: Combatant in w.flying():
			far_m = maxf(far_m, from_hull(combatant.ship.global_position))
	return far_m


# Tells every fighter of `w` in formation its order. Beside the ship the carrier leads and each has its own place in its frame;
# away from it they form on their own leader. A carrier that cannot lead (`led` false) leaves them to fight at will.
func _brief(w: CarrierWing, led: bool) -> void:
	var beside: bool = led and w.on_the_ship()
	var flying: Array[Combatant] = w.flying()
	var ids := PackedInt64Array()
	for combatant: Combatant in flying:
		ids.append(combatant.targetable.get_instance_id())
	_seat(w)
	var reach: Vector2 = HangarRules.reach(hangar.options, w.order == Order.ATTACK and not beside) if led else Vector2.ZERO
	var kept_by: int = hangar.ship.targetable.get_instance_id() if reach.x > 0.0 else 0
	for combatant: Combatant in flying:
		var pilot: AiPilot = WingBriefing.pilot_of(combatant)
		if pilot == null:
			continue
		var ctx: AiContext = _join_mates(pilot, combatant, ids)
		ctx.leader_target_id = w.target_id if not w.waiting else 0
		ctx.order = _pilot_order(w, beside)
		ctx.leader_id = hangar.ship.targetable.get_instance_id() if beside else ids[0]
		ctx.has_slot = beside or combatant.targetable.get_instance_id() != ids[0]
		var home: Vector3 = _seats.get(combatant.ship.get_instance_id(), Vector3.ZERO)
		ctx.slot_offset = home if beside else w.place_by_lead(combatant)
		ctx.keep_near(kept_by, reach.x, reach.y, home)
		# Told to form up, an evading fighter turns back in time; the hull's own length comes on top.
		ctx.leash_m = FlightRules.shared().cohesion_m + hangar.ship.half_extents().z if ctx.order == AiContext.Order.FORM_ON_ME else 0.0


## Tells `combatant` to fly `place` in `carrier`'s frame and fight nobody; `ids` are the `Targetable` ids of all who do.
static func tell_place(combatant: Combatant, carrier: CapitalBody, place: Vector3, ids: PackedInt64Array) -> void:
	var pilot: AiPilot = WingBriefing.pilot_of(combatant)
	if pilot == null or carrier.targetable == null:
		return
	if pilot.behaviour(&"formation") == null:
		pilot.add_behaviour(AiBehaviour.new(&"formation"))
	WingFit.give_rally(pilot)
	var ctx: AiContext = _join_mates(pilot, combatant, ids)
	ctx.leader_target_id = 0
	ctx.order = AiContext.Order.FORM_ON_ME
	ctx.leader_id = carrier.targetable.get_instance_id()
	ctx.has_slot = true
	ctx.slot_offset = place
	ctx.keep_near(0, 0.0, 0.0, Vector3.ZERO)
	ctx.leash_m = FlightRules.shared().cohesion_m + carrier.half_extents().z


# What every pilot of a carrier's wing is told, whatever its order: the others of `ids` are its wing, and how fast it catches up.
static func _join_mates(pilot: AiPilot, combatant: Combatant, ids: PackedInt64Array) -> AiContext:
	var rules: FlightRules = FlightRules.shared()
	var ctx: AiContext = pilot.context
	var mates: PackedInt64Array = ids.duplicate()
	mates.remove_at(mates.find(combatant.targetable.get_instance_id()))
	ctx.wing_ids = mates
	ctx.carrier_wing = true
	ctx.catch_up_m = rules.catch_up_beyond_m
	ctx.catch_up_mps = minf(rules.catch_up_mps, combatant.ship.spec.assist_speed_max_mps) if combatant.ship.spec != null else rules.catch_up_mps
	return ctx


func _pilot_order(w: CarrierWing, beside: bool) -> AiContext.Order:
	if beside:
		return AiContext.Order.FORM_ON_ME if w.order == Order.FORM_UP or w.order == Order.RECALL else AiContext.Order.COVER_ME
	return AiContext.Order.ATTACK_MY_TARGET if w.target_id != 0 else AiContext.Order.ENGAGE_AT_WILL


# What a wing answers to the order it just took.
func _text_of(w: CarrierWing) -> String:
	match w.order:
		Order.ATTACK when w.waiting:
			return "WAITING FOR %s TO COME IN REACH" % _name_of(w.target_id).to_upper()
		Order.ATTACK:
			return "ATTACKING %s" % _name_of(w.target_id).to_upper() if w.target_id != 0 else "NO TARGET, DEFENDING THE SHIP"
		Order.FORM_UP:
			return "FORMING UP"
		Order.AT_WILL:
			return "ENGAGING AT WILL"
		Order.RECALL:
			return "COMING HOME"
	return "DEFENDING THE SHIP" if not w.crew.is_empty() or hangar.rules.waiting_of(w.index) > 0 else "ABOARD"


static func _name_of(id: int) -> String:
	var marker: Targetable = _marker(id)
	return marker.display_name if marker != null else ""


static func _marker(id: int) -> Targetable:
	return instance_from_id(id) as Targetable if id != 0 and is_instance_id_valid(id) else null
