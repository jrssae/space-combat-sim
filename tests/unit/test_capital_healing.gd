extends GutTest
## Healing as GDScript sees it (D12.11, Q297): each step's writes and events reach the ship's copies, the ledger's total and the
## `HullHealth` stay one number, a whole section and a reactor back to full power say so, a hull with no rule hears nothing, and
## the data names the hulls that heal. Reports what a tick costs with 100 wounded ships. The rule itself is tested in Rust
## (`damage_store/tests/healing.rs`).

const HULL: float = 10000.0
const RATE: float = 0.001
const QUIET_S: float = 10.0
const LIMIT: float = 0.2
const STEP_S: float = CapitalRecovery.STEP_S

var _changes: Array = []
var _drive: Array[int] = [0]


# A bow and a stern of plain hull, a bridge and a reactor.
func _model() -> CapitalDamage:
	var entries: Dictionary = {}
	var layout: Array = [["bow", "structure", 0.4], ["stern", "structure", 0.4], ["bridge", "bridge", 0.1], ["reactor", "reactor", 0.1]]
	for i: int in layout.size():
		entries[layout[i][0]] = {"kind": layout[i][1], "hull_share": layout[i][2], "aabb_min": [-20.0, -20.0, 100.0 * i],
				"aabb_max": [20.0, 20.0, 100.0 * i + 100.0]}
	var m: CapitalDamage = CapitalDamage.from_entries(entries, {}, HULL)
	_changes = []
	_drive = [0]
	m.section_changed.connect(func(s: String, state: int) -> void: _changes.append([s, state]))
	m.drive_changed.connect(func() -> void: _drive[0] += 1)
	return m


func _heals(m: CapitalDamage, hull: HullHealth, turn: int = 1) -> void:
	DamageStore.store.capital_set_healing(m.ledger, hull.id, RATE, QUIET_S, LIMIT, STEP_S * turn / CapitalRecovery.TURNS)
	m.heal_limit = LIMIT * HULL


func _hurt(m: CapitalDamage, hull: HullHealth, section: String, damage: float) -> void:
	hull.apply(m.hit_part(section, damage))


# `seconds` of healing, each step's answer handed on as `CapitalRecovery.heal` does; how many steps healed `m`.
func _run(m: CapitalDamage, seconds: float, each: Callable = Callable()) -> int:
	var healed: int = 0
	for i: int in roundi(seconds / STEP_S):
		var out: Array = DamageStore.store.capital_heal_step(STEP_S)
		if not out.is_empty():
			DamageStore.take_writes(out[0])
			DamageStore.apply(out[1])
			healed += 1 if (out[2] as PackedInt64Array).has(m.ledger) else 0
		if each.is_valid():
			each.call()
	return healed


func test_the_copy_the_store_and_the_hull_agree_at_every_step() -> void:
	var m: CapitalDamage = _model()
	var hull := HullHealth.new(HULL)
	_heals(m, hull)
	_hurt(m, hull, "bow", 700.0)
	_hurt(m, hull, "bridge", 333.0)
	_hurt(m, hull, "reactor", 600.0)
	assert_eq(_drive[0], 1, "half its power")
	_changes.clear()
	assert_almost_eq(m.healable(), 700.0 + 0.5 * 933.0, 1e-6, "all it has lost, as the hull counts it")
	var agree: Array[bool] = [true]
	_run(m, 200.0, func() -> void:
		var total: PackedFloat64Array = DamageStore.store.capital_state(m.ledger, -1, 0)
		var held: PackedFloat64Array = DamageStore.store.hull_state(hull.id)
		agree[0] = agree[0] and total[0] == m.hull_hp and held[1] == hull.hp and hull.hp == m.hull_hp
		for s: CapitalSection in m.sections.values():
			var raw: PackedFloat64Array = DamageStore.store.capital_state(m.ledger, DamageStore.PART_SECTION, s.slot)
			agree[0] = agree[0] and raw[0] == s.hp and int(raw[1]) == s.state)
	assert_true(agree[0], "one number everywhere")
	assert_almost_eq(hull.hp, HULL, 1e-6)
	assert_almost_eq(m.healed, 1633.0, 1e-6)
	assert_eq(_changes.size(), 3)
	for change: Array in _changes:
		assert_eq(change[1], CapitalSection.State.INTACT, "%s is whole again" % change[0])
	assert_eq(_drive[0], 2, "and its full power is back")
	assert_eq(m.power(), 1.0)
	assert_eq(m.healable(), 0.0, "nothing left to heal")


func test_what_it_can_still_heal_stops_at_its_limit_and_at_what_is_lost() -> void:
	var m: CapitalDamage = _model()
	var hull := HullHealth.new(HULL)
	_heals(m, hull)
	_hurt(m, hull, "bow", 3500.0)
	assert_eq(m.healable(), 2000.0, "a fifth of its hull")
	_run(m, 60.0)
	assert_almost_eq(m.healable(), 2000.0 - m.healed, 1e-6)
	assert_gt(m.sections["bow"].healing_until, SimClock.now(), "the section shows as healing")
	_hurt(m, hull, "bow", 1000.0)
	assert_eq(m.healable(), 0.0, "the bow is lost")
	assert_eq(m.sections["bow"].healing_until, 0.0, "and no longer shows as healing")
	_run(m, 60.0)
	assert_eq(m.sections["bow"].hp, 0.0)
	assert_true(m.sections["bow"].lost())
	m.restore()
	assert_eq(m.healed, 0.0, "a repair starts it afresh")


