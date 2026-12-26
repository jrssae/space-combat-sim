class_name BrainThinkCase
extends GutTest
## The twin harness of the brain parity test: hand-built rows, a native brain slot and a GDScript twin that think side by side
## tick by tick, with the perception, the digests and the comparison that tell where they first differ.

const BRAINS_CLASS: StringName = &"ScsBrains"
const SIDES: Array[StringName] = [Factions.EARTH_ALLIANCE, Factions.RAIDERS, &"bench_c", &"bench_d"]
const TICKS: int = 240
const DT: float = 1.0 / 60.0
const NEAREST_K: int = 12
const STATIC_K: int = 4
## How many ULP (`UlpCompare`) a think's numbers may sit from the twin's: the native brains' transcendentals are
## the `libm` crate's, GDScript's the host's libm. Vectors count in 32 bits, the levels and scores in 64; flags, targets and
## the behaviour in control stay exact. Measured on Linux (glibc 2.43): worst 0 ULP (the
## brains call `test_brain_parity`'s face helpers, which part by 3, so the same 4).
const THINK_ULPS: int = 4


const FIXTURE: String = "brain_think"

## The worst ULP of any agreeing think in the file's run, reported at the end.
var _worst_ulps: int = 0
## The running test's thinks: the twins' (what a recording run stores) and the native brains' (what is compared with it).
var _twin_log: ThinkLog = null
var _native_log: ThinkLog = null


func before_each() -> void:
	Factions.use_table(BenchLayout.faction_table(BenchLayout.BATTLE))
	_twin_log = ThinkLog.new()
	_native_log = ThinkLog.new()


func after_all() -> void:
	gut.p("thinks that agree: worst %d ULP from the GDScript twins" % _worst_ulps)


func after_each() -> void:
	Factions.reset()


static func _bytes(value: Variant) -> String:
	return var_to_bytes(value).hex_encode()


static func _v3(rng: RandomNumberGenerator, scale: float) -> Vector3:
	return Vector3(rng.randf_range(-scale, scale), rng.randf_range(-scale, scale), rng.randf_range(-scale, scale))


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

	## The scan the GDScript twin perceives from: the same rows, loaded into its own field.
	func scan() -> ContactScan:
		var s := ContactScan.new()
		s._body_ids = ids
		s._ids = ids
		s._names = names
		for f: int in factions:
			s._factions.append(SIDES[f])
		s._positions = positions
		s._velocities = velocities
		for b: Basis in bases:
			s._forwards.append(-b.z.normalized())
			s._ups.append(b.y.normalized())
		s._radii = radii
		s._is_ship = is_ship
		s._hulls = hulls
		s._target_ids = target_ids
		s._kinds = kinds
		s._node_count = ids.size()
		s._bolt_positions = bolt_positions
		s._bolt_velocities = bolt_velocities
		for f: int in bolt_factions:
			s._bolt_factions.append(SIDES[f])
		s._bolt_shooters = bolt_shooters
		return s

	## The broadcast scan: the broadcasters only, with their reach.
	func broadcast_scan() -> ContactScan:
		var s := ContactScan.new()
		for i: int in ids.size():
			if reaches[i] <= 0.0:
				continue
			s._body_ids.append(ids[i])
			s._ids.append(ids[i])
			s._names.append(names[i])
			s._factions.append(SIDES[factions[i]])
			s._positions.append(positions[i])
			s._velocities.append(velocities[i])
			s._forwards.append(-bases[i].z.normalized())
			s._ups.append(bases[i].y.normalized())
			s._radii.append(radii[i])
			s._is_ship.append(is_ship[i])
			s._hulls.append(hulls[i])
			s._target_ids.append(target_ids[i])
			s._kinds.append(kinds[i])
			s._reach.append(reaches[i])
		s._node_count = s._ids.size()
		return s


# --- the twins ---------------------------------------------------------------------------------------------------------


## One asking ship: its GDScript pilot and its native slot, with everything the driver would give them.
class Twin:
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


