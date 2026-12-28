class_name CarrierComplement
extends Node
## The fighters a cradle carrier carries when it is nobody's raid (a mission's, the console's, a line-up's): one on every
## cradle, clamped, taken from the ship pool once the ship is in play. A raid's carrier has none: `CarrierJumps` brings its own.
## - **Launch.** When its brain counts a hostile within reach (`on_threat`, the count `CapitalHangar` hears too) it launches
##   some of them through its dock's traffic control: never fewer than its loadout's `launches` (the strike carrier's 6), at
##   most every cradle (18), the number drawn from a hash of the ship's name and the sortie (`launch_count`), so one ship
##   sends the same wings every run and two ships differ. The rest stay clamped.
## - **Recovery.** Nothing hostile within reach for `calm_s` and those out are called home; the next fight is a new sortie
##   with a new number, once all are home or `wait_s` after the call (a straggler that cannot come in holds up no launch).
##   Before a jump they are called home and waited for (`ready_to_jump`, as a hangar's).
## - **Reach.** Those out keep as near the hull as a capital's wing at will (`CarrierWings`, the same limit); with nothing to
##   attack inside it they wait beside the ship, in wings of six.
## - A hulk or a ship with no power launches nothing (its dock refuses). The fighters on its cradles die with the ship or
##   their section (`CarrierDock`); those clamped when it leaves play go with it, back to their pool,
##   and are on their cradles again should it come back (`CarrierReturn`), with those that followed it out.
## A child of the ship, beside its dock; `of(ship)` finds it. Console: the `capital` provider's `complement`.

const NODE_NAME: StringName = &"CarrierComplement"
## The fighters that wait together beside the ship.
const WING_SIZE: int = 6

## Nothing hostile within reach this long, s: those out come home.
var calm_s: float = 30.0
## Called home, they are waited for this long, s: then a jump leaves the rest, and the next fight launches without them.
var wait_s: float = 90.0
## Off: it carries nothing (a raid's carrier, a parked line-up ship, a test's lone capital).
var enabled: bool = true
## Fights it has launched for so far; the next launch's number is drawn from it.
var sortie: int = 0
## How many it asked its dock to launch in the fight going on (0: none yet).
var launched_now: int = 0
## Every fighter it has sent out, over all sorties.
var launched_total: int = 0
## The brain's last count of hostiles within reach, fighters and warships together.
var threat: int = 0
var calm_for_s: float = 0.0
var jumping: bool = false
var waited_s: float = 0.0

var _ship: CapitalShip = null
var _type: StringName = &""
var _least: int = 0
var _filled: bool = false
var _away: int = 0  # its fighters that left play with it: on their cradles again once it is back
var _taking: int = 0  # coming aboard now
var _label: String = ""  # the ship's name when its fighters came aboard: what its numbers are drawn from
var _crew: Array[Combatant] = []  # every fighter it brought aboard and has not lost
var _lost: Dictionary = {}  # combatant -> its destroyed callback


## The complement of `ship` when it has cradles and a fighter in its loadout, else null. Not yet aboard: they come once the
## ship is in play.
static func make(ship: CapitalShip) -> CarrierComplement:
	var launches: Dictionary = CapitalData.hull_entry(String(ship.type_id)).get("launches", {}) as Dictionary
	if ship.pads == null or launches.is_empty() or not CapitalHangar.stocked_on_spawn:
		return null
	var made := CarrierComplement.new()
	made.name = NODE_NAME
	made._ship = ship
	made._type = StringName(str(launches.keys()[0]))
	made._least = int(launches[launches.keys()[0]])
	return made


## The complement of `ship`, or null.
static func of(ship: Node) -> CarrierComplement:
	return ship.get_node_or_null(NodePath(NODE_NAME)) as CarrierComplement if ship != null else null


## Whether its first fighters are still to come aboard.
func is_expected() -> bool:
	return enabled and not _filled


func type() -> StringName:
	return _type


## Those still to come aboard need a ship of the pool each (`ShipPool.hold_for`): at first one for every cradle, later those that left play
## with it. The ones on its cradles are ships already.
func craft_held() -> Dictionary[StringName, int]:
	return {_type: _taking + (places() if is_expected() else _away)}


## How many fighters it has a cradle for.
func places() -> int:
	return _ship.pads.cradles.count()


## How many fighters the ship called `ship_name` launches on its `sortie`-th fight: from `least` to `cradles`, the same for
## the same name and sortie whatever else runs. Pure.
static func launch_count(ship_name: String, sortie_index: int, least: int, cradles: int) -> int:
	var low: int = clampi(least, 0, cradles)
	return low + posmod(hash([ship_name, "complement", sortie_index]), cradles - low + 1)


