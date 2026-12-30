class_name StationLaunchHall
extends RefCounted
## The moving parts of a Cobra bay drawn as props (the reference station's, M10-T140): each arm's launch carriages (a truss tower
## hung from the ceiling's track) a slot each (the first wave's over the doors, the second's a slot aft of them); each carriage's
## arm, turning in the bearings at the feet of the tower's three posts behind its fighter, two bars fore between the wings whose
## jaws squeeze the cockpit's sides, which turns it from stored to nose down about the bearings and swings back up after the
## release, the tower standing still; the grip's two jaws, which drop open as the drop begins (`LaunchSequence.grip_share`); the
## track's move a slot forward that brings the second wave over the doors (`LaunchSequence.track_share`); and each bay's two lamp
## sets, red with some white with the doors shut and red while any of its doors is open, as in the show. Found from the drum's
## props and hardpoints as `StationDoorLeaves` finds the leaves; a station without these props has none and nothing here moves.

## The bay's lights while a launch runs (`light`, `light_aft`, `light_white`), all inside the bay only
## (`LightEmitter.interior_only`), so the hull and the shut doors' faces outside never catch them: two red ones a quarter of the row
## fore and aft of its middle, shut and open, and a white one at the middle while the doors are shut. Their energy, range, and
## how far toward the axis from the hang points they hang.
const LIGHT_SHUT := Color(1.0, 0.13, 0.07)
const LIGHT_OPEN := Color(1.0, 0.08, 0.04)
const LIGHT_WHITE := Color(0.9, 0.88, 1.0)
const LIGHT_ENERGY: float = 5.0
const WHITE_ENERGY: float = 6.0
const LIGHT_RANGE_M: float = 45.0
const LIGHT_DEPTH_M: float = 5.0
const CARRIAGE_KIND: String = "launch_carriage"
const ARM_KIND: String = "launch_arm"
## The grip's jaws by the side of the arm's x they close from; each drops open toward the nose by the layout's `jaw_open_deg`.
const JAW_KINDS: Dictionary = {1.0: "launch_jaw_xpos", -1.0: "launch_jaw_xneg"}
const LAMPS_SHUT: String = "cobra_hall_white"
const LAMPS_OPEN: String = "cobra_hall_red"

# By arm name: the carriages and their arms, each an Array of {mm: MultiMesh or null, index, base: Transform3D (at rest, its origin
# on the hang point)} in track-slot order, fore to aft.
var _carriages: Dictionary = {}
var _arms: Dictionary = {}
var _jaws: Dictionary = {}  # arm name -> {side: the jaws, as the carriages}
var _pivot := Vector3.ZERO  # the arm's bearing at the posts' feet from the hang point, arm frame (`cobra_arm`'s `turn_pivot_m`)
var _jaw_open_rad: float = 0.0
# By bay name: {arm, slots: [the first wave's slot, the second's]}.
var _bays: Dictionary = {}
var _slot_m: Dictionary = {}  # arm name -> how far the track moves the second wave forward, m
var _track: Dictionary = {}  # arm name -> the track's last share (0 at rest, 1 a slot forward)
var _turns: Dictionary = {}  # "<arm>/<slot>" -> its arm's last share (0 up, 1 down)
var _grips: Dictionary = {}  # "<arm>/<slot>" -> its grip's last share (0 holding, 1 open)
# By arm name: {shut: Array of {mm, index, base}, open: the same}.
var _lamps: Dictionary = {}
var _open: Dictionary = {}  # arm name -> whether its bay was last set lit for open doors
## The launching bay's red lights in the scene's `LightRig` (lit by `show`, put out by `put_out`), or null.
var light: LightEmitter = null
var light_aft: LightEmitter = null
## Its white light, in the rig only while the doors are shut, or null.
var light_white: LightEmitter = null


