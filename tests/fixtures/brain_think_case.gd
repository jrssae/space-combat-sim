class_name BrainThinkCase
extends GutTest
## The harness of the brain think test: hand-built rows, native brain slots that think on them tick by tick, and the recording
## their thinks are held against.

const BRAINS_CLASS: StringName = &"ScsBrains"
const SIDES: Array[StringName] = [Factions.EARTH_ALLIANCE, Factions.RAIDERS, &"bench_c", &"bench_d"]
const TICKS: int = 240
const DT: float = 1.0 / 60.0
const NEAREST_K: int = 12
const STATIC_K: int = 4
const FIXTURE: String = "brain_think"

## The running test's thinks.
var _thinks: ThinkLog = null


func before_each() -> void:
	Factions.use_table(BenchLayout.faction_table(BenchLayout.BATTLE))
	_thinks = ThinkLog.new()


func after_each() -> void:
	Factions.reset()


# --- the world as rows -------------------------------------------------------------------------------------------------


## A seeded crowd as rows: ships of four sides (some capitals and props), rocks and mines, bolts, walking every tick.
class Rows:
	var ids := PackedInt64Array()
	var positions := PackedVector3Array()
	var velocities := PackedVector3Array()
	var bases: Array[Basis] = []
	var radii := PackedFloat64Array()
	var kinds := PackedByteArray()
	var factions := PackedInt32Array()
	var is_ship := PackedByteArray()
	var hulls := PackedFloat64Array()
	var target_ids := PackedInt64Array()
	var reaches := PackedFloat64Array()
	var names := PackedStringArray()
	var bolt_positions := PackedVector3Array()
	var bolt_velocities := PackedVector3Array()
	var bolt_factions := PackedInt32Array()
	var bolt_shooters := PackedInt64Array()
	var _spin: Array[Vector3] = []

	func _init(rng: RandomNumberGenerator, ships: int, statics: int, bolts: int, spread_m: float) -> void:
		for i: int in ships:
			var at: Vector3 = Vector3(rng.randf_range(-spread_m, spread_m), rng.randf_range(-spread_m * 0.3, spread_m * 0.3),
					rng.randf_range(-spread_m, spread_m))
			var side: int = i % 4 if i >= 4 else i
			var roll: float = rng.randf()
			var prop: bool = roll < 0.08
			var capital: bool = not prop and roll < 0.16
			ids.append(1000 + i)
			positions.append(at)
			velocities.append(Vector3.ZERO if prop else _random(rng, 150.0))
			bases.append(Basis.from_euler(Vector3(rng.randf_range(-PI, PI), rng.randf_range(-PI, PI), rng.randf_range(-PI, PI))))
			radii.append(3.0 if prop else (rng.randf_range(100.0, 400.0) if capital else rng.randf_range(5.0, 30.0)))
			kinds.append(BodyKind.PROP if prop else (BodyKind.CAPITAL if capital else BodyKind.SHIP))
			factions.append(side)
			is_ship.append(0 if prop else 1)
			hulls.append(-1.0 if prop and rng.randf() < 0.5 else rng.randf())
			target_ids.append(-1)
			reaches.append(100000.0 if side == 0 or (prop and rng.randf() < 0.5) else 0.0)
			names.append("%s %d" % ["BUOY" if prop else ("CAPITAL" if capital else "SHIP"), i])
			_spin.append(_random(rng, 0.3))
		for s: int in statics:
			var mine: bool = rng.randf() < 0.3
			ids.append(5000 + s)
			positions.append(Vector3(rng.randf_range(-spread_m, spread_m), rng.randf_range(-400.0, 400.0), rng.randf_range(-spread_m, spread_m)))
			velocities.append(Vector3.ZERO)
			bases.append(Basis.IDENTITY)
			radii.append(50.0 if mine else rng.randf_range(20.0, 200.0))
			kinds.append(BodyKind.MINE if mine else BodyKind.STATIC)
			factions.append(rng.randi_range(0, 3) if mine else 2)
			is_ship.append(0)
			hulls.append(-1.0)
			target_ids.append(-1)
			reaches.append(0.0)
			names.append("")
			_spin.append(Vector3.ZERO)
		for b: int in bolts:
			var near: int = rng.randi_range(0, ships - 1)
			var at: Vector3 = positions[near] + _random(rng, 400.0)
			bolt_positions.append(at)
			bolt_velocities.append((positions[near] - at).normalized() * rng.randf_range(300.0, 900.0) + _random(rng, 20.0))
			bolt_factions.append(rng.randi_range(0, 3))
			bolt_shooters.append(ids[rng.randi_range(0, ships - 1)])

	static func _random(rng: RandomNumberGenerator, scale: float) -> Vector3:
		return Vector3(rng.randf_range(-scale, scale), rng.randf_range(-scale, scale), rng.randf_range(-scale, scale))

	## One tick of the walk: ships drift and turn, hulls wear, selections change now and then, bolts fly on.
	func walk(rng: RandomNumberGenerator, dt: float) -> void:
		for i: int in ids.size():
			if kinds[i] == BodyKind.STATIC or kinds[i] == BodyKind.MINE:
				continue
			positions[i] += velocities[i] * dt
			if is_ship[i] == 1:
				velocities[i] += _random(rng, 2.0)
				bases[i] = (bases[i] * Basis.from_euler(_spin[i] * dt)).orthonormalized()
				if rng.randf() < 0.01:
					hulls[i] = maxf(hulls[i] - rng.randf_range(0.0, 0.3), 0.0)
				if rng.randf() < 0.02:
					target_ids[i] = ids[rng.randi_range(0, ids.size() - 1)] if rng.randf() < 0.8 else -1
		for b: int in bolt_positions.size():
			bolt_positions[b] += bolt_velocities[b] * dt
			if positions[0].distance_to(bolt_positions[b]) > 6000.0:
				bolt_positions[b] = positions[rng.randi_range(0, 3)] + _random(rng, 300.0)

	func load_into(brains: Object) -> void:
		var packed_bases := PackedVector3Array()
		for b: Basis in bases:
			packed_bases.append_array([b.x, b.y, b.z])
		assert(brains.load_rows(ids, positions, velocities, packed_bases, radii, kinds, factions, is_ship, hulls, target_ids,
				reaches, names), "the rows load")
		assert(brains.load_bolts(bolt_positions, bolt_velocities, bolt_factions, bolt_shooters), "the bolts load")


