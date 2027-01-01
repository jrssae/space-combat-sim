class_name WarshipRacks
extends Node
## A carrier whose craft are warships: the Drakh carrier and the forty raiders that hang in the recesses of its belly. Each is a capital
## ship of the catalog with its sections, its beam and its own captain, so neither the ship pool nor a dock for small craft can hold it.
## Those aboard are a count, drawn on their racks (`RackLook`); a few real hulls wait behind it (`RackHulls`) for those that go out.
##
## - **How many**: at most `out_most` are out at once (`out_at_once`: the hull's number in `capitals.json`, or a fleet's or a scenario's own
##   for the ship). The rest stay on the racks. A lost one's rack stays empty.
## - **Launch**: they drop straight down out of their recess one after another (`RackFlights`), on the captain's decision as soon as his
##   brain counts a hostile within reach, or on an order. Once one is lost the next goes `relief_s` later, while the threat lasts.
## - **Home**: with nothing hostile near for `calm_s`, when called, badly hurt (its own captain would leave the fight), and before the ship
##   leaves, which waits `wait_s` for them. A raider opens no jump point: one left behind is a ship of its own and looks for a way out.
##   One that comes home is as new for its next sortie, as a carrier's fighters are. With nothing hostile near the ship holds its course
##   until they hang there.
## - **Orders** (`give`): the raiders out are one wing, with a carrier wing's orders. At will and attack are their captains' business; to
##   defend the ship is to screen it; forming up they stand below its keel.
## - **Lost racks**: with the section they stand on go the ships that hang there and one just dropping; one on its way home is turned
##   away. A carrier without power sends nobody and takes nobody in, and those out are on their own.
## - While any is out the carrier stays a real body, however far from the player.
## A child of the ship; `of(ship)` finds it. Console: `hangar`, provider `hangars`.

signal launched(hull: CapitalShip)
signal docked(hull: CapitalShip)
signal turned_away(hull: CapitalShip, reason: String)

const NODE_NAME: StringName = &"WarshipRacks"
const Order = CarrierWing.Order
const LOOK_EVERY_S: float = 0.2
## They leave in this order over the racks (coprime to their number, so neighbors do not go together).
const STRIDE: int = 7

## The most out at once; seconds of calm before they are called home, a leaving ship waits for them, a lost one's relief takes, and between two.
var out_most: int = 4
var calm_s: float = 30.0
var wait_s: float = 90.0
var relief_s: float = 30.0
var gap_s: float = 2.0
## Whether the ship's captain sends and calls them; off for one the player flies.
var auto: bool = true
## `func() -> int`: the `Targetable` id an attack follows (none: the one it was given).
var target_source: Callable = Callable()
## What they are drawn by; null for a ship that never had any aboard.
var look: RackLook = null
var cradles: CarrierCradles = null
var order: Order = Order.AT_WILL
## The last count of hostiles within reach, fighters and warships.
var threat: Vector2i = Vector2i.ZERO
var sent: int = 0
var recoveries: int = 0
var recall_count: RecallCount = RecallCount.new()  # home since they were recalled
var lost: int = 0
var jumping: bool = false

var _ship: CapitalShip = null
var _type: StringName = &""
var _full: int = 0
var _flights: RackFlights = null
var _hulls: RackHulls = null
var _ready_hulls: bool = false
var _waiting: int = 0
var _since_launch_s: float = INF
var _look_in_s: float = 0.0
var _calm_for_s: float = 0.0
var _short_for_s: float = 0.0
var _waited_s: float = 0.0
var _fought: bool = false  # sent some against this threat
var _held: bool = false  # recalled by order: nobody goes until a new threat comes
var _fewest: Vector2i = Vector2i.ZERO
var _order_before: Order = Order.AT_WILL  # what a leaving ship's had, should it stay
var _sent_at: int = 0
var _target_id: int = 0


## The racks of `ship`, or null for a hull whose cradles take small craft. Full, unless hangars are left empty (`stocked_on_spawn`).
static func make(ship: CapitalShip, raw: Array) -> WarshipRacks:
	var type := StringName(str((raw[0] as Dictionary).get("craft", ""))) if not raw.is_empty() and raw[0] is Dictionary else &""
	if not ShipCatalog.is_capital(type):
		return null
	var made: WarshipRacks = JoinedPieces.new() if (raw[0] as Dictionary).get("joined", false) else WarshipRacks.new()
	made.name = NODE_NAME
	made._ship = ship
	made._type = type
	made._set_up(raw)
	return made