# Every point of the limit in the bridge or the reactor gives the hull half a point.
func test_what_it_can_still_heal_is_never_more_than_what_comes_back() -> void:
	for case: Array in [[{"bridge": 600.0}, 1700.0, 150.0], [{"bridge": 600.0, "bow": 3000.0}, 1700.0, 150.0],
			[{"bridge": 200.0, "bow": 3000.0}, 1700.0, 200.0], [{"bridge": 600.0, "reactor": 700.0, "bow": 900.0}, 0.0, 1350.0],
			[{"bridge": 600.0, "bow": 100.0}, 0.0, 400.0]]:
		var m: CapitalDamage = _model()
		var hull := HullHealth.new(HULL)
		_heals(m, hull)
		if float(case[1]) > 0.0:  # so much of its limit is spent
			_hurt(m, hull, "stern", case[1])
			_run(m, 200.0)
			assert_almost_eq(m.healed, float(case[1]), 1e-6)
		for section: String in case[0]:
			_hurt(m, hull, section, case[0][section])
		var promised: float = m.healable()
		assert_almost_eq(promised, float(case[2]), 1e-6, str(case))
		var before: float = hull.hp
		_run(m, 400.0)
		assert_gte(hull.hp - before, promised - 1e-6, "%s: at least that comes back" % [case])
		assert_almost_eq(m.healable(), 0.0, 1e-6)


func test_a_hull_with_no_rule_hears_nothing() -> void:
	var m: CapitalDamage = _model()
	var hull := HullHealth.new(HULL)
	_hurt(m, hull, "bow", 700.0)
	_changes.clear()
	assert_eq(_run(m, 60.0), 0)
	assert_eq(m.sections["bow"].hp, 3300.0)
	assert_eq(hull.hp, HULL - 700.0)
	assert_eq(m.healable(), 0.0)
	assert_true(DamageStore.store.capital_healing_state(m.ledger).is_empty())
	assert_true(_changes.is_empty())


func test_the_data_names_every_organic_hull_and_the_semi_organic_ones_at_half_the_rate() -> void:
	for id: String in ["shadow_battlecrab", "shadow_scout", "vorlon_destroyer", "vorlon_heavy_cruiser"]:
		assert_eq(CapitalData.healing_rule(StringName(id)), {"rate": RATE, "quiet_s": QUIET_S, "limit_share": LIMIT}, id)
	for id: String in ["isa_whitestar", "isa_victory"]:
		assert_eq(CapitalData.healing_rule(StringName(id))["rate"], 0.5 * RATE, id)
	for id: String in ["ea_omega", "minbari_sharlin", "drakh_carrier", "shadow_fighter", "vorlon_fighter"]:
		assert_eq(CapitalData.healing_rule(StringName(id)), {}, "%s does not heal" % id)
	for id: String in CapitalData.table("healing")["hulls"]:
		assert_false(CapitalData.hull_class(id) in ["", "fighter", "small_craft"], "%s is a hull with sections" % id)
	assert_eq(CapitalData.shock_s(&"shadows"), 8.0)
	assert_eq(CapitalData.shock_s(&"vorlons"), 0.0)


func test_every_capital_the_ancients_get_has_its_rule() -> void:
	for id: StringName in ShipCatalog.data().ids_where("role", "capital"):
		var heals: bool = ShipCatalog.entry_text(id, "faction") in ["shadows", "vorlons"]
		if heals or ShipCatalog.entry_text(id, "faction") == "drakh":
			assert_eq(not CapitalData.healing_rule(id).is_empty(), heals, "%s (capitals.json, healing.hulls)" % id)
	assert_true(CapitalData.healing_rule(&"ea_omega").is_empty())


func test_a_hundred_wounded_ships_heal_a_few_a_tick() -> void:
	var fleet: Array[CapitalDamage] = []
	var hulls: Array[HullHealth] = []
	for k: int in 100:
		fleet.append(_model())
		hulls.append(HullHealth.new(HULL))
		_heals(fleet[k], hulls[k], k % CapitalRecovery.TURNS + 1)
		for section: String in ["bow", "stern", "bridge", "reactor"]:
			_hurt(fleet[k], hulls[k], section, 400.0)
	var under_fire: Array = _ticks(60)  # no wound is quiet yet
	_ticks(600)
	var healing: Array = _ticks(600)
	gut.p("100 capitals that heal: a tick %d us (worst %d) while none is quiet; %d us (worst %d) with 4 wounds closing on each" % [
			under_fire[0], under_fire[1], healing[0], healing[1]])
	assert_eq(under_fire[2], 0)
	assert_eq(healing[2], 4, "at most four of the hundred heal on one tick")
	for m: CapitalDamage in fleet:
		assert_between(m.healed, 20.0 * STEP_S * RATE * HULL - 1e-6, 22.0 * STEP_S * RATE * HULL + 1e-6, "all of them healed")


# `count` ticks of healing: the median and the worst cost, us, and the most ships that healed on one.
func _ticks(count: int) -> Array:
	var cost: Array[int] = []
	var most: int = 0
	for i: int in count:
		var started: int = Time.get_ticks_usec()
		var out: Array = DamageStore.store.capital_heal_tick(1.0 / 60.0, STEP_S)
		if not out.is_empty():
			DamageStore.take_writes(out[0])
			DamageStore.apply(out[1])
			most = maxi(most, (out[2] as PackedInt64Array).size())
		cost.append(Time.get_ticks_usec() - started)
	cost.sort()
	return [cost[count / 2], cost[-1], most]
