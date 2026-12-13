class_name HitRocks
extends RefCounted
## The rocks and the mines' bodies as the hit sweep sees them (architecture §17.16), for the `HitResolver` that owns it. Rocks
## are `StaticRows` with no node: they stay in a grid of their own between ticks, rebuilt only when a rock changes, and a bolt
## that reaches one first is spent there (rocks never break; any bolt of another faction stops on one). The mines' bodies
## share that grid, every belt's mines after the rocks: a shot of any side that reaches one first is spent there and sets it
## off (`MineField.strike`).

## The earliest hit `earliest` found: the time along the tick and the segment, both ends taken from the static's centre.
var rock_t: float = INF
var rock_a := Vector3.ZERO
var rock_b := Vector3.ZERO
## Projectile and static pairs the grid tested on the last `pairs` (a work count).
var visited: int = 0

# One grid, kept until a rock or a belt changes or moves. Slots past `_rock_count` are mines: `_mine_belts` and `_mine_slots`
# name each one.
var _rocks: HitBroadPhase = HitBroadPhase.new()
var _solid: StaticRows.Solid = null
var _solid_moves: int = -1
var _rock_count: int = 0
var _static_positions := PackedVector3Array()
var _static_radii := PackedFloat64Array()
var _mine_belts: Array[MineField] = []
var _mine_slots := PackedInt32Array()
var _kept_belts: Array[MineField] = []
var _kept_origins := PackedVector3Array()
var _belts_version: int = -1


## This tick's projectile and static pairs that pass the sphere test over `core`'s bolt rows, as `bolt * size() + static`,
## ascending; the grid is built again only when a rock or a belt changed or moved.
func pairs(core: Object) -> PackedInt64Array:
	var solid: StaticRows.Solid = StaticRows.solid()
	if solid != _solid or solid.moves != _solid_moves or _belts_changed():
		_solid = solid
		_solid_moves = solid.moves  # shifted in place: the grid takes the new places
		_keep()
	visited = 0
	if _static_positions.is_empty():
		return PackedInt64Array()
	var keys: PackedInt64Array = _rocks.kept_pairs_core(core)
	visited = _rocks.visited
	return keys


## How many statics the grid holds: the rocks, then the mines.
func size() -> int:
	return _static_positions.size()


## Where static `s` stands.
func centre(s: int) -> Vector3:
	return _static_positions[s]


## Whether static `s` is a mine (else a rock).
func is_mine(s: int) -> bool:
	return s >= _rock_count


## The row id a hit on static `s` names as its target.
func row_id(s: int) -> int:
	return _mine_belts[s - _rock_count].row_id(_mine_slots[s - _rock_count]) if s >= _rock_count else _solid.ids[s]


## Sets off mine `s`; it goes off at the mines' next step.
func strike(s: int) -> void:
	_mine_belts[s - _rock_count].strike(_mine_slots[s - _rock_count])


# Whether a belt came, went or moved since the grid was kept.
func _belts_changed() -> bool:
	if MineField.fields_version != _belts_version:
		return true
	for k: int in _kept_belts.size():
		var belt: MineField = _kept_belts[k]
		if not is_instance_valid(belt) or belt.global_position != _kept_origins[k]:
			return true
	return false


# The rocks, then every belt's mines (in play or not; a spent one is passed over when a bolt reaches it), into the grid.
func _keep() -> void:
	_rock_count = _solid.ids.size()
	_static_positions = _solid.positions.duplicate()
	_static_radii = _solid.radii.duplicate()
	_mine_belts.clear()
	_mine_slots.clear()
	_kept_belts.clear()
	_kept_origins.clear()
	for belt: MineField in MineField.fields:
		if not is_instance_valid(belt) or not belt.placed or not belt.is_inside_tree():
			continue  # the battle's field holds moving mines: shots reach the placed ones only
		var origin: Vector3 = belt.global_position
		_kept_belts.append(belt)
		_kept_origins.append(origin)
		var offsets: PackedVector3Array = belt.offsets()
		for i: int in offsets.size():
			_static_positions.append(origin + offsets[i])
			_static_radii.append(MineField.BODY_RADIUS_M)
			_mine_belts.append(belt)
			_mine_slots.append(i)
	_belts_version = MineField.fields_version
	_rocks.keep(_static_positions, _static_radii)


## The earliest static a bolt from `start` to `end` (already taken as seen from the rocks) reaches among its pairs
## `keys[first..next)`, its slot in the grid with `rock_*` set, or -1. `base` is the bolt's table index times `size()`. A rock
## lets its own side's bolts through; a mine stops any shot.
func earliest(start: Vector3, end: Vector3, bolt_faction: StringName, hit_radius: float, base: int, keys: PackedInt64Array,
		first: int, next: int, friendly_fire: bool) -> int:
	var best: int = -1
	rock_t = INF
	for k: int in range(first, next):
		var s: int = keys[k] - base
		if s < _rock_count:
			if not friendly_fire and bolt_faction == _solid.factions[s]:
				continue  # a rock's own faction passes it, as a buoy's does
		else:
			var belt: MineField = _mine_belts[s - _rock_count]
			if not is_instance_valid(belt) or not belt.can_strike(_mine_slots[s - _rock_count]):
				continue  # spent, or already hit this tick
		var centre_at: Vector3 = _static_positions[s]
		var a: Vector3 = start - centre_at
		var b: Vector3 = end - centre_at
		var t: float = SweepMath.segment_sphere(a, b, Vector3.ZERO, _static_radii[s] + hit_radius)
		if t >= 0.0 and t < rock_t:
			rock_t = t
			rock_a = a
			rock_b = b
			best = s
	return best
