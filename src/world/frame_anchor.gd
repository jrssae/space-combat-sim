class_name FrameAnchor
extends RefCounted
## What the `WorldFrame` falls with (D64): with a star system set, the World falls with an anchor (a place on a rail, such as
## the station, or a free-falling test particle on an orbit), and `origin` is measured from that anchor, so every `UniversePos`
## is relative to it. The core holds the anchor in 64-bit. The tick's gravity sample is taken first in the tick
## (`WorldFrame.SAMPLE_PRIORITY`), so every mover reads the same one, and the anchor steps last (`FRAME_STEP_PRIORITY`, after
## the core's `sync_out`), with that same sample. Local physics feels only the residual: the pull at a point less the anchor's.
## With no system, or far from every body's zone, the residual is exactly zero.
##
## It also keeps the rail the world was laid out on (the home rail): while the console has the frame on another anchor,
## what is tied to the anchor rides the home rail, and it goes back exactly where it stood when the frame returns. The World
## is given per call; this keeps no reference to it.

## Meta on an anchor-tied node: what its drift still owes it below its own 32-bit step.
const DRIFT_OWED_META := &"_scs_drift_owed"

## The star system the frame falls in, or null for none (no pull at all), and the name of its anchor: a place, or the body a
## free-falling anchor circles.
var star_system: StarSystem = null
var anchor_name: StringName = &""
## Where the scenario's origin (a `UniversePos` of zero) stands from the place the World rides: game axes, m, 64-bit; zero on
## an orbit. The anchor is that point, carried along the place's rail.
var anchor_offset: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])
## The rail the world was laid out on: the place (or body) `WorldFrame.anchor_on_rail` was given, so what is tied to the anchor
## keeps riding it when the console puts the frame on another anchor; empty for a world laid out on an orbit or none.
var home_id: StringName = &""
## The system time at sim time 0 (the scenario's epoch). Everything that asks the ephemeris uses `WorldFrame.system_time()`.
var epoch_s: float = 0.0
## Where the scenario's origin stands from the home rail (`anchor_on_rail`'s offset), whether the anchor is a rail, whether
## the anchor-tied things ride the home rail rather than the anchor, and that rail's velocity in the local frame at the last
## sample.
var home_offset: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])
var rides_rail: bool = false
var tracks_home: bool = false
var home_velocity: Vector3 = Vector3.ZERO

var _sim: SimCore = null
# The home rail's point against the anchor at the last sample.
var _home_point: PackedFloat64Array = PackedFloat64Array()
# What the anchor-tied things still have to move, below what 32 bits could carry in one tick's shift: carried over, so a
# steady drift does not round the same way every tick.
var _drift_owed: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])
# Where each anchor-tied node and static row stood against the home rail when the console took the frame off it, 64-bit:
# far from the local origin 32 bits round them by metres, so they go back exactly when the frame returns.
var _pins: Dictionary = {}
var _row_pins: Dictionary[int, PackedFloat64Array] = {}


## The World's native core, once it has one.
func attach(sim: SimCore) -> void:
	_sim = sim


## The world is laid out on `place`'s rail, the scenario's origin `offset` from it.
func home_on(place: StringName, offset: PackedFloat64Array) -> void:
	home_id = place
	_pins.clear()
	_row_pins.clear()
	home_offset = offset.duplicate() if offset.size() == 3 else PackedFloat64Array([0.0, 0.0, 0.0])


## The world is laid out on an orbit: no home rail.
func home_none() -> void:
	home_id = &""
	_pins.clear()
	_row_pins.clear()


## Puts the core's frame on `place`'s rail; false, with a warning naming `world`, when it cannot.
func rail(world: Node3D, system: StarSystem, place: StringName, offset: PackedFloat64Array) -> bool:
	if not _take_system(world, system, place):
		return false
	if not _sim.core.frame_anchor_on_rail(system.index_of(place)):
		push_warning("WorldFrame: %s cannot anchor on %s" % [world.name, place])
		return false
	anchor_offset = offset.duplicate() if offset.size() == 3 else PackedFloat64Array([0.0, 0.0, 0.0])
	rides_rail = true
	_anchored(system, place)
	return true


