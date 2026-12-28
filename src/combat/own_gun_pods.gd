class_name OwnGunPods
extends Node
## The orders the player gives a freighter whose cargo pods hide turrets (`GunPods`), the only ones that open them: OPEN PODS or SHUT PODS in
## one press, and TURRETS for all its guns as a warship's (`TurretOrders`): on my target, cease fire, at will. `OwnShipOrders`' child, which
## shows them on the comms menu's "Your ship", on the HUD and in its console command. An order ends with another, a change of ship or a
## respawn.

## What the HUD says for a moment after an order.
signal said(text: String)

## What an entry's payload starts with; the rest is `<ship's instance id>:<system>:<order>`.
const PAYLOAD_PREFIX: String = "gunpods:"
const PODS: String = "pods"
const TURRETS: String = "turrets"
const OPEN: int = 1
const SHUT: int = 0
const WORDS: Dictionary[String, int] = {"open": OPEN, "shut": SHUT}
## The HUD's rows are read again this often, and at once after an order.
const STATUS_EVERY_S: float = 0.25

var services: GameServices = null

var _order: TurretOrders.Order = TurretOrders.Order.AT_WILL
var _watched: GunPods = null
var _rows: Array[Dictionary] = []
var _rows_at_s: float = -INF


## The pods of the ship the player flies, null in any other ship.
func aboard() -> GunPods:
	return services.combatant.gun_pods if services != null and services.combatant != null and is_instance_valid(services.ship) else null


## Once a tick: the core is told the orders each time, since it may be a new one.
func step() -> void:
	var pods: GunPods = aboard()
	if pods != _watched:
		if _watched != null and _watched.pod_lost.is_connected(_on_pod_lost):
			_watched.pod_lost.disconnect(_on_pod_lost)
		_watched = pods
		_order = TurretOrders.Order.AT_WILL
		if pods != null:
			pods.pod_lost.connect(_on_pod_lost)
	if pods != null:
		pods.push()


## The body the turrets that bear go for without the trigger: `target`'s when they are ordered on it, else 0.
func standing_target(target: Dictionary) -> int:
	return int(target["body"]) if aboard() != null and _order == TurretOrders.Order.MY_TARGET and not target.is_empty() else 0


func order() -> TurretOrders.Order:
	return _order


## Opens the pods or shuts them. Returns whether there is one left to.
func order_pods(open: bool) -> bool:
	var pods: GunPods = aboard()
	_rows_at_s = -INF
	if pods == null or not pods.order_open(open):
		said.emit("pods: none left" if pods != null else "pods: this ship has none")
		return false
	said.emit("pods: %s" % ("opening" if open else "shutting"))
	return true


## Orders every gun aboard; `target_name` is the hostile selected, "" for none.
func order_turrets(order_now: TurretOrders.Order, target_name: String) -> bool:
	var pods: GunPods = aboard()
	if pods == null:
		return false
	_order = order_now
	_rows_at_s = -INF
	pods.hold_fire(order_now == TurretOrders.Order.CEASE_FIRE)
	var line: String = "holding fire" if order_now == TurretOrders.Order.CEASE_FIRE else "firing at will"
	if order_now == TurretOrders.Order.MY_TARGET:
		line = "no hostile selected, firing at will" if target_name.is_empty() else "on %s" % target_name
	said.emit("turrets: %s" % line)
	return true


## A respawn: the ship is as new.
func forget() -> void:
	_order = TurretOrders.Order.AT_WILL
	_rows_at_s = -INF


## The entries of the ship's ring: the pods first, so the send button at once opens or shuts them.
func entries(target_name: String) -> Array[Dictionary]:
	var pods: GunPods = aboard()
	var out: Array[Dictionary] = []
	if pods == null:
		return out
	if pods.left() > 0:
		out.append(pods_entry(pods))
	out.append({"label": "TURRETS", "sub": TurretOrders.NAMES[_order], "detail": "Orders for the guns that fire by themselves, in the pods and out",
			"page": {"title": "TURRETS", "entries": turret_ring(target_name)}})
	return out


