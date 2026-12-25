class_name BenchFleet
extends RefCounted
## The mixed fleet of a `hull=mix` bench run: every capital of the plan a finished capital of the ship catalog, every small craft a
## finished fighter or civilian, in place of the sides' own fleets and the two fighters of the plain battle. Pure and seeded.
##
## Types are dealt from shuffled bags, one bag of every type after another, so all of them appear once there is room for all. A
## ship's type hangs on the seed and its place among the ships of its kind, never on how many ships fly: a larger run's fleet
## begins with the smaller one's. One small craft in `CIVILIAN_ONE_IN` is a civilian, at a seeded place in its four, so no side
## gets them all.
##
## Hulls are up to 2.6 km across, and those of neighboring fights fly at each other, so `apply` also lifts or lowers a ship until nothing it could ram comes near its course.

const CIVILIAN_ONE_IN: int = 4
## The room round a capital's or civilian's bounding sphere, m, held for this long on everyone's course, s.
const CLEARANCE_M: float = 300.0
const COURSE_S: float = 90.0
## A ship with no room tries this far above its place, then below, then twice as far, and so on.
const STEP_M: float = 2000.0
const MAX_STEPS: int = 20
## Civilians start this far out from their fight on their side, this far apart in rows of `CIVILIAN_ROW`: the fighters' ball holds
## 50 m between ships, and a Saturn 8 is 258 m long.
const CIVILIAN_OUT_M: float = 2500.0
const CIVILIAN_GAP_M: float = 600.0
const CIVILIAN_ROW: int = 4
## Two sides' fighters round a fight's center.
const FIGHT_BALL_M: float = BenchLayout.FIGHT_SIDE_OFFSET_M + BenchLayout.FIGHT_SIDE_RADIUS_M
const PLAYER_RADIUS_M: float = 50.0
## The room left round a box of `keep_out`, m.
const KEEP_OUT_M: float = 500.0

## Places no capital or civilian may fly through, in the player's frame: Babylon 5, when the run leaves it standing.
static var keep_out: Array[AABB] = []

static var _radii: Dictionary[StringName, float] = {}


## Something with a place, a course and a size that a ship may not meet.
class Body:
	var at: Vector3
	var velocity: Vector3
	var radius: float

	func _init(p_at: Vector3, p_velocity: Vector3, p_radius: float) -> void:
		at = p_at
		velocity = p_velocity
		radius = p_radius


## The finished capitals, in catalog order.
static func capitals() -> Array[StringName]:
	return _finished(&"capital")


## The finished fighters, in catalog order.
static func fighters() -> Array[StringName]:
	return _finished(&"fighter")


## The finished civilian craft, in catalog order.
static func civilians() -> Array[StringName]:
	return _finished(&"civilian")


## The types of the mix whose asset is not on disk: a run with any would not be what it says.
static func missing() -> Array[StringName]:
	var out: Array[StringName] = []
	for type: StringName in capitals() + fighters() + civilians():
		if radius_of(type) <= 0.0:
			out.append(type)
	return out


## The bounding sphere of `type`'s hull, m, by its asset's own dimensions; 0 when it is not generated.
static func radius_of(type: StringName) -> float:
	if not _radii.has(type):
		var dims: Dictionary = MeshAssets.read_manifest(ShipCatalog.entry_text(type, "asset")).get("dimensions_m", {})
		var size := Vector3(float(dims.get("span", 0.0)), float(dims.get("height", 0.0)), float(dims.get("length", 0.0)))
		if size == Vector3.ZERO:
			return 0.0
		_radii[type] = 0.5 * size.length()
	return _radii[type]


## Turns `plan` (a `BenchLayout` battle) into the mixed fleet of `seed_value`, in place. Returns how many ships found no clear place
## and stand where the plan had them.
static func apply(plan: Array[Dictionary], seed_value: int) -> int:
	_deal(plan, seed_value)
	var taken: Array[Body] = [Body.new(Vector3.ZERO, Vector3(0.0, 0.0, -BenchRunner.CRUISE_MPS), PLAYER_RADIUS_M)]
	var fights: Array[Body] = []
	var centers: Dictionary[Vector3, bool] = {}
	for e: Dictionary in plan:
		var center: Vector3 = e["fight_centre"]
		if not centers.has(center):
			centers[center] = true
			fights.append(Body.new(center, Vector3.ZERO, FIGHT_BALL_M))
	var crowded: int = 0
	for e: Dictionary in plan:
		if StringName(e["kind"]) == BenchLayout.KIND_CAPITAL:
			e["course"] = (e["velocity"] as Vector3) * COURSE_S
			crowded += _settle(e, taken, fights)
	var rows: Dictionary[Vector2i, int] = {}
	for e: Dictionary in plan:
		if is_civilian(e):
			var slot := Vector2i(int(e["group"]), int(e["side"]))
			var k: int = rows.get(slot, 0)
			rows[slot] = k + 1
			e["offset"] = _civilian_place(e, k)
			crowded += _settle(e, taken, fights)
	return crowded


