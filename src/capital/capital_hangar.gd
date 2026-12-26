class_name CapitalHangar
extends HangarBays
## A capital carrier's hangar (M10-T17, D12.10, Q53, Q58, Q71, Q73): its craft in its bays, launched through the ship pool as
## its faction's, and recovered as the raider carrier recovers its own (Q25 to Q30). A child of the `CapitalShip`; the dock it
## extends flies the craft out of and into the bays on the native rows (`ScsDockRows`), and this node decides.
##
## - **Stock.** Counts by craft type (`stock`): its loadout's craft (`stock_from_loadout`) from the moment it is made, unless
##   `stocked_on_spawn` is off (a test's lone capital) or it is emptied (`empty`: a parked line-up ship). Once it is in play the
##   pool gets the stock's worth of ships. A craft only exists while it is out: taken from the pool to launch, given back when
##   it docks.
## - **Wings** (`HangarRules`): the first wing goes when the brain sees a hostile within reach (`on_threat`), the next once the
##   threat has grown or the wings out have lost a share of theirs (the Nova's two of 12, the Omega's four of 8). While the
##   hangar launches, its brain holds the ship's course (the Launch state).
## - **Per tick** the dock's rows run in native code and place the bodies they hold (`native_bodies`); this node's tick only
##   steps its bays' doors and lifts while they work, and sleeps once nobody is out and every bay is at rest.
## - **Bays.** A bay with a roll-up door (the Hyperion's) opens it only for its own craft's launch or recovery, then shuts it.
##   A bay with a lift (the Nova's) sinks it empty, brings a trip of craft up (two rows of three) and sends them out, sinking for
##   the next once they have run clear, and takes craft drawn in back down (`BayElevator`, drawn by `BayElevatorNode`). A big hall (the Omega's) launches from lanes at its back. A shuttle that
##   folds its wings (`WingFoldNode`) folds them before it enters and spreads them once it has left.
## - **Recovery.** Every craft out is called home once nothing hostile has been within reach for a while, a badly hurt one
##   alone, and all of them before a jump: the jump waits a time for them (`ready_to_jump`), then leaves the rest.
## - **Orders** (`wings`, `CarrierWings`): its fighters fly as wings that take orders. The player's own carrier flies by them alone:
##   it launches and recalls nothing by itself, but for a badly hurt fighter.
## - A hulk or a ship with no power launches nothing and takes nobody in (Q72, Q78), nor does a lost bay.
## - **Visitors** (M10-T53): a craft that is not the hangar's (`ShipDock` flies it: the player, a mission's shuttle) may take
##   a berth its own craft leave free (`free_for_visitor`, `set_visitor`); the hangar keeps the berth and works the door.
## `HangarBays` is the bay table, doors, lifts and the pump; `HangarCraft` makes the craft ready from the pool.
## Console: command `hangar`, provider `hangars` (`HangarConsole`).

## The hangar finished a wing's queue: `wing` is its number (0 first), `size` the craft it sent.
signal wing_launched(wing: int, size: int)
## A craft out came home and went back to its pool.
signal recovered(ship: Ship, type: StringName)

const NODE_NAME: StringName = &"Hangar"
## How often the hangar decides about wings and recovery, s.
const DECIDE_S: float = 0.5
## How often the bays' doors, queues and lifts are looked at, s (the lifts' own motion is stepped every tick).
const PUMP_S: float = 0.1

## Whether a carrier comes into play with its loadout's craft aboard (M10-T17, the maintainer: full by default). A test or a
## balance fight with a lone capital turns it off for its run (and back on after) to keep that capital's hangar empty.
static var stocked_on_spawn: bool = true

