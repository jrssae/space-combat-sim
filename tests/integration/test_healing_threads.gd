extends GutTest
## Healing and shock with threads (D12.11, architecture §17.13): four test cruisers, one of them a far row, two of them Shadow
## ships that lose a section, take the same hits beside the seeded battle (`SeededBattle`) and heal, drift, and think alike tick
## for tick with one thread and six, and with the AI step on its worker thread or delayed. Each heals on its own beat, given by
## the order they joined in, never by the ledger's number. Reports the recovery's cost.

const TICKS: int = 600
const TYPE: StringName = &"capital_test_cruiser"
const QUICK: Dictionary = {"rate": 0.002, "quiet_s": 1.0, "limit_share": 0.2}
## The ticks a cruiser is hit on: [tick, cruiser, section, damage].
const HITS: Array = [[20, 0, "bow", 900.0], [20, 1, "bow", 900.0], [40, 2, "bridge", 300.0], [60, 1, "engine_l", 1e4],
		[60, 3, "engine_l", 1e4], [150, 0, "spine", 500.0], [200, 3, "bow", 700.0]]

var _threads_backup: Variant = null
var _step_backup: Variant = null


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")
	_step_backup = Settings.get_value(&"sim_step")


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)
	Settings.set_value(&"sim_step", _step_backup)


func test_they_heal_and_drift_the_same_whatever_the_threads() -> void:
	var one: Dictionary = await _battle(1, &"threaded")
	assert_gt(float(one["healed"]), 500.0, "they healed (%.0f points)" % float(one["healed"]))
	assert_eq(int(one["shocks"]), 2, "the two Shadow ships were in shock")
	assert_true(bool(one["far"]), "one of them a far row")
	assert_eq(int(one["together"]), 1, "never two of them on one tick")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var got: Dictionary = await _battle(other[0], other[1])
		var first: int = -1
		for t: int in TICKS:
			if one["digests"][t] != got["digests"][t]:
				first = t
				break
		assert_eq(first, -1, "%d threads, %s: every tick alike (first difference at %d)" % [other[0], other[1], first])


func _battle(threads: int, step: StringName) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	var fight: Dictionary = await SeededBattle.start(self)
	var world: WorldFrame = fight["world"]
	var sim: SimCore = fight["sim"]
	var centre: Vector3 = (fight["ships"] as Array[Combatant])[0].ship.global_position
	var caps: Array[CapitalShip] = []
	var others: Array[CapitalDamage] = []  # so that a run's ledgers have other numbers than the last one's
	for i: int in threads + (1 if step == &"delayed" else 0):
		others.append(CapitalDamage.from_entries({}, {}, 1.0))
	for k: int in 4:
		var faction: StringName = &"shadows" if k % 2 == 1 else Factions.EARTH_ALLIANCE
		var cap: CapitalShip = CapitalShip.create(TYPE, faction, "Cruiser %d" % k, Vector3.ZERO)
		assert_not_null(cap, "the test cruiser is generated (scripts/gen_assets.sh)")
		var at := Vector3(1500.0 * k, 2500.0, 0.0) if k < 3 else Vector3(0.0, -30000.0, 0.0)
		world.spawn(cap, world.to_universe(centre + at), Basis(Vector3.UP, 0.7 * k))
		CapitalRecovery.of(world).join(cap, QUICK)
		caps.append(cap)
	await get_tree().physics_frame
	var far: CapitalShip = caps[3]
	_send_far(sim.core, far)
	for cap: CapitalShip in caps:
		cap.set_course(Vector3.FORWARD, Vector3(30.0, 0.0, -30.0))
	var recovery: CapitalRecovery = CapitalRecovery.of(world)
	var digests: Array[int] = []
	var shocked: Dictionary = {}
	var step_us: Array[int] = []
	var together: int = 0
	for t: int in TICKS:
		for hit: Array in HITS:
			if int(hit[0]) == t:
				_hit(caps[int(hit[1])], hit[2], hit[3])
		var had: Array[float] = []
		for cap: CapitalShip in caps:
			had.append(cap.damage.healed)
		await get_tree().physics_frame
		step_us.append(recovery.last_us)
		var healed_now: int = 0
		for k: int in 4:
			healed_now += 1 if caps[k].damage.healed > had[k] else 0
		together = maxi(together, healed_now)
		var text: String = str(sim.core.capital_digest())
		for cap: CapitalShip in caps:
			if cap.in_shock:
				shocked[cap] = true
			text += "%s %s %s %s" % [var_to_str(cap.damageable.hull.hp), var_to_str(cap.damage.healed), cap.damage.sections["bow"].hp,
					recovery.shock_left_s(cap)]
			text += str(cap.global_position) + str(cap.linear_velocity)
		var row: Dictionary = sim.core.tier_state(far.get_instance_id())
		text += str(row.get("position")) + str(row.get("velocity")) + str(row.get("angular"))
		digests.append(text.hash())
	step_us.sort()
	gut.p("%d threads, %s: a tick of healing with four ships: median %d us, worst %d us" % [threads, step, step_us[step_us.size() / 2], step_us[-1]])
	var healed: float = 0.0
	for cap: CapitalShip in caps:
		healed += cap.damage.healed
	var out: Dictionary = {"digests": digests, "healed": healed, "shocks": shocked.size(), "together": together,
			"far": bool(sim.core.tier_has(far.get_instance_id()))}
	await SeededBattle.finish(fight)
	return out


# `cap` as a tier row its helm steers, as `TierDirector` hands one over (the battle has none).
func _send_far(core: Object, cap: CapitalShip) -> void:
	var id: int = cap.get_instance_id()
	core.tier_add(SimCore.KIND_CAPITAL, id, cap.damageable.get_instance_id(), 0, cap.global_position, cap.linear_velocity,
			cap.global_basis, Vector3.ZERO)
	core.tier_set_attrs(id, cap.targetable.get_instance_id(), cap.faction, cap.targetable.display_name,
			cap.damageable.bounding_radius, cap.targetable.broadcast_range_m, cap.damageable.hull.fraction())
	core.tier_set_control(id, cap.cruise_velocity, PackedFloat64Array(), 0.0, false)
	core.capital_tier_helm(id, cap.tier_type(core))
	cap.park_for_tier()


func _hit(cap: CapitalShip, section: String, damage: float) -> void:
	var info := HitInfo.new(cap.get_instance_id(), 0, &"", damage, cap.global_position)
	info.set_meta(CapitalShip.SECTION_META, section)
	info.set_meta(CapitalShip.REST_POINT_META, Vector3(0.0, 1e5, 0.0))
	cap.damageable.apply_hit(info)
