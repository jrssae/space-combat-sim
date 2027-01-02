class_name WarshipRacks
extends RackStock
## A carrier whose craft are warships: the Drakh carrier and the forty raiders that hang in the recesses of its belly. Each is a capital
## ship of the catalog with its sections, its beam and its own captain, so neither the ship pool nor a dock for small craft can hold it.
## Those aboard are a count, drawn on their racks (`RackLook`); a few real hulls wait behind it (`RackHulls`) for those that go out.
##
## - **Wings** (`RackWings`): a row of recesses is a wing, the front row the first, each with its own order.
## - **How many**: a captain has at most `out_most` out at once (`out_at_once`: the hull's number in `capitals.json`, or a fleet's or a
##   scenario's own for the ship); a pilot as many as there are. The rest stay on the racks. A lost one's rack stays empty.
## - **Launch**: a wing drops straight down out of its recesses together, the next `gap_s` after it (`RackFlights`), on the captain's
##   decision as soon as his brain counts a hostile within reach, or on an order. He sends whole wings: once one is lost or back aboard the
##   next goes `relief_s` later, while the threat lasts.
## - **Home**: with nothing hostile near for `calm_s`, when called, badly hurt (its own captain would leave the fight), and before the ship
##   leaves, which waits `wait_s` for them. A raider opens no jump point: one left behind is a ship of its own and looks for a way out.
##   One that comes home is as new for its next sortie, as a carrier's fighters are. With nothing hostile near the ship holds its course
##   until they hang there.
## - **Orders** (`give`): a carrier wing's. At will and attack are their captains' business; to defend the ship is to go for whoever comes
##   within its reach and to stand in formation below its keel while nobody does.
## - **A jump**: those out go through the ship's point with it, in formation (`RackJump`).
## - **Lost racks**: with the section they stand on go the ships that hang there and one just dropping; one on its way home is turned
##   away. A carrier without power sends nobody and takes nobody in, and those out are on their own.
## - While any is out the carrier stays a real body, however far from the player.
## A child of the ship; `of(ship)` finds it. Console: `hangar`, provider `hangars`.

signal launched(hull: CapitalShip)
signal docked(hull: CapitalShip)
signal turned_away(hull: CapitalShip, reason: String)

const NODE_NAME: StringName = &"WarshipRacks"
const LOOK_EVERY_S: float = 0.2
const ALL: int = RackWings.ALL
## Those at will with nobody in sight are looked at this often, s.
const IDLE_EVERY_S: float = 1.0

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


## `ship` is about to leave, or in a funnel, and sends nobody (`on`), or stays. `recall_too`: those out come with it.
static func hold_launches(ship: Node, on: bool, recall_too: bool = false) -> void:
	var racks: WarshipRacks = of(ship)
	if racks == null:
		return
	if racks.jumping != on:
		racks.jumping = on
		racks._waited_s = 0.0
		if on:
			racks.call_off_launches()
		for w: RackWing in racks.wings.list:
			if on:
				w.order_before = w.order
			else:
				w.order = w.order_before
		if not on:
			racks._command_all()
	if on and recall_too:
		racks.come_along()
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
	_flights.pull_mps2 = float(options["draw_mps2"])
	_flights.released.connect(_on_released)
	_flights.docked.connect(_on_docked)
	wings = RackWings.new(self, options["wings"])
	if wings.list.size() > 1:
		_flights.places = wings.flank_places(_ship.outline())
	_hulls = RackHulls.new(_ship, _type, _on_lost)
	_jump = RackJump.new(self, _ship, _flights)
	_full = mini(cradles.count(), carried(_ship.type_id))
	if CapitalHangar.stocked_on_spawn:
		restock()


func _ready() -> void:
	_ship.section_changed.connect(_on_section_changed)
	_ship.ship_disabled.connect(part.bind(false))
	_ship.damageable.destroyed.connect(func(_info: HitInfo) -> void: _on_carrier_lost())
	_ship.damageable.restored.connect(_on_restored)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _hulls != null:
		_hulls.clear()


func _physics_process(delta: float) -> void:
	if not _ship.visible:
		return
	prepare()
	_hulls.work()
	_flights.step(delta)
	_since_launch_s += delta
	if _waiting > 0 and _since_launch_s >= gap_s and not _flights.holds_back() and (not has_power() or _hulls.can_send(wings.next().waiting)):
		_launch_next()
	_look_in_s -= delta
	if _look_in_s <= 0.0:
		_decide(LOOK_EVERY_S - _look_in_s)
		_look_in_s = LOOK_EVERY_S
	if out_count() + _waiting == 0 and threat == Vector2i.ZERO and not jumping:
		_fought = false
		set_physics_process(_hulls.is_working() or _hulls.missing(self) > 0)


