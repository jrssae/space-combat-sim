extends GutTest
## The native brains against the GDScript `AiPilot`, bit for bit (M4-T17b, architecture §17.13): on hand-built rows (ships of
## four sides, props, rocks and mines, bolts) walking a seeded path, a native brain slot and a GDScript twin think side by
## side every tick for several scenarios (a plain crowd, a wing under each order, an objective, a guard post, a patrol route
## with its demos, a passive and a reckless pilot, a hit) and must give the same flight and combat command, the same
## wanted target, the same dodge, the same behaviour in control and the same scores. The twin's perception is picked as
## `AiPilotDriver.perceive` picks it (nearest k with the keeps, the nearest statics, incoming fire, broadcasts), from a scan
## built by hand on the same rows.

const BRAINS_CLASS: StringName = &"ScsBrains"
const SIDES: Array[StringName] = [Factions.EARTH_ALLIANCE, Factions.RAIDERS, &"bench_c", &"bench_d"]
const TICKS: int = 240
const DT: float = 1.0 / 60.0
const NEAREST_K: int = 12
const STATIC_K: int = 4
## How many ULP (`UlpCompare`) a think's numbers may sit from the twin's: since M9-T04 the native brains' transcendentals are
## the `libm` crate's, GDScript's the host's libm. Vectors count in 32 bits, the levels and scores in 64; flags, targets and
## the behaviour in control stay exact. Measured on Linux (glibc 2.43) on 2026-12-04: worst 0 ULP (the
## brains call `test_brain_parity`'s face helpers, which part by 3, so the same 4).
const THINK_ULPS: int = 4


## The worst ULP of any agreeing think in the file's run, reported at the end.
var _worst_ulps: int = 0


func before_each() -> void:
	Factions.use_table(BenchLayout.faction_table(BenchLayout.BATTLE))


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


## Notes in `seen` what twin `i`'s GDScript think just did of M8-T19's rules ("fired 0", "aimed 0", "held 2", "strayed 4"),
## so a test can tell that the branch it means to compare was flown.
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


func test_a_plain_crowd_thinks_the_same_natively_tick_by_tick() -> void:
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	assert_not_null(brains)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1707
	var rows := Rows.new(rng, 30, 12, 20, 2500.0)
	var twins: Array[Twin] = []
	for i: int in 6:
		var t: Twin = _twin(rows, i, [&"ally_starfury", &"raider"][i % 2], 100 + i, rng)
		t.friendly_fire = i % 3 == 0
		_make_slot(brains, t, rows)
		t.pilot.reset()
		brains.reset(t.slot)
		twins.append(t)
	var differences: PackedStringArray = _run(brains, rows, twins, rng, TICKS, {40: 0, 41: 0, 90: 2, 150: 4}, "crowd")
	assert_eq(differences.size(), 0, "the native brains think the same bits as the GDScript twins: %s" % differences.slice(0, 4))


func test_a_burst_of_hits_faster_than_the_reaction_thinks_the_same() -> void:
	# Q80: the reaction counts from the first unanswered hit in both brains, under a burst every 7 ticks and a lone hit after.
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1711
	var rows := Rows.new(rng, 24, 8, 12, 2500.0)
	var twins: Array[Twin] = []
	for i: int in 4:
		var t: Twin = _twin(rows, i, [&"raider", &"ally_starfury"][i % 2], 400 + i, rng, [0.2, 0.5, 0.95, 0.7][i], 0.5)
		_make_slot(brains, t, rows)
		t.pilot.reset()
		brains.reset(t.slot)
		twins.append(t)
	var hits: Dictionary = {}
	for k: int in 12:
		hits[30 + 7 * k] = 0
		hits[33 + 7 * k] = 1
	hits[200] = 0
	var differences: PackedStringArray = _run(brains, rows, twins, rng, TICKS, hits, "burst")
	assert_eq(differences.size(), 0, "a burst of hits thinks the same bits: %s" % differences.slice(0, 4))