## The racks of `ship`, or null.
static func of(ship: Node) -> WarshipRacks:
	return ship.get_node_or_null(NodePath(NODE_NAME)) as WarshipRacks if ship != null else null


## Whether a capital of `type` carries warships on racks, and how many.
static func carried(type: StringName) -> int:
	var launches: Dictionary = CapitalData.hull_entry(String(type)).get("launches", {}) as Dictionary
	var n: int = 0
	for craft: Variant in launches:
		n += int(launches[craft]) if ShipCatalog.is_capital(StringName(str(craft))) else 0
	return n


# --- what others ask of any ship, with racks or without ------------------------------------------------------------------


## `hull` is one of a carrier's and its captain wants out of the fight: it flies home. False for any other, or with no rack to go to.
static func takes_home(hull: CapitalShip) -> bool:
	for node: Node in hull.get_tree().get_nodes_in_group(NODE_NAME):
		var racks := node as WarshipRacks
		if racks._flights.stage_of(hull) >= 0:
			return racks.has_power() and racks._flights.call_home(hull)
	return false


## `ship` is about to leave, or in a funnel, and sends nobody (`on`), or stays.
static func hold_launches(ship: Node, on: bool, recall_too: bool = false) -> void:
	var racks: WarshipRacks = of(ship)
	if racks == null or racks.jumping == on:
		return
	racks.jumping = on
	racks._waited_s = 0.0
	if on:
		racks._waiting = 0
		racks._order_before = racks.order
		if recall_too:
			racks.recall()
	else:
		racks.order = racks._order_before
		racks._command_all()
	racks.set_physics_process(true)


static func is_held(ship: Node) -> bool:
	return of(ship) != null and of(ship).jumping


## Whether a hostile is within `ship`'s reach.
static func has_threat(ship: Node) -> bool:
	return of(ship) != null and of(ship).threat != Vector2i.ZERO


## How many of `ship`'s are still on their way to their racks or could be.
static func awaited(ship: Node) -> int:
	return of(ship).out_count() if of(ship) != null and of(ship).has_racks() else 0


## Nothing hangs on `ship` from now on.
static func empty_of(ship: Node) -> void:
	if of(ship) != null:
		of(ship).empty()


## How many of `ship`'s may be out at once, by the data that placed it (0 or less: its hull's own number).
static func allow(ship: Node, count: int) -> void:
	if of(ship) != null and count > 0:
		of(ship).out_most = count


# --- the ship ------------------------------------------------------------------------------------------------------------


func _set_up(raw: Array) -> void:
	add_to_group(NODE_NAME)
	cradles = CarrierCradles.from_hardpoints(raw)
	for index: int in cradles.count():
		var entry: Dictionary = raw[index]
		var out: Array = entry.get("release", [0.0, -1.0, 0.0])
		cradles.out_axes.append(Vector3(float(out[0]), float(out[1]), float(out[2])).normalized())
		# It hangs upright, its nose down a little: the hardpoint's `up` is the skin's, which looks down.
		var ahead: Array = entry.get("forward", [0.0, 0.0, -1.0])
		cradles.bases[index] = Basis.looking_at(Vector3(float(ahead[0]), float(ahead[1]), float(ahead[2])), Vector3.UP) \
				* Basis(Vector3.RIGHT, deg_to_rad(-float(entry.get("tilt_deg", 0.0))))
	var options: Dictionary = HangarRules.options(_ship.type_id)
	out_most = int(options["out_at_once"])
	calm_s = float(options["calm_s"])
	wait_s = float(options["wait_s"])
	relief_s = float(options["relief_s"])
	gap_s = float(options["launch_gap_s"])
	_flights = RackFlights.new(_ship, cradles, RackHulls.box_of(_type).get_center())
	_flights.launch_m = float(options["clear_m"])
	_flights.released.connect(_on_released)
	_flights.docked.connect(_on_docked)
	_hulls = RackHulls.new(_ship, _type, _on_lost)
	_full = mini(cradles.count(), carried(_ship.type_id))
	if CapitalHangar.stocked_on_spawn:
		restock()


## Every rack that stands and is not kept for one out holds a ship again.
func restock() -> void:
	lost = 0
	var left: int = _full - _flights.ships().size()
	for index: int in cradles.count():
		if cradles.states[index] == CarrierCradles.State.FREE and aboard() < left:
			cradles.set_state(index, CarrierCradles.State.DOCKED)
	if look == null and aboard() > 0:
		look = RackLook.hang(_ship, cradles, _type)
	_show()


func empty() -> void:
	_waiting = 0
	for index: int in cradles.count():
		if cradles.states[index] == CarrierCradles.State.DOCKED:
			cradles.set_state(index, CarrierCradles.State.FREE)
	_show()