## The brain's count of hostiles within `ship`'s reach changed, for the craft on its cradles or its racks.
static func heard(ship: Node, fighters: int, warships: int) -> void:
	var complement: CarrierComplement = of(ship)
	if complement != null:
		complement.on_threat(fighters, warships)
	elif WarshipRacks.of(ship) != null:
		WarshipRacks.of(ship).on_threat(fighters, warships)


## `ship` leaves play (it jumped out, it was taken away): the fighters clamped on it go with it.
static func gone_with(ship: Node) -> void:
	var complement: CarrierComplement = of(ship)
	if complement != null:
		complement._away += complement.stow_clamped()
	elif WarshipRacks.of(ship) != null:
		WarshipRacks.of(ship).part(true)


## What the console shows of it.
func describe() -> String:
	if not enabled:
		return "none aboard"
	return "%d clamped, %d out, %d launched in %d sorties" % [_crew.size() - out_count(), out_count(), launched_total, sortie]


## It carries nothing from now on: those clamped go back to their pool, those out fly on alone.
func empty() -> void:
	enabled = false
	_away = 0
	stow_clamped()


## The carrier leaves the game: its fighters go back to their pool, clamped, in its dock's hands or flying, and it knows none of them any more.
func stand_down() -> void:
	empty()
	var pool: ShipPool = ShipPool.for_tree(get_tree()) if is_inside_tree() else null
	if pool == null:
		return
	pool.let_go_of(self)
	if not _crew.is_empty():
		_ship.pads.reset()
	for c: Combatant in _crew.duplicate():
		_drop(c)
		if is_instance_valid(c.ship) and c.ship.is_inside_tree():
			pool.release(c)


## Its clamped fighters leave play with the ship (it jumped out, it was taken away): back to their pool. Returns how many.
func stow_clamped() -> int:
	var pool: ShipPool = ShipPool.for_tree(get_tree()) if is_inside_tree() else null
	if not _filled or pool == null or _crew.is_empty():
		return 0
	var n: int = 0
	for ship: Ship in _ship.pads.take_docked():
		var c: Combatant = pool.combatant_of(ship)
		if c != null and _crew.has(c):
			_drop(c)
			pool.release(c)
			n += 1
	return n


## `craft`, its own until it was handed over, followed it out.
func followed(craft: Ship) -> void:
	if enabled and not _crew.any(func(c: Combatant) -> bool: return c.ship == craft):
		_away += 1


## It is back in play: those that left with it are on their cradles at once, and the next fight is a new sortie. Returns all clamped.
func back() -> Array[Combatant]:
	launched_now = 0
	calm_for_s = 0.0
	if _filled:
		_man(_away)
	return _crew.filter(func(c: Combatant) -> bool: return _ship.pads.is_docked(c.ship))


## The brain's count of hostiles within reach changed.
func on_threat(fighters: int, warships: int) -> void:
	threat = maxi(fighters, 0) + maxi(warships, 0)
	set_physics_process(true)


## Fighters of its own flying now.
func out_count() -> int:
	var n: int = 0
	for c: Combatant in _crew:
		n += 0 if _ship.pads.is_docked(c.ship) else 1
	return n


## Every fighter of its own in play, clamped or out.
func craft() -> Array[Ship]:
	return Array(_crew.map(func(c: Combatant) -> Ship: return c.ship), TYPE_OBJECT, &"RigidBody3D", Ship)


## Those out, flying or on their way back.
func craft_out() -> Array[Combatant]:
	return _crew.filter(func(c: Combatant) -> bool: return not _ship.pads.is_docked(c.ship))


## `c` flies its own way out now: the ship's no more. False for one its dock still handles.
func hand_over(c: Combatant) -> bool:
	if _ship.pads.is_handling(c.ship):
		return false
	if _crew.has(c):
		_drop(c)
	return true


## `ship` is on its way out and launches nobody more (`on`), or stays: it launches by its rules again.
static func hold_launches(ship: Node, on: bool) -> void:
	WarshipRacks.hold_launches(ship, on, true)
	var complement: CarrierComplement = of(ship)
	if complement == null:
		return
	complement.jumping = on
	if not on:
		complement.keep_near()


## The ship wants to jump: those out are called home and the jump waits for them, up to `wait_s`, then leaves the rest. True
## once it may go.
func ready_to_jump() -> bool:
	if not jumping:
		jumping = true
		waited_s = 0.0
		_recall()
		set_physics_process(true)
	return out_count() == 0 or waited_s >= wait_s