# --- the pilots --------------------------------------------------------------------------------------------------------


## One asking ship: its native slot, the pilot that says who flies it, and everything the driver would give them.
class Flier:
	var row: int = 0
	var pilot: AiPilot = null
	var slot: int = -1
	var cap: ShipCapability = null
	var muzzle_local: Vector3 = Vector3(0.0, -1.4, -2.0)
	var radius: float = 10.0
	var tie_hash: int = 0
	var last_hit_s: float = -INF
	var last_bolt_hit_s: float = -INF
	var last_attacker_id: int = 0
	var selected_id: int = 0
	var friendly_fire: bool = false
	var now_s: float = 0.0
	var origin: UniversePos = UniversePos.new(12000.5, -300.25, 777.0)


static func _capability(rng: RandomNumberGenerator) -> ShipCapability:
	var cap := ShipCapability.new()
	cap.a_main = rng.randf_range(15.0, 40.0)
	cap.a_retro = rng.randf_range(5.0, 20.0)
	cap.a_rcs = Vector2(rng.randf_range(3.0, 12.0), rng.randf_range(3.0, 12.0))
	cap.rate_max_rad = Vector3(rng.randf_range(0.8, 2.0), rng.randf_range(0.8, 2.0), rng.randf_range(1.0, 3.0))
	cap.alpha_max_rad = Vector3(rng.randf_range(1.0, 4.0), rng.randf_range(1.0, 4.0), rng.randf_range(1.0, 6.0))
	return cap


static func _profile(name: StringName) -> AiProfile:
	return AiProfile.load_named(name)


