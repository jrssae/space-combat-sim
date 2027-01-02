class_name CapitalBreakup
extends RefCounted
## One capital's death as a plan (M10-T11, D12.8): its sections, its `BreakupPlan` (which section goes when, and what it blows
## with) and the `StagedWreck` that holds what has not gone yet on the ship's last motion. Built from the ship as it died;
## `CapitalWrecks` plays it (the blasts, the chunks, the fires). Everything is drawn from a seed of the ship's name, so the
## same death plays the same way with any thread count. Pure apart from reading the ship once.

var plan: BreakupPlan = null
var wreck: StagedWreck = null
## Per section (chunk index): its name, kind, its box in the chunk's frame, and its chunk's pose in the body frame.
var names := PackedStringArray()
var kinds := PackedStringArray()
var boxes: Array[AABB] = []
var poses: Array[Transform3D] = []
## The bodies it comes apart in: one a section, in their order (null for a section with nothing of its own), then the further fragments
## of the sections that break in several.
var parts: Array[CapitalWreckPart] = []
## The ship's skin variant its chunks are drawn with.
var skin_variant: float = 0.0
## Who it was: catalogue type, class and side (the blasts' rows), name (readouts).
var type_id: StringName = &""
var capital_class: StringName = &""
var faction: StringName = &""
var label: String = ""
## Whether its sections fly on as wreckage; false for a hull that is blown to nothing (`CapitalData.leaves_pieces`).
var leaves_pieces: bool = true
## How much its blasts throw (`look_of`).
var look: ExplosionPool.Look = ExplosionPool.Look.BATTLE
## The ship's length, width and height, m: its last fireball is sized by the longest.
var hull_size: Vector3 = Vector3.ZERO
## Its class's `breakup` row.
var numbers: Dictionary = {}
## The fire that eats through its sections before they go (`breakup.burns`); null for a hull that only comes apart.
var fire: BreakupFire = null
## The first blast (the death's own): set off at once, it goes on the killing hit's event.
var first_spec: BlastSpec = null
var first_at: Vector3 = Vector3.ZERO
## Per section: the one it lies loose in and goes with, with no blast or fire of its own, or -1.
var carried_by := PackedInt32Array()
## Per section: the seconds of the wreck's age its next fire is due and its last one may start (INF: none).
var fire_next := PackedFloat64Array()
var fire_end := PackedFloat64Array()
## Blasts set off so far.
var blasts: int = 0
## When its sliding pieces last looked about them (`CapitalParting.step`), s after the death.
var looked_s: float = -1.0

var _rng := RandomNumberGenerator.new()


