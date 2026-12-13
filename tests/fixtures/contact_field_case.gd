class_name ContactFieldCase
extends GutTest
## The shared harness of the contact field's tests: seeded hand-built scans (no scene), the recorded-answer cursor, the
## load arguments of a valid scan and the reference answer for statics.

const WORLDS: int = 40
const MAX_BODIES: int = 300
const QUERIES_PER_WORLD: int = 40
const SPREAD_GROUPS: int = 10
const GROUP_SIZE: int = 12
const GROUP_SPACING_M: float = 20000.0
const FACTIONS: Array[StringName] = [Factions.RAIDERS, Factions.EARTH_ALLIANCE, Factions.NEUTRAL, &"drifters"]

const FIXTURE: String = "contact_field"

# This test's recorded answers in order (first taken from the GDScript path): recorded when recording, read from the recording otherwise.
var _recorded: Array = []
var _next: int = 0
var _case: String = ""


func before_each() -> void:
	Factions.reset()
	_case = gut.get_current_test_object().name
	var stored: Variant = ParityFixture.stored(FIXTURE, _case)
	_recorded = [] if ParityFixture.recording() or stored == null else stored
	_next = 0


func after_each() -> void:
	Factions.reset()
	if ParityFixture.recording() and not _recorded.is_empty():
		ParityFixture.record(FIXTURE, _case, _recorded)


# `query` (a Callable taking the scan) answered on the native path, with the recorded answer (first taken from the GDScript path):
# `[native answer, its key, the recorded key]`.
func _both(scan: ContactScan, query: Callable) -> Array:
	var native: Variant = query.call(scan)
	var reference: String = String(_recorded[_next]) if _next < _recorded.size() else "not recorded"
	_next += 1
	return [native, _key(native), reference]


# An answer as the recording keeps it: a list of contacts as its size and a short digest of its ids, a count as itself.
static func _key(answer: Variant) -> String:
	if answer is Array:
		var ids: Array[int] = _ids(answer)
		return "%d:%s" % [ids.size(), ParityFixture.digest(ids).left(16)]
	return str(answer)


# A scan of the given bodies: body i has body id 1000 + i, contact id 5000 + i and name "SHIP i".
static func _scan(positions: PackedVector3Array, factions: Array[StringName], ships: PackedByteArray) -> ContactScan:
	var scan := ContactScan.new()
	for i: int in positions.size():
		scan._body_ids.append(1000 + i)
		scan._ids.append(5000 + i)
		scan._names.append("SHIP %d" % i)
		scan._factions.append(factions[i])
		scan._positions.append(positions[i])
		scan._velocities.append(Vector3.ZERO)
		scan._forwards.append(Vector3.FORWARD)
		scan._ups.append(Vector3.UP)
		scan._radii.append(10.0)
		scan._is_ship.append(ships[i])
		scan._hulls.append(1.0)
		scan._target_ids.append(-1)
	return scan


