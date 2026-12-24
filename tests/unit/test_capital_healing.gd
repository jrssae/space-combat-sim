extends GutTest
## Healing as GDScript sees it (D12.11, Q297, Q307, Q313): each step's writes and events reach the ship's copies, the ledger's total and the
## `HullHealth` stay one number, a whole section and a reactor back to full power say so, a hull with no rule hears nothing, and
## the data names the hulls that heal. Reports what a tick costs with 100 wounded ships. The rule itself is tested in Rust
## (`damage_store/tests/healing.rs`).

const HULL: float = 10000.0
const RATE: float = 0.001
const QUIET_S: float = 10.0
const LIMIT: float = 0.3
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
	assert_eq(m.healable(), 3000.0, "three tenths of its hull")
	_run(m, 60.0)
	assert_gt(m.healed, 400.0)
	assert_almost_eq(m.healable(), 3000.0 - m.healed, 1e-6)
	assert_gt(m.sections["bow"].healing_until, SimClock.now(), "the section shows as healing")
	_hurt(m, hull, "bow", 1000.0)
	assert_eq(m.healable(), 0.0, "the bow is lost")
	assert_eq(m.sections["bow"].healing_until, 0.0, "and no longer shows as healing")
	_run(m, 60.0)
	assert_eq(m.sections["bow"].hp, 0.0)
	assert_true(m.sections["bow"].lost())
	m.restore()
	assert_eq(m.healed, 0.0, "a repair starts it afresh")


# The rule by the maintainer's own numbers: the sections as big as the hull, so the limit alone counts.
func test_it_heals_to_three_tenths_above_the_lowest_it_has_ever_been() -> void:
	var m: CapitalDamage = CapitalDamage.from_entries({"bow": {"kind": "structure", "hull_share": 3.0, "aabb_min": [-20.0, -20.0, 0.0],
			"aabb_max": [20.0, 20.0, 400.0]}}, {}, HULL)
	var hull := HullHealth.new(HULL)
	_heals(m, hull)
	for case: Array in [[0.4, 0.7], [0.5, 0.7], [0.2, 0.5]]:
		_hurt(m, hull, "bow", m.hull_hp - float(case[0]) * HULL)
		assert_almost_eq(m.healable(), (float(case[1]) - float(case[0])) * HULL, 1e-6, str(case))
		_run(m, 600.0)
		assert_almost_eq(hull.fraction(), float(case[1]), 1e-9, "down to %s, back to %s" % case)
	m.restore()
	hull.restore()
	_hurt(m, hull, "bow", 0.3 * HULL)
	_run(m, 600.0)
	assert_almost_eq(hull.fraction(), 1.0, 1e-9, "repaired, it starts afresh")


# A fighter has one hull and no sections.
func test_a_fighters_hull_heals_by_the_same_rule() -> void:
	var hull := HullHealth.new(400.0)
	var other := HullHealth.new(400.0)
	DamageStore.store.hull_set_healing(hull.id, RATE, QUIET_S, LIMIT, STEP_S)
	hull.apply(300.0)
	other.apply(300.0)
	assert_eq([hull.healable(), other.healable()], [120.0, 0.0])
	var out: Array = []
	for i: int in 21:
		assert_true(out.is_empty(), "quiet for ten seconds first")
		out = DamageStore.store.capital_heal_step(STEP_S)
	assert_eq(out[3], PackedInt64Array([hull.id]))
	DamageStore.take_writes(out[0])
	assert_almost_eq(hull.hp, 100.2, 1e-9, "the copy follows")
	for i: int in 1000:
		out = DamageStore.store.capital_heal_step(STEP_S)
		if not out.is_empty():
			DamageStore.take_writes(out[0])
	assert_almost_eq(hull.hp, 220.0, 1e-9)
	assert_eq(other.hp, 100.0)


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
	for id: String in ["shadow_battlecrab", "shadow_battlecrab_1500", "shadow_battlecrab_2000", "shadow_scout", "vorlon_destroyer", "vorlon_heavy_cruiser", "shadow_fighter", "vorlon_fighter"]:
		assert_eq(CapitalData.healing_rule(StringName(id)), {"rate": RATE, "quiet_s": QUIET_S, "limit_share": LIMIT}, id)
	for id: String in ["isa_whitestar", "isa_victory", "drakh_carrier", "drakh_raider"]:
		assert_eq(CapitalData.healing_rule(StringName(id))["rate"], 0.5 * RATE, id)
	for id: String in ["ea_omega", "minbari_sharlin", "minbari_nial", "starfury_aurora", "raider_strike_carrier"]:
		assert_eq(CapitalData.healing_rule(StringName(id)), {}, "%s does not heal" % id)
	for id: String in CapitalData.table("healing")["hulls"]:
		assert_ne(CapitalData.hull_class(id), "", "%s is a hull of the loadouts" % id)
	assert_eq(CapitalData.shock_s(&"shadows"), 8.0)
	assert_eq(CapitalData.shock_s(&"vorlons"), 0.0)


func test_every_ship_of_the_ancients_and_the_drakh_has_its_rule() -> void:
	for role: String in ["capital", "fighter"]:
		for id: StringName in ShipCatalog.data().ids_where("role", role):
			if ShipCatalog.entry_text(id, "faction") in ["shadows", "vorlons", "drakh"]:
				assert_false(CapitalData.healing_rule(id).is_empty(), "%s (capitals.json, healing.hulls)" % id)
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