# --- orders --------------------------------------------------------------------------------------------------------------


## Sends `count` more (-1: as many as may be out) of wing `index` (`ALL`: front row first). Returns how many will go.
func launch(count: int = -1, index: int = ALL) -> int:
	if stop.turns_away(_ship, jumping, index) or not has_power() or not FleetGroup.is_in_play(_ship) or VortexCover.hides(_ship) or VortexTransits.carries(WorldFrame.of(_ship), _ship):
		return 0  # in a funnel its walls would kill them
	var going: int = wings.launch(count, index, room())
	if going > 0:
		_held = false
		_stay_real()
		set_physics_process(true)
	return going


## Those still waiting to launch stay on their racks: the ship jumps.
func call_off_launches() -> void:
	for w: RackWing in wings.list:
		stop.note(w.index, w.waiting)
		w.waiting = 0


## Calls wing `index` (`ALL`: everyone) home. Returns how many come.
func recall(index: int = ALL) -> int:
	var called: Array[RackWing] = wings.list if index == ALL else wings.chosen(index)
	for w: RackWing in called:
		w.waiting = 0
	if not has_racks() or not has_power():
		return 0
	var n: int = 0
	for w: RackWing in called:
		w.recall.start(wings.out(w) if w.order == Order.RECALL else 0)
		w.order = Order.RECALL
		for hull: CapitalShip in wings.ships(w):
			n += 1 if _flights.call_home(hull) or _flights.stage_of(hull) == RackFlights.Stage.LEAVING else 0
	return n


## As `recall`, and nobody goes again until a new threat comes or an order says so.
func recall_and_hold() -> int:
	_held = true
	_fewest = threat
	return recall()


## Gives wing `index` `wanted` (`ALL`: those out, or all with none out), an attack with a target's `Targetable` id where nothing else names
## it. A wing aboard goes out for it. Returns `{ok, line}` as `CarrierWings.give`.
func give(wanted: Order, target: int = 0, index: int = ALL) -> Dictionary:
	var chosen: Array[RackWing] = wings.chosen(index)
	var label: String = wings.callsign(chosen[0]).to_upper() if chosen.size() == 1 else "ALL WINGS"
	var why: String = "NO POWER" if not has_power() else "LOST"
	var took: bool = false
	for w: RackWing in chosen if has_power() else ([] as Array[RackWing]):
		var refused: String = _give(w, wanted, target)
		took = took or refused.is_empty()
		why = refused if why == "LOST" or refused.is_empty() else why
	return {"ok": took, "line": "%s: %s" % [label, CarrierWing.WORDS[wanted] if took else StringName(why)]}


# Wing `w` has `wanted` from now on: "", or why not.
func _give(w: RackWing, wanted: Order, target: int) -> String:
	var flies: bool = w.waiting + wings.out(w) > 0
	if wings.aboard(w) + wings.out(w) == 0:
		return "LOST"
	if not flies and wanted in [Order.FORM_UP, Order.RECALL]:
		return "ABOARD"
	if wanted == Order.RECALL and not has_racks():
		return RackWings.NO_RACK
	if not flies and launch(-1, w.index) == 0:
		return "CANNOT LAUNCH"
	w.order = wanted
	w.sent_at = target
	if wanted == Order.RECALL:
		recall(w.index)
	else:
		w.target_id = _live_target(w)
		_command_wing(w)
	return ""


func callsign(index: int = 0) -> String:
	return HangarRules.callsign(_ship.faction, index)


## How the wings that have or had ships stand, for `WingPage.states`.
func states() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for w: RackWing in wings.list:
		var now: Dictionary = wings.state(w)
		if int(now["left"]) + int(now["lost"]) > 0 or (now["recalled"] as Vector2i).y > 0:
			out.append(now)
	return out


func describe() -> String:
	return RackConsole.describe(self)


## The pilot flies the ship: they go and come on orders only, all of them if they are told to, and attack what `source` names.
func fly_by_order(source: Callable) -> void:
	auto = false
	out_most = _full
	target_source = source
	order = default_order()


func on_threat(fighters: int, warships: int) -> void:
	var calm: bool = threat == Vector2i.ZERO
	threat = Vector2i(maxi(fighters, 0), maxi(warships, 0))
	if _held and HangarRules.new_threat(threat.x, threat.y, _fewest):
		_held = false
	_fewest = _fewest.min(threat)
	if calm != (threat == Vector2i.ZERO):
		_on_calm_changed()
	set_physics_process(true)


