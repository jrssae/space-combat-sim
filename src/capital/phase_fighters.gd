class_name PhaseFighters
extends Node
## The fighters of a ship that fades (`PhaseTransit`, whose child this is).
##
## - **With their ship** (`go_with`): as its fade begins, those within `fighters_near_m` of it fade with it, as untouchable as it is
##   from the same moment on, and are aboard once it is gone (`through`). The others are left alone.
## - **Left alone** (`leave_alone`: their ship faded without them, or was destroyed): they fight on; once no enemy that can fight has
##   been within `alone_foe_m` for `alone_calm_s` they fade away by themselves, back to their pool: gone, not lost.
##
## Only the types in `fighters` of `capitals.json`'s `phase_transit` can: any other stays where it is.

const LOOK_S: float = 0.5

## Fighters that faded with their ships, and alone (readouts).
var went_along: int = 0
var went_alone: int = 0

var _with: Dictionary[CapitalShip, Dictionary] = {}  # ship -> {leave, going (told to go), held (in a bay's hands)}
var _alone: Array[Dictionary] = []  # {c, brain, hangar, calm_s, fade_s (-1 before its fade)}
var _faded: Dictionary[Ship, Dictionary] = {}  # what a fading fighter has back afterwards: {skins, layer, mask}
var _look_s: float = 0.0


## Whether a craft of `type` can fade.
static func can_fade(type: StringName) -> bool:
	return (CapitalData.table("phase_transit").get("fighters", []) as Array).has(String(type))


## `ship` begins to get away: its fighters out form up with it, unless they were called already or it waits for none (`LeaveAtOnce`).
func call_up(ship: CapitalShip) -> void:
	var leave: CarrierLeave = _leave_of(ship)
	if leave != null and leave.stage == CarrierLeave.Stage.HERE:
		leave.form_up()


## `ship` begins to fade: the fighters near it do too, and the others are on their own unless it comes back for them.
func go_with(ship: CapitalShip) -> void:
	if ship.hangar != null:
		ship.hangar.form_to_jump(true)  # nobody leaves it while it fades
	var leave: CarrierLeave = _leave_of(ship)
	if leave == null:
		return
	var crew: Array[Combatant] = leave.crew().filter(_fades)
	var going: Array[Combatant] = leave.fade(crew.filter(func(c: Combatant) -> bool:
		return c.ship.global_position.distance_to(ship.global_position) <= _rule("fighters_near_m")))
	var held: Array[Ship] = ship.hangar.held_ships()
	_with[ship] = {"leave": leave, "going": going, "held": held}
	for c: Combatant in going:
		_coast(c)
		_begin(c.ship)
	for craft: Ship in held:
		_begin(craft)
	if not leave.comes_back:
		leave_alone(crew.filter(func(c: Combatant) -> bool: return not going.has(c) and not held.has(c.ship)))


## `ship` is this far here (`PhaseTransit`), `covered` or not, and so are those that fade with it.
func show_with(ship: CapitalShip, phase: float, covered: bool) -> void:
	for craft: Ship in _along(ship):
		_show(craft, phase, covered)
		var driver: AiPilotDriver = Jumpgate.pilot_of(craft)
		if driver != null and not ship.hangar.is_handling(craft):
			driver.in_passage = true  # one on its way out as the fade began is clear of its lane now


## `ship` is gone, and the fighters with it are aboard.
func through(ship: CapitalShip) -> void:
	if not _with.has(ship):
		return
	var along: Array[Ship] = _along(ship)
	for c: Combatant in _with[ship]["going"]:
		if along.has(c.ship):
			(_with[ship]["leave"] as CarrierLeave).through(c.ship)
			went_along += 1
	CarrierReturn.close_bays(ship)
	for craft: Ship in along:
		ship.hangar.take_aboard(craft)  # those that were in a bay's hands as the fade began, and no more
	_make_whole(ship)


## `ship` died in its fade: its fighters are whole again, and alone.
func stay(ship: CapitalShip) -> void:
	if not _with.has(ship):
		return
	var going: Array[Combatant] = _with[ship]["going"]
	_make_whole(ship)
	leave_alone(going)


## `crew` have no ship to go home to. `hangar` is theirs while its ship may still come back into play (a player's, destroyed).
func leave_alone(crew: Array[Combatant], hangar: CapitalHangar = null) -> void:
	for c: Combatant in crew:
		if c == null or not _is_flying(c) or not _fades(c) or _alone.any(func(e: Dictionary) -> bool: return e["c"] == c):
			continue
		c.ship.tier_exempt = true  # a parked ship is drawn in a batch, which cannot fade
		_free_pilot(c)
		_alone.append({"c": c, "brain": c.driver.brain, "hangar": hangar, "calm_s": 0.0, "fade_s": -1.0})


## The ship of `hangar` was destroyed: its craft out are left alone.
func orphan(hangar: CapitalHangar) -> void:
	var crew: Array[Combatant] = []
	crew.assign(hangar.craft_out().map(func(entry: Dictionary) -> Combatant: return entry["combatant"]))
	leave_alone(crew, hangar)


## The fighters without a ship that are still here.
func alone() -> Array[Combatant]:
	var out: Array[Combatant] = []
	out.assign(_alone.map(func(e: Dictionary) -> Combatant: return e["c"]))
	return out