# A think as `[label, value]` fields: the flight command, fire, the wanted target, the dodge, the wish, the behaviour in
# control and the scores.
static func _digest(flight: FlightCommand, fire: bool, wanted: int, avoiding: bool, urgent: bool, has_desired: bool,
		all_axes: bool, desired: Vector3, current: String, raw: PackedFloat64Array, weighted: PackedFloat64Array) -> Array:
	return [["levels", PackedFloat64Array([flight.main_left, flight.main_right, flight.retro_left, flight.retro_right])],
			["strafe", flight.strafe], ["rot", flight.rot], ["brake", flight.brake], ["fire", fire], ["wanted", wanted],
			["avoiding", [avoiding, urgent]], ["desired", [has_desired, all_axes, desired if has_desired else Vector3.ZERO]],
			["current", current], ["raw", raw], ["weighted", weighted]]


## One think of `t`'s slot as its digest (`AiPilot.NATIVE_*` give the output's layout).
static func _think_native(brains: Object, t: Flier, rows: Rows, relations: PackedByteArray) -> Array:
	var out: PackedFloat64Array = brains.think(t.slot, relations, t.now_s, DT, rows.hulls[t.row], t.selected_id,
			t.last_hit_s, t.last_bolt_hit_s, t.last_attacker_id, t.friendly_fire, t.origin.x, t.origin.y, t.origin.z)
	assert(not out.is_empty(), "the native think answered")
	var flight := FlightCommand.new()
	flight.main_left = out[AiPilot.NATIVE_MAIN_LEFT]
	flight.main_right = out[AiPilot.NATIVE_MAIN_LEFT + 1]
	flight.retro_left = out[AiPilot.NATIVE_MAIN_LEFT + 2]
	flight.retro_right = out[AiPilot.NATIVE_MAIN_LEFT + 3]
	flight.strafe = Vector2(out[AiPilot.NATIVE_STRAFE], out[AiPilot.NATIVE_STRAFE + 1])
	flight.rot = Vector3(out[AiPilot.NATIVE_ROT], out[AiPilot.NATIVE_ROT + 1], out[AiPilot.NATIVE_ROT + 2])
	flight.brake = out[AiPilot.NATIVE_BRAKE] != 0.0
	var wanted: int = AiPilot.native_target_id(out)
	var kind: int = int(out[AiPilot.NATIVE_CURRENT])
	var raw := PackedFloat64Array()
	var weighted := PackedFloat64Array()
	for i: int in AiPilot.TIE_ORDER.size():
		raw.append(out[AiPilot.NATIVE_RAW + i])
		weighted.append(out[AiPilot.NATIVE_WEIGHTED + i])
	return _digest(flight, out[AiPilot.NATIVE_FIRE] != 0.0, wanted, out[AiPilot.NATIVE_AVOIDING] != 0.0,
			out[AiPilot.NATIVE_AVOIDING + 1] != 0.0, out[AiPilot.NATIVE_HAS_DESIRED] != 0.0, out[AiPilot.NATIVE_ALL_AXES] != 0.0,
			Vector3(out[AiPilot.NATIVE_DESIRED], out[AiPilot.NATIVE_DESIRED + 1], out[AiPilot.NATIVE_DESIRED + 2]),
			String(AiPilot.TIE_ORDER[kind]) if kind >= 0 else "none", raw, weighted)


## Makes `t`'s native slot from its pilot, as the pilot itself would.
static func _make_slot(brains: Object, t: Flier, rows: Rows) -> void:
	var pilot: AiPilot = t.pilot
	t.slot = brains.create(pilot.seed_value, AiPilot.native_profile(pilot.base_profile), AiPilot.native_tactics(pilot.base_profile.tactics),
			AiPilot.native_kinds(pilot.behaviours), pilot.temperament.skill, pilot.temperament.aggression)
	assert(t.slot >= 0, "a slot was made")
	brains.set_settings(NEAREST_K, STATIC_K)
	brains.bind_ship(t.slot, AiPilot.native_capability(t.cap), t.muzzle_local, 650.0, 3.0, t.radius, t.tie_hash, rows.ids[t.row],
			rows.ids[t.row])