## Whether plan entry `e` is a civilian craft.
static func is_civilian(e: Dictionary) -> bool:
	return StringName(e["kind"]) == BenchLayout.KIND_FIGHTER and ShipCatalog.is_civilian(StringName(e["type"]))


## The types of `plan`'s capitals, in plan order.
static func capital_types(plan: Array[Dictionary]) -> Array[StringName]:
	var out: Array[StringName] = []
	for e: Dictionary in plan:
		if StringName(e["kind"]) == BenchLayout.KIND_CAPITAL:
			out.append(StringName(e["type"]))
	return out


## How many of each type `plan` holds, in catalog order.
static func counts(plan: Array[Dictionary]) -> Dictionary[StringName, int]:
	var out: Dictionary[StringName, int] = {}
	for type: StringName in ShipCatalog.data().ids():
		var n: int = plan.reduce(func(sum: int, e: Dictionary) -> int: return sum + (1 if StringName(e["type"]) == type else 0), 0)
		if n > 0:
			out[type] = n
	return out


## The closest two bodies come to each other in the next `COURSE_S`, between their spheres, m.
static func gap_m(a: Body, b: Body) -> float:
	var apart: Vector3 = b.at - a.at
	var closing: Vector3 = b.velocity - a.velocity
	var when: float = clampf(-apart.dot(closing) / closing.length_squared(), 0.0, COURSE_S) if closing != Vector3.ZERO else 0.0
	return (apart + closing * when).length() - a.radius - b.radius


static func _finished(role: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for type: StringName in ShipCatalog.data().finalized_ids():
		if ShipCatalog.data().role(type) == role:
			out.append(type)
	return out


# Gives every entry its type, its hull's size and a small craft its type's own pilot.
static func _deal(plan: Array[Dictionary], seed_value: int) -> void:
	var small: int = 0
	var dealt: Dictionary[StringName, int] = {&"capital": 0, &"fighter": 0, &"civilian": 0}
	var types: Dictionary[StringName, Array] = {&"capital": capitals(), &"fighter": fighters(), &"civilian": civilians()}
	for e: Dictionary in plan:
		var role: StringName = &"capital"
		if StringName(e["kind"]) == BenchLayout.KIND_FIGHTER:
			var four: int = small / CIVILIAN_ONE_IN
			role = &"civilian" if small % CIVILIAN_ONE_IN == posmod(hash([seed_value, "civilian", four]), CIVILIAN_ONE_IN) else &"fighter"
			small += 1
		var type: StringName = _nth(types[role], role, dealt[role], seed_value)
		dealt[role] += 1
		e["type"] = type
		e["radius"] = radius_of(type)
		if role != &"capital":
			e["behaviour"] = {"type": "ai", "profile": ShipCatalog.entry_text(type, "ai_profile")}


# The type of the `index`th ship of `role`: its place in the shuffled bag it falls in.
static func _nth(types: Array, role: StringName, index: int, seed_value: int) -> StringName:
	var bag: Array = types.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, String(role), index / types.size()])
	for i: int in range(bag.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var swapped: Variant = bag[i]
		bag[i] = bag[j]
		bag[j] = swapped
	return bag[index % types.size()]


# Where the `k`th civilian of its side of its fight starts, before it is settled.
static func _civilian_place(e: Dictionary, k: int) -> Vector3:
	var out: Vector3 = BenchLayout.side_direction(int(e["side"]))
	var across: Vector3 = Vector3.UP.cross(out)
	var column: float = float(k % CIVILIAN_ROW) - 0.5 * float(CIVILIAN_ROW - 1)
	return (e["fight_centre"] as Vector3) + out * CIVILIAN_OUT_M + across * column * CIVILIAN_GAP_M \
			+ Vector3.UP * float(k / CIVILIAN_ROW) * CIVILIAN_GAP_M


# Moves `e` up or down until its course is clear of `taken`, the fights' balls at the start and `keep_out`, and adds it to `taken`.
# Returns 1 when nothing was clear, else 0.
static func _settle(e: Dictionary, taken: Array[Body], fights: Array[Body]) -> int:
	var home: Vector3 = e["offset"]
	var body := Body.new(home, e["velocity"], float(e["radius"]))
	var found: bool = false
	for step: int in 2 * MAX_STEPS + 1:
		body.at = home + Vector3.UP * STEP_M * float((step + 1) / 2) * (1.0 if step % 2 == 1 else -1.0)
		if _is_clear(body, taken, fights):
			found = true
			break
	if not found:
		body.at = home
	e["offset"] = body.at
	taken.append(body)
	return 0 if found else 1


static func _is_clear(body: Body, taken: Array[Body], fights: Array[Body]) -> bool:
	for box: AABB in keep_out:
		var room: AABB = box.grow(body.radius + KEEP_OUT_M)
		if room.has_point(body.at) or room.intersects_segment(body.at, body.at + body.velocity * COURSE_S) != null:
			return false
	for ball: Body in fights:
		if body.at.distance_to(ball.at) < body.radius + ball.radius + CLEARANCE_M:
			return false
	for other: Body in taken:
		if gap_m(body, other) < CLEARANCE_M:
			return false
	return true
