class_name PlatformMesh
extends RefCounted
## Where the platforms of a group stand (`CapitalPost`), from the data a scenario or the console gives. Pure: the same entry gives the same
## places. Each has its nearest neighbors `spacing_m` off, so with guns that reach farther every platform covers the ones beside it.
##
## An entry: `type` (a platform of the catalogue), `faction` (else the type's own), `name` (each gets a number after it), `count`, `shape`,
## `spacing_m`, `centre` [x, y, z] and `forward` [x, y, z], the way they all face. The shapes:
## - `mesh`: a filled lump in three dimensions, up to twelve neighbors each; four of them stand at the corners of a pyramid;
## - `wall`: one layer across `forward`, six neighbors each;
## - `shell`: spread evenly over a ball round the centre, for closing a place in;
## - `ring`: a circle round `forward`;
## - `line`: side by side.

const ENTRY_KEYS: Array[StringName] = [&"type", &"faction", &"name", &"count", &"shape", &"spacing_m", &"centre", &"forward"]
const SHAPES: Array[String] = ["mesh", "wall", "shell", "ring", "line"]
const SPACING_M: float = 750.0
## The least room between two platforms' middles, m: they are 100 m to 400 m across.
const LEAST_M: float = 150.0
const MOST: int = 200
## A shell's radius in spacings, by the root of how many stand on it: the closest pair is then the spacing apart.
const SHELL_RADIUS: float = 0.325


## The empty string when `entry` is a group this class can lay out, else what is wrong with it.
static func problem(entry: Dictionary) -> String:
	var stray: String = KeyCheck.problem(entry, ENTRY_KEYS, "platform entry")
	if not stray.is_empty():
		return stray
	var type := StringName(str(entry.get("type", "")))
	if not ShipCatalog.is_platform(type):
		return "type must be a platform in the catalogue (%s), got %s" % [
				", ".join(PackedStringArray(ShipCatalog.data().ids_where("role", "platform"))), JSON.stringify(entry.get("type"))]
	if entry.has("faction") and not Factions.is_known(StringName(str(entry["faction"]))):
		return "faction must be a known faction, got %s" % JSON.stringify(entry["faction"])
	var count: Variant = entry.get("count", 1)
	if not (count is float or count is int) or float(count) != floorf(float(count)) or int(count) < 1 or int(count) > MOST:
		return "count must be a whole number from 1 to %d" % MOST
	if not SHAPES.has(str(entry.get("shape", SHAPES[0]))):
		return "shape must be one of %s" % [SHAPES]
	var spacing: Variant = entry.get("spacing_m", SPACING_M)
	if not (spacing is float or spacing is int) or float(spacing) < LEAST_M:
		return "spacing_m must be a number of at least %d" % int(LEAST_M)
	if JsonFile.vec3_or_null(entry.get("centre", [0, 0, 0])) == null:
		return "centre must be [x, y, z] (numbers)"
	var forward: Variant = JsonFile.vec3_or_null(entry.get("forward", [0, 0, -1]))
	if forward == null or (forward as Vector3).is_zero_approx():
		return "forward must be [x, y, z] (numbers), not zero"
	return ""


## A scenario's `platforms[]`, checked, each `{"entry": Dictionary, "centre": UniversePos}`, or an error string.
static func read(raw: Variant, system: StringName, source: String) -> Variant:
	if not (raw is Array):
		return "%s: platforms must be an array" % source
	var out: Array[Dictionary] = []
	for i: int in (raw as Array).size():
		var where: String = "%s: platforms[%d]" % [source, i]
		if not ((raw as Array)[i] is Dictionary):
			return "%s must be an object" % where
		var entry: Dictionary = (raw as Array)[i]
		var wrong: String = problem(entry)
		if not wrong.is_empty():
			return "%s: %s" % [where, wrong]
		out.append({"entry": entry, "centre": ScenarioValues.universe_pos(entry.get("centre", [0, 0, 0]), system)})
	return out