func _physics_process(delta: float) -> void:
	if _alone.is_empty():
		return
	_look_s += delta
	var looks: bool = _look_s >= LOOK_S
	for entry: Dictionary in _alone.duplicate():
		var c: Combatant = entry["c"]
		if not _is_flying(c) or c.driver.brain != entry["brain"] or _has_ship_again(entry):
			_drop(entry)
		elif float(entry["fade_s"]) >= 0.0:
			_fade_alone(entry, delta)
		elif looks:
			entry["calm_s"] = 0.0 if _foe_near(c) else float(entry["calm_s"]) + _look_s
			if float(entry["calm_s"]) >= _rule("alone_calm_s"):
				entry["fade_s"] = 0.0
				_coast(c)
				_begin(c.ship)
	if looks:
		_look_s = 0.0


func _fade_alone(entry: Dictionary, delta: float) -> void:
	var c: Combatant = entry["c"]
	entry["fade_s"] = float(entry["fade_s"]) + delta
	var share: float = clampf(float(entry["fade_s"]) / _rule("out_s"), 0.0, 1.0)
	var phase: float = lerpf(1.0, _rule("gone_phase"), share)
	_show(c.ship, phase, phase < _rule("covered_phase"))
	if share < 1.0:
		return
	went_alone += 1
	_alone.erase(entry)
	var hangar: CapitalHangar = entry["hangar"] if is_instance_valid(entry["hangar"]) else null
	if hangar != null:
		hangar.hand_over(c.ship)
	ShipPool.for_tree(get_tree()).release(c)
	_restore(c.ship)


func _drop(entry: Dictionary) -> void:
	_alone.erase(entry)
	var c: Combatant = entry["c"]
	if is_instance_valid(c) and is_instance_valid(c.ship):
		_restore(c.ship)


# Whether its ship is in play again and has it back.
func _has_ship_again(entry: Dictionary) -> bool:
	var hangar: CapitalHangar = entry["hangar"] if is_instance_valid(entry["hangar"]) else null
	return hangar != null and FleetGroup.is_in_play(hangar.ship) and not JumpCapability.is_destroyed(hangar.ship)


func _foe_near(c: Combatant) -> bool:
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim == null or sim.core == null:
		return false
	sim.turrets.refresh_relations()
	return sim.core.foe_near((sim.core.factions() as Array).find(c.faction), c.ship.global_position, _rule("alone_foe_m"))


# How the fighters of `ship` stand as it leaves; null for one with none out.
func _leave_of(ship: CapitalShip) -> CarrierLeave:
	var brains: CapitalBrains = CapitalBrains.of(ship.get_parent())
	if brains == null or ship.hangar == null or (ship.hangar.out_count() == 0 and not ship.hangar.is_launching()):
		return null
	var known: CarrierLeave = brains.leave_of(ship)
	return known if known != null else brains.call_up(ship)


# Those of `ship`'s that fade with it and are still there.
func _along(ship: CapitalShip) -> Array[Ship]:
	var out: Array[Ship] = []
	if _with.has(ship):
		for c: Combatant in _with[ship]["going"]:
			if _is_flying(c):
				out.append(c.ship)
		for craft: Variant in _with[ship]["held"]:
			if is_instance_valid(craft) and (craft as Ship).is_visible_in_tree():
				out.append(craft)
	return out


# The fade of `ship` is over for all that began it, one shot down on the way too: its hull flies again.
func _make_whole(ship: CapitalShip) -> void:
	var began: Array = _with[ship]["held"]
	for c: Combatant in _with[ship]["going"]:
		if is_instance_valid(c):
			began.append(c.ship)
	_with.erase(ship)
	for craft: Variant in began:
		if is_instance_valid(craft):
			_restore(craft as Ship)


func _fades(c: Combatant) -> bool:
	var pool: ShipPool = ShipPool.for_tree(get_tree())
	return pool != null and can_fade(pool.type_of(c))


static func _is_flying(c: Combatant) -> bool:
	return is_instance_valid(c) and is_instance_valid(c.ship) and c.driver != null and c.ship.is_visible_in_tree() and not JumpCapability.is_destroyed(c.ship)


# Its pilot picks its own fights.
static func _free_pilot(c: Combatant) -> void:
	var pilot: AiPilot = WingBriefing.pilot_of(c)
	if pilot != null:
		pilot.context.clear_wing()
		pilot.context.carrier_wing = false
		pilot.context.order = AiContext.Order.ENGAGE_AT_WILL


# Nobody flies or fires it while it fades.
static func _coast(c: Combatant) -> void:
	c.driver.in_passage = true
	c.ship.set_flight_command(FlightCommand.new())
	c.ship.set_combat_command(CombatCommand.new())


func _begin(craft: Ship) -> void:
	_faded[craft] = {"skins": craft.find_children("*", "MeshInstance3D", true, false), "layer": craft.collision_layer, "mask": craft.collision_mask}


func _show(craft: Ship, phase: float, covered: bool) -> void:
	for node: Node in _faded[craft]["skins"]:
		if is_instance_valid(node):
			ShadowSkinMaterial.set_phase(node as MeshInstance3D, phase)
	if craft.inside_station != covered:
		craft.inside_station = covered  # out of every ship's sight and aim
		craft.collision_layer = 0 if covered else int(_faded[craft]["layer"])
		craft.collision_mask = 0 if covered else int(_faded[craft]["mask"])


# Whole again: in play, or in its pool for its next flight.
func _restore(craft: Ship) -> void:
	if not _faded.has(craft):
		return
	_show(craft, 1.0, false)
	craft.collision_layer = int(_faded[craft]["layer"])
	craft.collision_mask = int(_faded[craft]["mask"])
	_faded.erase(craft)
	var driver: AiPilotDriver = Jumpgate.pilot_of(craft)
	if driver != null:
		driver.in_passage = false


static func _rule(key: String) -> float:
	return float(CapitalData.table("phase_transit").get(key, 0.0))