## Pushes the pilot's context, its wing, objective, guard and route to the slot, as the facade does.
static func _push_context(brains: Object, t: Flier) -> void:
	AiPilot.native_push_context(brains, t.slot, t.pilot.context)


func _relations(own: int) -> PackedByteArray:
	var row := PackedByteArray()
	for other: StringName in SIDES:
		row.append(Factions.relation(SIDES[own], other))
	return row


## Flies `fliers` for `ticks`, with a seeded walk of the rows, the scripted hits of `hit_at` (tick -> index of the pilot hit by
## a bolt) and `events` (tick -> what happens to the rows or the orders), and notes in `seen` what they did.
func _run(brains: Object, rows: Rows, fliers: Array[Flier], rng: RandomNumberGenerator, ticks: int, hit_at: Dictionary,
		events: Dictionary = {}, seen: Dictionary = {}) -> void:
	rows.load_into(brains)
	for tick: int in ticks:
		if events.has(tick):
			(events[tick] as Callable).call()
			rows.load_into(brains)
		for i: int in fliers.size():
			var t: Flier = fliers[i]
			t.now_s += DT
			if hit_at.has(tick) and int(hit_at[tick]) == i:
				t.last_hit_s = t.now_s
				t.last_bolt_hit_s = t.now_s
				t.last_attacker_id = rows.ids[(t.row + 1) % rows.ids.size()]
			if tick % 37 == 0:
				t.selected_id = rows.ids[rng.randi_range(0, rows.ids.size() - 1)] if rng.randf() < 0.5 else 0
			_think(brains, t, i, rows)
			_note(seen, brains.describe(t.slot), i)
		rows.walk(rng, DT)
		rows.load_into(brains)


## One logged think of `t`, pilot `i` of the test; returns its digest.
func _think(brains: Object, t: Flier, i: int, rows: Rows) -> Array:
	var think: Array = _think_native(brains, t, rows, _relations(rows.factions[t.row]))
	_thinks.add(i, think, think[8][1])
	return think


## Holds the test's thinks against their recording, bit for bit. The recording was taken from the GDScript pilots the native
## ones were ported from: a difference is a change of behaviour in play. The rows walk by the engine's trig, so only Linux
## reads it.
func _check_recorded(case: String) -> void:
	if not ParityFixture.exact():
		pass_test("%s: only Linux compares with the recording" % case)
		return
	var thinks: Dictionary = _thinks.value()
	var recorded: Variant = await ParityFixture.expected(FIXTURE, case, func() -> Variant: return thinks)
	assert_not_null(recorded, "%s: the thinks were recorded" % case)
	if recorded != null:
		assert_eq(ThinkLog.difference(ParityFixture.encode(thinks), recorded), "", "%s: the native brains think as recorded" % case)


## Notes in `seen` what pilot `i`'s last think did ("fired 0", "aimed 0", "held 2", "attacked 1", "evaded 3"), so a test can
## tell that the branch it means to compare was flown.
static func _note(seen: Dictionary, did: Dictionary, i: int) -> void:
	match String(did["behaviour"]):
		"formation":
			if did.get("firing", false):
				seen["fired %d" % i] = true
			if did.has("target"):
				seen["aimed %d" % i] = true
			if did["state"] == "holding":
				seen["held %d" % i] = true
		"attack":
			seen["attacked %d" % i] = true
		"evade":
			seen["evaded %d" % i] = true


func _flier(rows: Rows, row: int, profile: StringName, seed_value: int, rng: RandomNumberGenerator, skill: float = -1.0,
		aggression: float = -1.0) -> Flier:
	var t := Flier.new()
	t.row = row
	var base: AiProfile = _profile(profile)
	var temperament: AiTemperament = null
	if skill >= 0.0:
		temperament = AiTemperament.new(skill, aggression)
	t.pilot = AiPilot.new(base, seed_value, [] as Array[AiBehaviour], temperament)
	t.cap = _capability(rng)
	t.radius = rows.radii[row]
	t.tie_hash = hash("SHIP %d" % row)
	return t