## Whether it launches and recovers on its own (the console and tests turn it off to drive it by hand; a jump still recalls).
var auto: bool = true
## After the player's recall (M10-T77, Q101) it launches nothing of its own until a new threat (`HangarRules.new_threat`).
var launch_held: bool = false
## The brain's last count of hostiles within reach.
var threat_fighters: int = 0
var threat_warships: int = 0
## Wings out in this fight, the fighters they took, how many of those were lost, and the threat the last one met.
var wings_out: int = 0
var wing_fighters: int = 0
var wing_losses: int = 0
var threat_at_last: float = 0.0
## Seconds with nothing hostile within reach; whether every craft is called home.
var calm_for_s: float = 0.0
var recalling: bool = false
## Waiting to jump, and for how long; `forming`: with its fighters in formation, nobody docks (`CarrierLeave`).
var jumping: bool = false
var forming: bool = false
var waited_s: float = 0.0
## Readouts: wings sent, craft sent, craft recovered, craft left behind at a jump, launches refused (`refused`, in `HangarBays`).
var wings_sent: int = 0
var sent: int = 0
var recoveries: int = 0
var left_behind: int = 0
## Its own cost so far: ticks and their time, us (the dock's rows and this node's decisions; a readout).
var ticks: int = 0
var tick_us: float = 0.0
## Its fighters' wings and the orders they fly under.
var wings: CarrierWings = null

var _out: Dictionary = {}  # ship instance id -> {ship, combatant, type}
var _decide_s: float = 0.0
var _fought: bool = false  # a hostile came within reach since everyone was last home
var _pump_s: float = 0.0
var _pool_ready: bool = false
var _prepared: Dictionary = {}  # craft type -> ships this hangar has built into the pool
var _held_floor: Vector2i = Vector2i.ZERO  # the fewest hostile fighters and warships within reach since the recall
var _wings_gone: Array[int] = []  # the wings (0 first) out in this fight


## A hangar for `p_ship` from its bays and its hull's options; null when no bay takes craft. Call before it enters the tree.
## With `racks` the craft on the racks outside its hull are its own too.
static func make(p_ship: CapitalShip, racks: bool = false) -> CapitalHangar:
	var opts: Dictionary = HangarRules.options(p_ship.type_id)
	var berths: CarrierCradles = BayBerths.of(p_ship.hardpoints(), opts)
	if racks:
		BayBerths.add_racks(berths, p_ship.hardpoints(), opts)
	if berths.count() == 0:
		return null
	var made := CapitalHangar.new()
	made.name = NODE_NAME
	made.ship = p_ship
	made.options = opts
	made.setup(berths)
	made.launch_gap_s = float(opts["launch_gap_s"])
	made.capture_gate = made._may_enter
	made.native_bodies = true
	made.build_bays(berths)
	made.wings = CarrierWings.new(made)
	if stocked_on_spawn:
		made.stock_from_loadout()
	return made


## The fighters on the racks of `p_ship` (the raiders' strike carrier) become its hangar's, wings that take orders, instead of the
## complement its captain launches by himself. Call before the ship enters the tree; nothing for a hull without such racks.
static func take_racks(p_ship: CapitalShip) -> void:
	if p_ship.pads == null:
		return
	for node: Node in [CarrierComplement.of(p_ship), p_ship.pad_doors, p_ship.pads, p_ship.hangar]:
		if node != null:
			p_ship.remove_child(node)
			node.free()
	p_ship.pads = null
	p_ship.pad_doors = null
	p_ship.hangar = make(p_ship, true)
	if p_ship.hangar != null:
		p_ship.add_child(p_ship.hangar)
		p_ship.section_changed.connect(p_ship.hangar.on_section_changed)


## The hangar of `capital`, or null.
static func of(capital: Node) -> CapitalHangar:
	return capital.get_node_or_null(NodePath(NODE_NAME)) as CapitalHangar if capital != null else null


func _ready() -> void:
	super._ready()
	launched.connect(_on_launched)
	docked.connect(_on_docked)
	in_bay.connect(_on_in_bay)
	var hull: Damageable = Damageable.of(ship)
	if hull != null:
		hull.destroyed.connect(_on_hull_destroyed)
		hull.restored.connect(cradles.mend)
	_add_lift_nodes()
	lifted.connect(_on_lifted)
	set_physics_process(true)
	_prepare_when_placed.call_deferred()


