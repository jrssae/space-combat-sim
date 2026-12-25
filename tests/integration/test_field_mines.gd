extends FieldCase
## The mines of a placed field, a tick at a time: what sets one off, whom it hurts, the chain, laying again and a rebase.


func test_a_mine_detonates_on_a_hostile_never_a_friend_hurts_every_hull_in_its_blast_and_is_gone() -> void:
	var mines: MineField = field.add_mines([{"offset": Vector3(0.0, 0.0, -1000.0), "faction": Factions.EARTH_ALLIANCE},
			{"offset": Vector3(0.0, 0.0, -2000.0), "faction": Factions.EARTH_ALLIANCE}], world.to_universe(Vector3.ZERO))
	assert_eq(mines.count(), 2)
	assert_eq(mines.alive_count(), 2)
	var friend: TargetDrone = _drone(Vector3(30.0, 0.0, -1000.0), Factions.EARTH_ALLIANCE)
	for i: int in 2 * MineKinds.CHECK_TICKS:
		_step()
	assert_eq(mines.alive_count(), 2, "a friend inside the trigger sets nothing off")
	var hostile: TargetDrone = _drone(Vector3(0.0, 40.0, -1000.0))
	var far: TargetDrone = _drone(Vector3(0.0, 0.0, -1300.0))
	var ticks: int = 0
	while mines.is_alive(0) and ticks < 10:
		_step()
		ticks += 1
	assert_false(mines.is_alive(0), "the hostile set it off")
	assert_lte(ticks, MineKinds.CHECK_TICKS, "within one trigger cadence")
	assert_true(mines.is_alive(1), "the other mine is untouched")
	assert_lt(hostile.damageable.hull.hp, hostile.damageable.hull.max_hp, "the hostile is hurt")
	assert_lt(friend.damageable.hull.hp, friend.damageable.hull.max_hp, "and so is the friend in the blast")
	assert_eq(far.damageable.hull.hp, far.damageable.hull.max_hp, "but not a hull beyond it")
	assert_eq(mines.total_set_off(), 1)
	assert_eq(mines.alive_count(), 1, "the row is removed")
	var hp: float = hostile.damageable.hull.hp
	for i: int in 2 * MineKinds.CHECK_TICKS:
		_step()
	assert_eq(hostile.damageable.hull.hp, hp, "a mine goes off once")


func test_a_mine_checks_every_third_tick_and_is_laid_again_after_a_while() -> void:
	var rows: Array[Dictionary] = []
	for i: int in 30:
		rows.append({"offset": Vector3(float(i) * 300.0, 0.0, -1000.0), "faction": Factions.EARTH_ALLIANCE})
	var mines: MineField = field.add_mines(rows, world.to_universe(Vector3.ZERO))
	var hostile: TargetDrone = _drone(Vector3(0.0, 0.0, -1010.0))
	for i: int in MineKinds.CHECK_TICKS:
		_step()
	assert_false(mines.is_alive(0))
	hostile.global_position = Vector3(0.0, 0.0, 5000.0)
	for i: int in roundi(MineField.RELAY_S / DT) + MineKinds.CHECK_TICKS:
		_step()
	assert_true(mines.is_alive(0), "laid again in its place, so the belt holds the mix")
	assert_eq(mines.alive_count(), 30)
	# Once the bench run is over a spent mine stays gone.
	mines.relays = false
	var second: TargetDrone = _drone(Vector3(0.0, 0.0, -1010.0))
	for i: int in MineKinds.CHECK_TICKS:
		_step()
	assert_false(mines.is_alive(0))
	second.global_position = Vector3(0.0, 0.0, 5000.0)
	for i: int in roundi(MineField.RELAY_S / DT) + MineKinds.CHECK_TICKS:
		_step()
	assert_false(mines.is_alive(0), "not laid again after the run")
	assert_eq(mines.alive_count(), 29)