# Seeded positions in one of four shapes: a furball, spread groups, a coarse lattice (equal ranges) or far from the origin.
static func _positions(rng: RandomNumberGenerator, n: int, shape: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var far := Vector3(rng.randf_range(-2.0e5, 2.0e5), rng.randf_range(-2.0e5, 2.0e5), rng.randf_range(-2.0e5, 2.0e5))
	for i: int in n:
		match shape:
			0:
				out.append(Vector3(rng.randf_range(-3000.0, 3000.0), rng.randf_range(-3000.0, 3000.0),
						rng.randf_range(-3000.0, 3000.0)))
			1:
				var group := Vector3(float(i / GROUP_SIZE) * GROUP_SPACING_M, 0.0, 0.0)
				out.append(group + Vector3(rng.randf_range(-1500.0, 1500.0), rng.randf_range(-1500.0, 1500.0),
						rng.randf_range(-1500.0, 1500.0)))
			2:
				out.append(Vector3(rng.randi_range(-14, 14), rng.randi_range(-14, 14), rng.randi_range(-14, 14)) * 625.0)
			_:
				out.append(far + Vector3(rng.randf_range(-6000.0, 6000.0), rng.randf_range(-6000.0, 6000.0),
						rng.randf_range(-6000.0, 6000.0)))
	# Some bodies exactly on the sensor range of body 0, and one just past it.
	if n > 3:
		out[1] = out[0] + Vector3(ContactScan.SENSOR_RANGE_M, 0.0, 0.0)
		out[2] = out[0] + Vector3(0.0, -ContactScan.SENSOR_RANGE_M, 0.0)
		out[3] = out[0] + Vector3(0.0, 0.0, ContactScan.SENSOR_RANGE_M + 0.001)
	return out


# A seeded world: bodies of every faction (some props), and bolts around them, some aimed straight at a body.
static func _world(rng: RandomNumberGenerator, n: int, shape: int) -> ContactScan:
	var positions := _positions(rng, n, shape)
	var factions: Array[StringName] = []
	var ships := PackedByteArray()
	for i: int in n:
		factions.append(FACTIONS[rng.randi_range(0, FACTIONS.size() - 1)])
		ships.append(1 if rng.randf() < 0.85 else 0)
	var scan := _scan(positions, factions, ships)
	for b: int in rng.randi_range(0, 400):
		# Half the bolts fly about the first 30 bodies, so the queries on them see some incoming fire.
		var target: int = rng.randi_range(0, mini(n, 30) - 1) if rng.randf() < 0.5 else rng.randi_range(0, n - 1)
		var direction := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		direction = direction.normalized() if direction.length_squared() > 1e-6 else Vector3.FORWARD
		var at: Vector3 = positions[target] + direction * rng.randf_range(0.0, 1200.0)
		var velocity := Vector3(rng.randf_range(-600.0, 600.0), rng.randf_range(-600.0, 600.0), rng.randf_range(-600.0, 600.0))
		var faction: StringName = FACTIONS[rng.randi_range(0, FACTIONS.size() - 1)]
		if rng.randf() < 0.5:
			# Aimed at the body, by its enemy, with a miss of a few metres either side of the 15 m line.
			velocity = -direction * rng.randf_range(300.0, 600.0) + Vector3(rng.randf_range(-8.0, 8.0), 0.0, 0.0)
			if factions[target] == Factions.RAIDERS:
				faction = Factions.EARTH_ALLIANCE
			elif factions[target] == Factions.EARTH_ALLIANCE:
				faction = Factions.RAIDERS
		scan._bolt_positions.append(at)
		scan._bolt_velocities.append(velocity)
		scan._bolt_factions.append(faction)
		scan._bolt_shooters.append(1000 + rng.randi_range(0, n - 1) if rng.randf() < 0.7 else 0)
	return scan


# A broadcast scan (`shared_broadcasts`' shape) over the same bodies, each with its own reach.
static func _broadcasters(rng: RandomNumberGenerator, scan: ContactScan) -> ContactScan:
	var reach_choices: Array[float] = [0.0, 3000.0, 100000.0, 1.0e6]
	var b := _scan(scan._positions, scan._factions, scan._is_ship)
	for i: int in scan._positions.size():
		b._reach.append(reach_choices[rng.randi_range(0, reach_choices.size() - 1)])
	return b


static func _ids(list: Array[Contact]) -> Array[int]:
	var out: Array[int] = []
	for c: Contact in list:
		out.append(c.id)
	return out


# Whether two answers are the very same contact objects in the same order (the facade shares each faction's list).
static func _same(a: Array[Contact], b: Array[Contact]) -> bool:
	if a.size() != b.size():
		return false
	for i: int in a.size():
		if not is_same(a[i], b[i]):
			return false
	return true


# The arguments of a valid `load` of three bodies and one bolt; a test replaces one entry to break it.
static func _load_args() -> Dictionary:
	var factions: Array[StringName] = [Factions.RAIDERS, Factions.EARTH_ALLIANCE, Factions.RAIDERS]
	var bolt_factions: Array[StringName] = [Factions.EARTH_ALLIANCE]
	return {
		"body_ids": PackedInt64Array([1000, 1001, 1002]),
		"positions": PackedVector3Array([Vector3.ZERO, Vector3(10, 0, 0), Vector3(20, 0, 0)]),
		"factions": factions,
		"is_ship": PackedByteArray([1, 1, 1]),
		"reach": PackedFloat64Array(),
		"bolt_positions": PackedVector3Array([Vector3(0, 0, 100)]),
		"bolt_velocities": PackedVector3Array([Vector3(0, 0, -300)]),
		"bolt_factions": bolt_factions,
		"bolt_shooters": PackedInt64Array([0]),
	}


static func _load_raw(field: Object, args: Dictionary) -> Variant:
	return field.load(args["body_ids"], args["positions"], args["factions"], args["is_ship"], args["reach"],
			args["bolt_positions"], args["bolt_velocities"], args["bolt_factions"], args["bolt_shooters"],
			ContactScan.SENSOR_RANGE_M)


# 20 to 200 m, and gives every row its kind (a few bodies are props). Body ids 100000 + i, contact ids 200000 + i.
static func _add_statics(rng: RandomNumberGenerator, scan: ContactScan, count: int) -> void:
	var n: int = scan._body_ids.size()
	scan._kinds = PackedByteArray()
	for i: int in n:
		scan._kinds.append(BodyKind.PROP if scan._is_ship[i] == 0 and rng.randf() < 0.5 else BodyKind.SHIP)
	for s: int in count:
		var near: Vector3 = scan._positions[rng.randi_range(0, n - 1)] if n > 0 else Vector3.ZERO
		scan._body_ids.append(100000 + s)
		scan._ids.append(200000 + s)
		scan._names.append("")
		scan._factions.append(FACTIONS[s % FACTIONS.size()] if s % 4 == 3 else Factions.NEUTRAL)  # a mine has a side
		scan._positions.append(near + Vector3(rng.randf_range(-4000.0, 4000.0), rng.randf_range(-4000.0, 4000.0),
				rng.randf_range(-1500.0, 1500.0)))
		scan._velocities.append(Vector3.ZERO)
		scan._forwards.append(Vector3.FORWARD)
		scan._ups.append(Vector3.UP)
		scan._radii.append(rng.randf_range(20.0, 200.0))
		scan._is_ship.append(0)
		scan._hulls.append(-1.0)
		scan._target_ids.append(-1)
		scan._kinds.append(BodyKind.MINE if s % 4 == 3 else BodyKind.STATIC)


# The nearest `k` statics by surface distance (ties to the earlier row), in scan order: the reference `statics_for` meets.
# A mine counts only for its own side (its faction, or one friendly to it); rocks count for everyone.
static func _expected_statics(scan: ContactScan, own_id: int, at: Vector3, k: int, range_m: float,
		own_faction: StringName) -> Array[int]:
	var found: Array = []
	for i: int in scan._body_ids.size():
		if not BodyKind.is_static(scan._kinds[i]) or scan._body_ids[i] == own_id:
			continue
		if scan._kinds[i] == BodyKind.MINE and scan._factions[i] != own_faction \
				and Factions.relation(own_faction, scan._factions[i]) != Factions.Relation.FRIENDLY:
			continue
		var surface: float = scan._positions[i].distance_to(at) - scan._radii[i]
		if surface <= absf(range_m):
			found.append([surface, i])
	if found.size() > k:
		found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
		found.resize(k)
	var out: Array[int] = []
	for entry: Array in found:
		out.append(scan._ids[entry[1]])
	out.sort_custom(func(a: int, b: int) -> bool: return scan._ids.find(a) < scan._ids.find(b))
	return out