## Puts the core's frame on a free-falling particle with `state` against `body` at system time `time_s`; false, with a
## warning naming `world`, when it cannot.
func orbit(world: Node3D, system: StarSystem, body: StringName, state: PackedFloat64Array, time_s: float) -> bool:
	if not _take_system(world, system, body):
		return false
	var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	if not _sim.core.frame_anchor_in_orbit(system.index_of(body), state, time_s, dt):
		push_warning("WorldFrame: %s cannot fall round %s from %s" % [world.name, body, state])
		return false
	anchor_offset = PackedFloat64Array([0.0, 0.0, 0.0])
	rides_rail = false
	_anchored(system, body)
	return true


## No star system: nothing pulls.
func clear() -> void:
	star_system = null
	anchor_name = &""
	anchor_offset = PackedFloat64Array([0.0, 0.0, 0.0])
	home_id = &""
	tracks_home = false
	_pins.clear()
	_row_pins.clear()


## The home rail's state `home` in the local frame at this sample: what is tied to the anchor moves as the rail moved against
## the anchor since the last one (`drift` takes that step), then the rail's place and velocity are kept.
func follow(home: PackedFloat64Array, origin: UniversePos, drift: Callable) -> void:
	# The rail against the anchor itself, which no rebase changes.
	var point := PackedFloat64Array([home[0] + origin.x + anchor_offset[0], home[1] + origin.y + anchor_offset[1],
			home[2] + origin.z + anchor_offset[2]])
	if _home_point.size() == 3:
		drift.call(PackedFloat64Array([_home_point[0] - point[0], _home_point[1] - point[1], _home_point[2] - point[2]]))
	_home_point = point
	home_velocity = Vector3(home[3], home[4], home[5])


## The frame moved by `moved` (metres, 64-bit) against its anchor: the 32-bit shift the anchor-tied things take now, what is
## below that carried to the next.
func carry(moved: PackedFloat64Array) -> Vector3:
	var shift := Vector3.ZERO
	for axis: int in 3:
		_drift_owed[axis] -= moved[axis]
		shift[axis] = _drift_owed[axis]
		_drift_owed[axis] -= shift[axis]
	return shift


## Moves `world`'s anchor-tied nodes the other way from `moved`.
func drift_nodes(world: Node3D, moved: PackedFloat64Array) -> void:
	var step := PackedFloat64Array([-moved[0], -moved[1], -moved[2]])
	for member: Node in world.get_tree().get_nodes_in_group(WorldFrame.ANCHORED_GROUP):
		var node := member as Node3D
		if node != null and world.is_ancestor_of(node):
			_drift_node(node, step)


## Leaving the home rail (its state `home` in the local frame): notes where `world`'s anchor-tied nodes and static rows stand
## against it.
func pin(world: Node3D, home: PackedFloat64Array) -> void:
	_pins.clear()
	_row_pins.clear()
	if home.size() < 3:
		return
	for member: Node in world.get_tree().get_nodes_in_group(WorldFrame.ANCHORED_GROUP):
		var node := member as Node3D
		if node != null and world.is_ancestor_of(node):
			var at: Vector3 = node.global_position
			_pins[node] = PackedFloat64Array([at.x - home[0], at.y - home[1], at.z - home[2]])
	var owner: int = world.get_instance_id()
	for i: int in StaticRows.ids.size():
		if StaticRows.worlds[i] == owner:
			var at: Vector3 = StaticRows.positions[i]
			_row_pins[StaticRows.ids[i]] = PackedFloat64Array([at.x - home[0], at.y - home[1], at.z - home[2]])


## Back on the home rail (its state `home`): the pinned nodes and rows go back exactly where they stood against it. True when
## anything was pinned; the World then lets every holder of their places take them again.
func unpin(world: Node3D, home: PackedFloat64Array) -> bool:
	if _pins.is_empty() and _row_pins.is_empty():
		return false
	if home.size() >= 3:
		for key: Variant in _pins:
			var node: Node3D = key as Node3D if is_instance_valid(key) else null
			if node != null and node.is_inside_tree():
				var pin_at: PackedFloat64Array = _pins[key]
				node.global_position = Vector3(home[0] + pin_at[0], home[1] + pin_at[1], home[2] + pin_at[2])
				node.remove_meta(DRIFT_OWED_META)
		var places: Dictionary = {}
		for id: int in _row_pins:
			var row: PackedFloat64Array = _row_pins[id]
			places[id] = Vector3(home[0] + row[0], home[1] + row[1], home[2] + row[2])
		StaticRows.place_rows(world, places)
	_pins.clear()
	_row_pins.clear()
	return true


## Whether the frame is on the rail the world was laid out on, so the anchor-tied things stand where the scenario put them:
## false after the console moved it to a body's orbit or another rail.
func on_home_rail() -> bool:
	return home_id != &"" and not tracks_home and anchor_name == home_id


