class_name StationLaunchHall
extends RefCounted
## The moving parts of a Cobra hall drawn as props (the reference station's, M10-T140): each door's launch arm, which turns its
## fighter from stored to nose out about the rack's hang point and swings back up after the release, and each hall's two lamp sets,
## white with the doors shut and red while any of its doors is open, as in the show. Found from the drum's props and hardpoints as
## `StationDoorLeaves` finds the leaves; a station without these props has none and nothing here moves.

## The hall's light over the first fighter's rack while a launch runs (`light`): its colours, shut and open, energy, range, and how
## far toward the axis from the rack it hangs.
const LIGHT_SHUT := Color(1.0, 0.9, 0.84)
const LIGHT_OPEN := Color(1.0, 0.1, 0.05)
const LIGHT_ENERGY: float = 6.0
const LIGHT_RANGE_M: float = 60.0
const LIGHT_DEPTH_M: float = 9.0
const ARM_KIND: String = "launch_arm_%d"
const LAMPS_SHUT: String = "cobra_hall_white"
const LAMPS_OPEN: String = "cobra_hall_red"

# By bay name: {mm: MultiMesh or null, index, base: Transform3D (the arm up, its origin on the turn's axis)}.
var _arms: Dictionary = {}
# By arm name: {shut: Array of {mm, index, base}, open: the same}.
var _lamps: Dictionary = {}
var _arm_shares: Dictionary = {}  # bay name -> last share set
var _open: Dictionary = {}  # arm name -> whether its hall was last set lit for open doors
## The launching hall's light in the scene's `LightRig` (lit by `show`, put out by `put_out`), or null.
var light: LightEmitter = null


## The arms and lamps of every bay and arm in `hardpoints`, found among `piece`'s props (the drum's `RenderPiece`).
static func find(piece: RenderPiece, hardpoints: StationHardpoints) -> StationLaunchHall:
	var made := StationLaunchHall.new()
	if piece == null or piece.sections == null or hardpoints == null:
		return made
	var groups: Dictionary = {}
	for group: Dictionary in piece.sections.prop_groups:
		groups[String(group["kind"])] = group
	for bay: Dictionary in hardpoints.cobra_bays:
		var found: Array[Dictionary] = _instances(piece, groups, ARM_KIND % int(bay["door_number"]), bay["normal"] as Vector3)
		if not found.is_empty():
			made._arms[String(bay["name"])] = found[0]
			var arm: String = String(bay.get("arm", ""))
			if not made._lamps.has(arm):
				made._lamps[arm] = {"shut": _instances(piece, groups, LAMPS_SHUT, bay["normal"] as Vector3),
						"open": _instances(piece, groups, LAMPS_OPEN, bay["normal"] as Vector3)}
				made._open[arm] = true  # so the first set_open(false) draws the shut lamps
				made.set_open(arm, false)
	return made