func test_wings_under_each_order_and_a_leaderless_wing_think_the_same() -> void:
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1708
	var rows := Rows.new(rng, 24, 6, 10, 1800.0)
	var twins: Array[Twin] = []
	var formation := Formation.new()
	for i: int in 8:
		var t: Twin = _twin(rows, i, &"ally_starfury", 200 + i, rng)
		_make_slot(brains, t, rows)
		var ctx: AiContext = t.pilot.context
		var leader_row: int = (i + 4) % rows.ids.size()
		ctx.order = [AiContext.Order.COVER_ME, AiContext.Order.FORM_ON_ME, AiContext.Order.ATTACK_MY_TARGET,
				AiContext.Order.ENGAGE_AT_WILL][i % 4] as AiContext.Order
		ctx.leader_id = rows.ids[leader_row] if i < 6 else 0
		ctx.leader_target_id = rows.target_ids[leader_row] if i % 2 == 0 else rows.ids[(i + 9) % rows.ids.size()]
		ctx.has_slot = i < 7
		ctx.slot_offset = formation.offset(1 + i % 3)
		ctx.wing_ids = PackedInt64Array([rows.ids[leader_row], rows.ids[(i + 5) % rows.ids.size()], rows.ids[(i + 6) % rows.ids.size()]])
		if i % 3 == 1:
			ctx.leader_link_position = t.origin.plus_local(rows.positions[leader_row] + Vector3(9000.0, 0.0, 0.0))
			ctx.leader_link_velocity = Vector3(30.0, 0.0, -20.0)
		t.pilot.add_behaviour(BehaviourFormation.new(t.pilot.profile))
		t.pilot.add_behaviour(BehaviourRally.new(t.pilot.profile))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"formation"))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"rally"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		twins.append(t)
	var differences: PackedStringArray = _run(brains, rows, twins, rng, TICKS, {60: 1, 120: 3}, "wings")
	assert_eq(differences.size(), 0, "wing pilots think the same bits natively: %s" % differences.slice(0, 4))


func test_the_hold_fire_orders_shots_from_the_slot_and_the_flights_rules_think_the_same() -> void:
	# M8-T19 (D85): the two hold-fire orders, a ship in its slot shooting at a hostile in reach, a flight's cover and its
	# cohesion distance, each flown by the native brain and its GDScript twin.
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1719
	var rows := Rows.new(rng, 40, 6, 10, 1800.0)
	var formation := Formation.new()
	var form: AiContext.Order = AiContext.Order.FORM_ON_ME
	var at_will: AiContext.Order = AiContext.Order.ENGAGE_AT_WILL
	# Per twin: its order, whether it sits on its slot with a hostile dead ahead, cover, the cohesion and rejoin distances.
	var plan: Array[Array] = [
		[form, true, false, 0.0, 0.0],
		[AiContext.Order.FORM_HOLD_FIRE, true, false, 0.0, 0.0],
		[AiContext.Order.HOLD_POSITION, true, false, 0.0, 0.0],
		[at_will, true, true, 2500.0, 1000.0],
		[at_will, false, true, 400.0, 150.0],
		[at_will, false, true, 0.0, 0.0],
		[form, false, false, 0.0, 0.0],
		[AiContext.Order.FORM_HOLD_FIRE, false, false, 0.0, 0.0],
		[AiContext.Order.HOLD_POSITION, false, false, 0.0, 0.0],
		[AiContext.Order.COVER_ME, true, true, 0.0, 0.0],
		[AiContext.Order.ATTACK_MY_TARGET, false, true, 3000.0, 1000.0],
		[form, true, false, 0.0, 0.0],
	]
	var twins: Array[Twin] = []
	for i: int in plan.size():
		var leader_row: int = 12 + i
		var hostile_row: int = 24 + i
		var on_slot: bool = plan[i][1]
		var offset: Vector3 = formation.offset(1 + i % 3)
		for r: int in [i, leader_row, hostile_row]:  # ships, whatever the crowd's rolls made of these rows
			rows.kinds[r] = BodyKind.SHIP
			rows.is_ship[r] = 1
			rows.radii[r] = 8.0
		rows.factions[leader_row] = rows.factions[i]
		rows.factions[hostile_row] = (rows.factions[i] + 1) % 4
		if on_slot:
			var nose: Vector3 = -rows.bases[leader_row].z
			rows.positions[i] = Formation.slot_point(rows.positions[leader_row], nose, rows.bases[leader_row].y, offset)
			rows.velocities[i] = rows.velocities[leader_row]
			rows.bases[i] = rows.bases[leader_row]
			rows._spin[i] = Vector3.ZERO
			rows._spin[leader_row] = Vector3.ZERO
			rows.positions[hostile_row] = rows.positions[i] + nose * 600.0
			rows.velocities[hostile_row] = rows.velocities[leader_row]
		# The last pilot never starts a fight: on its slot it does not shoot either.
		var t: Twin = _twin(rows, i, &"ally_starfury", 300 + i, rng, 0.5 if i == plan.size() - 1 else -1.0, 0.0)
		_make_slot(brains, t, rows)
		var ctx: AiContext = t.pilot.context
		ctx.order = plan[i][0]
		ctx.leader_id = rows.ids[leader_row] if i != 8 else 0
		ctx.leader_target_id = rows.ids[hostile_row]
		ctx.has_slot = i != 8
		ctx.slot_offset = offset
		ctx.wing_ids = PackedInt64Array([rows.ids[leader_row], rows.ids[(i + 1) % plan.size()]])
		ctx.cover = plan[i][2]
		ctx.cohesion_m = plan[i][3]
		ctx.rejoined_m = plan[i][4]
		if i == 7:
			ctx.leader_id = 999  # out of sight: flown on the link
			ctx.leader_link_position = t.origin.plus_local(rows.positions[leader_row] + Vector3(9000.0, 0.0, 0.0))
			ctx.leader_link_velocity = Vector3(30.0, 0.0, -20.0)
		t.pilot.add_behaviour(BehaviourFormation.new(t.pilot.profile))
		t.pilot.add_behaviour(BehaviourRally.new(t.pilot.profile))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"formation"))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"rally"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		twins.append(t)
	# Half way an order changes under each hold: any other order lifts it.
	var lift := func() -> void:
		for i: int in [1, 2, 8]:
			twins[i].pilot.context.order = at_will
			_push_context(brains, twins[i])
	var seen: Dictionary = {}
	var differences: PackedStringArray = _run(brains, rows, twins, rng, TICKS, {50: 3, 100: 0}, "flights", {120: lift}, seen)
	assert_eq(differences.size(), 0, "the new orders and the flights' rules think the same bits natively: %s" % differences.slice(0, 4))
	assert_true(seen.has("fired 0"), "the ship on its slot under FORM ON ME fired (%s)" % str(seen.keys()))
	assert_false(seen.has("aimed 1"), "form up, hold fire: no shot from the slot")
	assert_true(seen.has("held 2") and seen.has("held 8"), "hold position held, with a leader and without")
	assert_true(seen.has("attacked 2") or seen.has("attacked 8") or seen.has("attacked 1"), "an order lifted a hold")
	assert_true(seen.has("strayed 4"), "the wingman far from its lead strayed")
	assert_false(seen.has("attacked 4"), "and did not attack")
	assert_false(seen.has("aimed 11"), "a pilot that never starts a fight does not shoot from its slot")