func _ready() -> void:
	_ship.section_changed.connect(_on_section_changed)
	_ship.ship_disabled.connect(part.bind(false))
	_ship.damageable.destroyed.connect(func(_info: HitInfo) -> void: _on_carrier_lost())
	_ship.damageable.restored.connect(_on_restored)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _hulls != null:
		_hulls.clear()


## Builds the hulls that may go out, while nobody minds the time it takes.
func prepare() -> void:
	if _ready_hulls or aboard() == 0 or not _ship.is_inside_tree():
		return
	_ready_hulls = true
	_hulls.prepare(mini(out_most, aboard()))


func _physics_process(delta: float) -> void:
	if not _ship.visible:
		return
	prepare()
	_flights.step(delta)
	_since_launch_s += delta
	if _waiting > 0 and _since_launch_s >= gap_s and not _flights.holds_back() and (not has_power() or _hulls.can_send()):
		_launch_one()
	_look_in_s -= delta
	if _look_in_s <= 0.0:
		_decide(LOOK_EVERY_S - _look_in_s)
		_look_in_s = LOOK_EVERY_S
	if out_count() + _waiting == 0 and threat == Vector2i.ZERO and not jumping:
		_fought = false
		set_physics_process(_hulls.missing(self) > 0)


# --- counts --------------------------------------------------------------------------------------------------------------


func aboard() -> int:
	return cradles.count_in(CarrierCradles.State.DOCKED)


## Those off their racks: dropping, out and coming home.
func out_count() -> int:
	return _flights.ships().size()


## Those it has left, aboard and out.
func left() -> int:
	return aboard() + out_count()


func waiting_count() -> int:
	return _waiting


func leaving_count() -> int:
	return _flights.count_in([RackFlights.Stage.LEAVING])


func homeward_count() -> int:
	return _flights.count_in([RackFlights.Stage.HOMING, RackFlights.Stage.DRAWN_IN])


func busy_count() -> int:
	return _flights.count_in([RackFlights.Stage.LEAVING, RackFlights.Stage.DRAWN_IN])


func craft_out() -> Array[CapitalShip]:
	return _flights.ships()


func is_leaving(hull: CapitalShip) -> bool:
	return _flights.stage_of(hull) == RackFlights.Stage.LEAVING


func rack_of(hull: CapitalShip) -> int:
	return _flights.rack_of(hull)


func has_racks() -> bool:
	return cradles.count_in(CarrierCradles.State.LOST) < cradles.count()


func has_power() -> bool:
	return _ship.damage == null or _ship.damage.has_power()


# --- orders --------------------------------------------------------------------------------------------------------------


## Sends `count` more (-1: as many as may be out). Returns how many will go.
func launch(count: int = -1) -> int:
	if jumping or not has_power() or not FleetGroup.is_in_play(_ship) or VortexCover.hides(_ship) or VortexTransits.carries(WorldFrame.of(_ship), _ship):
		return 0  # in a funnel its walls would kill them
	var most: int = mini(out_most - out_count(), aboard()) - _waiting
	var going: int = maxi(mini(count, most) if count >= 0 else most, 0)
	if going > 0:
		_held = false
		_waiting += going
		if order == Order.RECALL:
			order = _default_order()
		recall_count.call_off()
		_stay_real()
		set_physics_process(true)
	return going


## Calls everyone home. Returns how many come.
func recall() -> int:
	_waiting = 0
	if not has_racks() or not has_power():
		return 0
	recall_count.start(out_count() if order == Order.RECALL else 0)
	order = Order.RECALL
	var n: int = 0
	for hull: CapitalShip in _flights.ships():
		n += 1 if _flights.call_home(hull) or _flights.stage_of(hull) == RackFlights.Stage.LEAVING else 0
	return n


## As `recall`, and nobody goes again until a new threat comes or an order says so.
func recall_and_hold() -> int:
	_held = true
	_fewest = threat
	return recall()


## Gives those out `wanted`, an attack with a target's `Targetable` id where nothing else names it. With none out it sends them. Returns
## `{ok, line}` as `CarrierWings.give`.
func give(wanted: Order, target: int = 0) -> Dictionary:
	var why: String = ""
	if not has_power():
		why = "NO POWER"
	elif left() == 0:
		why = "LOST"
	elif out_count() + _waiting == 0 and wanted in [Order.FORM_UP, Order.RECALL]:
		why = "ABOARD"
	elif wanted == Order.RECALL and not has_racks():
		why = "NO RACK LEFT"
	elif out_count() + _waiting == 0 and launch() == 0:
		why = "CANNOT LAUNCH"
	if not why.is_empty():
		return {"ok": false, "line": "%s: %s" % [callsign().to_upper(), why]}
	order = wanted
	_sent_at = target
	if wanted == Order.RECALL:
		recall()
	else:
		recall_count.call_off()
		_target_id = _live_target()
		_command_all()
	return {"ok": true, "line": "%s: %s" % [callsign().to_upper(), CarrierWing.WORDS[wanted]]}