## Before a jump in peace: those out are called home. True once the ship need not wait for any.
func ready_to_jump() -> bool:
	hold_launches(_ship, true)
	if order != Order.RECALL:
		recall()
	return out_count() == 0 or not has_racks() or _waited_s >= wait_s


## The ship leaves with its fighters formed up: those out take their places beside it, but for a wing that was called home.
func come_along() -> void:
	if auto:
		for w: RackWing in wings.list:
			w.order = w.order_before
	_command_all()


## How many of those out are where they go through the ship's point from (x), and how many it waits for (y).
func along() -> Vector2i:
	var hulls: Array[CapitalShip] = _flights.ships()
	return Vector2i(hulls.filter(_flights.is_formed.bind(CarrierLeave.CLOSE_M)).size(), hulls.size()) if has_racks() else Vector2i.ZERO


func jump() -> RackJump:
	return _jump


## The ship and those out part for good: each is a ship of its own from now on, and with `follows` looks for a way out as its carrier did.
## A pilot's ship comes back from its jump, and those out are still its own.
func part(follows: bool) -> void:
	if follows and _ship.pilot != null:
		return
	_waiting = 0
	_flights.steady(false)
	var core: Object = _ship.surfaces.core
	for hull: CapitalShip in _flights.ships():
		if follows and _flights.stage_of(hull) in [RackFlights.Stage.DRAWN_IN, RackFlights.Stage.AWAY]:
			take_in(hull)  # it is as good as aboard
			continue
		_flights.let_fly(hull)
		_forget(hull)
		_charge(hull, false)
		_hulls.let_go(hull)
		if core != null and is_instance_valid(core):
			core.capital_set_orders(hull.get_instance_id(), 0, 0, false, follows)
	_ship.tier_held = false


## Everything of this carrier's that still flies out of play, for a fleet that is taken out of the scene.
func take_in_all() -> void:
	for hull: CapitalShip in _flights.ships():
		_forget(hull)
		_hulls.put_away(hull)


## `hull` is on its rack at once.
func take_in(hull: CapitalShip) -> void:
	var index: int = _flights.rack_of(hull)
	var wing: int = _flights.wing_of(hull)
	_forget(hull)
	cradles.set_state(index, CarrierCradles.State.DOCKED)
	_on_docked(hull, wing)


## `hull` is out of its funnel, or never went in: it has its orders again.
func take_back(hull: CapitalShip) -> void:
	_flights.let_fly(hull)
	_command(hull)


# --- inside --------------------------------------------------------------------------------------------------------------


## What a wing that goes out is told where nobody says.
func default_order() -> Order:
	return Order.AT_WILL if auto else Order.DEFEND


# The next wing drops, as many of it as were asked for and as there are hulls for.
func _launch_next() -> void:
	var w: RackWing = wings.next()
	for index: int in w.racks:
		if w.waiting == 0 or cradles.states[index] != CarrierCradles.State.DOCKED:
			continue
		if has_power() and not _hulls.can_send():
			return
		var hull: CapitalShip = null
		if has_power():
			hull = _hulls.bring_in(_ship.global_transform.orthonormalized() * cradles.docked_transform(index, RackHulls.box_of(_type).get_center()),
					_ship.linear_velocity)
		if hull == null:
			break
		w.waiting -= 1
		_since_launch_s = 0.0
		sent += 1
		cradles.set_state(index, CarrierCradles.State.BUSY)
		_flights.launch(hull, index, w.index)
		_show()
		if w.waiting == 0:
			return
	w.waiting = 0


func _on_released(hull: CapitalShip) -> void:
	_command(hull)
	launched.emit(hull)


func _on_docked(hull: CapitalShip, wing: int) -> void:
	recoveries += 1
	wings.list[maxi(wing, 0)].recall.came_in()
	_charge(hull, false)
	_hulls.put_away(hull)
	_show()
	docked.emit(hull)


func _forget(hull: CapitalShip) -> void:
	_flights.forget(hull)
	_jump.forget(hull)


# What `hull` does now, by its wing's order. One being drawn in or dropping is told when it is let go.
func _command(hull: CapitalShip) -> void:
	var w: RackWing = wings.of(hull)
	if w.order == Order.RECALL or not jumping and _is_badly_hurt(hull):
		_flights.call_home(hull)
		return
	var marker: Targetable = w.target()
	var guards: bool = w.order == Order.DEFEND or w.order == Order.ATTACK and marker == null
	if jumping or w.order == Order.FORM_UP or guards and threat == Vector2i.ZERO:
		_flights.form_up(hull)
		return
	_flights.turn_back(hull)
	if _flights.stage_of(hull) == RackFlights.Stage.OUT:
		hull.surfaces.core.capital_set_orders(hull.get_instance_id(), marker.get_parent().get_instance_id() if marker != null else 0, 0,
				guards or marker != null, false)