func test_an_evasion_on_a_leash_thinks_the_same() -> void:
	# M8-T06 (maintainer, 2026-11-18): wingmen hit 3 km from their leads with a hostile on the tail, with a leash and
	# without, the lead in sight and on the wing's link, each flown by the native brain and its GDScript twin.
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1806
	var rows := Rows.new(rng, 40, 6, 10, 1800.0)
	var formation := Formation.new()
	var form: AiContext.Order = AiContext.Order.FORM_ON_ME
	# Per twin: its order, its leash, whether its lead is out of sight (flown on the link).
	var plan: Array[Array] = [
		[form, 2500.0, false],
		[form, 0.0, false],
		[AiContext.Order.ENGAGE_AT_WILL, 2500.0, false],
		[form, 2500.0, true],
		[AiContext.Order.FORM_HOLD_FIRE, 600.0, false],
		[AiContext.Order.ENGAGE_AT_WILL, 0.0, false],
	]
	var twins: Array[Twin] = []
	for i: int in plan.size():
		var leader_row: int = 12 + i
		var hostile_row: int = 24 + i
		for r: int in [i, leader_row, hostile_row]:
			rows.kinds[r] = BodyKind.SHIP
			rows.is_ship[r] = 1
			rows.radii[r] = 8.0
		rows.factions[leader_row] = rows.factions[i]
		rows.factions[hostile_row] = (rows.factions[i] + 1) % 4
		# 3 km out from its lead, flying with it, the hostile 400 m astern with its nose on it.
		rows.positions[i] = rows.positions[leader_row] + rows.bases[leader_row].x * 3000.0
		rows.velocities[i] = rows.velocities[leader_row]
		rows.bases[i] = rows.bases[leader_row]
		rows.positions[hostile_row] = rows.positions[i] + rows.bases[i].z * 400.0
		rows.velocities[hostile_row] = rows.velocities[i]
		rows.bases[hostile_row] = rows.bases[i]
		for r: int in [i, leader_row, hostile_row]:
			rows._spin[r] = Vector3.ZERO
		var t: Twin = _twin(rows, i, &"ally_starfury", 500 + i, rng)
		_make_slot(brains, t, rows)
		var ctx: AiContext = t.pilot.context
		ctx.order = plan[i][0]
		ctx.leader_id = rows.ids[leader_row]
		ctx.has_slot = true
		ctx.slot_offset = formation.offset(1 + i % 3)
		ctx.wing_ids = PackedInt64Array([rows.ids[leader_row]])
		ctx.leash_m = plan[i][1]
		if bool(plan[i][2]):
			ctx.leader_id = 999  # out of sight: the leash runs to the link
			ctx.leader_link_position = t.origin.plus_local(rows.positions[leader_row] + Vector3(4000.0, 0.0, 0.0))
			ctx.leader_link_velocity = Vector3(30.0, 0.0, -20.0)
		t.pilot.add_behaviour(BehaviourFormation.new(t.pilot.profile))
		t.pilot.add_behaviour(BehaviourRally.new(t.pilot.profile))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"formation"))
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"rally"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		twins.append(t)
	var seen: Dictionary = {}
	var differences: PackedStringArray = _run(brains, rows, twins, rng, TICKS, {5: 0, 6: 1, 7: 2, 8: 3, 9: 4, 10: 5}, "leash", {}, seen)
	assert_eq(differences.size(), 0, "an evasion on a leash thinks the same bits natively: %s" % differences.slice(0, 4))
	for i: int in plan.size():
		assert_true(seen.has("evaded %d" % i), "twin %d evaded (%s)" % [i, str(seen.keys())])
	assert_true(seen.has("leashed 0"), "3 km out on a 2.5 km leash under FORM ON ME")
	assert_true(seen.has("leashed 2"), "and in a flight engaging at will")
	assert_true(seen.has("leashed 3"), "the lead out of sight: on the link")
	assert_true(seen.has("leashed 4"), "a short leash")
	assert_false(seen.has("leashed 1") or seen.has("leashed 5"), "without a leash the evasion is as it was")