## The twin's GDScript perception this tick, picked as the driver picks it.
static func _perceive(t: Twin, rows: Rows, scan: ContactScan, broadcasts: ContactScan) -> Perception:
	var p := Perception.new()
	p.now_s = t.now_s
	p.position = rows.positions[t.row]
	p.basis = rows.bases[t.row]
	p.velocity = rows.velocities[t.row]
	p.angular_velocity = Vector3.ZERO
	p.self_id = rows.ids[t.row]
	p.hull_fraction = rows.hulls[t.row]
	p.faction = SIDES[rows.factions[t.row]]
	p.capability = t.cap
	p.muzzle_offset = p.basis * t.muzzle_local
	p.muzzle_speed_mps = 650.0
	p.weapon_lifetime_s = 3.0
	p.frame_origin = t.origin
	var own_id: int = rows.ids[t.row]
	var keeper: Callable = func() -> Array:
		var ids: PackedInt64Array = t.pilot.keep_ids().duplicate()
		if t.selected_id != 0:
			ids.append(t.selected_id)
		if t.last_attacker_id != 0 and t.now_s - t.last_hit_s <= AiPilotDriver.KEEP_ATTACKER_S:
			ids.append(t.last_attacker_id)
		return [ids, t.pilot.keep_names()]
	p.contacts = scan.nearest_for(own_id, p.position, p.faction, NEAREST_K, keeper)
	p.contact_rows = scan.picked_rows
	p.statics = scan.statics_for(own_id, p.position, p.faction, STATIC_K)
	p.static_rows = scan.picked_rows
	p.incoming_fire = scan.incoming_fire(own_id, p.position, p.velocity, p.faction)
	p.broadcasts = broadcasts.broadcasts_for(own_id, p.position, p.faction)
	p.last_hit_s = t.last_hit_s
	p.last_bolt_hit_s = t.last_bolt_hit_s
	p.last_attacker_id = t.last_attacker_id
	p.friendly_fire = t.friendly_fire
	return p


## The GDScript think with the driver's avoidance, as `_digest`'s labelled fields.
static func _think_gdscript(t: Twin, p: Perception) -> Array:
	t.pilot.has_desired_velocity = false
	var pc: PilotCommand = t.pilot.think(p, DT)
	var avoiding: bool = false
	var urgent: bool = false
	if not pc.flight.brake and not (p.contacts.is_empty() and p.statics.is_empty()):
		var wish: Vector3 = t.pilot.desired_velocity if t.pilot.has_desired_velocity else p.velocity
		var result: Dictionary = AvoidanceMath.filter_seen(p, t.radius, wish, t.pilot.avoid_exempt_id, t.tie_hash,
				t.pilot.current is BehaviourFormation)
		var filtered: Vector3 = result["v_des"]
		if filtered != wish:
			avoiding = true
			urgent = bool(result["urgent"])
			var horizon: float = AiPilotDriver.URGENT_SEEK_HORIZON_S if urgent else PilotSteering.HORIZON_S
			PilotSteering.apply_seek(pc.flight, PilotSteering.seek(p.velocity, filtered, p.basis, p.capability, horizon,
					t.pilot.has_desired_velocity and t.pilot.desired_all_axes))
	return _digest(pc.flight, pc.combat.fire, t.pilot.wanted_target_id, avoiding, urgent, t.pilot.has_desired_velocity,
			t.pilot.desired_all_axes, t.pilot.desired_velocity, String(t.pilot.current.id) if t.pilot.current != null else "none",
			_scores(t.pilot, false), _scores(t.pilot, true))


static func _scores(pilot: AiPilot, weighted: bool) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for id: StringName in AiPilot.TIE_ORDER:
		out.append(pilot.score_of(id) if weighted else pilot.raw_score_of(id))
	return out


