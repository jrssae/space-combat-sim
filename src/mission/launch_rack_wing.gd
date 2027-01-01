class_name LaunchRackWing
extends Node
## The rest of the player's wing in Babylon 5's launch bay in free flight: a fighter on every carriage of the arm the player's own
## does not hang on, the wing's own craft whatever the player flies (`LaunchWings.craft_of`) in its paint, numbered 2 onward. They
## are pictures, as the craft in a carrier's bay are (`HangarStands`): no pilot, no body, nothing to target; they ride the drum and
## stay when the player leaves.
##
## A change of ship or livery redraws them. One that launches is missing from its place while it flies, and so many hang there as the
## wing has left to launch (`LaunchWings.aboard`). `places` puts each launching fighter on the carriage its picture hung on. Missions
## launch with their own wingmen and never have them.

## Farther off than this they are not drawn, m.
const SEEN_M: float = 5000.0
const NODE_NAME: StringName = &"LaunchRackWing"

var services: GameServices = null

var _craft: Node3D = null  # holds the parked meshes, under the drum section that draws the carriages
var _wing: String = ""  # the arm they hang on
var _door: int = 0  # the door the player's fighter left from, whose carriage stays free; 0 before a launch
var _seen: Dictionary = {}  # the player's launch that parked them
var _ship: Ship = null  # the player's ship and paint they were drawn after
var _paint: Livery = null
var _hung: Array[Dictionary] = []  # each `{mesh, number, bay, wave, rest}`, by number


func _init() -> void:
	name = NODE_NAME
	process_mode = Node.PROCESS_MODE_PAUSABLE


## The meshes of the fighters parked now, in the order of their numbers.
func parked() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if _craft != null and is_instance_valid(_craft):
		for one: Dictionary in _hung:
			if (one["mesh"] as MeshInstance3D).visible:
				out.append(one["mesh"])
	return out


## The door the places of wing `wing`'s arm count from: the player's own while its wing hangs there, else the first.
func door_of(wing: String) -> int:
	return _door if _holds(wing) else 1


## The place on wing `wing`'s arm, counted from door `door`, that each fighter called `ids` launches from: where its number hangs, or a
## free one for a number that hangs nowhere. The player (`player_id`) has the first. Empty, for one after the other, where none hang.
func places(wing: String, door: int, ids: PackedStringArray, player_id: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	if not _holds(wing) or door != _door:
		return out
	for id: String in ids:
		var number: int = int(Livery.parse_name(id)[1])
		out.append(0 if id == player_id else (number - 1 if number > 1 and number <= _hung.size() + 1 and not out.has(number - 1) else -1))
	for i: int in out.size():
		if out[i] < 0:
			out[i] = range(1, 2 * LaunchDirector.WING_SIZE).filter(func(place: int) -> bool: return not out.has(place))[0]
	return out


func _holds(wing: String) -> bool:
	return _door > 0 and wing.to_lower() == _wing and not _hung.is_empty()


func _physics_process(_delta: float) -> void:
	if services == null or not services.livery_choice or services.launches == null:
		return
	for launch: Dictionary in services.launches.launches:
		if not String(launch["player"]).is_empty() and not is_same(launch, _seen):
			_seen = launch
			var seq: LaunchSequence = launch["seq"]
			_wing = launch["wing"]
			_door = int((seq.bays[int(seq.fighters[0]["bay"])] as Dictionary)["door_number"])
			_ship = null  # draw them afresh
	if _door == 0 or not services.player_alive or not is_instance_valid(services.ship):
		return
	if not is_same(services.ship, _ship) or not is_same(services.ship.livery, _paint):
		if _ship != null:  # another ship or livery: the wing the next launch leaves with
			_wing = services.launch_arm(services.docking.relaunch_wing)
			_door = services.docking.relaunch_door
		_ship = services.ship
		_paint = services.ship.livery
		_draw()
	if not _hung.is_empty() and not is_instance_valid(_craft):
		_clear()  # the station they hung in is gone, and they with it
	if not _hung.is_empty():
		_show_who_is_home()


# Those of the wing that fly are missing from their places, as is any where a launching fighter hangs; the rest ride the track.
func _show_who_is_home() -> void:
	var out: Dictionary = {}  # the numbers flown and the places taken
	var own: Wing = services.launches.wings.led_by_player(_wing.to_upper())
	if own != null:
		for member: Combatant in own.members():
			out[int(Livery.parse_name(member.display_name)[1])] = true
	for launch: Dictionary in services.launches.launches:
		if launch["wing"] == _wing:
			var seq: LaunchSequence = launch["seq"]
			for f: Dictionary in seq.fighters:
				if f["phase"] != LaunchSequence.Phase.RELEASED:
					out["%s/%d" % [(seq.bays[int(f["bay"])] as Dictionary)["name"], f["wave"]]] = true
	var left: int = services.launches.wings.aboard(_wing)
	var hall: StationLaunchHall = services.launches.launch_hall()
	for one: Dictionary in _hung:
		var mesh: MeshInstance3D = one["mesh"]
		mesh.visible = left > 0 and not out.has(one["number"]) and not out.has("%s/%d" % [one["bay"], one["wave"]])
		if mesh.visible:
			left -= 1
			mesh.position = (one["rest"] as Vector3) + hall.carriage_shift(one["bay"], one["wave"])


func _clear() -> void:
	if _craft != null and is_instance_valid(_craft):
		_craft.get_parent().remove_child(_craft)
		_craft.queue_free()
	_craft = null
	_hung.clear()


func _draw() -> void:
	_clear()
	# Only a fighter of a wing that leaves from a Cobra bay has one there.
	var alone: bool = services.wings != null and services.wings.player_flies_alone
	if DockingBayFit.launch_of(services.player_hull) != DockingBayFit.Launch.COBRA_BAY or alone:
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
		_hung.append({"mesh": shown, "number": i + 1, "bay": bay_name, "wave": int(f["wave"]), "rest": shown.position})


# The drum section whose props are the launch carriages, or null.
func _carriage_section(station: Station) -> Node3D:
	if station == null or station.drum_piece == null or station.drum_piece.sections == null:
		return null
	for group: Dictionary in station.drum_piece.sections.prop_groups:
		if String(group["kind"]) == StationLaunchHall.CARRIAGE_KIND:
			return station.drum_piece.section_node(String(group["section"]))
	return null