## Fills the hangar with the loadout's craft (`loadouts.json` `launches`) that its bays take and the catalogue has, up to the
## bays' capacity, less those out. Returns how many came aboard.
func stock_from_loadout() -> int:
	_wake()
	stock.clear()
	var launches: Dictionary = CapitalData.hull_entry(String(ship.type_id)).get("launches", {}) as Dictionary
	var total: int = 0
	for raw: Variant in launches:
		var type := StringName(str(raw))
		var out: int = _out.values().filter(func(entry: Dictionary) -> bool: return entry["type"] == type).size()
		var room: int = roundi(BayLoss.room(cradles, type))
		var n: int = (room if _on_racks(type) else mini(int(launches[raw]), room)) - out
		if n > 0 and ShipCatalog.has_type(type):
			stock[type] = n
			total += n
	wings.restock()
	return total


# Whether craft of `type` ride racks outside the hull: there is one on each.
func _on_racks(type: StringName) -> bool:
	return range(cradles.count()).any(func(i: int) -> bool: return cradles.outside[i] and cradles.takes(i, type))


## Empties the hangar: nothing aboard or queued (a lone capital in a test or a balance fight; `hangar empty`).
func empty() -> void:
	_clear_queues()
	stock.clear()
	wings.restock()


## Makes sure the ship pool can field the stock: adds ships of each type to it up to the most this hangar has carried. Returns
## how many were built.
func prepare_pool() -> int:
	var pool: ShipPool = ShipPool.for_tree(get_tree()) if is_inside_tree() else null
	if pool == null:
		return 0
	_pool_ready = true
	return HangarCraft.fill_pool(pool, stock, _prepared)


## How many craft of `type` the bays it leaves by hold together.
func capacity_for(type: StringName) -> int:
	return BayBerths.capacity_for(ship.hardpoints(), options, type)


## Whether a visiting craft may take cradle `index`: the bay works, nothing uses the cradle, and the hangar's own craft that
## it would take (aboard, queued or out) leave a berth over.
func free_for_visitor(index: int) -> bool:
	if index < 0 or index >= cradles.count() or cradles.states[index] != CarrierCradles.State.FREE or not has_power() \
			or not ship.bay_works(cradles.bays[index]):
		return false
	var takes: PackedStringArray = cradles.crafts[index]
	var own: int = 0
	for type: String in takes:
		own += int(stock.get(StringName(type), 0))
	for entry: Dictionary in _out.values():
		own += 1 if takes.has(String(entry["type"])) else 0
	for queued: Dictionary in rules.queue_of(cradles.bays[index]):
		own += 1 if takes.has(String(queued["type"])) else 0
	var berths: int = 0
	for i: int in _bays[cradles.bays[index]]["cradles"]:
		berths += 1 if cradles.crafts[i] == takes and not _visitors.has(i) else 0
	return own < berths


## Fighters aboard (the stock's fighter types), craft out, and craft waiting in a bay's queue.
func fighters_aboard() -> int:
	var n: int = 0
	for type: Variant in stock:
		n += int(stock[type]) if HangarCraft.is_fighter(type) else 0
	return n


func out_count() -> int:
	return _out.size()


## The brain's count of hostiles within reach changed (`CapitalBrains`).
func on_threat(fighters: int, warships: int) -> void:
	_wake()
	threat_fighters = maxi(fighters, 0)
	threat_warships = maxi(warships, 0)
	if launch_held:
		if HangarRules.new_threat(threat_fighters, threat_warships, _held_floor):
			launch_held = false
		else:
			_held_floor = Vector2i(mini(_held_floor.x, threat_fighters), mini(_held_floor.y, threat_warships))