## The carriages, arms and lamps of every bay and arm in `hardpoints`, found among `piece`'s props (the drum's `RenderPiece`).
static func find(piece: RenderPiece, hardpoints: StationHardpoints) -> StationLaunchHall:
	var made := StationLaunchHall.new()
	if piece == null or piece.sections == null or hardpoints == null:
		return made
	var pivot: Array = hardpoints.cobra_arm.get("turn_pivot_m", [0.0, 0.0])
	made._pivot = Vector3(0.0, float(pivot[0]), float(pivot[1]))
	made._jaw_open_rad = deg_to_rad(float(hardpoints.cobra_arm.get("jaw_open_deg", 0.0)))
	var groups: Dictionary = {}
	for group: Dictionary in piece.sections.prop_groups:
		groups[String(group["kind"])] = group
	for bay: Dictionary in hardpoints.cobra_bays:
		var arm: String = String(bay.get("arm", ""))
		var normal: Vector3 = bay["normal"]
		if not made._carriages.has(arm):
			var carriages: Array[Dictionary] = _instances(piece, groups, CARRIAGE_KIND, normal)
			if carriages.is_empty():
				continue
			made._carriages[arm] = carriages
			made._arms[arm] = _instances(piece, groups, ARM_KIND, normal)
			made._jaws[arm] = {}
			for side: float in JAW_KINDS:
				made._jaws[arm][side] = _instances(piece, groups, String(JAW_KINDS[side]), normal)
			made._slot_m[arm] = LaunchFit.path_length(bay["staging_path"] as Array[Vector3])
			made._lamps[arm] = {"shut": _instances(piece, groups, LAMPS_SHUT, normal), "open": _instances(piece, groups, LAMPS_OPEN, normal)}
			made._open[arm] = true  # so the first set_open(false) draws the shut lamps
			made.set_open(arm, false)
		var first: int = 2 * (int(bay["door_number"]) - 1)
		if first + 1 < (made._carriages[arm] as Array).size():
			made._bays[String(bay["name"])] = {"arm": arm, "slots": [first, first + 1]}
	return made


# The instances of prop kind `kind` that stand on the arm facing `normal`, in the order they were placed, with their node's MultiMesh
# when drawn.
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


## How many launch arms there are (a carriage each, two a door).
func arm_count() -> int:
	var n: int = 0
	for arm: String in _arms:
		n += (_arms[arm] as Array).size()
	return n


## Turns the arm holding bay `bay_name`'s fighter of `wave` (1 or 2): `share` 0 up to 1 down (a quarter turn about the arm's
## across axis through its bearing, nose to the doors); its tower stands still.
func set_arm(bay_name: String, wave: int, share: float) -> void:
	share = clampf(share, 0.0, 1.0)
	var slot: int = _slot(bay_name, wave)
	if slot < 0:
		return
	var arm: String = _bays[bay_name]["arm"]
	var key: String = "%s/%d" % [arm, slot]
	if float(_turns.get(key, 0.0)) == share:
		return
	_turns[key] = share
	_upload(arm, slot)


## Opens the grip holding bay `bay_name`'s fighter of `wave` (1 or 2): `share` 0 holding to 1 open.
func set_grip(bay_name: String, wave: int, share: float) -> void:
	share = clampf(share, 0.0, 1.0)
	var slot: int = _slot(bay_name, wave)
	if slot < 0:
		return
	var arm: String = _bays[bay_name]["arm"]
	var key: String = "%s/%d" % [arm, slot]
	if float(_grips.get(key, 0.0)) == share:
		return
	_grips[key] = share
	_upload(arm, slot)


## How far the grip holding bay `bay_name`'s fighter of `wave` was last opened (0 holding to 1 open).
func grip_share(bay_name: String, wave: int = 1) -> float:
	var slot: int = _slot(bay_name, wave)
	return float(_grips.get("%s/%d" % [_bays[bay_name]["arm"], slot], 0.0)) if slot >= 0 else 0.0


## How far the arm holding bay `bay_name`'s fighter of `wave` was last turned (0 up to 1 down).
func arm_share(bay_name: String, wave: int = 1) -> float:
	var slot: int = _slot(bay_name, wave)
	return float(_turns.get("%s/%d" % [_bays[bay_name]["arm"], slot], 0.0)) if slot >= 0 else 0.0


## Moves arm `arm_name`'s track: `share` 0 at rest to 1 a slot forward (the second wave over the doors).
func set_track(arm_name: String, share: float) -> void:
	share = clampf(share, 0.0, 1.0)
	if not _carriages.has(arm_name) or float(_track.get(arm_name, 0.0)) == share:
		return
	_track[arm_name] = share
	for slot: int in (_carriages[arm_name] as Array).size():
		_upload(arm_name, slot)


