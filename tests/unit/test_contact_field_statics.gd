extends ContactFieldCase
## The contact scan's statics in native code: rocks and mines stay out of the contacts, the nearest k come beside them, a query
## visits only the cells its range reaches, a mine counts only for its own side, and a malformed kinds array is refused.

func test_statics_stay_out_of_the_contacts_and_the_nearest_k_static_come_beside_them() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026_11_09
	var compared: int = 0
	var with_statics: int = 0
	for world: int in 12:
		var n: int = [1, 300, 40, 120][world % 4] if world < 4 else rng.randi_range(1, MAX_BODIES)
		var scan := _world(rng, n, world % 4)
		_add_statics(rng, scan, 1000)
		for q: int in 30:
			var at_index: int = rng.randi_range(0, n - 1)
			var own_id: int = 1000 + at_index
			var own_at: Vector3 = scan._positions[at_index]
			var faction: StringName = scan._factions[at_index]
			var k: int = rng.randi_range(1, 20)
			var k_static: int = [0, 1, 4, 4, 8][rng.randi_range(0, 4)]
			var range_m: float = ContactScan.SENSOR_RANGE_M if rng.randf() < 0.8 else rng.randf_range(300.0, 9000.0)
			var label: String = "world %d (%d bodies), query %d, k %d, k_static %d" % [world, n, q, k, k_static]
			var answers: Array = [
				_both(scan, func(s: ContactScan) -> Variant: return s.contacts_for(own_id, own_at, faction, range_m)),
				_both(scan, func(s: ContactScan) -> Variant: return s.nearest_for(own_id, own_at, faction, k, Callable(), range_m)),
				_both(scan, func(s: ContactScan) -> Variant: return s.statics_for(own_id, own_at, faction, k_static, range_m)),
			]
			var statics_as_contacts: int = 0
			for list: int in 2:
				for c: Contact in answers[list][0] as Array[Contact]:
					if c.id >= 200000:
						statics_as_contacts += 1
			assert_eq(statics_as_contacts, 0, "%s: no static is ever a contact" % label)
			assert_eq(answers[0][1], answers[0][2], "%s: contacts_for, as recorded" % label)
			assert_eq(answers[1][1], answers[1][2], "%s: nearest_for, as recorded" % label)
			assert_eq(answers[2][1], answers[2][2], "%s: statics_for, as recorded" % label)
			assert_eq(_ids(answers[2][0]), _expected_statics(scan, own_id, own_at, k_static, range_m, faction),
					"%s: the nearest k_static by surface distance, in scan order" % label)
			compared += 1
			if not (answers[2][0] as Array).is_empty():
				with_statics += 1
	gut.p("%d queries compared with 1 000 statics a world, %d of them near statics" % [compared, with_statics])
	assert_gt(with_statics, 100, "statics were found")


func test_a_query_for_statics_visits_only_the_cells_its_range_reaches() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	# Spread's shape with a field of 1 000 rocks around every group: a query tests its own neighbourhood, not 1 120 rows.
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
	_add_statics(rng, scan, 1000)
	var worst: int = 0
	for i: int in n:
		var near: Array = _both(scan, func(s: ContactScan) -> Variant: return s.statics_for(1000 + i, positions[i], factions[i], 4))
		worst = maxi(worst, scan.native_visits())
		assert_eq(near[1], near[2], "body %d: statics, as recorded" % i)
	gut.p("worst rows visited by one statics query: %d of %d" % [worst, n + 1000])
	assert_between(worst, 1, 400, "a query tests the rows near it, not the whole world")


func test_four_factions_every_pair_hostile_give_the_recorded_hostile_lists() -> void:
	var sides: Array[StringName] = [Factions.EARTH_ALLIANCE, Factions.RAIDERS, &"bench_a", &"bench_b"]
	var table_ids: Array = []
	for side: StringName in sides:
		table_ids.append({"id": String(side), "name": String(side).capitalize()})
	var parsed: Dictionary = FactionTable.from_dict({"factions": table_ids, "relations": [], "default": "hostile"})
	assert_true(parsed["ok"], "the four-side table is valid: %s" % parsed["error"])
	Factions.use_table(parsed["table"])
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var hostile_seen: int = 0
	for world: int in 8:
		var n: int = rng.randi_range(30, 300)
		var scan := _world(rng, n, world % 4)
		for i: int in n:
			scan._factions[i] = sides[rng.randi_range(0, 3)]
		for b: int in scan._bolt_factions.size():
			scan._bolt_factions[b] = sides[rng.randi_range(0, 3)]
		for q: int in 30:
			var at_index: int = rng.randi_range(0, n - 1)
			var faction: StringName = scan._factions[at_index]
			var nearest: Array = _both(scan, func(s: ContactScan) -> Variant:
				return s.nearest_for(1000 + at_index, s._positions[at_index], faction, 6))
			var fire: Array = _both(scan, func(s: ContactScan) -> Variant:
				return s.incoming_fire(1000 + at_index, s._positions[at_index], Vector3.ZERO, faction))
			assert_eq(nearest[1], nearest[2], "world %d query %d: nearest_for, as recorded" % [world, q])
			assert_eq(fire[1], fire[2], "world %d query %d: incoming_fire, as recorded" % [world, q])
			for c: Contact in nearest[0] as Array[Contact]:
				if c.relation == Factions.Relation.HOSTILE:
					hostile_seen += 1
	assert_gt(hostile_seen, 500, "every other side is hostile")


