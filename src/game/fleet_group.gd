class_name FleetGroup
extends RefCounted
## One fleet in the scene: what it is made of, where it gathers and how it comes in. `FleetSpawner` makes and steps it.

enum State { WAITING, ARRIVING, SPREADING, HERE }

const STATE_NAMES: PackedStringArray = ["waiting", "arriving", "spreading", "here"]

## The checked fleet file (`FleetData.load_fleet`).
var fleet: Dictionary = {}
## What it is called, and the side it flies for (the file's, or the one its scenario entry gives it).
var label: String = ""
var faction: StringName = &""
## Where the fleet's own middle is, and its frame: -z ahead.
var at: UniversePos = null
var basis: Basis = Basis.IDENTITY
## How it comes in (`FleetSpawner.ARRIVALS`), and when, s of sim time.
var arrive: StringName = &"placed"
var due_s: float = 0.0
## Whether it lays its file's minefields once it stands in its places.
var lays_mines: bool = true
## The capitals' helms stay where they are put, or their brains steer.
var held: bool = false
var state: State = State.WAITING
## Its warships in the file's order, each one's hull type and its place in the fleet's frame.
var capitals: Array[CapitalShip] = []
var types: Array[StringName] = []
var places: PackedVector3Array = PackedVector3Array()
## Its small craft that no carrier holds, each with the pilot it was given: a ship the pool has used again flies another.
var craft: Dictionary[Combatant, PilotBrain] = {}
## The first point it came out of, all it came out of, and how many it opened so far.
var point: JumpVortex = null
var points: Array[JumpVortex] = []
var points_opened: int = 0
## Ships still to come through a gate, in order: each a capital's index or, past those, a wing's.
var gate_queue: PackedInt32Array = PackedInt32Array()
var gate_last: CapitalShip = null
var gate_asked: bool = false
## When each capital on its way to its place is there: ship -> s of sim time.
var there_s: Dictionary[CapitalShip, float] = {}
## What each ship still in a funnel flies once it is out: ship -> [heading, velocity against the World's rest].
var courses: Dictionary[CapitalShip, PackedVector3Array] = {}
var leaving: bool = false
## How its warships share the points they open as they leave.
var party: JumpParty = null
## Its way toward the enemy, while it is under way there; null for a fleet at rest or one whose brains have the helm.
var closing: FleetClosing = null
## The minefields it laid; they stay when it leaves.
var minefields: Array[MineField] = []
## Its warships' way to their places, while they come in and are not closing.
var gather: FleetGather = FleetGather.new()
## Its craft already sent into a way out.
var sent: Dictionary[Combatant, bool] = {}


## Where a place of the fleet's frame is now, World-local.
func local_of(world: WorldFrame, place: Vector3) -> Vector3:
	return world.universe_to_local(at.plus_local(basis * place))


## Whether it is only built, for whoever calls it in (`FleetSpawner.call_in`): nobody knows of it yet.
func is_parked() -> bool:
	return state == State.WAITING and is_inf(due_s)


## Its warships that still exist, waiting, flying or wrecked.
func hulls() -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	for ship: Variant in capitals:
		if is_instance_valid(ship):
			out.append(ship as CapitalShip)
	return out


## Those in play and not wrecked.
func live_capitals() -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	for ship: CapitalShip in hulls():
		if is_in_play(ship):
			out.append(ship)
	return out


## Its loose small craft still flying.
func live_craft() -> Array[Combatant]:
	var out: Array[Combatant] = []
	for c: Combatant in craft:
		if is_instance_valid(c) and c.driver != null and c.driver.brain == craft[c] and not c.damageable.hull.destroyed:
			out.append(c)
	return out


static func is_in_play(ship: CapitalShip) -> bool:
	return is_instance_valid(ship) and ship.is_inside_tree() and not JumpCapability.is_destroyed(ship) and not ship.is_hulk() \
			and (ship.visible or ship.is_tier_parked())


## Whether others must fly round `ship`: it is there, flying or a wreck, neither stowed nor broken up.
static func is_in_the_way(ship: CapitalShip) -> bool:
	return is_instance_valid(ship) and ship.is_inside_tree() and not JumpCapability.is_destroyed(ship) and (ship.visible or ship.is_tier_parked())


func describe() -> String:
	return "%s (%s, %s): %s, %d of %d warships, %d of its own small craft%s" % [label, fleet["id"], faction, STATE_NAMES[state],
			live_capitals().size(), capitals.size(), live_craft().size(), ", leaving" if leaving else ""]
