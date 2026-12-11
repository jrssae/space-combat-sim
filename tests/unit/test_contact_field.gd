extends ContactFieldCase
## The contact scan's queries in native code (M4-T05b, architecture §17.5): `ContactScan` hands its arrays to the native
## `ScsContactField` and builds what callers get from the indices it returns. The native path must answer exactly as the
## GDScript one did (maintainer, 2026-11-02: bit-identical): the same contacts in the same order, the same `incoming_fire`
## and the same broadcasts. The GDScript loops went in M4-T42; their answers are recorded (M4-T37). Scans are filled by
## hand (no scene), so seeded worlds of any size are cheap.



func test_the_scan_takes_the_native_path_when_the_library_is_loaded() -> void:
	var scan := _scan(PackedVector3Array([Vector3.ZERO, Vector3(100, 0, 0)]), [Factions.RAIDERS, Factions.EARTH_ALLIANCE],
			PackedByteArray([1, 1]))
	assert_eq(scan.path(), &"native", "the native field answers (%s)" % NativeLib.version(ContactScan.NATIVE_CLASS))


func test_seeded_worlds_give_the_recorded_answers() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026_11_03
	var compared: int = 0
	var cut: int = 0
	var under_fire: int = 0
	var hearing: int = 0
	var mismatches := PackedStringArray()
	const NAMES: Array[String] = ["contacts_for", "nearest_for", "nearest_for with keeper", "incoming_fire", "broadcasts_for"]
	for world: int in WORLDS:
		var n: int = 1 if world == 0 else (MAX_BODIES if world == 1 else rng.randi_range(1, MAX_BODIES))
		var shape: int = world % 4
		var scan := _world(rng, n, shape)
		var heard := _broadcasters(rng, scan)
		assert_eq(scan.path(), &"native", "world %d: the native path" % world)
		for q: int in mini(QUERIES_PER_WORLD, n + 2):
			var at_index: int = rng.randi_range(0, mini(n, 30) - 1) if rng.randf() < 0.5 else rng.randi_range(0, n - 1)
			var own_id: int = 1000 + at_index
			var own_at: Vector3 = scan._positions[at_index]
			if q == n:
				own_id = -1  # a ship the scan does not know
			elif q == n + 1 or rng.randf() < 0.2:
				own_at += Vector3(rng.randf_range(-900.0, 900.0), rng.randf_range(-900.0, 900.0), rng.randf_range(-900.0, 900.0))
			var faction: StringName = FACTIONS[rng.randi_range(0, FACTIONS.size() - 1)] if rng.randf() < 0.3 \
					else scan._factions[at_index]
			var velocity := Vector3(rng.randf_range(-300.0, 300.0), rng.randf_range(-300.0, 300.0), rng.randf_range(-300.0, 300.0))
			if rng.randf() < 0.6:
				velocity *= 0.02  # slow enough that the aimed bolts still arrive
			var range_m: float = ContactScan.SENSOR_RANGE_M
			if rng.randf() < 0.15:
				range_m = [0.0, 700.0, 2500.0, 8000.0, 30000.0][rng.randi_range(0, 4)]
			var k: int = rng.randi_range(1, 20)
			var kept_ids := PackedInt64Array([5000 + rng.randi_range(0, n - 1), 0, -1, 5000 + n + 7])
			var kept_names := PackedStringArray(["ship %d" % rng.randi_range(0, n - 1)])
			var keeper := func() -> Array: return [kept_ids, kept_names]
			var label: String = "world %d (%d bodies, shape %d), query %d, k %d, range %.0f" % [world, n, shape, q, k, range_m]
			var answers: Array = [
				_both(scan, func(s: ContactScan) -> Variant: return s.contacts_for(own_id, own_at, faction, range_m)),
				_both(scan, func(s: ContactScan) -> Variant: return s.nearest_for(own_id, own_at, faction, k, Callable(), range_m)),
				_both(scan, func(s: ContactScan) -> Variant: return s.nearest_for(own_id, own_at, faction, k, keeper, range_m)),
				_both(scan, func(s: ContactScan) -> Variant: return s.incoming_fire(own_id, own_at, velocity, faction)),
				_both(heard, func(s: ContactScan) -> Variant: return s.broadcasts_for(own_id, own_at, faction)),
			]
			for a: int in answers.size():
				if answers[a][1] != answers[a][2]:
					mismatches.append("%s: %s %s against the recorded %s" % [label, NAMES[a], answers[a][1], answers[a][2]])
			compared += 1
			if (answers[1][0] as Array).size() < (answers[0][0] as Array).size():
				cut += 1
			if int(answers[3][0]) > 0:
				under_fire += 1
			if not (answers[4][0] as Array).is_empty():
				hearing += 1
	gut.p("%d queries compared over %d worlds: %d cut by nearest-k, %d under fire, %d hearing broadcasts" % [compared,
			WORLDS, cut, under_fire, hearing])
	assert_eq(mismatches.size(), 0, "every answer is the GDScript path's (recorded): %s" % ", ".join(mismatches.slice(0, 3)))
	assert_gt(cut, 50, "the nearest-k cut, the nearest hostile and the keeper were exercised")
	assert_gt(under_fire, 50, "incoming fire was counted")
	assert_gt(hearing, 50, "broadcasts were heard")