func test_a_kinds_array_of_the_wrong_length_is_rejected_and_the_scan_answers_nothing() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 61
	var scan := _world(rng, 40, 0)
	_add_statics(rng, scan, 50)
	scan._kinds.append(BodyKind.STATIC)  # one kind too many
	var own_at: Vector3 = scan._positions[2]
	var found: Array[Contact] = scan.statics_for(1002, own_at, scan._factions[2], 4)
	assert_engine_error("lengths", "the field says why it refused")
	assert_eq(scan.path(), &"none", "nothing answers the scan")
	assert_eq(found.size(), 0, "statics_for gives nothing")


func test_a_side_sees_its_own_mines_and_never_an_enemys() -> void:
	# Q27 (maintainer, 2026-11-03): a side knows its own mines (and its friends') and steers clear of them; enemy mines are
	# hidden from it until they go off. Rocks are obstacles for every side. Four sides, two of them friends, every other
	# pair hostile; mines of every side and rocks round every ship; the recorded reference's statics.
	var sides: Array[StringName] = [Factions.EARTH_ALLIANCE, Factions.RAIDERS, &"bench_a", &"bench_b"]
	var table_ids: Array = []
	for side: StringName in sides:
		table_ids.append({"id": String(side), "name": String(side).capitalize()})
	var parsed: Dictionary = FactionTable.from_dict({"factions": table_ids,
			"relations": [{"a": "earth_alliance", "b": "bench_a", "relation": "friendly"}], "default": "hostile"})
	assert_true(parsed["ok"], "the four-side table is valid: %s" % parsed["error"])
	Factions.use_table(parsed["table"])
	assert_eq(Factions.relation(Factions.EARTH_ALLIANCE, &"bench_a"), Factions.Relation.FRIENDLY, "two sides are friends")
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026_11_27
	var own_mines: int = 0
	var friend_mines: int = 0
	var rocks: int = 0
	for world: int in 6:
		var n: int = rng.randi_range(20, 120)
		var scan := _world(rng, n, world % 4)
		for i: int in n:
			scan._factions[i] = sides[rng.randi_range(0, 3)]
		_add_statics(rng, scan, 600)
		for s: int in range(n, scan._body_ids.size()):
			if scan._kinds[s] == BodyKind.MINE:
				scan._factions[s] = sides[rng.randi_range(0, 3)]
		for q: int in 40:
			var at_index: int = rng.randi_range(0, n - 1)
			var faction: StringName = scan._factions[at_index]
			var own_at: Vector3 = scan._positions[at_index]
			var statics: Array = _both(scan, func(s: ContactScan) -> Variant: return s.statics_for(1000 + at_index, own_at, faction, 8))
			var label: String = "world %d query %d (%s)" % [world, q, faction]
			assert_eq(statics[1], statics[2], "%s: the GDScript path's statics (recorded)" % label)
			assert_eq(_ids(statics[0]), _expected_statics(scan, 1000 + at_index, own_at, 8, ContactScan.SENSOR_RANGE_M, faction),
					"%s: the reference's" % label)
			for c: Contact in statics[0] as Array[Contact]:
				if c.kind == BodyKind.STATIC:
					rocks += 1
					continue
				assert_ne(c.relation, Factions.Relation.HOSTILE, "%s: never an enemy mine" % label)
				if c.faction == faction:
					own_mines += 1
				else:
					friend_mines += 1
	gut.p("statics handed out: %d own mines, %d friends' mines, %d rocks" % [own_mines, friend_mines, rocks])
	assert_gt(own_mines, 20, "a side's own mines are among its statics")
	assert_gt(friend_mines, 0, "and its friends'")
	assert_gt(rocks, 100, "rocks for everyone")