## How far arm `arm_name`'s track was last moved (0 at rest to 1 a slot forward).
func track_share(arm_name: String) -> float:
	return float(_track.get(arm_name, 0.0))


## Where the carriage holding bay `bay_name`'s fighter of `wave` stands now, in its section's frame (its origin on the hang point;
## it moves only with the track).
func carriage_transform(bay_name: String, wave: int = 1) -> Transform3D:
	var slot: int = _slot(bay_name, wave)
	return _carriage_at(String(_bays[bay_name]["arm"]), slot) if slot >= 0 else Transform3D.IDENTITY


## Where the arm holding bay `bay_name`'s fighter of `wave` stands now, in its section's frame.
func arm_transform(bay_name: String, wave: int = 1) -> Transform3D:
	var slot: int = _slot(bay_name, wave)
	return _arm_at(String(_bays[bay_name]["arm"]), slot) if slot >= 0 else Transform3D.IDENTITY


## How far the track has moved that carriage from where it rests, in its section's frame.
func carriage_shift(bay_name: String, wave: int = 1) -> Vector3:
	var slot: int = _slot(bay_name, wave)
	if slot < 0:
		return Vector3.ZERO
	return carriage_transform(bay_name, wave).origin - (((_carriages[_bays[bay_name]["arm"]] as Array)[slot] as Dictionary)["base"] as Transform3D).origin


func _slot(bay_name: String, wave: int) -> int:
	if not _bays.has(bay_name) or wave < 1 or wave > 2:
		return -1
	return int((_bays[bay_name]["slots"] as Array)[wave - 1])


# A slot's place on the track now: at rest, or moved a slot forward with the conveyor.
func _track_at(arm: String, slot: int) -> Transform3D:
	var base: Transform3D = ((_carriages[arm] as Array)[slot] as Dictionary)["base"]
	var forward: Vector3 = -(base.basis * Vector3.BACK).normalized()
	return Transform3D(base.basis, base.origin + forward * float(_slot_m[arm]) * track_share(arm))


func _turn(arm: String, slot: int) -> float:
	return 0.5 * PI * float(_turns.get("%s/%d" % [arm, slot], 0.0))


func _carriage_at(arm: String, slot: int) -> Transform3D:
	return _track_at(arm, slot)


# The arm turns with its fighter about the bearing at the posts' feet.
func _arm_at(arm: String, slot: int) -> Transform3D:
	var at: Transform3D = _track_at(arm, slot)
	var turn := Basis(Vector3.RIGHT, _turn(arm, slot))
	return at * Transform3D(turn, _pivot - turn * _pivot)


# A jaw on its upright hinge at its bar's fore end (placed in the arm's frame), swung toward the nose by its grip's share: down
# the drop once the fighter hangs nose down.
func _jaw_at(arm: String, slot: int, side: float) -> Transform3D:
	var jaw: Dictionary = ((_jaws[arm] as Dictionary)[side] as Array)[slot]
	var arm_base: Transform3D = ((_arms[arm] as Array)[slot] as Dictionary)["base"]
	var hinge: Transform3D = arm_base.affine_inverse() * (jaw["base"] as Transform3D)
	var fold := Basis(Vector3.UP, -side * _jaw_open_rad * float(_grips.get("%s/%d" % [arm, slot], 0.0)))
	return _arm_at(arm, slot) * hinge * Transform3D(fold, Vector3.ZERO)


func _upload(arm: String, slot: int) -> void:
	_put(_carriages[arm], slot, _carriage_at(arm, slot))
	var arms: Array = _arms.get(arm, [])
	_put(arms, slot, _arm_at(arm, slot) if slot < arms.size() else Transform3D.IDENTITY)
	for side: float in (_jaws.get(arm, {}) as Dictionary):
		var jaws: Array = _jaws[arm][side]
		if slot < jaws.size() and slot < arms.size():
			_put(jaws, slot, _jaw_at(arm, slot, side))


func _put(instances: Array, slot: int, at: Transform3D) -> void:
	if slot < instances.size() and (instances[slot] as Dictionary)["mm"] != null:
		var one: Dictionary = instances[slot]
		MultiMeshUpload.set_instance_transform(one["mm"] as MultiMesh, int(one["index"]), at)