# A think as `[label, value]` fields: the flight command, fire, the wanted target, the dodge, the wish, the behaviour in
# control and the scores.
static func _digest(flight: FlightCommand, fire: bool, wanted: int, avoiding: bool, urgent: bool, has_desired: bool,
		all_axes: bool, desired: Vector3, current: String, raw: PackedFloat64Array, weighted: PackedFloat64Array) -> Array:
	return [["levels", PackedFloat64Array([flight.main_left, flight.main_right, flight.retro_left, flight.retro_right])],
			["strafe", flight.strafe], ["rot", flight.rot], ["brake", flight.brake], ["fire", fire], ["wanted", wanted],
			["avoiding", [avoiding, urgent]], ["desired", [has_desired, all_axes, desired if has_desired else Vector3.ZERO]],
			["current", current], ["raw", raw], ["weighted", weighted]]


# Whether one field of two thinks agrees: within THINK_ULPS for numbers, exact for the rest.
static func _field_same(a: Array, b: Array) -> bool:
	return a[0] == b[0] and UlpCompare.distance(a[1], b[1]) <= THINK_ULPS


static func _same_think(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for k: int in a.size():
		if not _field_same(a[k], b[k]):
			return false
	return true


# The worst ULP between the numbers of two thinks that agree on everything else.
static func _think_ulps(a: Array, b: Array) -> int:
	var worst: int = 0
	for k: int in mini(a.size(), b.size()):
		worst = maxi(worst, UlpCompare.distance(a[k][1], b[k][1]))
	return worst


## The native think as the same digest (`AiPilot.NATIVE_*` give the output's layout).
static func _think_native(brains: Object, t: Twin, rows: Rows, relations: PackedByteArray) -> Array:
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


## Makes the twin's native slot as the facade does, from its GDScript pilot.
static func _make_slot(brains: Object, t: Twin, rows: Rows) -> void:
	var pilot: AiPilot = t.pilot
	t.slot = brains.create(pilot.seed_value, AiPilot.native_profile(pilot.base_profile), AiPilot.native_tactics(pilot.base_profile.tactics),
			AiPilot.native_kinds(pilot.behaviours), pilot.temperament.skill, pilot.temperament.aggression)
	assert(t.slot >= 0, "a slot was made")
	brains.set_settings(NEAREST_K, STATIC_K)
	brains.bind_ship(t.slot, AiPilot.native_capability(t.cap), t.muzzle_local, 650.0, 3.0, t.radius, t.tie_hash, rows.ids[t.row],
			rows.ids[t.row])


## Pushes the GDScript context's wing, objective, guard and route to the slot, as the facade does.
static func _push_context(brains: Object, t: Twin) -> void:
	AiPilot.native_push_context(brains, t.slot, t.pilot.context)


func _relations(own: int) -> PackedByteArray:
	var row := PackedByteArray()
	for other: StringName in SIDES:
		row.append(Factions.relation(SIDES[own], other))
	return row


## Runs `twins` beside their slots for `ticks`, with a seeded walk of the rows and the scripted events `hit_at` (tick ->
## twin index hit by a bolt), and lists the first differences.
func _run(brains: Object, rows: Rows, twins: Array[Twin], rng: RandomNumberGenerator, ticks: int, hit_at: Dictionary,
		label: String, events: Dictionary = {}, seen: Dictionary = {}) -> PackedStringArray:
	var differences := PackedStringArray()
	var scan: ContactScan = rows.scan()
	var broadcasts: ContactScan = rows.broadcast_scan()
	rows.load_into(brains)
	for tick: int in ticks:
		if events.has(tick):
			(events[tick] as Callable).call()
			scan = rows.scan()
			broadcasts = rows.broadcast_scan()
			rows.load_into(brains)
		for i: int in twins.size():
			var t: Twin = twins[i]
			t.now_s += DT
			if hit_at.has(tick) and int(hit_at[tick]) == i:
				t.last_hit_s = t.now_s
				t.last_bolt_hit_s = t.now_s
				t.last_attacker_id = rows.ids[(t.row + 1) % rows.ids.size()]
			if tick % 37 == 0:
				t.selected_id = rows.ids[rng.randi_range(0, rows.ids.size() - 1)] if rng.randf() < 0.5 else 0
			var p: Perception = _perceive(t, rows, scan, broadcasts)
			var a: Array = _think_gdscript(t, p)
			var b: Array = _think_native(brains, t, rows, _relations(rows.factions[t.row]))
			_note(seen, t, i)
			_log(i, a, b)
			if _same_think(a, b):
				_worst_ulps = maxi(_worst_ulps, _think_ulps(a, b))
			else:
				var lists: Array = brains.last_lists()
				var wish: Vector3 = t.pilot.desired_velocity if t.pilot.has_desired_velocity else p.velocity
				var filtered: Dictionary = AvoidanceMath.filter_seen(p, t.radius, wish, t.pilot.avoid_exempt_id, t.tie_hash)
				var kernels: Object = NativeLib.instantiate(ContactScan.PILOT_CLASS)
				kernels.load(rows.ids, rows.positions, rows.velocities, rows.radii, rows.kinds, rows.factions, rows.is_ship)
				var avoided: Vector4 = kernels.avoid(p.contact_rows, p.static_rows, t.pilot.avoid_exempt_id, p.position, p.velocity,
						t.radius, wish, t.cap.a_retro, t.cap.rate_max_rad, t.cap.a_rcs, hash(t.tie_hash))
				differences.append("%s: twin %d tick %d (%d contacts, %d statics, incoming %d): native %s | gdscript %s | rows native %s %s gdscript %s %s | wish %s gd filtered %s %s kernel %s" % [
						label, i, tick, p.contacts.size(), p.statics.size(), p.incoming_fire, _differing(b, a), _differing(a, b),
						lists[0], lists[1], p.contact_rows, p.static_rows, _bytes(wish), _bytes(filtered["v_des"]), filtered["urgent"],
						_bytes(Vector3(avoided.x, avoided.y, avoided.z))])
			if differences.size() > 2:
				return differences
		rows.walk(rng, DT)
		scan = rows.scan()
		broadcasts = rows.broadcast_scan()
		rows.load_into(brains)
	return differences


func _log(i: int, a: Array, b: Array) -> void:
	_twin_log.add(i, a, a[8][1])
	_native_log.add(i, b, b[8][1])


## Holds the native thinks of the test against the recording of its GDScript twins (`SCS_RECORD_FIXTURES=1` takes it). The
## rows walk by the engine's trig, so only Linux reads the recording.
func _check_recorded(case: String) -> void:
	if not ParityFixture.exact():
		return
	var twins: Dictionary = _twin_log.value()
	var recorded: Variant = await ParityFixture.expected(FIXTURE, case, func() -> Variant: return twins)
	assert_not_null(recorded, "%s: the twins' thinks were recorded" % case)
	if recorded != null:
		assert_eq(ThinkLog.difference(ParityFixture.encode(_native_log.value()), recorded), "", "%s: the native brains think as recorded" % case)


## Notes in `seen` what twin `i`'s GDScript think just did of the flights-of-three rules ("fired 0", "aimed 0", "held 2",
## "strayed 4"), so a test can tell that the branch it means to compare was flown.
static func _note(seen: Dictionary, t: Twin, i: int) -> void:
	var formation := t.pilot.current as BehaviourFormation
	if formation != null:
		if formation.firing:
			seen["fired %d" % i] = true
		if formation.target_id() != PilotBrain.TARGET_NONE:
			seen["aimed %d" % i] = true
		if formation.holding:
			seen["held %d" % i] = true
	if t.pilot.context.strayed:
		seen["strayed %d" % i] = true
	if t.pilot.current != null and t.pilot.current.id == &"attack":
		seen["attacked %d" % i] = true
	var evade := t.pilot.current as BehaviourEvade
	if evade != null:
		seen["evaded %d" % i] = true
		if evade.leashed:
			seen["leashed %d" % i] = true


## The fields of `a` that differ from `b`, for the message.
static func _differing(a: Array, b: Array) -> String:
	var out := PackedStringArray()
	for k: int in a.size():
		if k >= b.size() or not _field_same(a[k], b[k]):
			out.append("%s %s" % [a[k][0], _bytes(a[k][1])])
	return " ; ".join(out)


func _twin(rows: Rows, row: int, profile: StringName, seed_value: int, rng: RandomNumberGenerator, skill: float = -1.0,
		aggression: float = -1.0) -> Twin:
	var t := Twin.new()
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