# A bolt or a missile of any side that reaches a mine's body sets it off at the mines' next step, the shooter's own
# side's mine too; one that passes clear of the body flies on.
func test_a_shot_sets_off_a_mine_whoever_fired_it() -> void:
	var ea: StringName = Factions.EARTH_ALLIANCE
	var raiders: StringName = Factions.RAIDERS
	# The mine's side, the shooter's side, whether the shot is a missile.
	var cases: Array = [[ea, ea, false], [ea, raiders, false], [raiders, ea, false], [raiders, raiders, false], [ea, ea, true]]
	var rows: Array[Dictionary] = []
	for k: int in cases.size() + 1:
		rows.append({"offset": Vector3(400.0 * k, 0.0, -1000.0), "faction": ea if k == cases.size() else cases[k][0]})
	var mines: MineField = field.add_mines(rows, world.to_universe(Vector3.ZERO))
	var hits: Array[HitInfo] = []
	var resolver: HitResolver = _resolver(hits)
	for k: int in cases.size():
		var at := Vector3(400.0 * k + 2.0, 0.0, -1100.0)  # 2 m off the centre: inside the 3 m body
		var shot: Projectile = _missile(at, cases[k][1]) if cases[k][2] else _bolt(at, cases[k][1])
		var ticks: int = 0
		while mines.is_alive(k) and ticks < 40:
			shot._physics_process(DT)
			resolver.resolve(DT)
			_step()
			ticks += 1
		var label: String = "%s's %s on a %s mine" % [cases[k][1], "missile" if cases[k][2] else "bolt", cases[k][0]]
		assert_false(mines.is_alive(k), "%s sets it off" % label)
		assert_true(shot.is_spent(), "%s stops on it" % label)
	assert_eq(mines.by_shot, cases.size(), "every one by a shot")
	assert_eq(resolver.mines_struck, cases.size())
	assert_eq(hits.size(), cases.size(), "each shot one hit")
	for k: int in mini(hits.size(), cases.size()):
		assert_eq(hits[k].target_id, mines.row_id(k), "hit %d on its mine's row" % k)
	# A bolt passing 8 m off the last mine's centre misses its body.
	var last: int = cases.size()
	var miss: Projectile = _bolt(Vector3(400.0 * last + 8.0, 0.0, -1100.0), Factions.RAIDERS)
	for i: int in 30:
		miss._physics_process(DT)
		resolver.resolve(DT)
		_step()
	assert_true(mines.is_alive(last), "a shot clear of the body leaves it")
	assert_false(miss.is_spent(), "and flies on")
	assert_false(mines.strike(0), "a spent mine cannot be struck")


# A hull that touches a mine's body sets it off on any tick, whatever its side and the mine's, also when it flew
# through between two ticks; a friend inside the trigger but clear of the body sets nothing off.
func test_a_touch_sets_off_a_mine_of_any_side() -> void:
	var mines: MineField = field.add_mines([{"offset": Vector3(0.0, 0.0, -1000.0), "faction": Factions.EARTH_ALLIANCE},
			{"offset": Vector3(500.0, 0.0, -1000.0), "faction": Factions.RAIDERS},
			{"offset": Vector3(1000.0, 0.0, -1000.0), "faction": Factions.EARTH_ALLIANCE},
			{"offset": Vector3(1500.0, 0.0, -1000.0), "faction": Factions.RAIDERS}], world.to_universe(Vector3.ZERO))
	var own: TargetDrone = _drone(Vector3(0.0, 4.0, -1000.0), Factions.EARTH_ALLIANCE)
	var other: TargetDrone = _drone(Vector3(500.0, 0.0, -995.0), Factions.RAIDERS)
	var friend: TargetDrone = _drone(Vector3(1000.0, 30.0, -1000.0), Factions.EARTH_ALLIANCE)
	# 3 000 m/s: 50 m a tick, from 30 m short of the mine to 20 m past it since the last tick.
	var fast: TargetDrone = _drone(Vector3(1500.0, 1.0, -1020.0), Factions.RAIDERS)
	fast.linear_velocity = Vector3(0.0, 0.0, -3000.0)
	_step()
	assert_false(mines.is_alive(0), "its own side's ship touching it sets it off")
	assert_false(mines.is_alive(1), "so does one of the other side, on the same tick (no trigger cadence)")
	assert_false(mines.is_alive(3), "and one that passed through it since the last tick")
	assert_true(mines.is_alive(2), "a friend 30 m off, inside the trigger but clear of the body, does not")
	assert_eq(mines.by_touch, 3, "all by a touch")
	assert_eq(mines.by_trigger, 0)
	assert_lt(own.damageable.hull.hp, own.damageable.hull.max_hp, "the blast hurts whoever touched it")
	assert_lt(other.damageable.hull.hp, other.damageable.hull.max_hp)
	for i: int in 2 * MineKinds.CHECK_TICKS:
		_step()
	assert_true(mines.is_alive(2), "the friend never sets it off")
	assert_eq(friend.damageable.hull.hp, friend.damageable.hull.max_hp)