## The plan for `ship` dying at `xform` (World-local) moving at `velocity` and turning at `spin` (world frame), its killing hit
## `info` (null for none); null when the ship has no sections.
static func from_ship(ship: CapitalShip, xform: Transform3D, velocity: Vector3, spin: Vector3, info: HitInfo) -> CapitalBreakup:
	if ship == null or ship.sections == null or not ship.sections.valid or ship.damage == null:
		return null
	var b := CapitalBreakup.new()
	b.type_id = ship.type_id
	b.capital_class = ship.capital_class
	b.faction = ship.faction
	b.label = ship.targetable.display_name if ship.targetable != null else String(ship.name)
	b.skin_variant = ship.skin_variant
	var cls: StringName = BlastTable.capital_class(ship.type_id, ship.capital_class, ship.faction)
	var classes: Dictionary = CapitalData.table("breakup").get("classes", {})
	b.numbers = classes.get(String(cls), classes.get(String(BlastTable.DEFAULT_CLASS), {}))
	var seed_value: int = hash([b.label, String(b.type_id)])
	b.fire = BreakupFire.of(ship.type_id, seed_value)
	if b.fire != null:
		b.numbers = b.numbers.merged(b.fire.numbers, true)
	b.leaves_pieces = CapitalData.leaves_pieces(ship.type_id)
	b.look = look_of(ship)
	b.hull_size = 2.0 * ship.half_extents()
	var chunk_by_name: Dictionary = {}
	for raw: Variant in ship.hardpoints().get("chunks", []):
		if raw is Dictionary:
			chunk_by_name[str((raw as Dictionary).get("name", ""))] = raw
	var rotors: Dictionary = {}
	for rotor: CapitalRotor in ship.rotors:
		rotors[rotor.piece_name] = rotor
	var by_section: Dictionary = {}  # each section's collision shapes, in its piece's frame, as narrow as the ship wore them
	var riding: Array[Array] = []  # [part, the section that carries it, its fragment]
	var further: Array[CapitalWreckPart] = []
	var torn: Array[CapitalWreckPart] = []  # the parts of the sections a tear runs through
	var rounds: CapitalTubeRounds = CapitalTubeRounds.of(ship)
	var over: Array[Array] = []  # [a gun's remains, the parts of its section, whether a tear runs through that]
	for entry: Dictionary in ship.sections.pieces:
		by_section[str(entry["name"])] = _worn_shapes(entry.get("shapes", []), rotors.get(str(entry.get("piece", CapitalSections.HULL))))
	var centres := PackedVector3Array()
	var spent := PackedByteArray()
	for entry: Dictionary in ship.sections.pieces:
		var section_name: String = str(entry["name"])
		var section: CapitalSection = ship.damage.sections.get(section_name)
		var chunk: Dictionary = chunk_by_name.get(section_name, {})
		var piece: String = str(entry.get("piece", CapitalSections.HULL))
		var box: AABB = section.box if section != null else AABB()
		var offset: Vector3 = JsonFile.vec3(chunk.get("offset")) if not chunk.is_empty() else box.get_center()
		var pivot := Vector3.ZERO
		var width := Basis.IDENTITY
		var turn := Transform3D.IDENTITY  # the piece's frame in the body's: a rotor at its pivot, turned as it stopped
		var rotor: CapitalRotor = rotors.get(piece)
		if rotor != null:
			turn = rotor.pose_for(Transform3D.IDENTITY, rotor.angle)
			pivot = rotor.pivot
			width = _worn_width(rotor)
		b.names.append(section_name)
		b.kinds.append(section.kind if section != null else "")
		b.boxes.append(AABB(box.position - offset, box.size))
		var mass_kg: float = ship.mass * float((ship.sections.by_name.get(section_name, {}) as Dictionary).get("hull_share", 0.0))
		var pieces: Array[Dictionary] = CapitalWreckPart.entries_of(chunk)
		var whole: bool = pieces.size() == 1 and not chunk.has("cut")
		var own: Array[CapitalWreckPart] = []
		for k: int in pieces.size():
			var piece_entry: Dictionary = pieces[k]
			var part := CapitalWreckPart.new()
			part.section = b.names.size() - 1
			var at: Vector3 = (JsonFile.vec3(piece_entry["offset"]) if k > 0 else offset) - pivot  # its place in the piece's frame
			part.pose = turn * Transform3D(Basis.IDENTITY, at)
			part.to_part = Transform3D(Basis.IDENTITY, -at)
			part.mesh = ship.chunk_mesh(section_name, k) if not chunk.is_empty() else null
			part.drawn = Transform3D(width, width * at - at)
			part.shapes = CapitalWreckPart.shapes_for(piece_entry, section_name, by_section)
			part.mass_kg = mass_kg * float(piece_entry.get("share", 1.0))
			part.box = b.boxes[part.section] if part.mesh == null else part.drawn * part.mesh.get_aabb()
			if pieces.size() > 1:
				b._part_from_the_rest(part, k, turn * (box.get_center() - pivot))
			own.append(part)
			if k == 0:
				b.poses.append(part.pose)
				for pair: CapitalGunPair in ship.gun_pairs:
					if pair.section == section_name and whole:
						_put_on(part, pair.remains())
					elif pair.section == section_name:
						over.append([pair.remains(), own, chunk.has("cut")])
				if rounds != null and whole:
					_put_on(part, rounds.remains(section_name))
			if chunk.has("rides"):
				var on: Dictionary = piece_entry.get("rides", chunk["rides"])
				riding.append([part, str(on.get("section", "")), int(on.get("fragment", 0))])
			elif k > 0:
				further.append(part)
			if k == 0:
				var gone: bool = rotor != null and rotor.is_off  # it came off before the ship died
				b.parts.append(null if chunk.has("rides") or part.is_empty() or gone else part)
		if chunk.has("cut"):
			torn.append_array(own)
		centres.append(box.get_center())
		spent.append(1 if section != null and section.state == CapitalSection.State.DESTROYED else 0)
	if b.names.is_empty():
		return null
	b.parts.append_array(further)
	for gun: Array in over:
		_put_on(_under(gun[0], gun[1], torn if gun[2] else [] as Array[CapitalWreckPart]), gun[0])
	b.carried_by.resize(b.names.size())
	b.carried_by.fill(-1)
	for rider: Array in riding:
		var on: Array[CapitalWreckPart] = b.parts_of(b.names.find(rider[1]))
		if not on.is_empty():
			on[clampi(rider[2], 0, on.size() - 1)].carry(rider[0])
			b.carried_by[(rider[0] as CapitalWreckPart).section] = on[0].section
	b._rng.seed = seed_value
	var first: int = b._first(ship, info, xform)
	if b.carried_by[first] >= 0:
		first = b.carried_by[first]
	b.plan = BreakupPlan.for_sections(centres, b.kinds, first, spent, b.numbers, seed_value)
	var times: PackedFloat64Array = b.fire.times(b.names) if b.fire != null else PackedFloat64Array()
	if not times.is_empty():
		b.plan.retime(times)
	for i: int in b.names.size():
		if b.carried_by[i] >= 0:
			b.plan.blast_kind[i] = ""
	var offsets: Array[Vector3] = []
	for pose: Transform3D in b.poses:
		offsets.append(pose.origin)
	b.wreck = StagedWreck.new(b.plan, offsets, offsets, xform, velocity, spin)
	b.wreck.set_local_poses(b.poses)
	CapitalParting.plan(b)
	b.fire_next.resize(b.names.size())
	b.fire_end.resize(b.names.size())
	b.fire_next.fill(INF)
	b.fire_end.fill(INF)
	return b