## Whether the frame rides a rail, a place's or a body's own (`frame drop`), rather than a free-falling particle.
func on_rail() -> bool:
	return star_system != null and rides_rail


## The anchor against the centre of the body it circles: position then velocity (six numbers, m and m/s, game axes, 64-bit);
## empty with none.
func anchor_state() -> PackedFloat64Array:
	if star_system == null or not _has_core():
		return PackedFloat64Array()
	var raw: PackedFloat64Array = _sim.core.frame_anchor_state(1.0 / float(Engine.physics_ticks_per_second))
	return raw.slice(1) if raw.size() == 7 else PackedFloat64Array()


## What the frame falls with, for the console: `none`, `rail <place>` or `orbit <body>`.
func anchor_text() -> String:
	if star_system == null or not _has_core():
		return "none"
	return "%s %s" % [_sim.core.frame_anchor_kind(), anchor_name]


## The body that pulls hardest at a local position, for the HUD's reference: `{index, id, position, velocity, pull}`, its
## centre and velocity in the local frame (64-bit numbers, `PackedFloat64Array` of three) and its pull there; empty where
## nothing pulls.
func reference_body(local_pos: Vector3) -> Dictionary:
	if star_system == null or not _has_core():
		return {}
	var raw: PackedFloat64Array = _sim.core.frame_reference_body(local_pos, _tick_s())
	if raw.size() != 10:
		return {}
	var index: int = int(raw[0])
	return {"index": index, "id": star_system.id_at(index), "position": raw.slice(1, 4), "velocity": raw.slice(4, 7),
			"pull": Vector3(raw[7], raw[8], raw[9])}


## The ships and capitals that hit a body this tick, as `[body id, body index, ...]` (the core checks every row).
func impacts() -> PackedInt64Array:
	if star_system == null or not _has_core():
		return PackedInt64Array()
	return _sim.core.frame_impacts()


## A body or place's centre and velocity in the local frame (six numbers, 64-bit), empty when it cannot be placed.
func body_state(id: StringName) -> PackedFloat64Array:
	if star_system == null or not _has_core() or not star_system.has_id(id):
		return PackedFloat64Array()
	return _sim.core.frame_body_state(star_system.index_of(id), _tick_s())


## The pull at the anchor this tick, which the whole frame falls with.
func pull() -> Vector3:
	if star_system == null or not _has_core():
		return Vector3.ZERO
	return _sim.core.callv(&"frame_pull", [])


func _has_core() -> bool:
	return _sim != null and is_instance_valid(_sim) and _sim.core != null


# The sim time one physics tick covers (what `delta` is), with the engine's time scale in it.
static func _tick_s() -> float:
	return Engine.time_scale / float(Engine.physics_ticks_per_second)


func _take_system(world: Node3D, system: StarSystem, id: StringName) -> bool:
	if not _has_core():
		push_warning("WorldFrame: %s has no core, so no frame" % world.name)
		return false
	if system == null or not system.is_valid() or not system.has_id(id):
		push_warning("WorldFrame: %s: no usable star system with %s" % [world.name, id])
		return false
	_sim.core.frame_set_system(system.ephemeris(), system.a_min)
	_sim.core.frame_set_impact_radii(system.impact_radii())
	return true


func _anchored(system: StarSystem, id: StringName) -> void:
	star_system = system
	anchor_name = id
	tracks_home = home_id != &"" and not (rides_rail and id == home_id)
	_home_point = PackedFloat64Array()


# Moves an anchor-tied node by `step` (m, 64-bit), carrying over what its own 32-bit position could not take: far from the
# origin (Babylon 5 is 27 500 km off with the player in a low orbit) one rounding per tick would add up to kilometres.
func _drift_node(node: Node3D, step: PackedFloat64Array) -> void:
	var owed: PackedFloat64Array = node.get_meta(DRIFT_OWED_META, PackedFloat64Array([0.0, 0.0, 0.0]))
	var want := PackedFloat64Array([owed[0] + step[0], owed[1] + step[1], owed[2] + step[2]])
	var before: Vector3 = node.global_position
	node.global_position = before + Vector3(want[0], want[1], want[2])
	var after: Vector3 = node.global_position
	node.set_meta(DRIFT_OWED_META, PackedFloat64Array([want[0] - (after.x - before.x), want[1] - (after.y - before.y),
			want[2] - (after.z - before.z)]))