## The entry that opens `pods` in one press, or shuts them when they are ordered open; how they stand is under it.
func pods_entry(pods: GunPods) -> Dictionary:
	return {"label": "SHUT PODS" if pods.ordered_open else "OPEN PODS", "sub": "now %s" % GunPods.STATE_NAMES[pods.state()],
			"detail": "The guns fold away; raiders see a freighter again" if pods.ordered_open else "The guns come out; raiders see a warship",
			"payload": _payload(PODS, SHUT if pods.ordered_open else OPEN)}


func turret_ring(target_name: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for each: TurretOrders.Order in CapitalPage.TURRET_RING:
		var sub: String = "now" if each == _order else ""
		var detail: String = CapitalPage.TURRET_DETAILS[each]
		if each == TurretOrders.Order.MY_TARGET and target_name.is_empty():
			sub = "now: none selected" if each == _order else "none selected"
		elif each == TurretOrders.Order.MY_TARGET:
			detail = "%s; guns that cannot bear pick their own" % target_name
		out.append({"label": TurretOrders.NAMES[each].to_upper(), "sub": sub, "detail": detail, "payload": _payload(TURRETS, each)})
	return out


static func is_payload(value: Variant) -> bool:
	return value is String and (value as String).begins_with(PAYLOAD_PREFIX)


## Carries out an entry's payload; one for a ship no longer flown does nothing.
func run_payload(payload: String, target_name: String) -> void:
	var parts: PackedStringArray = payload.trim_prefix(PAYLOAD_PREFIX).split(":")
	if aboard() == null or parts.size() < 3 or parts[0].to_int() != services.ship.get_instance_id():
		return
	if parts[1] == PODS:
		order_pods(parts[2].to_int() == OPEN)
	elif parts[1] == TURRETS:
		order_turrets(parts[2].to_int() as TurretOrders.Order, target_name)


## The HUD's rows: the turrets with their order, the interceptors and the pods.
func rows(has_target: bool) -> Array[Dictionary]:
	var pods: GunPods = aboard()
	if pods == null:
		return []
	if absf(SimClock.now() - _rows_at_s) >= STATUS_EVERY_S:
		_rows_at_s = SimClock.now()
		_rows = CapitalStatus.rows(_counts(), _order, has_target)
		_rows.append(CapitalStatus.row("PODS", pods.left(), pods.count(), GunPods.STATE_NAMES[pods.state()].to_upper(), false))
	return _rows


# `CapitalStatus.Count`s of the ship's own mounts.
func _counts() -> PackedInt64Array:
	var out: PackedInt64Array = CapitalStatus.NONE.duplicate()
	var sim: SimCore = SimCore.current()
	var core: Object = sim.core if sim != null else null
	var focus: int = int(core.turret_focus(services.ship.get_instance_id())) if core != null else 0
	for mount: TurretMount in services.combatant.turrets:
		var works: int = 0 if mount.knocked_out else 1
		if mount.grid_kind == TurretMount.SHIP_BATTERY:
			out[CapitalStatus.Count.INTERCEPTORS] += 1
			out[CapitalStatus.Count.INTERCEPTORS_WORKING] += works
			continue
		var aimed_at: int = int(core.turret_state(mount.slot()).get("aimed_at", 0)) if core != null else 0
		out[CapitalStatus.Count.TURRETS] += 1
		out[CapitalStatus.Count.WORKING] += works
		out[CapitalStatus.Count.ENGAGED] += 1 if works == 1 and aimed_at != 0 else 0
		out[CapitalStatus.Count.BEARING] += 1 if works == 1 and focus != 0 and aimed_at == focus else 0
	return out


func describe() -> String:
	var pods: GunPods = aboard()
	return "none" if pods == null else "%s, %d of %d left" % [GunPods.STATE_NAMES[pods.state()], pods.left(), pods.count()]


func _on_pod_lost(_pod: String) -> void:
	_rows_at_s = -INF
	said.emit("pod shot off: %d left" % _watched.left())


func _payload(system: String, value: int) -> String:
	return "%s%d:%s:%d" % [PAYLOAD_PREFIX, services.ship.get_instance_id(), system, value]
