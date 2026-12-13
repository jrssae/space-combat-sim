class_name BenchMines
extends RefCounted
## The battle bench's mine groups (`BenchLayout.mines` asks): each side's share in seeded, chained groups laid on the other
## sides' approaches inside the rock slab, clear of the starting hulls, the rocks and each other. Pure and seeded.

## Mine groups: each side's share laid as seeded groups of 4 to 8 inside the rock slab, where the fighters were measured
## to fight: ahead of each side's capitals, 2.5 to 4.4 km out along its direction from the fight's centre, where its fighters come out
## of their jump points and the others' meet them. A side's groups lie on the other sides' approaches.
const MINE_GROUP_MIN: int = 4
const MINE_GROUP_MAX: int = 8
const MINE_GROUP_MEAN: float = 6.0
## Each mine of a group lies this far from one laid before it, inside its blast, so a group goes off as a chain.
const MINE_STEP_MIN_M: float = 40.0
const MINE_STEP_MAX_M: float = 70.0
## No two mines of a group closer than this.
const MINE_SPACING_M: float = 30.0
## The nearest mines of two groups never closer than this (the blast and a margin), so no chain crosses.
const MINE_GROUP_GAP_M: float = 250.0
## Where a group's first mine lies on an approach: along it from the fight's centre, across it, and above the centre (the
## measured fights sit lower than the centre), m.
const MINE_ALONG_MIN_M: float = 2500.0
const MINE_ALONG_MAX_M: float = 4400.0
const MINE_ACROSS_M: float = 700.0
const MINE_HEIGHT_MIN_M: float = -1000.0
const MINE_HEIGHT_MAX_M: float = 300.0
## A mine stays this far clear of a rock's bounding sphere and inside the slab by this much, m.
const MINE_ROCK_CLEARANCE_M: float = 10.0
const MINE_SLAB_MARGIN_M: float = 100.0
## The player starts at the origin, about this big.
const MINE_PLAYER_RADIUS_M: float = 20.0
## The cell of the grids that keep the obstacles and the laid mines, m.
const MINE_GRID_M: float = 250.0