## Queues `count` craft of `type` for launch (an order, the console), one ticket with its traffic control. Returns how many it
## queued.
func launch(type: StringName, count: int) -> int:
	set_physics_process(true)
	var types: Array[StringName] = []
	types.resize(maxi(count, 0))
	types.fill(type)
	return _ask_launch(types, "%d %s" % [count, type])


## Launches wing `index` (0 first; -1 the first still aboard) of fighters now. Returns how many it queued (0 when that wing is
## out already or none is left).
func launch_wing(index: int = -1) -> int:
	set_physics_process(true)
	if index < 0:
		index = next_wing()
	if index < 0 or _wings_gone.has(index):
		return 0
	if wings.by_order:
		return wings.launch(index)
	var queued: int = launch_fighters(index, HangarRules.wing_size(options["wings"], index, fighters_aboard()))
	if queued > 0:
		_wings_gone.append(index)
		wings_out += 1
		wings_sent += 1
		wing_fighters += queued
		threat_at_last = HangarRules.threat(threat_fighters, threat_warships, float(options["warship_weight"]))
		wing_launched.emit(wings_out - 1, queued)
	return queued


## Queues `count` of the fighters aboard for wing `index`, as one group: nothing cuts in between them. Returns how many.
func launch_fighters(index: int, count: int) -> int:
	set_physics_process(true)
	return _ask_launch(HangarCraft.next_fighters(stock, count), "wing %d" % (index + 1), index)


## Calls off wing `index`'s launches still waiting: their fighters stay aboard.
func call_off(index: int) -> void:
	for type: StringName in rules.call_off(index):
		stock[type] = int(stock.get(type, 0)) + 1


## How many wings it launches in a fight (`HangarRules`' sizes for its hull).
func wing_count() -> int:
	return (options["wings"] as Array).size()


## Whether wing `index` (0 first) went out in this fight and its craft are not all home yet.
func wing_is_out(index: int) -> bool:
	return _wings_gone.has(index) or (wings.by_order and wings.list[index].crew.size() + rules.waiting_of(index) > 0)


## The first wing still aboard (0 first), or -1 when every wing has gone.
func next_wing() -> int:
	for k: int in wing_count():
		if not wing_is_out(k):
			return k
	return -1


## Calls every craft out home. Returns how many it could send to a bay now (the rest are called again at the next decision).
func recall_all() -> int:
	set_physics_process(true)
	if wings.by_order:
		wings.give(-1, CarrierWing.Order.RECALL)
		call_off(-1)  # and the shuttles not out yet
	else:
		recalling = true
	var n: int = 0
	for entry: Dictionary in _out.values():
		entry["called"] = not HangarCraft.is_fighter(entry["type"])  # a shuttle is no wing's: it is called until it is home
		n += 1 if _recall_one(entry) else 0
	return returning_count() if wings.by_order else n


## The player's recall (M10-T77, Q101): `recall_all`, and none of its own launches until a new threat comes within reach.
func recall_and_hold() -> int:
	launch_held = true
	_held_floor = Vector2i(threat_fighters, threat_warships)
	return recall_all()


## Craft out that a bay can still take home.
func homeward_count() -> int:
	return _out.values().filter(func(entry: Dictionary) -> bool: return takes_home(entry["type"])).size()


func lose_aboard(lost: Dictionary[StringName, int]) -> void:
	var before: int = fighters_aboard()
	super.lose_aboard(lost)
	BayLoss.lose_from_wings(wings, before - fighters_aboard())


## The ship wants to jump: its craft are called home and awaited up to `wait_s`, then the rest are left. True once it may go. Those no
## bay is left for are not waited for.
func ready_to_jump() -> bool:
	set_physics_process(true)
	if not jumping:
		jumping = true
		waited_s = 0.0
		_clear_queues()
		recall_all()
	if not HangarRules.may_leave(homeward_count(), waited_s, options):
		return false
	left_behind += _out.size()
	abandon()
	for key: int in _out.keys():
		_forget(key)
	return true