## Lights arm `arm_name`'s bay for open doors (red) or shut ones (red with some white).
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


## Whether arm `arm_name`'s bay is lit for open doors.
func is_open(arm_name: String) -> bool:
	return bool(_open.get(arm_name, false))


## One launch's tick: its arms turned with their fighters and their grips opened as they drop, its track moved with the second wave,
## its bay lit red while any of its doors is open, and the bay's lights (added to `rig` the first time) by its first fighter's
## carriage.
func show(seq: LaunchSequence, station: Station, rig: LightRig) -> void:
	var open: Dictionary = {}  # arm name -> any door open
	for i: int in seq.bays.size():
		var bay: Dictionary = seq.bays[i]
		var arm: String = String(bay.get("arm", ""))
		for wave: int in [1, 2]:
			set_arm(String(bay["name"]), wave, seq.arm_share(i, wave))
			set_grip(String(bay["name"]), wave, seq.grip_share(i, wave))
		open[arm] = bool(open.get(arm, false)) or seq.door_share(i) > 0.0
	for arm: String in open:
		set_track(arm, seq.track_share())
		set_open(arm, bool(open[arm]))
	if _carriages.is_empty() or seq.fighters.is_empty() or rig == null:
		return
	var first: Dictionary = seq.bays[int(seq.fighters[0]["bay"])]
	var shut: bool = not is_open(String(first.get("arm", "")))
	if light == null:
		light = _emitter("cobra hall", LIGHT_SHUT, LIGHT_ENERGY)
		light_aft = _emitter("cobra hall aft", LIGHT_SHUT, LIGHT_ENERGY)
		light_white = _emitter("cobra hall white", LIGHT_WHITE, WHITE_ENERGY)
		rig.add_emitter(light)
		rig.add_emitter(light_aft)
	var fore := Vector3.INF
	var aft := -Vector3.INF
	var along: Vector3 = (first["forward"] as Vector3).normalized()
	for bay: Dictionary in seq.bays:
		var at: Vector3 = bay["rail_start"]
		fore = at if fore == Vector3.INF or at.dot(along) > fore.dot(along) else fore
		aft = at if aft == -Vector3.INF or at.dot(along) < aft.dot(along) else aft
	var up: Vector3 = -(first["normal"] as Vector3).normalized() * LIGHT_DEPTH_M
	_hang(light, station, fore.lerp(aft, 0.25) + up)
	_hang(light_aft, station, fore.lerp(aft, 0.75) + up)
	_hang(light_white, station, fore.lerp(aft, 0.5) + up)
	for red: LightEmitter in [light, light_aft]:
		red.color = LIGHT_SHUT if shut else LIGHT_OPEN
	if shut != rig.has_emitter(light_white):
		if shut:
			rig.add_emitter(light_white)
		else:
			rig.remove_emitter(light_white)


# Hangs a light at `point` of the drum. It rides the drum as drawn, which turns between the physics ticks too: a light moved only by
# the tick falls behind the launch towers and catches up again, and its glow on them flickers.
static func _hang(lamp: LightEmitter, station: Station, point: Vector3) -> void:
	lamp.position = station.to_world(point, StationHardpoints.DRUM)
	lamp.anchor = station.drum_pivot
	lamp.offset = point


static func _emitter(label: String, color: Color, energy: float) -> LightEmitter:
	var made := LightEmitter.new(label, LightEmitter.PRIORITY_MUZZLE_FLASH, color, energy, LIGHT_RANGE_M)
	made.interior_only = true
	return made


## A launch ended at once: its arms up and gripping, its track at rest, its bay lit for shut doors.
func rest(seq: LaunchSequence) -> void:
	for bay: Dictionary in seq.bays:
		for wave: int in [1, 2]:
			set_arm(String(bay["name"]), wave, 0.0)
			set_grip(String(bay["name"]), wave, 0.0)
		set_track(String(bay.get("arm", "")), 0.0)
		set_open(String(bay.get("arm", "")), false)


## Puts the bay's lights out (no launch running).
func put_out(rig: LightRig) -> void:
	if rig != null:
		for emitter: LightEmitter in [light, light_aft, light_white]:
			if emitter != null and rig.has_emitter(emitter):
				rig.remove_emitter(emitter)
	light = null
	light_aft = null
	light_white = null