func _command_wing(w: RackWing) -> void:
	for hull: CapitalShip in wings.ships(w):
		_command(hull)
	set_physics_process(true)


func _command_all() -> void:
	for hull: CapitalShip in _flights.ships():
		_command(hull)
	set_physics_process(true)


# The first hostile is within reach, or the last one gone: those that defend the ship go, or come back.
func _on_calm_changed() -> void:
	_command_all()


# One in formation has no captain at the helm to turn for home: it goes when one on its own would.
func _is_badly_hurt(hull: CapitalShip) -> bool:
	return has_racks() and hull.damageable.hull.fraction() < float(CapitalData.table("capital_brain").get("withdraw_hull", 0.3))


# Those at will stand beside the ship while nobody is in sight, rather than stay behind as it flies on; the badly hurt go home.
func _call_idle() -> void:
	var brains: CapitalBrains = CapitalBrains.of(WorldFrame.of(_ship))
	for hull: CapitalShip in _flights.ships() if brains != null and not jumping else ([] as Array[CapitalShip]):
		if _is_badly_hurt(hull):
			_flights.call_home(hull)
			continue
		if wings.of(hull).order != Order.AT_WILL:
			continue
		var sees: bool = threat != Vector2i.ZERO or int(brains.brain_state(hull).get("target", 0)) != 0
		if sees and _flights.stage_of(hull) == RackFlights.Stage.FORMING:
			_command(hull)
		elif not sees and _flights.stage_of(hull) == RackFlights.Stage.OUT:
			_flights.form_up(hull)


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


func _live_target(w: RackWing) -> int:
	return int(target_source.call()) if target_source.is_valid() else w.sent_at


func _decide(passed_s: float) -> void:
	_flights.look()
	_jump.look()
	_hulls.make_up(self, passed_s)
	_flights.steady(threat == Vector2i.ZERO and homeward_count() > 0)
	_stay_real()
	_end_recalls()
	for w: RackWing in wings.list:
		if w.order == Order.ATTACK and _live_target(w) != w.target_id:
			w.target_id = _live_target(w)
			_command_wing(w)
	_idle_in_s -= passed_s
	if _idle_in_s <= 0.0:
		_idle_in_s = IDLE_EVERY_S
		_call_idle()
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
		order = default_order()
		_command_all()
	var next: RackWing = wings.due() if wings.flying() < maxi(roundi(float(out_most) / wings.list[0].racks.size()), 1) else null
	_short_for_s = _short_for_s + passed_s if next != null else 0.0
	if next != null and (not _fought or _short_for_s >= relief_s):
		_fought = launch(-1, next.index) > 0 or _fought
		_short_for_s = 0.0


# A far carrier is only a row, whose racks nobody can leave: it is a real body while any is out.
func _stay_real() -> void:
	_ship.tier_held = out_count() + _waiting > 0
	if _ship.tier_held and _ship.is_tier_parked() and TierDirector.current() != null:
		TierDirector.current().promote_body(_ship.get_instance_id())


func _on_lost(hull: CapitalShip) -> void:
	if _flights.stage_of(hull) < 0:
		return
	wings.of(hull).lost += 1
	_forget(hull)
	_charge(hull, false)
	_hulls.spend(hull)
	lost += 1


func _on_section_changed(section: String, state_now: int) -> void:
	if state_now != CapitalSection.State.DISABLED and state_now != CapitalSection.State.DESTROYED:
		return
	var gone: PackedInt32Array = cradles.on_section(section)
	for index: int in gone:
		if cradles.states[index] == CarrierCradles.State.DOCKED:
			lost += 1
			wings.of_rack(index).lost += 1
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
	for w: RackWing in wings.list:
		w.waiting = mini(w.waiting, wings.aboard(w))
	_end_recalls()
	_show()


# A recall ends with nobody left on the way home: those outside have no rack to come to and fly by the default order again.
func _end_recalls() -> void:
	for w: RackWing in wings.list if not jumping else ([] as Array[RackWing]):
		if w.order == Order.RECALL and wings.out(w) > 0 and wings.returning(w) == 0:
			w.order = default_order()
			_command_wing(w)


func _on_carrier_lost() -> void:
	part(false)
	empty()


func _on_restored() -> void:
	cradles.mend()
	for hull: CapitalShip in _flights.ships():
		cradles.set_state(_flights.rack_of(hull), CarrierCradles.State.BUSY)