# Off its anchor the mines drift with it, so a ship at rest against them sweeps no phantom path through
# one, and a ship still in the World frame that a mine drifted across touches it.
func test_off_the_anchor_a_touch_is_taken_against_the_drifting_mines() -> void:
	var mines: MineField = field.add_mines([{"offset": Vector3(0.0, 0.0, -1000.0), "faction": Factions.EARTH_ALLIANCE},
			{"offset": Vector3(500.0, 0.0, -1000.0), "faction": Factions.EARTH_ALLIANCE}], world.to_universe(Vector3.ZERO))
	var at_rest: TargetDrone = _drone(Vector3(0.0, 1.0, -1030.0), Factions.EARTH_ALLIANCE)
	var still: TargetDrone = _drone(Vector3(500.0, 1.0, -970.0), Factions.EARTH_ALLIANCE)
	world.apply_boost(Vector3(0.0, 0.0, 3000.0))  # the anchor now moves at -3 000 m/s here: 50 m a tick
	assert_false(world.riding(), "(the frame is off its anchor)")
	at_rest.linear_velocity = world.rest_velocity()
	still.linear_velocity = Vector3.ZERO
	_step()
	assert_true(mines.is_alive(0), "a friend 30 m off and at rest against the mine does not touch it")
	assert_false(mines.is_alive(1), "a friend the mine drifted across since the last tick does")
	assert_eq(mines.by_touch, 1)


# A blast sets off every mine whose body it reaches in the same tick, and those mines' blasts carry it on.
func test_a_blast_sets_off_the_mines_it_reaches() -> void:
	var mines: MineField = field.add_mines([{"offset": Vector3(0.0, 0.0, -1000.0), "faction": Factions.RAIDERS},
			{"offset": Vector3(80.0, 0.0, -1000.0), "faction": Factions.EARTH_ALLIANCE},
			{"offset": Vector3(160.0, 0.0, -1000.0), "faction": Factions.EARTH_ALLIANCE},
			{"offset": Vector3(400.0, 0.0, -1000.0), "faction": Factions.EARTH_ALLIANCE}], world.to_universe(Vector3.ZERO))
	assert_true(mines.strike(0), "a shot hits the first")
	_step()
	assert_false(mines.is_alive(0))
	assert_false(mines.is_alive(1), "80 m off: in its blast")
	assert_false(mines.is_alive(2), "160 m off: in the second one's blast")
	assert_true(mines.is_alive(3), "240 m beyond the last blast: untouched")
	assert_eq([mines.by_shot, mines.by_blast], [1, 2])
	assert_eq(mines.total_set_off(), 3)


func test_a_rebase_shifts_the_mines() -> void:
	var mines: MineField = field.add_mines([{"offset": Vector3(100.0, 0.0, -1000.0), "faction": Factions.RAIDERS}],
			world.to_universe(Vector3.ZERO))
	var before: Vector3 = mines.position_of(0)
	var offset := Vector3(1000.0, -200.0, 500.0)
	world.rebase(offset)
	assert_almost_eq(mines.position_of(0).distance_to(before - offset), 0.0, 1e-3)
	assert_eq(mines.kind, Targetable.Kind.MINE, "a row of kind mine for the body registry")
	assert_eq(StaticRows.count(), 1, "a placed mine is a static row, so its own side steers round it")


func test_mines_attach_the_core() -> void:
	# In a world whose core is gone a new field attaches it again, so its mines never sit idle.
	sim.free()
	assert_null(SimCore.for_tree(get_tree()), "no core in this tree")
	var mines: MineField = field.add_mines([{"offset": Vector3(100.0, 0.0, -1000.0), "faction": Factions.RAIDERS}],
			world.to_universe(Vector3.ZERO))
	sim = SimCore.for_tree(get_tree())
	assert_not_null(sim, "mines attach the core")
	assert_eq(sim.get_parent(), world, "under the mines' world")
	_drone(Vector3(100.0, 0.0, -1000.0))
	for i: int in MineKinds.CHECK_TICKS:
		_step()
	assert_false(mines.is_alive(0), "and the core steps them")
