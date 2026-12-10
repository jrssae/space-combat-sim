class_name StationHits
extends RefCounted
## Where the station's hits land: a hit on either piece goes by what it strikes there (`StationDamage`): a grid mount, the
## command or reactor section, or the hull in its section, all off the one hull both pieces share. Each section's lost points
## go to the HUD's zones and to the station's `section_damaged` signal.

var _sections: StationSections = null
var _damage: StationDamage = null
var _hull: HullHealth = null
var _frame_hull: Damageable = null
var _frame: Node3D = null  # the station, for the frame's transform
var _drum_body: Node3D = null
var _damaged: Signal
var _repaired: Signal


## Ready once the damage model is built; until then every hit lands nothing.
func setup(sections: StationSections, damage: StationDamage, hull: HullHealth, frame_hull: Damageable, frame: Node3D,
		drum_body: Node3D, damaged: Signal, repaired: Signal) -> void:
	_sections = sections
	_damage = damage
	_hull = hull
	_frame_hull = frame_hull
	_frame = frame
	_drum_body = drum_body
	_damaged = damaged
	_repaired = repaired


## A hit on one piece (its `Damageable`'s router). Returns the hull points it removed.
func route(info: HitInfo, body: String) -> float:
	var node: Node3D = _drum_body if body == StationHardpoints.DRUM else _frame
	if _damage == null or node == null or not node.is_inside_tree():
		return 0.0
	var local: Vector3 = node.global_transform.affine_inverse() * info.point
	var index: int = _sections.section_at(body, local)
	var before: float = _sections.health[index] if index >= 0 else 0.0
	var removed: float = _take_hull(_damage.hit(body, local, info.damage))
	if index >= 0:
		_note_section(index, before)
	return removed


## A hit of `amount` on section `index` itself, no mount struck. True when it lost the section.
func damage_section(index: int, amount: float) -> bool:
	if _damage == null or index < 0 or index >= _sections.count():
		return false
	var was_lost: bool = _sections.is_lost(index)
	var before: float = _sections.health[index]
	_take_hull(_damage.hit_section(index, amount))
	_note_section(index, before)
	return not was_lost and _sections.is_lost(index)


## A maintenance bot's work on section `index`: a lost section comes back above zero and can be lost again.
func repair_section(index: int, amount: float) -> void:
	if _sections == null or index < 0 or index >= _sections.count() or _sections.is_whole(index):
		return
	var came_back: bool = _sections.repair(index, amount)
	if _frame_hull != null and index < _frame_hull.zones.totals.size():
		_frame_hull.zones.totals[index] = minf(_frame_hull.zones.totals[index], _sections.max_health[index] - _sections.health[index])
	if came_back or _sections.is_whole(index):
		_repaired.emit(index, String(_sections.sections[index]["name"]), _sections.health[index])


## A tick's beam hits on either piece: each section's lost points on the HUD's zones as a single hit's are, and the signal
## once a section.
func landed(summary: HitSummary) -> void:
	var told: Dictionary = {}
	var at: PackedInt32Array = summary.zones
	var amounts: PackedFloat64Array = summary.zone_amounts
	for k: int in at.size():
		var index: int = at[k]
		if _frame_hull != null:
			_frame_hull.zones.record_zone(index, amounts[k])
		told[index] = true
	for index: int in told:
		_damaged.emit(index, String(_sections.sections[index]["name"]), _sections.health[index])


# The hull's share of a hit off the shared hull; all of it once the station is destroyed.
func _take_hull(amount: float) -> float:
	if _hull == null:
		return 0.0
	return _hull.apply(_hull.hp if _damage.is_destroyed else amount)


# A section's points fell from `before`: the HUD's zone and the signal.
func _note_section(index: int, before: float) -> void:
	var lost: float = before - _sections.health[index]
	if lost <= 0.0:
		return
	if _frame_hull != null:
		_frame_hull.zones.record_zone(index, lost)
	_damaged.emit(index, String(_sections.sections[index]["name"]), _sections.health[index])