func test_incoming_fire_agrees_on_bolts_that_graze_the_15_m_line() -> void:
	# Bolts whose closest approach is within a few micrometres of the line: the 32-bit rounding of GDScript's maths
	# decides about one in ten of them, so only the same precision gives the same counts.
	var rng := RandomNumberGenerator.new()
	rng.seed = 15
	var differ: int = 0
	var counted: int = 0
	for trial: int in 400:
		var own_at := Vector3(rng.randf_range(-500.0, 500.0), rng.randf_range(-500.0, 500.0), rng.randf_range(-500.0, 500.0))
		var own_velocity := Vector3(rng.randf_range(-150.0, 150.0), rng.randf_range(-150.0, 150.0), rng.randf_range(-150.0, 150.0))
		var scan := _scan(PackedVector3Array([own_at]), [Factions.RAIDERS], PackedByteArray([1]))
		for b: int in 4:
			var along := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized()
			var side: Vector3 = along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized()
			var miss: float = ContactScan.INCOMING_MISS_M + rng.randf_range(-5.0e-6, 5.0e-6)
			scan._bolt_positions.append(own_at + side * miss - along * rng.randf_range(100.0, 700.0))
			scan._bolt_velocities.append(own_velocity + along * rng.randf_range(400.0, 600.0))
			scan._bolt_factions.append(Factions.EARTH_ALLIANCE)
			scan._bolt_shooters.append(0)
		var answer: Array = _both(scan, func(s: ContactScan) -> Variant: return s.incoming_fire(1000, own_at, own_velocity, Factions.RAIDERS))
		counted += int(answer[0])
		if answer[1] != answer[2]:
			differ += 1
	gut.p("400 ships, 1 600 grazing bolts: %d counted as incoming, %d ships with a count other than the recorded" % [counted, differ])
	assert_eq(differ, 0, "the GDScript path's count for every ship (recorded)")
	assert_between(counted, 200, 1400, "the bolts straddle the line")


func test_k_of_zero_or_less_cuts_nothing() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var scan := _world(rng, 60, 0)
	var own_at: Vector3 = scan._positions[4]
	var faction: StringName = scan._factions[4]
	for k: int in [0, -3]:
		var answer: Array[Contact] = scan.nearest_for(1004, own_at, faction, k)
		var every: Array[Contact] = scan.contacts_for(1004, own_at, faction)
		assert_gt(every.size(), 12, "a crowd that k 12 would cut")
		assert_true(_same(answer, every), "k %d: contacts_for's list" % k)
		var raw: PackedInt32Array = scan._native().nearest(1004, own_at, faction, k, ContactScan.SENSOR_RANGE_M)
		assert_eq(raw.size(), every.size(), "k %d: the field itself cuts nothing and adds no marker" % k)


