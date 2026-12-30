class_name LaunchRackWing
extends Node
## The rest of the player's wing in Babylon 5's launch bay in free flight: a fighter on every carriage of the arm the player's own
## does not hang on, the wing's own craft whatever the player flies (`LaunchWings.craft_of`) in its paint, numbered 2 onward. They are pictures, as the craft in a carrier's
## bay are (`HangarStands`): no pilot, no body, nothing to target; they ride the drum and stay when the player leaves.
##
## It only watches: the player launching alone parks them on that arm, a change of ship or livery redraws them, and a launch that
## brings real fighters to the arm takes them away. Missions launch with their own wingmen and never have them.

## Farther off than this they are not drawn, m.
const SEEN_M: float = 5000.0
const NODE_NAME: StringName = &"LaunchRackWing"

var services: GameServices = null

var _craft: Node3D = null  # holds the parked meshes, under the drum section that draws the carriages
var _wing: String = ""  # the arm they hang on
var _door: int = 0  # the door the player's fighter left from, whose carriage stays free; 0 while no wing is parked
var _seen: Dictionary = {}  # the player's launch that parked them
var _ship: Ship = null  # the player's ship and paint they were drawn after
var _paint: Livery = null


func _init() -> void:
	name = NODE_NAME
	process_mode = Node.PROCESS_MODE_PAUSABLE


## The parked fighters' meshes, in the order of their numbers.
func parked() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if _craft != null and is_instance_valid(_craft):
		for child: Node in _craft.get_children():
			out.append(child as MeshInstance3D)
	return out


func _physics_process(_delta: float) -> void:
	if services == null or not services.livery_choice or services.launches == null:
		return
	for launch: Dictionary in services.launches.launches:
		var alone: bool = not String(launch["player"]).is_empty() and (launch["ships"] as Dictionary).size() == 1
		if not alone:
			if launch["wing"] == _wing:
				_door = 0
				_clear()
		elif not is_same(launch, _seen):
			_seen = launch
			var seq: LaunchSequence = launch["seq"]
			_wing = launch["wing"]
			_door = int((seq.bays[int(seq.fighters[0]["bay"])] as Dictionary)["door_number"])
			_ship = null  # draw them afresh
	if _door == 0 or not services.player_alive or not is_instance_valid(services.ship):
		return
	if is_same(services.ship, _ship) and is_same(services.ship.livery, _paint):
		return
	if _ship != null:  # another ship or livery: the wing the next launch leaves with
		_wing = services.launch_arm(services.docking.relaunch_wing)
		_door = services.docking.relaunch_door
	_ship = services.ship
	_paint = services.ship.livery
	_draw()


func _clear() -> void:
	if _craft != null and is_instance_valid(_craft):
		_craft.get_parent().remove_child(_craft)
		_craft.queue_free()
	_craft = null


func _draw() -> void:
	_clear()
	# Only a fighter of a wing that leaves from a Cobra bay has one there, and none while real ones of it fly.
	var alone: bool = services.wings != null and services.wings.player_flies_alone
	if DockingBayFit.launch_of(services.player_hull) != DockingBayFit.Launch.COBRA_BAY or alone or _wingmen_fly():
		return
	var station: Station = services.launches.station()
	var hall: StationLaunchHall = services.launches.launch_hall()
	var section: Node3D = _carriage_section(station)
	if hall == null or section == null:
		return
	var ids := PackedStringArray()
	for i: int in 2 * station.hardpoints.bays_of(_wing).size():
		ids.append(str(i + 1))
	# The stored places of a whole wing, the player's first.
	var seq: LaunchSequence = LaunchSequence.create(station.hardpoints, _wing, ids, services.launches.profile, _door)
	if not seq.valid:
		return
	var wing_paint: String = _paint.wing if _paint != null else ""
	_craft = Node3D.new()
	_craft.name = "RackWing"
	section.add_child(_craft)
	for i: int in range(1, seq.fighters.size()):
		var f: Dictionary = seq.fighters[i]
		var bay_name: String = (seq.bays[int(f["bay"])] as Dictionary)["name"]
		if hall.carriage_transform(bay_name, int(f["wave"])) == Transform3D.IDENTITY:
			continue  # no carriage to hang it on
		var spec: ShipSpec = ShipCatalog.hull_spec(LaunchWings.craft_of(_wing, i + 1))
		var mesh: Mesh = MeshAssets.for_asset(spec.asset_id) if spec != null else null
		if mesh == null:
			continue
		var shown := MeshInstance3D.new()
		shown.name = "Fighter%d" % (i + 1)
		shown.mesh = mesh
		shown.layers = LightRig.INTERIOR_LAYER  # in the hall the sun does not reach it
		shown.visibility_range_end = SEEN_M
		shown.transform = section.transform.affine_inverse() * seq.local_pose(String(f["id"]))
		Livery.for_wing(wing_paint, i + 1, MeshAssets.livery_section(spec.asset_id)).apply(shown)
		_craft.add_child(shown)
		LightsOut.dress(shown, false)  # nobody is aboard


# Whether fighters of the player's wing are in play: its own wingmen, or ones launched from this arm.
func _wingmen_fly() -> bool:
	var own: Wing = services.wings.player_wing() if services.wings != null else null
	if own != null and own.members().any(func(c: Combatant) -> bool:
			return c != services.combatant and services.launches.is_flying(c)):
		return true
	return services.launches.wing_strength(_wing) > 0


# The drum section whose props are the launch carriages, or null.
func _carriage_section(station: Station) -> Node3D:
	if station == null or station.drum_piece == null or station.drum_piece.sections == null:
		return null
	for group: Dictionary in station.drum_piece.sections.prop_groups:
		if String(group["kind"]) == StationLaunchHall.CARRIAGE_KIND:
			return station.drum_piece.section_node(String(group["section"]))
	return null