## The parts section `index` comes apart in, the first one first; none for one that rides on another.
func parts_of(index: int) -> Array[CapitalWreckPart]:
	var out: Array[CapitalWreckPart] = []
	for part: CapitalWreckPart in parts:
		if part != null and part.section == index:
			out.append(part)
	return out


## Where the wreck carries `part` now, on its place or sliding out of it, World-local.
func held_at(part: CapitalWreckPart) -> Transform3D:
	return wreck.pose() * part.place()


## The velocity `part` flies free with: the wreck's at its place and its own on its way out.
func release_velocity(part: CapitalWreckPart) -> Vector3:
	return wreck.point_velocity(part.place().origin) + wreck.basis * part.way * maxf(part.out_mps, 0.0)


## The spin `part` lets go with (World frame).
func release_spin(part: CapitalWreckPart) -> Vector3:
	return wreck.spin + part.tumble


## The blast section `index` sets off as it leaves, as large as it is drawn, or null for none.
func blast_of(index: int) -> BlastSpec:
	var kind: String = plan.blast_kind[index]
	if kind == "":
		return null
	return BlastTable.sized_for(BlastTable.capital_section(type_id, capital_class, faction, kind), kind, hull_size, boxes[index].size, _per_box())


## Where section `index`'s blast goes off now: its box's centre on its chunk's place in the wreck (World-local).
func blast_point(index: int) -> Vector3:
	return wreck.chunk_transform(index) * boxes[index].get_center()


