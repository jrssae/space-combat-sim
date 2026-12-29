class_name RadarContacts
extends RefCounted
## What the radar shows this frame (M4-T36, architecture §17.21): every targetable the player's `TargetingController.candidates()`
## would list (in play, not the ship's own, within its reach), as packed arrays read straight from the targetables. The radar
## needs only a position, a faction and a broadcast range per contact, so building a `TargetInfo` for each and sorting them by
## range, as the candidate list does, was most of the HUD's frame at 500 ships. Since M4-T23 the contacts come from the core's
## rows, ships in the low-attention tier among them.

var ids := PackedInt64Array()
## World-local, as `TargetInfo.position`.
var positions := PackedVector3Array()
## Each contact's faction, as an index into `faction_names` (the core's faction order, M4-T23).
var faction_ix := PackedInt32Array()
var faction_names: Array[StringName] = []
## Each contact's faction, built when read (tests).
var factions: Array[StringName]:
	get:
		var out: Array[StringName] = []
		for k: int in faction_ix:
			out.append(faction_names[k])
		return out
## Each contact's broadcast range (`Targetable.broadcast_range_m`), m: 0 for none, `INF` for everywhere.
var reach := PackedFloat64Array()
## Each contact's `Targetable.RadarMark` : a ship, a civilian hull (its role, not its faction, M7-T56), a navigation
## target or a station.
var marks := PackedByteArray()
## Each contact's extent, m: a station's bounding radius, so its rectangle takes its real size on the radar; 0 for the rest, and
## `BY_HULL` for a station drawn by its hull, whose position is then the nearest point of it.
var extents := PackedFloat64Array()
## The stations drawn by their hulls: contact id -> [its `ScsRadarHull`, where that one's pieces are now].
var hulls: Dictionary[int, Array] = {}

const BY_HULL: float = -1.0


func size() -> int:
	return ids.size()


## The contacts a ship's `candidates()` would list, without building the list: the targetables of `tree` in play and not
## under `own_body`, within `sensor_range_m` of it or their own broadcast range, and the low-attention tier's ships, read in
## one pass over the native core's rows (M4-T23: the radar reads rows, not nodes; a frame's walk of the targetables cost more
## than the tier's few hundred extra contacts). Empty in a tree with no core.
static func gather(tree: SceneTree, own_body: Node3D, sensor_range_m: float) -> RadarContacts:
	var out := RadarContacts.new()
	if tree == null or own_body == null or not own_body.is_inside_tree():
		return out
	var sim: SimCore = SimCore.for_tree(tree)
	if sim == null or sim.core == null:
		return out
	var rows: Array = sim.core.radar_contacts(own_body.global_position, own_body.get_instance_id(), sensor_range_m)
	out.ids = rows[0]
	out.positions = rows[1]
	out.faction_ix = rows[2]
	out.reach = rows[3]
	out.marks = rows[4]  # the core knows a civilian ship (1, `RadarMark.CIVILIAN`)
	out.faction_names.assign(sim.core.factions())
	out.extents.resize(out.ids.size())
	_add_marks(out, own_body.global_position)
	_add_mines(out, own_body, sensor_range_m)
	return out


## The same contacts from a list of `TargetInfo`s (tests, and a `HudInput` filled by hand).
static func from_infos(infos: Array[TargetInfo]) -> RadarContacts:
	var out := RadarContacts.new()
	for info: TargetInfo in infos:
		out.ids.append(info.id)
		out.positions.append(info.position)
		var k: int = out.faction_names.find(info.faction)
		if k < 0:
			k = out.faction_names.size()
			out.faction_names.append(info.faction)
		out.faction_ix.append(k)
		out.reach.append(info.broadcast_range_m)
		out.marks.append(_mark_of(info))
		out.extents.append(info.bounding_radius if info.station else 0.0)
	return out


# A `TargetInfo`'s radar mark, as `Targetable.radar_mark` gives it.
static func _mark_of(info: TargetInfo) -> int:
	if info.station:
		return Targetable.RadarMark.STATION
	match info.role:
		Targetable.Role.BEACON:
			return Targetable.RadarMark.NAVIGATION
		Targetable.Role.CIVILIAN:
			return Targetable.RadarMark.CIVILIAN
	return Targetable.RadarMark.SHIP


# The marks the core's rows do not carry (`Targetable.radar_marks`: the stations, the navigation targets, the civilian liners),
# each found among the contacts natively: a few dozen finds over the frame's contacts. A station brings its hull too, or its extent.
static func _add_marks(out: RadarContacts, own_position: Vector3 = Vector3.ZERO) -> void:
	if out.extents.size() != out.ids.size():
		out.extents.resize(out.ids.size())
	var listed: Dictionary = Targetable.radar_marks()
	for id: int in listed:
		var k: int = out.ids.find(id)
		if k < 0:
			continue
		out.marks[k] = listed[id]
		var marker := instance_from_id(id) as Targetable
		if listed[id] != Targetable.RadarMark.STATION or marker == null:
			continue
		var station := marker.get_parent() as Station
		var mooring: Mooring = Targetable.shown_mooring(marker)
		if mooring != null:
			out.hulls[id] = [mooring.radar_hull, mooring.radar_places()]
			out.positions[k] = mooring.nearest_hull(own_position)
		elif station != null and station.surfaces.radar_hull != null:
			out.hulls[id] = [station.surfaces.radar_hull, station.radar_places()]
			out.positions[k] = station.nearest_hull(own_position)
		else:
			out.extents[k] = marker.get_bounding_radius()
			continue
		out.extents[k] = BY_HULL


# The mines of every field the ship's side may see (M10-T15, Q20): its own and its friends' always, a hostile one only within 1 km
# of the ship. They are dots like any contact, never targets (no id of a body).
static func _add_mines(out: RadarContacts, own_body: Node3D, sensor_range_m: float) -> void:
	if MineField.fields.is_empty():
		return
	var damageable: Damageable = Damageable.of(own_body)
	var viewer: StringName = damageable.faction if damageable != null else Factions.NEUTRAL
	var found: Array = MineField.radar_contacts(own_body.global_position, viewer, sensor_range_m)
	var ids: PackedInt64Array = found[0]
	if ids.is_empty():
		return
	out.ids.append_array(ids)
	out.positions.append_array(found[1] as PackedVector3Array)
	out.faction_ix.append_array(found[2] as PackedInt32Array)
	for _i: int in ids.size():
		out.reach.append(INF)  # a mine within the radar's sight is identified: its side's colour
		out.marks.append(Targetable.RadarMark.SHIP)
		out.extents.append(0.0)
