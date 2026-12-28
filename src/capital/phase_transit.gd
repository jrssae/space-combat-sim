class_name PhaseTransit
extends Node
## How a Shadow ship comes and goes: no jump point and no gate, its skin ripples and it fades out of normal space or into it. A child
## of `World`, made on first use; a hull does this when its `jump` in `loadouts.json` is `shimmer` (`CapitalData.fades`), with the
## numbers of `phase_transit` in `capitals.json`.
##
## - **Leaving** (`leave`): it gets away first. The fade begins once it moves away from the nearest hostile capital at `away_mps`, at
##   the latest after `retreat_most_s`; with none near, at once. A ship in shock waits for its end.
## - **The fade** takes `out_s` and cannot be stopped. The ship holds its fire from the first ripple. It can be hit until its phase is
##   down to `covered_phase`: from there on no shot, ram or sensor finds it. At `gone_phase` it leaves play.
## - **Its fighters** (`PhaseFighters`) are not waited for by a battlecrab (`LeaveAtOnce`); those near it as the fade begins fade with it.
## - **Arriving** (`arrive`) is the same backwards: nothing touches it until its phase is up to `covered_phase`, and it fires once it is whole.

const NODE_NAME: StringName = &"PhaseTransit"
## Hostile capitals farther off than this are nothing to get away from, m.
const NEAR_M: float = 20000.0
## How far off the place a retreating ship steers for is, m.
const AWAY_M: float = 100000.0

enum Stage { RETREAT, OUT, IN }
const STAGE_NAMES: Array[String] = ["getting away", "fading out", "fading in"]

## Ships that faded out and in so far (readouts).
var left: int = 0
var arrived: int = 0
## Those that fade with their ship, and those left without one.
var fighters: PhaseFighters = PhaseFighters.new()

var _moves: Dictionary[Variant, Dictionary] = {}


static func of(world: Node) -> PhaseTransit:
	return world.get_node_or_null(NodePath(NODE_NAME)) as PhaseTransit if world != null and is_instance_valid(world) else null


static func attach(world: Node) -> PhaseTransit:
	var found: PhaseTransit = of(world)
	if found == null and world != null:
		found = PhaseTransit.new()
		found.name = NODE_NAME
		world.add_child(found)
	return found


func _init() -> void:
	add_child(fighters)


## `ship` leaves: `on_gone(ship)` runs as it is gone. It gives up before the fade when `still(ship)` says no, and `on_stay(ship)` runs.
## One that still fades in leaves once it is here.
func leave(ship: CapitalShip, on_gone: Callable, still: Callable = Callable(), on_stay: Callable = Callable()) -> void:
	if stage_of(ship) == Stage.IN:
		_moves[ship]["then"] = leave.bind(ship, on_gone, still, on_stay)
	elif not _moves.has(ship):
		_begin(ship, Stage.RETREAT, {"on_gone": on_gone, "still": still, "on_stay": on_stay})
		fighters.call_up(ship)


## `ship` stays after all: false, and nothing changed, once it fades.
func call_off(ship: CapitalShip) -> bool:
	if stage_of(ship) == Stage.OUT:
		return false
	if stage_of(ship) == Stage.RETREAT:
		_finish(ship)
	elif stage_of(ship) == Stage.IN:
		_moves[ship].erase("then")
	return true


## `ship` is whole and here at once, whatever it was at, even gone (a player's respawn).
func put_back(ship: CapitalShip) -> void:
	fighters.stay(ship)
	arrive(ship)  # one already gone is still drawn as it went
	_finish(ship)


## `ship`, just placed where it is to appear, comes out of hyperspace there.
func arrive(ship: CapitalShip) -> void:
	if _moves.has(ship):
		return
	_begin(ship, Stage.IN, {})
	_hold_fire(ship, true)
	_cover(ship, true)
	_show(ship, _rule("gone_phase"))


func stage_of(ship: CapitalShip) -> int:
	return int(_moves[ship]["stage"]) if _moves.has(ship) else -1


## How far `ship` is here, 1 (whole) to 0.
func phase_of(ship: CapitalShip) -> float:
	return float(_moves[ship]["phase"]) if _moves.has(ship) else 1.0


## Whether nothing can hit or find `ship` now.
func is_covered(ship: CapitalShip) -> bool:
	return _moves.has(ship) and _moves[ship].has("layer")


## One line on `ship` (the console).
func describe(ship: CapitalShip) -> String:
	if not _moves.has(ship):
		return "here"
	return "%s, phase %.2f%s" % [STAGE_NAMES[stage_of(ship)], phase_of(ship), ", nothing can hit it" if is_covered(ship) else ""]


## Where `ship` steers for to get away, World: straight away from the nearest hostile capital, on ahead with none near.
static func way_off(ship: CapitalShip) -> Vector3:
	var enemy: CapitalShip = nearest_hostile(ship)
	var way: Vector3 = -ship.global_basis.z
	if enemy != null and not enemy.global_position.is_equal_approx(ship.global_position):
		way = enemy.global_position.direction_to(ship.global_position)
	return ship.global_position + way * AWAY_M