## The ship wants to jump with its fighters in formation (`on`), or stays after all.
func form_to_jump(on: bool) -> void:
	set_physics_process(true)
	jumping = on
	forming = on
	recalling = false
	if on:
		_clear_queues()


## `craft` flies its own way out now: the hangar's no more. False for one still in a bay's hands.
func hand_over(craft: Ship) -> bool:
	turn_back(craft.get_instance_id())
	if not is_handling(craft):
		_forget(craft.get_instance_id())
	return not is_handling(craft)


## Calls craft `key` home. False when no bay can take it now (the next decision calls it again).
func send_home(key: int) -> bool:
	return _out.has(key) and _recall_one(_out[key])


## Craft `key`, on its way home, is its pilot's again, unless it is cleared in already: that one docks.
func turn_back(key: int) -> void:
	var held: Dictionary = _held.get(key, {})
	if not held.is_empty() and bool(held["returning"]) and bool(held["flying"]) and not bool(held.get("cleared", false)):
		_let_go(key, false)


## The carrier leaves the game: every craft out goes back to its pool.
func stand_down() -> void:
	_clear_queues()
	var pool: ShipPool = ShipPool.for_tree(get_tree()) if is_inside_tree() else null
	for key: int in _out.keys():
		var combatant := _out[key]["combatant"] as Combatant
		_let_go(key, false)
		_forget(key)
		if pool != null and is_instance_valid(combatant.ship) and combatant.ship.is_inside_tree():
			pool.release(combatant)


## The craft out, each `{ship, combatant, type}`.
func craft_out() -> Array[Dictionary]:
	return Array(_out.values(), TYPE_DICTIONARY, &"", null)


func _physics_process(delta: float) -> void:
	var t0: int = Time.get_ticks_usec()
	_clock_s += delta
	super._physics_process(delta)
	set_physics_process(true)
	for lift: BayElevator in _moving:
		_advance_lift(lift, delta)  # every tick: a lift moves in step with the rows it carries
	_pump_s += delta
	if _pump_s >= PUMP_S:
		match_stands()
		for bay: String in _bays:
			_pump(bay, _pump_s)
		wings.step()
		_pump_s = 0.0
		_decide_s += PUMP_S
		if _decide_s >= DECIDE_S:
			_decide(_decide_s)
			_decide_s = 0.0
		if _out.is_empty() and _held.is_empty() and queued_count() == 0 and _all_idle():
			# Nobody out, nothing to send, every bay at rest: it sleeps until a threat, an order or a stock wakes it.
			_all_home()
			set_physics_process(false)
	ticks += 1
	tick_us += float(Time.get_ticks_usec() - t0)


# Back to work, deciding at once (a sleeping hangar heard of a threat or was stocked).
func _wake() -> void:
	set_physics_process(true)
	_decide_s = DECIDE_S
	_pump_s = PUMP_S


# Everyone is home: the next fight starts with the first wing again.
func _all_home() -> void:
	wings_out = 0
	_wings_gone.clear()
	wing_fighters = 0
	wing_losses = 0
	recalling = false
	_fought = threat_fighters + threat_warships > 0