func test_objectives_guards_temperaments_and_live_retunes_think_the_same() -> void:
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1709
	var rows := Rows.new(rng, 28, 10, 16, 3000.0)
	var twins: Array[Twin] = []
	for i: int in 8:
		var skill: float = [0.2, 0.45, 0.7, 0.95][i % 4]
		var aggression: float = [0.0, 0.25, 0.75, 1.0][i % 4]
		var t: Twin = _twin(rows, i, [&"raider", &"civilian", &"ally_starfury", &"instructor"][i % 4], 300 + i, rng, skill, aggression)
		_make_slot(brains, t, rows)
		match i % 4:
			0:
				t.pilot.context.objective_name = rows.names[(i + 7) % 28].to_lower()
			1:
				BehaviourGuard.attach(t.pilot, t.origin.plus_local(rows.positions[i] + Vector3(300.0, 0.0, 0.0)), "", Vector3.ZERO, 1200.0)
				brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"guard"))
			2:
				BehaviourGuard.attach(t.pilot, null, rows.names[(i + 3) % 28], Vector3(40.0, 0.0, 60.0), 900.0)
				brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"guard"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		twins.append(t)
	# At tick 40 the objective's name moves to another body and the guarded ship is renamed: both twins must follow the
	# names, as the GDScript matches them every tick.
	var swap: Callable = func() -> void:
		var a: int = (0 + 7) % 28
		var b: int = (a + 11) % 28
		var name_a: String = rows.names[a]
		rows.names[a] = rows.names[b]
		rows.names[b] = name_a
		rows.names[(2 + 3) % 28] = "ELSEWHERE"
	var differences: PackedStringArray = _run(brains, rows, twins, rng, TICKS / 2, {20: 1, 70: 5}, "objectives", {40: swap})
	# A live retune, as the console does it: both sides change together.
	for i: int in twins.size():
		var t: Twin = twins[i]
		var again := AiTemperament.new([0.95, 0.2][i % 2], [1.0, 0.5][i % 2])
		t.pilot.set_temperament(again)
		brains.set_temperament(t.slot, again.skill, again.aggression)
	differences.append_array(_run(brains, rows, twins, rng, TICKS / 2, {30: 0}, "retuned"))
	assert_eq(differences.size(), 0, "objectives, guards, temperaments and retunes think the same bits: %s" % differences.slice(0, 4))