## Where `count` platforms stand off the group's middle, m, `spacing_m` between neighbors, in `shape` (-Z the way they face).
static func offsets(shape: String, count: int, spacing_m: float = SPACING_M) -> PackedVector3Array:
	var out := PackedVector3Array()
	match shape:
		"wall":
			out = _nearest(count, Vector3i(2 + ceili(1.2 * sqrt(count)), 2 + ceili(sqrt(count)), 0),
					func(i: int, j: int, _k: int) -> Variant: return Vector3(i + 0.5 * j, sqrt(0.75) * j, 0.0))
		"line":
			for i: int in count:
				out.append(Vector3(i, 0.0, 0.0))
		"ring":
			var radius: float = 0.5 / sin(PI / count) if count > 1 else 0.0
			for i: int in count:
				out.append(radius * Vector3(sin(TAU * i / count), cos(TAU * i / count), 0.0))
		"shell":
			var radius: float = SHELL_RADIUS * sqrt(count)
			for i: int in count:  # a spiral from pole to pole, the same share of the ball at each step
				var y: float = 1.0 - (2.0 * i + 1.0) / count
				var turn: float = i * PI * (3.0 - sqrt(5.0))
				out.append(radius * Vector3(sqrt(1.0 - y * y) * cos(turn), y, sqrt(1.0 - y * y) * sin(turn)))
		_:
			# Balls packed as close as they go: the points of a cube's grid whose three numbers add up to an even one.
			out = _nearest(count, Vector3i.ONE * (2 + ceili(pow(count, 1.0 / 3.0))),
					func(i: int, j: int, k: int) -> Variant: return null if posmod(i + j + k, 2) != 0 else sqrt(0.5) * Vector3(i, j, k))
	var middle := Vector3.ZERO
	for at: Vector3 in out:
		middle += at / count
	for i: int in out.size():
		out[i] = (out[i] - middle) * spacing_m
	return out


## Spawns `entry`'s platforms round `centre`, those whose hull is built; an entry with a `problem` spawns none, with a warning.
static func spawn(world: WorldFrame, entry: Dictionary, centre: UniversePos) -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	var wrong: String = problem(entry)
	if not wrong.is_empty():
		push_warning("PlatformMesh: %s" % wrong)
		return out
	var type := StringName(str(entry["type"]))
	var faction := StringName(str(entry.get("faction", ShipCatalog.data().faction(type))))
	var forward: Vector3 = (JsonFile.vec3_or_null(entry.get("forward", [0, 0, -1])) as Vector3).normalized()
	var basis: Basis = Basis.looking_at(forward, Vector3.UP if absf(forward.y) < 0.95 else Vector3.BACK)
	var title: String = str(entry.get("name", ""))
	if title.is_empty():
		title = ShipCatalog.entry_text(type, "name")
	var places: PackedVector3Array = offsets(str(entry.get("shape", SHAPES[0])), int(entry.get("count", 1)), float(entry.get("spacing_m", SPACING_M)))
	var taken: Dictionary = ShipNames.names_in_play(world.get_tree())
	var number: int = 0
	for offset: Vector3 in places:
		number += 1
		while taken.has("%s %d" % [title, number]):
			number += 1
		var made: CapitalShip = CapitalShip.create(type, faction, "%s %d" % [title, number], world.rest_velocity())
		if made == null:
			break
		world.spawn(made, centre.plus_local(basis * offset), basis)
		out.append(made)
	return out


# The `count` places of a grid nearest to a hole among its points, `reach` cells looked in each way; `at` gives a cell's place, null for none
# there. Ties go by the cells' order, so the same count gives the same places.
static func _nearest(count: int, reach: Vector3i, at: Callable) -> PackedVector3Array:
	var found: Array[Array] = []
	var hole: Vector3 = Vector3(0.36, 0.35, 0.34)
	for i: int in range(-reach.x, reach.x + 1):
		for j: int in range(-reach.y, reach.y + 1):
			for k: int in range(-reach.z, reach.z + 1):
				var place: Variant = at.call(i, j, k)
				if place != null:
					found.append([(place as Vector3).distance_squared_to(hole), found.size(), place])
	found.sort()
	var out := PackedVector3Array()
	for n: int in count:
		out.append(found[n][2])
	return out