## How much the blasts of `cap`'s death throw: a cutscene's full spray when its class's data or a mission asks for it.
static func look_of(cap: CapitalBody) -> ExplosionPool.Look:
	var ship := cap as CapitalShip
	var asked: bool = ship != null and (ship.cutscene_death or CapitalData.cutscene_death(ship.type_id))
	return ExplosionPool.Look.CUTSCENE if asked else ExplosionPool.Look.BATTLE


## The way out of the ship at section `index`'s blast (World frame), for its spray of bits; zero for one at the ship's middle.
func way_out(index: int) -> Vector3:
	var local: Vector3 = poses[index] * boxes[index].get_center()
	return wreck.basis * local.normalized() if local.length() > 0.25 * boxes[index].size.length() else Vector3.ZERO


## What section `index`'s explosion is drawn with (`BlastSpec.drawn_radius_m`): its blast's own, or its part's size with no blast.
func drawn_radius(index: int, spec: BlastSpec) -> float:
	return spec.drawn_radius_m() if spec != null else BlastTable.section_fireball_m(boxes[index].size, _per_box()) / ExplosionPool.FIREBALL_FINAL_SCALE


# How large its sections' fireballs are by their boxes: its fire's own number, which lets the holes show, else 0 for the table's.
func _per_box() -> float:
	return float(numbers.get("fireball_per_box", 0.0))



## Section `index` is loose: its fires start now and burn for its plan's `fire_s`.
func light_fires(index: int) -> void:
	var burn: float = plan.fire_s[index]
	if burn <= 0.0 or carried_by[index] >= 0 or float(numbers.get("fire_radius_m", 0.0)) <= 0.0:
		return
	fire_next[index] = wreck.age_s + _fire_gap()
	fire_end[index] = wreck.age_s + burn


## How far the fire has eaten through section `index` by now, 0 to 1: nothing for a hull with no `fire`.
func burnt(index: int) -> float:
	return fire.eaten(names[index], wreck.age_s) if fire != null else 0.0


## The color of its flames: a fire's own, else a blast's (white).
func flame() -> Color:
	return fire.flame if fire != null else Color.WHITE


## The fires due by now: indices of `parts`, each with a point in that part's frame; the next ones are drawn from the seed.
func fires_due() -> Array:
	var out: Array = []
	for i: int in names.size():
		while fire_next[i] <= wreck.age_s and fire_next[i] <= fire_end[i]:
			var mine: Array[CapitalWreckPart] = parts_of(i)
			var part: CapitalWreckPart = mine[_rng.randi_range(0, mine.size() - 1) if mine.size() > 1 else 0] if not mine.is_empty() else null
			var box: AABB = part.box if part != null else boxes[i]
			var local: Vector3 = box.position + box.size * Vector3(_rng.randf(), _rng.randf(), _rng.randf())
			out.append([parts.find(part) if part != null else i, local])
			fire_next[i] += _fire_gap()
		if fire_next[i] > fire_end[i]:
			fire_next[i] = INF
	return out


## Whether nothing is left to play: every section gone and every fire out.
func finished() -> bool:
	if not wreck.finished() or (fire != null and not fire.finished(wreck.age_s)):
		return false
	for t: float in fire_next:
		if t < INF:
			return false
	return true


# Part `k` of a section in several, a section round `middle` (body frame), the way it is thrown (off the
# ship's centre and off the others) and a tumble of its own, drawn from the ship's name and its place.
func _part_from_the_rest(part: CapitalWreckPart, k: int, middle: Vector3) -> void:
	var out: Vector3 = part.pose.origin.normalized() + (part.pose.origin - middle).normalized()
	part.way = out.normalized() if out.length_squared() > 1e-6 else Vector3.UP
	if k == 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([label, String(type_id), names[part.section], k])
	var axis := Vector3(rng.randfn(), rng.randfn(), rng.randfn())
	axis = axis.normalized() if axis.length_squared() > 1e-9 else Vector3.UP
	part.tumble = axis * deg_to_rad(rng.randf_range(0.3, 1.0) * float(numbers.get("spin_deg_s", 0.0)))


