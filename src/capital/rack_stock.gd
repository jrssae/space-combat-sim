class_name RackStock
extends Node
## What hangs on a carrier's racks (`WarshipRacks`) and what of it is out: its numbers from the data, the racks, the hulls behind them, and
## the counts of both.

const Order = CarrierWing.Order

## The most out at once; seconds of calm before they are called home, a leaving ship waits for them, a lost wing's relief takes, and between two.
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
var wings: RackWings = null
## What the first wing that is out is told; set, it is every wing's.
var order: Order:
	get:
		return wings.order()
	set(wanted):
		wings.set_order(wanted)
## The last count of hostiles within reach, fighters and warships.
var threat: Vector2i = Vector2i.ZERO
var sent: int = 0
var recoveries: int = 0
var lost: int = 0
var jumping: bool = false
## What a jump does to its launches.
var stop := LaunchStop.new()

var _ship: CapitalShip = null
var _type: StringName = &""
var _full: int = 0
var _flights: RackFlights = null
var _hulls: RackHulls = null
var _jump: RackJump = null
var _ready_hulls: bool = false
var _waiting: int:
	get:
		return wings.waiting()
	set(count):
		wings.set_waiting(count)
var _since_launch_s: float = INF
var _look_in_s: float = 0.0
var _idle_in_s: float = 0.0
var _calm_for_s: float = 0.0
var _short_for_s: float = 0.0
var _waited_s: float = 0.0
var _fought: bool = false  # sent some against this threat
var _held: bool = false  # recalled by order: nobody goes until a new threat comes
var _fewest: Vector2i = Vector2i.ZERO


## Every rack that stands and is not kept for one out holds a ship again.
func restock() -> void:
	lost = 0
	for w: RackWing in wings.list:
		w.lost = 0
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


## Builds the hulls that may go out, while nobody minds the time it takes.
func prepare() -> void:
	if _ready_hulls or aboard() == 0 or not _ship.is_inside_tree():
		return
	_ready_hulls = true
	_hulls.prepare(mini(out_most, aboard()))


func _show() -> void:
	if look != null:
		look.match_racks(cradles)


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


## Whether `hull`, called home, will come: not one that found no rack to take it. One still leaving turns round once it is let go.
func is_bound_home(hull: CapitalShip) -> bool:
	return _flights.stage_of(hull) not in [RackFlights.Stage.OUT, RackFlights.Stage.FORMING]


## Whether `hull` drops out of its recess now, is drawn into it, or is in a funnel: where it may touch the ship.
func in_recess(hull: CapitalShip) -> bool:
	return _flights.stage_of(hull) in [RackFlights.Stage.LEAVING, RackFlights.Stage.DRAWN_IN, RackFlights.Stage.AWAY]


func rack_of(hull: CapitalShip) -> int:
	return _flights.rack_of(hull)


## The index of the wing `hull` flies with.
func wing_of(hull: CapitalShip) -> int:
	return _flights.wing_of(hull)


## How many more may be out.
func room() -> int:
	return out_most - out_count() - _waiting


## How many of `hulls` stand in their places below the ship.
func formed(hulls: Array[CapitalShip]) -> int:
	return hulls.filter(_flights.is_formed.bind(RackFlights.FORMED_M)).size()


func has_racks() -> bool:
	return cradles.count_in(CarrierCradles.State.LOST) < cradles.count()


func has_power() -> bool:
	return _ship.damage == null or _ship.damage.has_power()