func callsign() -> String:
	return HangarRules.callsign(_ship.faction, 0)


## How the raiders stand as one wing: `CarrierWings.state`'s keys with `WingPage.states`' own.
func state() -> Dictionary:
	var out: int = out_count()
	var marker := instance_from_id(_target_id) as Targetable if order == Order.ATTACK and is_instance_id_valid(_target_id) else null
	var now: Dictionary = {"callsign": callsign(), "order": CarrierWing.WORDS[order] if out + _waiting > 0 else &"",
			"target": marker.display_name if marker != null else "", "waiting": false, "left": left(), "aboard": aboard() - _waiting,
			"launching": _waiting + leaving_count(), "out": out - leaving_count(), "lost": lost, "resting": 0,
			"ready": maxi(mini(out_most - out, aboard()) - _waiting, 0), "index": 0, "full": _full,
			"recalled": recall_count.reading(out if order == Order.RECALL else 0)}
	if order == Order.FORM_UP:
		now["formed"] = _flights.formed_count()
	return now


## The pilot flies the ship: they go and come on orders only, and attack what `source` names.
func fly_by_order(source: Callable) -> void:
	auto = false
	target_source = source
	order = _default_order()


func on_threat(fighters: int, warships: int) -> void:
	threat = Vector2i(maxi(fighters, 0), maxi(warships, 0))
	if _held and HangarRules.new_threat(threat.x, threat.y, _fewest):
		_held = false
	_fewest = _fewest.min(threat)
	set_physics_process(true)


## Before a jump: those out are called home. True once the ship need not wait for any.
func ready_to_jump() -> bool:
	hold_launches(_ship, true, true)
	return out_count() == 0 or not has_racks() or _waited_s >= wait_s


## The ship and those out part for good: each is a ship of its own from now on, and with `follows` looks for a way out as its carrier did.
func part(follows: bool) -> void:
	_waiting = 0
	_flights.steady(false)
	var core: Object = _ship.surfaces.core
	for hull: CapitalShip in _flights.ships():
		if _flights.stage_of(hull) == RackFlights.Stage.DRAWN_IN and follows:
			_on_home(hull)  # it is as good as aboard
			continue
		_flights.let_fly(hull)
		_flights.forget(hull)
		_charge(hull, false)
		_hulls.let_go(hull)
		if core != null and is_instance_valid(core):
			core.capital_set_orders(hull.get_instance_id(), 0, 0, false, follows)
	_ship.tier_held = false


## Everything of this carrier's that still flies out of play, for a fleet that is taken out of the scene.
func take_in_all() -> void:
	for hull: CapitalShip in _flights.ships():
		_flights.forget(hull)
		_hulls.put_away(hull)


# --- inside --------------------------------------------------------------------------------------------------------------


func _default_order() -> Order:
	return Order.AT_WILL if auto else Order.DEFEND


func _launch_one() -> void:
	var index: int = -1
	for k: int in cradles.count():
		var at: int = k * STRIDE % cradles.count()
		if cradles.states[at] == CarrierCradles.State.DOCKED:
			index = at
			break
	var hull: CapitalShip = null
	if index >= 0 and has_power():
		hull = _hulls.bring_in(_ship.global_transform.orthonormalized() * cradles.docked_transform(index, RackHulls.box_of(_type).get_center()),
				_ship.linear_velocity)
	if hull == null:
		_waiting = 0
		return
	_waiting -= 1
	_since_launch_s = 0.0
	sent += 1
	cradles.set_state(index, CarrierCradles.State.BUSY)
	_flights.launch(hull, index)
	_show()


func _on_released(hull: CapitalShip) -> void:
	_command(hull)
	launched.emit(hull)


func _on_docked(hull: CapitalShip) -> void:
	recoveries += 1
	recall_count.came_in()
	_charge(hull, false)
	_hulls.put_away(hull)
	_show()
	docked.emit(hull)


# `hull`, being drawn in, is on its rack at once.
func _on_home(hull: CapitalShip) -> void:
	var index: int = _flights.rack_of(hull)
	_flights.forget(hull)
	cradles.set_state(index, CarrierCradles.State.DOCKED)
	_on_docked(hull)