func test_a_patrol_route_with_demos_flies_the_same() -> void:
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1710
	var rows := Rows.new(rng, 10, 0, 0, 900.0)
	var twins: Array[Twin] = []
	for i: int in 3:
		var t: Twin = _twin(rows, i, &"instructor", 400 + i, rng)
		_make_slot(brains, t, rows)
		var route := Route.new()
		route.name = "LESSON"
		route.cruise_mps = 60.0
		route.loop = i == 2
		route.yield_to_attack = i == 1
		route.pace = Route.PACE_PLAYER if i == 0 else Route.PACE_NONE
		route.pace_id = rows.ids[5] if i == 0 else 0
		for w: int in 4:
			route.add(t.origin.plus_local(rows.positions[i] + Vector3(200.0 * float(w + 1), 0.0, -100.0 * float(w))),
					Manoeuvres.NAMES[(w + i) % Manoeuvres.NAMES.size()] if w % 2 == 0 else &"", 1.0 if w == 1 else 0.0)
		BehaviourFollowPath.attach(t.pilot, route)
		brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"follow_path"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		twins.append(t)
	# The leaders fly their routes: rows 0 to 2 move as the twins' commands would roughly take them, so waypoints are reached.
	var differences := PackedStringArray()
	var scan: ContactScan = rows.scan()
	var broadcasts: ContactScan = rows.broadcast_scan()
	rows.load_into(brains)
	for tick: int in TICKS * 2:
		for i: int in twins.size():
			var t: Twin = twins[i]
			t.now_s += DT
			var p: Perception = _perceive(t, rows, scan, broadcasts)
			var a: Array = _think_gdscript(t, p)
			var b: Array = _think_native(brains, t, rows, _relations(rows.factions[t.row]))
			if _same_think(a, b):
				_worst_ulps = maxi(_worst_ulps, _think_ulps(a, b))
			else:
				differences.append("route: twin %d tick %d: %s | %s" % [i, tick, _differing(b, a), _differing(a, b)])
			# Fly toward the wish: the route's waypoints come within reach, so arrivals, demos and holds happen.
			if t.pilot.has_desired_velocity:
				rows.velocities[t.row] = rows.velocities[t.row].lerp(t.pilot.desired_velocity, 0.2)
			var to_nose: Vector3 = PilotSteering.face(rows.bases[t.row], rows.velocities[t.row], t.cap.rate_max_rad)
			rows.bases[t.row] = (rows.bases[t.row] * Basis.from_euler(Vector3(to_nose.x, -to_nose.y, 0.0) * 0.05)).orthonormalized()
		if differences.size() > 6:
			break
		rows.walk(rng, DT)
		scan = rows.scan()
		broadcasts = rows.broadcast_scan()
		rows.load_into(brains)
	var path := twins[2].pilot.behaviour(&"follow_path") as BehaviourFollowPath
	assert_gt(path.visited.size(), 0, "the looping route reached a waypoint in the run")
	assert_eq(differences.size(), 0, "the routes and demos fly the same bits natively: %s" % differences.slice(0, 4))


func test_a_duplicate_name_follows_the_first_listed_row_as_the_gdscript_does() -> void:
	# M4-T18: a row earlier in the row order (out of sensor range: a parked or far body) carries the same name as a live ship
	# in range. The GDScript matches the name among the contacts every tick, so the objective and the guarded ship are the
	# live one; the native brains must not stick to the first row with the name.
	var brains: Object = NativeLib.instantiate(BRAINS_CLASS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1711
	var rows := Rows.new(rng, 28, 6, 10, 2000.0)
	var live: int = 15
	var stale: int = 9
	rows.names[stale] = rows.names[live]
	rows.positions[stale] = Vector3(40000.0, 0.0, 0.0)
	rows.velocities[stale] = Vector3.ZERO
	var twins: Array[Twin] = []
	for i: int in 6:
		var t: Twin = _twin(rows, i, [&"raider", &"ally_starfury", &"civilian"][i % 3], 500 + i, rng)
		_make_slot(brains, t, rows)
		if i % 2 == 0:
			t.pilot.context.objective_name = rows.names[live].to_lower()
		else:
			BehaviourGuard.attach(t.pilot, null, rows.names[live], Vector3(30.0, 0.0, 50.0), 900.0)
			brains.add_behaviour(t.slot, AiPilot.TIE_ORDER.find(&"guard"))
		t.pilot.reset()
		brains.reset(t.slot)
		_push_context(brains, t)
		twins.append(t)
	var differences: PackedStringArray = _run(brains, rows, twins, rng, TICKS / 2, {25: 1}, "duplicate name")
	assert_eq(differences.size(), 0, "a duplicate name follows the listed row, bit for bit: %s" % differences.slice(0, 4))