# The part a turning gun of a section in several pieces stood on: the nearest of its `own`, or of the `others` if one of those is nearer.
static func _under(remains: Dictionary, own: Array[CapitalWreckPart], others: Array[CapitalWreckPart]) -> CapitalWreckPart:
	var best: CapitalWreckPart = own[0]
	if (remains["meshes"] as Array).is_empty():
		return best
	var at: Vector3 = ((remains["meshes"] as Array)[0]["transform"] as Transform3D).origin
	var least: float = INF
	for part: CapitalWreckPart in own + others:
		var local: Vector3 = part.to_part * at
		var off: float = local.distance_to(local.clamp(part.box.position, part.box.end))
		if off < least:
			best = part
			least = off
	return best


# A turning gun's remains (`CapitalGunPair.remains`, in the body's frame) on the part it stood on.
static func _put_on(part: CapitalWreckPart, remains: Dictionary) -> void:
	part.shapes.append_array(remains["shapes"])
	for picture: Dictionary in remains["meshes"]:
		part.pictures.append({"mesh": picture["mesh"], "transform": part.to_part * (picture["transform"] as Transform3D)})


# How much of its width a turning part had, drawn in or not, as the ship died.
static func _worn_width(rotor: CapitalRotor) -> Basis:
	var posed := rotor as CapitalPosedPart
	return CapitalPosedPart.squeeze(posed.axis, posed.width_at(posed.angle)) if posed != null else Basis.IDENTITY


# The collision shapes `all` of a section, as narrow as `rotor`, the part it is on, stood (null: on the hull).
static func _worn_shapes(all: Array, rotor: CapitalRotor) -> Array:
	if rotor == null:
		return all
	var width: float = _worn_width(rotor).determinant()
	return all.map(func(shape: Dictionary) -> Dictionary: return CapitalPosedPart.narrowed(shape, rotor.axis, width))


func _fire_gap() -> float:
	var every: Variant = numbers.get("fire_every_s", [0.5, 1.0])
	return _rng.randf_range(float(every[0]), float(every[1])) if every is Array and (every as Array).size() >= 2 else 0.75


# The section that goes first: the one that blew, else the one the killing hit landed on (or nearest its point), else (a death
# with no point: the console's, a Vorlon's refusal to hulk) its reactor, as M10-T09's death blast is; one drawn from the seed
# for a hull with no reactor.
func _first(ship: CapitalShip, info: HitInfo, xform: Transform3D) -> int:
	var blown: int = names.find(ship.damage.blown)
	if blown >= 0:
		return blown
	if info != null and info.cause != HitInfo.CAUSE_CONSOLE and info.cause != HitInfo.CAUSE_NO_HULK:
		if info.has_meta(CapitalShip.SECTION_META):
			var named: int = names.find(str(info.get_meta(CapitalShip.SECTION_META)))
			if named >= 0:
				return named
		if info.point.is_finite():
			var local: Vector3 = xform.affine_inverse() * info.point
			var best: int = -1
			var best_d: float = INF
			for i: int in names.size():
				var box := AABB(boxes[i].position + poses[i].origin, boxes[i].size)
				var d: float = _box_distance(box, local)
				if d < best_d:
					best_d = d
					best = i
			if best >= 0:
				return best
	var reactor: int = kinds.find(CapitalSection.REACTOR)
	return reactor if reactor >= 0 else _rng.randi_range(0, names.size() - 1)


static func _box_distance(box: AABB, p: Vector3) -> float:
	var q: Vector3 = p.clamp(box.position, box.end)
	return q.distance_to(p)