# The wings and the recovery, a couple of times a second.
func _decide(dt: float) -> void:
	drop_gone_rows()
	_drop_gone()
	if not has_power():
		_clear_queues()
		return
	var threat_now: float = HangarRules.threat(threat_fighters, threat_warships, float(options["warship_weight"]))
	if jumping:
		waited_s += dt
	if threat_now > 0.0:
		calm_for_s = 0.0
		_fought = true
		recalling = jumping and not forming
	elif _fought and not forming:
		calm_for_s += dt
		if auto and not recalling and not _out.is_empty() and HangarRules.fight_over(calm_for_s, options):
			recall_all()
	for entry: Dictionary in _out.values():
		var hull: Damageable = Damageable.of(entry["ship"])
		var key: int = entry["ship"].get_instance_id()
		var hurt: bool = not forming and (auto or wings.by_order) and hull != null and HangarRules.goes_home(hull.hull.fraction(), options) \
				and takes_home(entry["type"])
		if hurt:
			wings.sent_home(key)
		if recalling or hurt or wings.called_home(key) or bool(entry.get("called", false)):
			_recall_one(entry)
	if _out.is_empty() and queued_count() == 0 and not is_launching():
		_all_home()
	if not auto or jumping or recalling or launch_held:
		return
	if wings_out < (options["wings"] as Array).size() and fighters_aboard() > 0 and (HangarRules.first_wing_due(threat_now, wings_out)
			or (wings_out > 0 and queued_count() == 0
			and HangarRules.next_wing_due(threat_now, threat_at_last, wing_fighters, wing_losses, options))):
		launch_wing()


# Takes the craft of launch `entry` from the pool and sends it out of cradle `index`; it goes back to stock when none can come.
func _send(entry: Dictionary, index: int) -> void:
	var type: StringName = entry["type"]
	var wing: int = int(entry.get("wing", -1))
	var combatant: Combatant = _acquire(type, index, maxi(wing, 0))
	if combatant != null:
		combatant.ship.tier_exempt = true  # its carrier's while out: parked in the tier it would read as lost (as CarrierJumps')
	if combatant == null or not launch_ship(combatant.ship, index):
		refused += 1
		stock[type] = int(stock.get(type, 0)) + 1
		if combatant != null:
			ShipPool.for_tree(get_tree()).release(combatant)
		return
	sent += 1
	var lost: Callable = _on_craft_destroyed.bind(combatant.ship.get_instance_id())
	_out[combatant.ship.get_instance_id()] = {"ship": combatant.ship, "combatant": combatant, "type": type, "lost": lost}
	combatant.damageable.destroyed.connect(lost)
	_rows.keep_clear_of(combatant.ship.get_instance_id(), combatant.ship.get_rid())
	wings.joined(wing, combatant.ship.get_instance_id(), combatant)
	var fold: WingFoldNode = WingFoldNode.attach(combatant.ship)
	if fold != null:
		fold.snap(true)  # it waited in the bay folded


func _acquire(type: StringName, index: int, callsign_wing: int = 0) -> Combatant:
	return HangarCraft.acquire(ShipPool.for_tree(get_tree()), WorldFrame.of(ship), ship, carrier(), cradles, index, type, sent,
			callsign_wing)


# Asks its traffic control for the launch of `types` as one ticket, each craft in the bay it leaves by with the shortest
# queue and still works, out of stock with it; it stops at the first it cannot queue. Fighters of a wing carry its number.
# Returns how many it queued.
func _ask_launch(types: Array[StringName], label: String, wing: int = -1) -> int:
	if not has_power() or VortexCover.hides(ship) or VortexTransits.carries(WorldFrame.of(ship), ship) or ShipPool.for_tree(get_tree()) == null:
		return 0
	match_stands()
	var waiting: Dictionary = {}  # bay -> launches queued there, this order's too
	for bay: String in _bays:
		waiting[bay] = rules.queue_of(bay).size()
	var entries: Array[Dictionary] = []
	for type: StringName in types:
		if int(stock.get(type, 0)) <= 0:
			break
		var best: String = ""
		for bay: String in _bays:
			var takes: bool = false
			for i: int in _bays[bay]["cradles"]:
				takes = takes or cradles.launches(i, type)
			if takes and ship.bay_works(bay) and int(waiting[bay]) < on_its_racks(bay) and (best.is_empty() or int(waiting[bay]) < int(waiting[best])):
				best = bay
		if best.is_empty():
			refused += 1
			break
		waiting[best] = int(waiting[best]) + 1
		stock[type] = int(stock[type]) - 1
		entries.append({"type": type, "bay": best, "label": String(type), "wing": wing})
	if not entries.is_empty():
		rules.ask_launches(entries, label)
	return entries.size()