# The instances of prop kind `kind` that stand on the arm facing `normal` (one an arm), with their node's MultiMesh when drawn.
static func _instances(piece: RenderPiece, groups: Dictionary, kind: String, normal: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not groups.has(kind):
		return out
	var group: Dictionary = groups[kind]
	var section: Node = piece.section_node(String(group["section"]))
	var node: MultiMeshInstance3D = null
	if section != null:
		node = section.get_node_or_null("Props_%s" % kind.to_pascal_case()) as MultiMeshInstance3D
	var placed: Array[Transform3D] = group["transforms"]
	for i: int in placed.size():
		if (placed[i].basis * Vector3.UP).normalized().dot(normal.normalized()) >= 0.99:
			out.append({"mm": node.multimesh if node != null else null, "index": i, "base": placed[i]})
	return out


## How many bays have a launch arm.
func arm_count() -> int:
	return _arms.size()


## Turns bay `bay_name`'s arm: `share` 0 up to 1 down (a quarter turn about the arm's across axis, nose to the doors).
func set_arm(bay_name: String, share: float) -> void:
	share = clampf(share, 0.0, 1.0)
	if not _arms.has(bay_name) or float(_arm_shares.get(bay_name, 0.0)) == share:
		return
	_arm_shares[bay_name] = share
	var arm: Dictionary = _arms[bay_name]
	if arm["mm"] != null:
		MultiMeshUpload.set_instance_transform(arm["mm"] as MultiMesh, int(arm["index"]), arm_transform(bay_name))


## How far bay `bay_name`'s arm was last turned (0 up to 1 down).
func arm_share(bay_name: String) -> float:
	return float(_arm_shares.get(bay_name, 0.0))


## Where bay `bay_name`'s arm stands now, in its section's frame.
func arm_transform(bay_name: String) -> Transform3D:
	if not _arms.has(bay_name):
		return Transform3D.IDENTITY
	var base: Transform3D = (_arms[bay_name] as Dictionary)["base"]
	return Transform3D(base.basis * Basis(Vector3.RIGHT, 0.5 * PI * arm_share(bay_name)), base.origin)


## Lights arm `arm_name`'s hall for open doors (red) or shut ones (white and red).
func set_open(arm_name: String, open: bool) -> void:
	if not _lamps.has(arm_name) or bool(_open.get(arm_name, false)) == open:
		return
	_open[arm_name] = open
	var sets: Dictionary = _lamps[arm_name]
	for which: String in ["shut", "open"]:
		var shown: bool = open == (which == "open")
		for lamp: Dictionary in sets[which] as Array:
			if lamp["mm"] != null:
				var base: Transform3D = lamp["base"]
				MultiMeshUpload.set_instance_transform(lamp["mm"] as MultiMesh, int(lamp["index"]),
						base if shown else Transform3D(Basis.from_scale(Vector3.ONE * 1e-4), base.origin))


## Whether arm `arm_name`'s hall is lit for open doors.
func is_open(arm_name: String) -> bool:
	return bool(_open.get(arm_name, false))


## One launch's tick: its arms turned with their fighters, its hall lit red while any of its doors is open, and the hall's light
## (added to `rig` the first time) over its first fighter's rack in the same colours.
func show(seq: LaunchSequence, station: Station, rig: LightRig) -> void:
	var open: Dictionary = {}  # arm name -> any door open
	for i: int in seq.bays.size():
		var bay: Dictionary = seq.bays[i]
		set_arm(String(bay["name"]), seq.arm_share(i))
		open[String(bay.get("arm", ""))] = bool(open.get(String(bay.get("arm", "")), false)) or seq.door_share(i) > 0.0
	for arm: String in open:
		set_open(arm, bool(open[arm]))
	if arm_count() == 0 or seq.fighters.is_empty():
		return
	if light == null and rig != null:
		light = LightEmitter.new("cobra hall", LightEmitter.PRIORITY_MUZZLE_FLASH, LIGHT_SHUT, LIGHT_ENERGY, LIGHT_RANGE_M)
		rig.add_emitter(light)
	if light == null:
		return
	var first: Dictionary = seq.bays[int(seq.fighters[0]["bay"])]
	var at: Vector3 = (first["rail_start"] as Vector3) - (first["normal"] as Vector3).normalized() * LIGHT_DEPTH_M
	light.position = station.to_world(at, StationHardpoints.DRUM)
	light.color = LIGHT_OPEN if is_open(String(first.get("arm", ""))) else LIGHT_SHUT


## A launch ended at once: its arms up, its hall lit for shut doors.
func rest(seq: LaunchSequence) -> void:
	for bay: Dictionary in seq.bays:
		set_arm(String(bay["name"]), 0.0)
		set_open(String(bay.get("arm", "")), false)


## Puts the hall's light out (no launch running).
func put_out(rig: LightRig) -> void:
	if light != null and rig != null:
		rig.remove_emitter(light)
	light = null