func test_a_query_visits_only_the_cells_its_range_reaches() -> void:
	# Spread's shape: groups of 12, 20 km apart, so every body but its own group is out of range.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var n: int = SPREAD_GROUPS * GROUP_SIZE
	var positions := PackedVector3Array()
	var factions: Array[StringName] = []
	var ships := PackedByteArray()
	for i: int in n:
		positions.append(Vector3(float(i / GROUP_SIZE) * GROUP_SPACING_M, 0.0, 0.0)
				+ Vector3(rng.randf_range(-1000.0, 1000.0), rng.randf_range(-1000.0, 1000.0), rng.randf_range(-1000.0, 1000.0)))
		factions.append(Factions.RAIDERS if i % 2 == 0 else Factions.EARTH_ALLIANCE)
		ships.append(1)
	var scan := _scan(positions, factions, ships)
	var worst: int = 0
	for i: int in n:
		var nearest: Array = _both(scan, func(s: ContactScan) -> Variant: return s.nearest_for(1000 + i, positions[i], factions[i], 12))
		worst = maxi(worst, scan.native_visits())
		var contacts: Array = _both(scan, func(s: ContactScan) -> Variant: return s.contacts_for(1000 + i, positions[i], factions[i]))
		worst = maxi(worst, scan.native_visits())
		assert_eq(nearest[1], nearest[2], "body %d: nearest, as recorded" % i)
		assert_eq(contacts[1], contacts[2], "body %d: contacts, as recorded" % i)
	gut.p("worst bodies visited by one query: %d of %d" % [worst, n])
	assert_between(worst, GROUP_SIZE, 2 * GROUP_SIZE, "a query tests its own group, not the %d bodies of the whole world" % n)


func test_a_freed_body_is_noticed() -> void:
	var alive := Node.new()
	var doomed := Node.new()
	var scan := _scan(PackedVector3Array([Vector3.ZERO, Vector3(10, 0, 0)]), [Factions.RAIDERS, Factions.RAIDERS],
			PackedByteArray([1, 1]))
	scan._body_ids = PackedInt64Array([alive.get_instance_id(), doomed.get_instance_id()])
	assert_true(scan._bodies_alive(), "both exist")
	doomed.free()
	assert_false(scan._bodies_alive(), "one was freed")
	alive.free()


# If the grid's overflow guard regresses, this test hangs instead of failing: a shard stuck here is that regression.
func test_a_huge_finite_range_gives_the_recorded_answers_and_finishes_quickly() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var n: int = 120
	var scan := _world(rng, n, 0)
	var own_at: Vector3 = scan._positions[7]
	var faction: StringName = scan._factions[7]
	# Past 2^31 cells of 5 km on every axis the box's cell count no longer fits a 64-bit product.
	for range_m: float in [1.0e13, 1.0e14, 1.0e30, 1.0e300]:
		var started: int = Time.get_ticks_msec()
		var contacts: Array = _both(scan, func(s: ContactScan) -> Variant: return s.contacts_for(1007, own_at, faction, range_m))
		assert_eq(scan.native_visits(), n, "range %s: too big a box to enumerate, so every body is tested" % range_m)
		var nearest: Array = _both(scan, func(s: ContactScan) -> Variant: return s.nearest_for(1007, own_at, faction, 12, Callable(), range_m))
		assert_lt(Time.get_ticks_msec() - started, 2000, "range %s: finishes quickly" % range_m)
		assert_eq((contacts[0] as Array).size(), n - 1, "range %s: every other body is seen" % range_m)
		assert_eq(contacts[1], contacts[2], "range %s: contacts_for, as recorded" % range_m)
		assert_eq(nearest[1], nearest[2], "range %s: nearest_for, as recorded" % range_m)