static func nearest_hostile(ship: CapitalShip) -> CapitalShip:
	var best: CapitalShip = null
	var best_m: float = NEAR_M
	var brains: CapitalBrains = CapitalBrains.of(ship.world)
	for other: CapitalShip in brains.ships() if brains != null else ([] as Array[CapitalShip]):
		if other == ship or not FleetGroup.is_in_play(other) \
				or Factions.relation(ship.faction, other.faction) != Factions.Relation.HOSTILE:
			continue
		var away_m: float = other.global_position.distance_to(ship.global_position)
		if away_m < best_m:
			best_m = away_m
			best = other
	return best


## About how long `ship` needs from now until it is gone, s.
static func exit_s() -> float:
	return _rule("retreat_most_s") + _rule("out_s")


func _physics_process(delta: float) -> void:
	for ship: Variant in _moves.keys():
		if not is_instance_valid(ship):
			_moves.erase(ship)
		elif JumpCapability.is_destroyed(ship as Node) or (ship as CapitalShip).is_hulk():
			fighters.stay(ship as CapitalShip)
			_finish(ship as CapitalShip)
		else:
			_step(ship as CapitalShip, _moves[ship], delta)


func _step(ship: CapitalShip, move: Dictionary, delta: float) -> void:
	move["s"] = float(move["s"]) + delta
	var gone_phase: float = _rule("gone_phase")
	match int(move["stage"]):
		Stage.RETREAT:
			var still: Callable = move["still"]
			if still.is_valid() and not bool(still.call(ship)):
				var on_stay: Callable = move["on_stay"]
				_finish(ship)
				if on_stay.is_valid():
					on_stay.call(ship)
			elif not ship.in_shock and (float(move["s"]) >= _rule("retreat_most_s") or _is_away(ship)):
				move["stage"] = Stage.OUT
				move["s"] = 0.0
				_hold_fire(ship, true)
				fighters.go_with(ship)
		Stage.OUT:
			var share: float = clampf(float(move["s"]) / _rule("out_s"), 0.0, 1.0)
			_show(ship, lerpf(1.0, gone_phase, share))
			if share >= 1.0:
				var on_gone: Callable = move["on_gone"]
				left += 1
				fighters.through(ship)
				_finish(ship, false)
				on_gone.call(ship)
		Stage.IN:
			var share: float = clampf(float(move["s"]) / _rule("in_s"), 0.0, 1.0)
			_show(ship, lerpf(gone_phase, 1.0, share))
			if share >= 1.0:
				arrived += 1
				_finish(ship)
				if move.has("then"):
					(move["then"] as Callable).call()


# Whether `ship` is on its way: nothing hostile near, or it moves away from the nearest one.
static func _is_away(ship: CapitalShip) -> bool:
	var enemy: CapitalShip = nearest_hostile(ship)
	if enemy == null:
		return true
	return (ship.linear_velocity - enemy.linear_velocity).dot(enemy.global_position.direction_to(ship.global_position)) >= _rule("away_mps")


func _begin(ship: CapitalShip, stage: Stage, more: Dictionary) -> void:
	var move: Dictionary = {"stage": stage, "s": 0.0, "phase": 1.0, "tier_exempt": ship.tier_exempt,
			"skins": ship.find_children("*", "MeshInstance3D", true, false)}
	move.merge(more)
	_moves[ship] = move
	ship.tier_exempt = true  # a parked ship is drawn in a batch, which cannot fade


# `ship` is done with it. Gone (`stays` false), it is out of play as it is: whole again only for whoever brings it back.
func _finish(ship: CapitalShip, stays: bool = true) -> void:
	_show(ship, 1.0 if stays else _rule("gone_phase"))
	_cover(ship, false)
	ship.tier_exempt = bool(_moves[ship]["tier_exempt"])
	_moves.erase(ship)
	_hold_fire(ship, false)


func _show(ship: CapitalShip, phase: float) -> void:
	_moves[ship]["phase"] = phase
	for node: Node in _moves[ship]["skins"]:
		if is_instance_valid(node):
			ShadowSkinMaterial.set_phase(node as MeshInstance3D, phase)
	_cover(ship, phase < _rule("covered_phase"))
	fighters.show_with(ship, phase, is_covered(ship))


# Out of reach of shots, rams and sensors, or back in it.
func _cover(ship: CapitalShip, on: bool) -> void:
	var move: Dictionary = _moves[ship]
	if on == move.has("layer"):
		return
	if on:
		move["layer"] = ship.collision_layer
		move["mask"] = ship.collision_mask
		ship.collision_layer = 0
		ship.collision_mask = 0
	else:
		ship.collision_layer = int(move["layer"])
		ship.collision_mask = int(move["mask"])
		move.erase("layer")
	SimCore.set_sheltered(ship.get_instance_id(), on)


func _hold_fire(ship: CapitalShip, on: bool) -> void:
	var guns: CapitalGuns = CapitalGuns.of(get_parent())
	if guns != null:
		guns.hold(ship, on)
	var beams: CapitalBeams = CapitalBeams.of(get_parent())
	if beams != null:
		beams.hold(ship, on)


static func _rule(key: String) -> float:
	return float(CapitalData.table("phase_transit").get(key, 0.0))
