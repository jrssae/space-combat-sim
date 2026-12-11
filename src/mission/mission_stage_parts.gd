class_name MissionStageParts
extends RefCounted
## The scene parts `MissionStage` and its helpers (`MissionArrivals`, `MissionPilots`) all read: one owner, so pointing the
## stage at another part reaches every helper.

var world: WorldFrame = null
var ships: ShipPool = null
var wings: WingDirector = null
var player: Combatant = null
var jumps: JumpPointPool = null
var gates: JumpgateHost = null
var system_id: StringName = &"local"
var seed_value: int = 0
## A scenario route by its name (`GameServices.scenario_route`), or an empty Callable.
var routes: Callable = Callable()
