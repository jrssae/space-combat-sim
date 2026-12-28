extends GutTest
## What a welder's work brings a capital (`CapitalDamage.mend`), as GDScript sees it: the store, the ship's copies and the hull stay one
## number, a whole section says so and what is lost stays lost. The rule itself is tested in Rust (`damage_store/tests/mending.rs`).

const HULL: float = 10000.0


func _model() -> CapitalDamage:
	var entries: Dictionary = {}
	var layout: Array = [["bow", "structure", 0.4], ["stern", "structure", 0.4], ["bridge", "bridge", 0.1], ["reactor", "reactor", 0.1]]
	for i: int in layout.size():
		entries[layout[i][0]] = {"kind": layout[i][1], "hull_share": layout[i][2], "aabb_min": [-20.0, -20.0, 100.0 * i],
				"aabb_max": [20.0, 20.0, 100.0 * i + 100.0]}
	return CapitalDamage.from_entries(entries, {}, HULL)


func test_the_copy_the_store_and_the_hull_agree() -> void:
	var m: CapitalDamage = _model()
	var hull := HullHealth.new(HULL)
	hull.apply(m.hit_part("bow", 1000.0))
	hull.apply(m.hit_part("reactor", 600.0))
	watch_signals(m)
	for part: Array in [["bow", 0.1, 400.0], ["bow", 1.0, 600.0], ["reactor", 0.5, 250.0], ["reactor", 0.5, 50.0]]:
		assert_almost_eq(m.mend(part[0], part[1], hull), part[2] as float, 1e-6, str(part))
		var total: PackedFloat64Array = DamageStore.store.capital_state(m.ledger, -1, 0)
		assert_eq([total[0], DamageStore.store.hull_state(hull.id)[1]], [m.hull_hp, m.hull_hp])
		assert_eq(hull.hp, m.hull_hp)
	assert_almost_eq(hull.hp, HULL, 1e-6)
	assert_signal_emitted_with_parameters(m, "section_changed", ["reactor", CapitalSection.State.INTACT])
	assert_signal_emit_count(m, "section_changed", 2)
	assert_signal_emit_count(m, "drive_changed", 1, "the reactor's full power")
	assert_false(m.sections.values().any(func(s: CapitalSection) -> bool: return m.mendable(s.name)))


func test_a_lost_section_and_a_hulk_get_nothing() -> void:
	var m: CapitalDamage = _model()
	var hull := HullHealth.new(HULL)
	hull.apply(m.hit_part("bow", 4000.0))
	assert_false(m.mendable("bow"))
	assert_eq(m.mend("bow", 1.0, hull), 0.0)
	assert_eq(m.mend("nowhere", 1.0, hull), 0.0)
	assert_eq(m.sections["bow"].state, CapitalSection.State.DISABLED)
	hull.apply(m.hit_part("stern", 100.0))
	assert_true(m.mendable("stern"))
	assert_true(m.scuttle())
	assert_false(m.mendable("stern"))
	assert_eq(m.mend("stern", 1.0, hull), 0.0)


func test_a_one_piece_hull() -> void:
	var hull := HullHealth.new(100.0)
	hull.apply(60.0)
	assert_eq(hull.mend(20.0), 20.0)
	assert_eq(hull.mend(90.0), 40.0)
	assert_eq(hull.hp, 100.0)
	hull.apply(200.0)
	assert_eq(hull.mend(50.0), 0.0)
	assert_true(hull.destroyed)


func test_the_silhouette_clears_as_the_hull_does() -> void:
	var zones := DamageZones.new(DamageZones.Layout.X_FIGHTER)
	zones.record_zone(0, 20.0)
	zones.scale(0.25)
	assert_eq(zones.totals[0], 5.0)


func test_only_the_tender_carries_one() -> void:
	assert_true(WeldWork.tool_of(&"ea_construction_tender") is Vector3)
	for type: StringName in ShipCatalog.data().ids():
		if type != &"ea_construction_tender":
			assert_null(WeldWork.tool_of(type), str(type))