# Calls one craft out to the bay lane it comes home to with the fewest others there or already coming, nearest first.
func _recall_one(entry: Dictionary) -> bool:
	var craft: Ship = entry["ship"]
	if not is_instance_valid(craft) or is_handling(craft) or not has_power():
		return false
	var type: StringName = entry["type"]
	var local: Vector3 = carrier().global_transform.affine_inverse() * craft.global_position
	var there: Dictionary = lane_loads()
	var best: int = -1
	var best_key: float = INF
	for i: int in cradles.count():
		if not cradles.recovers(i, type) or not ship.bay_works(cradles.bays[i]) or (cradles.outside[i] and there.get(i, 0) != 0):
			continue  # a rack holds one: with none empty it stays out
		var key: float = float(there.get(i, 0)) * 1e7 + cradles.approach_point(i).distance_to(local)
		if key < best_key:
			best = i
			best_key = key
	return best >= 0 and recall_to(craft, best)


# Craft out that were destroyed or left play some other way are no longer the hangar's.
func _drop_gone() -> void:
	for key: int in _out.keys():
		var craft: Ship = _out[key]["ship"]
		if not is_instance_valid(craft) or not craft.is_inside_tree() or (not craft.is_visible_in_tree() and not is_handling(craft)):
			_forget(key)


# The hangar lets go of craft `key` for good (`lost` or `docked`, or neither: left behind): it is not listened to any more.
func _forget(key: int, lost: bool = false, docked: bool = false) -> void:
	var entry: Dictionary = _out.get(key, {})
	wings.gone(key, lost, docked)
	_out.erase(key)
	_rows.forget_out(key)
	var combatant: Combatant = entry.get("combatant") as Combatant
	if combatant != null and is_instance_valid(combatant.damageable) and combatant.damageable.destroyed.is_connected(entry["lost"]):
		combatant.damageable.destroyed.disconnect(entry["lost"])


# The pool gets the stock's worth of ships once the carrier is in play (not for a hangar emptied straight after spawning).
func _prepare_when_placed() -> void:
	if not _pool_ready and not stock.is_empty() and is_inside_tree():
		_pool_ready = true
		prepare_pool()


# A craft home: off its cradle and back to its pool, one more aboard.
func _on_docked(craft: Ship) -> void:
	var index: int = _pads.index_of(craft)
	if index >= 0:
		take_from(index)
	var entry: Dictionary = _out.get(craft.get_instance_id(), {})
	_forget(craft.get_instance_id(), false, true)
	var type: StringName = entry.get("type", &"")
	if type != &"":
		stock[type] = int(stock.get(type, 0)) + 1
	recoveries += 1
	var fold: WingFoldNode = WingFoldNode.of(craft)
	if fold != null:
		fold.snap(false)
	var pool: ShipPool = ShipPool.for_tree(get_tree())
	var combatant: Combatant = entry.get("combatant") as Combatant
	if pool != null and combatant != null:
		pool.release(combatant)
	recovered.emit(craft, type)


func _on_craft_destroyed(_info: HitInfo, key: int) -> void:
	if _held.has(key):
		_let_go(key, true)  # the rows place bodies natively: a dead craft leaves them at once
	if _out.has(key):
		_forget(key, true)
		wing_losses += 1


## `craft`, its own and beside the ship, is aboard: gone with it, unseen.
func take_aboard(craft: Ship) -> void:
	if _out.has(craft.get_instance_id()):
		_on_docked(craft)


# The carrier died: what was aboard died with it (Q28), and those out that can fade have no ship any more.
func _on_hull_destroyed(_info: HitInfo) -> void:
	if CapitalData.fades(ship.type_id):
		PhaseTransit.attach(ship.get_parent()).fighters.orphan(self)
	_clear_queues()
	stock.clear()
	wings.hull_lost()