# What `hull` does now, by the order. One being drawn in or dropping is told when it is let go.
func _command(hull: CapitalShip) -> void:
	if order == Order.RECALL or jumping:
		_flights.call_home(hull)
		return
	if order == Order.FORM_UP:
		_flights.form_up(hull)
		return
	_flights.turn_back(hull)
	if _flights.stage_of(hull) != RackFlights.Stage.OUT:
		return
	var marker := instance_from_id(_target_id) as Targetable if order == Order.ATTACK and is_instance_id_valid(_target_id) else null
	_charge(hull, order == Order.DEFEND or (order == Order.ATTACK and marker == null))
	hull.surfaces.core.capital_set_orders(hull.get_instance_id(), marker.get_parent().get_instance_id() if marker != null else 0, 0, marker != null, false)


func _command_all() -> void:
	for hull: CapitalShip in _flights.ships():
		_command(hull)
	set_physics_process(true)


# Whether `hull` screens its carrier.
func _charge(hull: CapitalShip, on: bool) -> void:
	if on == hull.has_meta(&"capital_charge"):
		return
	if on:
		hull.set_meta(&"capital_charge", _ship.get_instance_id())
	else:
		hull.remove_meta(&"capital_charge")
	var brains: CapitalBrains = CapitalBrains.of(WorldFrame.of(_ship))
	if brains != null:
		brains.refresh(hull)


func _live_target() -> int:
	return int(target_source.call()) if target_source.is_valid() else _sent_at


func _decide(passed_s: float) -> void:
	_flights.look()
	_hulls.make_up(self, passed_s)
	_flights.steady(threat == Vector2i.ZERO and homeward_count() > 0)
	_stay_real()
	if order == Order.ATTACK and _live_target() != _target_id:
		_target_id = _live_target()
		_command_all()
	_waited_s += passed_s if jumping else 0.0
	if jumping or not auto or not has_power():
		return
	if threat == Vector2i.ZERO:
		_calm_for_s += passed_s
		if _calm_for_s >= calm_s and order != Order.RECALL and out_count() + _waiting > 0:
			recall()
			_fought = false
		return
	_calm_for_s = 0.0
	if _held:
		return
	if order == Order.RECALL:  # a fight again before they were home
		order = _default_order()
		_command_all()
	var short: bool = out_count() + _waiting < mini(out_most, left())
	_short_for_s = _short_for_s + passed_s if short else 0.0
	if short and (not _fought or _short_for_s >= relief_s):
		_fought = launch() > 0 or _fought
		_short_for_s = 0.0


# A far carrier is only a row, whose racks nobody can leave: it is a real body while any is out.
func _stay_real() -> void:
	_ship.tier_held = out_count() + _waiting > 0
	if _ship.tier_held and _ship.is_tier_parked() and TierDirector.current() != null:
		TierDirector.current().promote_body(_ship.get_instance_id())


func _on_lost(hull: CapitalShip) -> void:
	if _flights.stage_of(hull) < 0:
		return
	_flights.forget(hull)
	_charge(hull, false)
	_hulls.spend(hull)
	lost += 1


func _on_section_changed(section: String, state_now: int) -> void:
	if state_now != CapitalSection.State.DISABLED and state_now != CapitalSection.State.DESTROYED:
		return
	var gone: PackedInt32Array = cradles.on_section(section)
	for index: int in gone:
		lost += 1 if cradles.states[index] == CarrierCradles.State.DOCKED else 0
		cradles.lose(index)
	for hull: CapitalShip in _flights.ships():
		if not gone.has(_flights.rack_of(hull)):
			continue
		if _flights.stage_of(hull) == RackFlights.Stage.LEAVING:
			hull.damageable.kill(HitInfo.CAUSE_CARRIER_LOST)
		elif _flights.stage_of(hull) != RackFlights.Stage.OUT and _flights.stage_of(hull) != RackFlights.Stage.FORMING:
			_flights.let_fly(hull)
			if not _flights.call_home(hull):
				turned_away.emit(hull, "%s has lost its racks" % _ship.targetable.display_name)
	_waiting = mini(_waiting, aboard())
	if not has_racks() and order == Order.RECALL:
		order = _default_order()
		_command_all()
	_show()


func _on_carrier_lost() -> void:
	part(false)
	empty()


func _on_restored() -> void:
	cradles.mend()
	for hull: CapitalShip in _flights.ships():
		cradles.set_state(_flights.rack_of(hull), CarrierCradles.State.BUSY)


func _show() -> void:
	if look != null:
		look.match_racks(cradles)