func test_a_load_with_mismatched_array_lengths_is_rejected_and_the_field_answers_nothing() -> void:
	var control: Object = NativeLib.instantiate(ContactScan.NATIVE_CLASS)
	assert_eq(_load_raw(control, _load_args()), true, "a consistent load is taken")
	assert_eq(control.contacts(1000, Vector3.ZERO, 5000.0).size(), 2, "and answers")
	var cases: Dictionary = {
		"positions short": ["positions", PackedVector3Array([Vector3.ZERO, Vector3(10, 0, 0)])],
		"positions long": ["positions", PackedVector3Array([Vector3.ZERO, Vector3(10, 0, 0), Vector3(20, 0, 0), Vector3.ONE])],
		"factions short": ["factions", [Factions.RAIDERS] as Array[StringName]],
		"is_ship short": ["is_ship", PackedByteArray([1])],
		"reach wrong": ["reach", PackedFloat64Array([1.0, 2.0])],
		"body ids short": ["body_ids", PackedInt64Array([1000])],
		"bolt velocities short": ["bolt_velocities", PackedVector3Array()],
		"bolt factions long": ["bolt_factions", [Factions.RAIDERS, Factions.RAIDERS] as Array[StringName]],
		"bolt shooters long": ["bolt_shooters", PackedInt64Array([0, 0])],
	}
	for label: String in cases:
		var args: Dictionary = _load_args()
		args[cases[label][0]] = cases[label][1]
		var field: Object = NativeLib.instantiate(ContactScan.NATIVE_CLASS)
		_load_raw(field, _load_args())  # a scan the field already holds must be dropped too
		assert_eq(_load_raw(field, args), false, "%s: the load is rejected" % label)
		assert_engine_error("lengths", "%s: one error says why" % label)
		assert_eq(field.contacts(1000, Vector3.ZERO, 5000.0).size(), 0, "%s: no contacts" % label)
		assert_eq(field.nearest(1000, Vector3.ZERO, Factions.RAIDERS, 1, 5000.0).size(), 0, "%s: no nearest" % label)
		assert_eq(field.broadcasts(1000, Vector3.ZERO, 0.0).size(), 0, "%s: no broadcasts" % label)
		assert_eq(field.incoming(1000, Vector3.ZERO, Vector3.ZERO, Factions.RAIDERS), 0, "%s: no incoming fire" % label)
		assert_eq(field.factions().size(), 0, "%s: no factions" % label)
		assert_true(field.bodies_alive(), "%s: nothing to be freed" % label)


func test_a_scan_the_field_rejects_answers_nothing() -> void:
	# M4-T42: no GDScript loops answer a refused scan any more; the field says why and the scan sees nothing.
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var scan := _world(rng, 50, 0)
	scan._is_ship.append(1)  # one flag too many: the field refuses it
	var own_at: Vector3 = scan._positions[3]
	var faction: StringName = scan._factions[3]
	var found: Array[Contact] = scan.nearest_for(1003, own_at, faction, 12)
	assert_engine_error("lengths", "the field says why it refused")
	assert_eq(scan.path(), &"none", "nothing answers the scan")
	assert_eq(scan.native_visits(), -1, "and it has no native work count")
	assert_eq(found.size(), 0, "nearest_for gives nothing")
	found.append(Contact.new())  # a list the caller owns
	assert_eq(scan.contacts_for(1003, own_at, faction).size(), 0, "contacts_for gives nothing")
	assert_eq(scan.statics_for(1003, own_at, faction, 4).size(), 0, "statics_for gives nothing")
	assert_eq(scan.broadcasts_for(1003, own_at, faction).size(), 0, "broadcasts_for gives nothing")
	assert_eq(scan.incoming_fire(1003, own_at, Vector3.ZERO, faction), 0, "incoming_fire counts nothing")
	assert_eq(scan.path(), &"none", "the refusal sticks for this scan")
	assert_true(scan._bodies_alive() == false, "the freed-body check runs without the field (these ids are not nodes)")


func test_a_negative_range_acts_as_its_magnitude() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 53
	var scan := _world(rng, 80, 0)
	var own_at: Vector3 = scan._positions[4]
	var faction: StringName = scan._factions[4]
	for magnitude: float in [2500.0, 5000.0, 9000.0]:
		var contacts: Array = _both(scan, func(s: ContactScan) -> Variant: return s.contacts_for(1004, own_at, faction, -magnitude))
		var nearest: Array = _both(scan, func(s: ContactScan) -> Variant: return s.nearest_for(1004, own_at, faction, 12, Callable(), -magnitude))
		assert_gt((contacts[0] as Array).size(), 0, "range -%s: something is in range" % magnitude)
		assert_eq(contacts[1], contacts[2], "range -%s: contacts_for, as recorded" % magnitude)
		assert_eq(nearest[1], nearest[2], "range -%s: nearest_for, as recorded" % magnitude)
		assert_true(_same(contacts[0], scan.contacts_for(1004, own_at, faction, magnitude)), "range -%s: as +%s" % [magnitude, magnitude])