func _physics_process(delta: float) -> void:
	if not enabled or _ship == null or not is_instance_valid(_ship) or _ship.pads == null:
		set_physics_process(false)
		return
	if not _filled:
		_fill()
		return
	if _away > 0:
		_man(_away)  # one that came after it
	if jumping:
		waited_s += delta
		return
	if threat > 0:
		calm_for_s = 0.0
		if launched_now == 0:
			_launch()
		return
	calm_for_s += delta
	if launched_now > 0 and calm_for_s >= calm_s:
		_recall()
		# Everyone home, or the stragglers have had their time: the next fight is a new sortie, launched from those aboard.
		# One still out stays its own and takes its cradle whenever it comes in.
		if out_count() == 0 or calm_for_s >= calm_s + wait_s:
			launched_now = 0


## Tells its fighters how far from the ship they go and where beside it they wait.
func keep_near() -> void:
	var options: Dictionary = HangarRules.options(_ship.type_id)
	var reach: Vector2 = HangarRules.reach(options, false)
	if _crew.is_empty() or reach.x <= 0.0 or _ship.targetable == null:
		return
	var rules: FlightRules = FlightRules.shared()
	var spec: ShipSpec = _crew[0].ship.spec
	var spacing: float = maxf(Formation.DEFAULT_SPACING_M, spec.formation_spacing_m if spec != null else 0.0)
	var sizes := PackedInt32Array()
	while sizes.size() * WING_SIZE < _crew.size():
		sizes.append(mini(WING_SIZE, _crew.size() - sizes.size() * WING_SIZE))
	var places: Array[PackedVector3Array] = CarrierPlaces.deal(_ship.half_extents(), _ship.pads.cradles, sizes, spacing)
	for k: int in _crew.size():
		var pilot: AiPilot = WingBriefing.pilot_of(_crew[k])
		if pilot == null:
			continue
		pilot.context.catch_up_m = rules.catch_up_beyond_m
		pilot.context.catch_up_mps = minf(rules.catch_up_mps, spec.assist_speed_max_mps) if spec != null else rules.catch_up_mps
		pilot.context.keep_near(_ship.targetable.get_instance_id(), reach.x, reach.y, places[k / WING_SIZE][k % WING_SIZE])


# One fighter on every free cradle, each with its pilot and the ship's side. Waits for the pool and the world.
func _fill() -> void:
	var pool: ShipPool = ShipPool.for_tree(get_tree())
	var world: WorldFrame = WorldFrame.of(_ship)
	if pool == null or world == null or not _ship.visible:
		return
	_filled = true
	_label = _ship.targetable.display_name
	_man(_ship.pads.free_count())


# `count` fighters from the pool onto free cradles.
func _man(count: int) -> void:
	_away = 0
	var pool: ShipPool = ShipPool.for_tree(get_tree())
	var world: WorldFrame = WorldFrame.of(_ship)
	var pads: CarrierDock = _ship.pads
	pool.hold_for(self)
	_taking = count
	pool.ready_for_holders()
	_taking = 0
	for k: int in count:
		var index: int = pads.cradles.first_in(CarrierCradles.State.FREE)
		var c: Combatant = HangarCraft.acquire(pool, self, world, _ship, _ship, pads.cradles, index, _type, k, 0) if index >= 0 else null
		if c == null:
			break
		c.ship.tier_exempt = true  # its carrier's while out, as a hangar's: parked in the tier, hidden, it would read as gone
		if not pads.dock_now(c.ship):
			pool.release(c)
			break
		_crew.append(c)
		var pilot: AiPilot = WingBriefing.pilot_of(c)
		if pilot != null and pilot.behaviour(&"formation") == null:
			pilot.add_behaviour(AiBehaviour.new(&"formation"))
		_lost[c] = _on_lost.bind(c)
		c.damageable.destroyed.connect(_lost[c] as Callable)


# This fight's wing leaves its cradles, one after another; the others stay clamped.
func _launch() -> void:
	var pads: CarrierDock = _ship.pads
	var count: int = mini(launch_count(_label, sortie, _least, pads.cradles.count()), pads.docked_count())
	var asked: int = pads.launch_all(count) if count > 0 else 0
	if asked <= 0:
		return  # no power, or nobody aboard: it asks again while the threat lasts
	keep_near()
	sortie += 1
	launched_now = asked
	launched_total += asked


func _recall() -> void:
	for c: Combatant in _crew:
		if not _ship.pads.is_docked(c.ship) and not _ship.pads.is_handling(c.ship):
			_ship.pads.recall(c.ship)


func _on_lost(_info: HitInfo, c: Combatant) -> void:
	_drop(c)


func _drop(c: Combatant) -> void:
	_crew.erase(c)
	if _lost.has(c):
		if is_instance_valid(c.damageable) and c.damageable.destroyed.is_connected(_lost[c] as Callable):
			c.damageable.destroyed.disconnect(_lost[c] as Callable)
		_lost.erase(c)