## Lays `count` mines with the seeded `rng` in `fights` (inside `slab`) for the sides `side_list`, clear of the starting `ships`
## (plan entries) and `rock_rows`: the rows `BenchLayout.mines` returns.
static func lay(rng: RandomNumberGenerator, count: int, fights: Array[Vector3], slab: AABB, side_list: Array[StringName],
		ships: Array[Dictionary], rock_rows: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var obstacles: Dictionary = {}
	for e: Dictionary in ships:
		_grid_add(obstacles, e["offset"] as Vector3, float(e["radius"]) + MineKinds.number(MineKinds.PROX, "trigger_m"))
	_grid_add(obstacles, Vector3.ZERO, MINE_PLAYER_RADIUS_M + MineKinds.number(MineKinds.PROX, "trigger_m"))
	for r: Dictionary in rock_rows:
		_grid_add(obstacles, r["offset"] as Vector3, float(r["radius"]) + MineField.BODY_RADIUS_M + MINE_ROCK_CLEARANCE_M)
	var inside := slab.grow(-MINE_SLAB_MARGIN_M)
	var laid: Dictionary = {}  # every mine laid so far, to keep groups apart
	var specs: Array[Vector2i] = mine_groups(count, side_list.size(), rng)
	for g: int in specs.size():
		var side: int = specs[g].x
		var group: Array[Vector3] = []
		var fight: Vector3 = fights[g % fights.size()]
		for attempt: int in 200:
			# The next fight only once this one has no room; the approach of another side, in turn over this side's groups.
			fight = fights[(g + attempt / 50) % fights.size()]
			var other: int = (side + 1 + (g / side_list.size() + attempt) % (side_list.size() - 1)) % side_list.size()
			group = _mine_group(rng, fight, BenchLayout.side_direction(other), specs[g].y, inside, obstacles, laid)
			if not group.is_empty():
				break
		for at: Vector3 in group:
			_grid_add(laid, at, MINE_GROUP_GAP_M)
			out.append({"offset": at, "faction": side_list[side], "side": side, "group": g, "fight_centre": fight})
	return out


## The groups for `count` mines over `side_count` sides: `Vector2i(side, size)`, sides taken in turn, each side's sizes from
## `MINE_GROUP_MIN` to `MINE_GROUP_MAX` and adding up to its share (the first sides take the remainder).
static func mine_groups(count: int, side_count: int, rng: RandomNumberGenerator) -> Array[Vector2i]:
	var per_side: Array = []
	var most: int = 0
	for side: int in side_count:
		var share: int = count / side_count + (1 if side < count % side_count else 0)
		var groups: int = clampi(roundi(float(share) / MINE_GROUP_MEAN), ceili(float(share) / MINE_GROUP_MAX),
				maxi(1, share / MINE_GROUP_MIN))
		var sizes := PackedInt32Array()
		sizes.resize(groups)
		sizes.fill(mini(MINE_GROUP_MIN, share / groups))
		var left: int = share - sizes[0] * groups
		while left > 0:
			# The rest one at a time to a random group with room, so the sizes vary.
			var k: int = rng.randi_range(0, groups - 1)
			if sizes[k] < MINE_GROUP_MAX:
				sizes[k] += 1
				left -= 1
		per_side.append(sizes)
		most = maxi(most, groups)
	var out: Array[Vector2i] = []
	for k: int in most:
		for side: int in side_count:
			var sizes: PackedInt32Array = per_side[side]
			if k < sizes.size():
				out.append(Vector2i(side, sizes[k]))
	return out


# One group of `size` mines on the approach `direction` of the fight at `centre`: the first at a seeded place in the measured
# fight volume, each next a step from one laid before. Empty when it cannot be laid clear of `obstacles`, of other groups
# (`laid`) and inside `inside`.
static func _mine_group(rng: RandomNumberGenerator, centre: Vector3, direction: Vector3, size: int, inside: AABB,
		obstacles: Dictionary, laid: Dictionary) -> Array[Vector3]:
	var across: Vector3 = direction.cross(Vector3.UP)
	var first: Vector3 = centre + direction * rng.randf_range(MINE_ALONG_MIN_M, MINE_ALONG_MAX_M) \
			+ across * rng.randf_range(-MINE_ACROSS_M, MINE_ACROSS_M) + Vector3.UP * rng.randf_range(MINE_HEIGHT_MIN_M, MINE_HEIGHT_MAX_M)
	var group: Array[Vector3] = []
	if not _mine_spot_clear(first, group, inside, obstacles, laid):
		return group
	group.append(first)
	while group.size() < size:
		var placed: bool = false
		for attempt: int in 40:
			var step := Vector3(rng.randfn(), rng.randfn(), rng.randfn())
			if step.length_squared() < 1e-6:
				continue
			var at: Vector3 = group[rng.randi_range(0, group.size() - 1)] + step.normalized() * rng.randf_range(MINE_STEP_MIN_M, MINE_STEP_MAX_M)
			if _mine_spot_clear(at, group, inside, obstacles, laid):
				group.append(at)
				placed = true
				break
		if not placed:
			group.clear()
			break
	return group


# Spheres (`at`, `reach`) kept in every `MINE_GRID_M` cell they overlap, so a point asks only its own cell.
static func _grid_add(grid: Dictionary, at: Vector3, reach: float) -> void:
	var lo: Vector3i = _grid_cell(at - Vector3.ONE * reach)
	var hi: Vector3i = _grid_cell(at + Vector3.ONE * reach)
	for x: int in range(lo.x, hi.x + 1):
		for y: int in range(lo.y, hi.y + 1):
			for z: int in range(lo.z, hi.z + 1):
				var key := Vector3i(x, y, z)
				if not grid.has(key):
					grid[key] = []
				(grid[key] as Array).append(Vector4(at.x, at.y, at.z, reach))


# Whether `at` lies inside a sphere of `grid`.
static func _grid_reaches(grid: Dictionary, at: Vector3) -> bool:
	for s: Vector4 in grid.get(_grid_cell(at), []) as Array:
		if at.distance_squared_to(Vector3(s.x, s.y, s.z)) < s.w * s.w:
			return true
	return false


static func _grid_cell(at: Vector3) -> Vector3i:
	return Vector3i(floori(at.x / MINE_GRID_M), floori(at.y / MINE_GRID_M), floori(at.z / MINE_GRID_M))


static func _mine_spot_clear(at: Vector3, group: Array[Vector3], inside: AABB, obstacles: Dictionary,
		laid: Dictionary) -> bool:
	if not inside.has_point(at) or _grid_reaches(obstacles, at) or _grid_reaches(laid, at):
		return false
	for other: Vector3 in group:
		if other.distance_squared_to(at) < MINE_SPACING_M * MINE_SPACING_M:
			return false
	return true