func test_more_than_256_factions_are_told_apart() -> void:
	# Bodies f0 to f299 along a line; only f0 and f290 are hostile. A faction index kept in a byte would read f290 as f34.
	var count: int = 300
	var ids: Array = []
	for i: int in count:
		ids.append({"id": "f%d" % i, "name": "F%d" % i})
	var table_dict: Dictionary = {"factions": ids,
			"relations": [{"a": "f0", "b": "f290", "relation": "hostile"}], "default": "neutral"}
	var parsed: Dictionary = FactionTable.from_dict(table_dict)
	assert_true(parsed["ok"], "the 300 faction table is valid: %s" % parsed["error"])
	Factions.use_table(parsed["table"])
	var positions := PackedVector3Array()
	var factions: Array[StringName] = []
	var ships := PackedByteArray()
	for i: int in count:
		positions.append(Vector3(float(i) * 10.0, 0.0, 0.0))
		factions.append(StringName("f%d" % i))
		ships.append(1)
	var scan := _scan(positions, factions, ships)
	scan._bolt_positions.append(Vector3(0.0, 0.0, 100.0))
	scan._bolt_velocities.append(Vector3(0.0, 0.0, -300.0))
	scan._bolt_factions.append(&"f290")
	scan._bolt_shooters.append(0)
	var nearest: Array = _both(scan, func(s: ContactScan) -> Variant: return s.nearest_for(1000, Vector3.ZERO, &"f0", 3))
	var fire: Array = _both(scan, func(s: ContactScan) -> Variant: return s.incoming_fire(1000, Vector3.ZERO, Vector3.ZERO, &"f0"))
	assert_eq(fire[2], "1", "GDScript (recorded): the f290 bolt is hostile to f0")
	assert_eq(fire[0], 1, "native: the same")
	assert_eq(nearest[1], nearest[2], "nearest_for: the recorded contacts")
	assert_true(_ids(nearest[0]).has(5290), "the cut keeps the nearest hostile ship, body 290")
	assert_eq(scan._native().factions().size(), count, "the field lists every faction")


func test_a_hostility_row_too_short_for_a_faction_counts_it_as_not_hostile() -> void:
	var args: Dictionary = _load_args()
	args["positions"] = PackedVector3Array([Vector3.ZERO, Vector3(10, 0, 0), Vector3(20, 0, 0), Vector3(30, 0, 0)])
	args["body_ids"] = PackedInt64Array([1000, 1001, 1002, 1003])
	args["is_ship"] = PackedByteArray([1, 1, 1, 1])
	var factions: Array[StringName] = [&"a", &"b", &"c", &"b"]
	args["factions"] = factions
	var bolt_factions: Array[StringName] = [&"c"]
	args["bolt_factions"] = bolt_factions
	var field: Object = NativeLib.instantiate(ContactScan.NATIVE_CLASS)
	_load_raw(field, args)
	assert_eq(field.factions(), factions.slice(0, 3) as Array[StringName], "a, b, c in first-seen order")
	field.set_hostile_row(&"a", PackedByteArray([0, 0]))  # nothing for c at index 2
	assert_eq(field.incoming(1000, Vector3.ZERO, Vector3.ZERO, &"a"), 0, "the bolt of c is not hostile")
	assert_eq(field.nearest(1000, Vector3.ZERO, &"a", 1, 5000.0), PackedInt32Array([1, -1]), "no hostile ship is added")
	field.set_hostile_row(&"a", PackedByteArray([0, 0, 1]))
	assert_eq(field.incoming(1000, Vector3.ZERO, Vector3.ZERO, &"a"), 1, "with c in the row the bolt counts")
	assert_eq(field.nearest(1000, Vector3.ZERO, &"a", 1, 5000.0), PackedInt32Array([1, 2, -1]), "and c's ship joins the cut")


# Adds `count` static rows (rocks, every fourth a mine) to a hand-built scan, scattered over the bodies' space, with radii of
