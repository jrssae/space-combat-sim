extends BenchCase
## The benchmark harness, the battle and the typical run: the entity counts, the mines that go off after a run, AI
## fighters setting mines off in a battle of 300, and killed ships leaving play.


func test_a_short_battle_writes_every_entity_count_and_puts_the_factions_back() -> void:
	var game_table: FactionTable = Factions.table()
	var anchor_before: String = main.world.anchor_text()
	# Long enough for a second salvo: the first comes as the ships leave their jump points, before the measured window.
	assert_true(_exec("bench battle 50 12 warmup=0.5 seed=1 label=battle_test").ok)
	await _ticks(2)
	var sides: Array[StringName] = BenchLayout.sides(BenchLayout.BATTLE)
	for a: StringName in sides:
		for b: StringName in sides:
			if a != b:
				assert_true(Factions.is_hostile(a, b), "during the run %s and %s fight" % [a, b])
	var mix: Dictionary = BenchLayout.mix(BenchLayout.BATTLE, 50)
	assert_eq(_capitals().size(), int(mix["capitals"]), "the capitals are in play")
	assert_eq(main.bench.field.asteroid_count(), int(mix["asteroids"]), "and the rocks")
	assert_eq(main.world.anchor_text(), "orbit %s" % BenchLayout.GRAVITY_BODY, "the battle is flown in a low orbit of a body of the data")
	assert_true(main.world.gravity_active(), "so it pulls")
	assert_gt(main.world.environment_accel(Vector3(0.0, 0.0, -5000.0)).length(), 1e-3, "5 km out: the tide of a real body")
	var by_faction: Dictionary = {}
	for c: Combatant in main.ships.alive():
		by_faction[c.faction] = int(by_faction.get(c.faction, 0)) + 1
		assert_eq(c.targetable.faction, c.faction)
		assert_eq(c.damageable.faction, c.faction)
		assert_eq(c.cannon.faction, c.faction)
	assert_eq(by_faction.size(), 4, "fighters of four sides: %s" % by_faction)
	await wait_for_signal(main.bench.finished, 90.0, "the bench finishes")
	var s: Dictionary = _summary_of("battle_test")
	assert_eq(String(s.get("layout", "")), "battle")
	var entities: Dictionary = s.get("entities", {})
	for key: String in ENTITY_KEYS:
		assert_true(entities.has(key), "the summary counts %s" % key)
	assert_eq(int(entities.get("capitals", 0)), int(mix["capitals"]))
	assert_eq(int(entities.get("turrets", 0)), int(mix["turrets"]))
	assert_eq(int(entities.get("interceptors", 0)), int(mix["interceptors"]))
	assert_eq(int(entities.get("asteroids", 0)), int(mix["asteroids"]))
	assert_eq(int(entities.get("beams", 0)), int(mix["beams"]), "every capital's beam emitters")
	assert_between(int(entities.get("mines", 0)), roundi(0.9 * int(mix["mines"])), int(mix["mines"]), "the belts hold the mix")
	assert_gt(int(entities.get("missiles", 0)), 0, "missiles and torpedoes in flight")
	assert_eq(int(entities.get("sides", 0)), 4)
	assert_eq(int(entities.get("fighters_near", 0)) + int(entities.get("fighters_far", 0)), int(mix["fighters"]),
			"every fighter is near or far")
	assert_true((s.get("mix", {}) as Dictionary).has("turrets"), "the mix the run asked for")
	var weapons: Dictionary = s.get("weapons", {})
	assert_eq((weapons.get("parts_us", {}) as Dictionary).keys(), BenchCounts.PARTS, "what the capitals' weapons cost, by part")
	assert_gt(int(weapons.get("gun_shots", 0)), 0, "and that they fired")
	assert_true(FileAccess.get_file_as_string(ROOT.path_join("battle_test/summary.md")).contains("turrets"), "the page lists them")
	assert_eq(Factions.table(), game_table, "the game's faction table is back")
	assert_false(Factions.is_known(sides[2]), "the bench factions are gone")
	for c: Combatant in main.ships.alive():
		assert_true(c.faction == Factions.EARTH_ALLIANCE or c.faction == Factions.RAIDERS, "%s flies for a game faction again" % c.display_name)
	assert_eq(main.world.anchor_text(), anchor_before, "the frame's anchor is back (%s)" % anchor_before)
	assert_eq(main.world.environment_accel(Vector3(0.0, 0.0, -5000.0)), Vector3.ZERO, "and nothing pulls on the station's rail")
	# The battle flies on after its window, so nothing the player was looking at vanishes when the run ends.
	var field: BenchField = main.bench.field
	assert_eq(_capitals().size(), int(mix["capitals"]), "the capitals stay in play")
	for cap: CapitalShip in _capitals():
		assert_true(cap.is_inside_tree(), "%s is still in the world" % cap.name)
		assert_true(Factions.is_known(cap.faction), "%s flies for a game faction (%s)" % [cap.name, cap.faction])
		assert_eq(cap.targetable.faction, cap.faction)
		assert_eq(cap.damageable.faction, cap.faction)
		assert_false(cap.damageable.invulnerable, "%s is mortal once the run is over (M7-T59)" % cap.name)
	assert_eq(field.asteroid_count(), int(mix["asteroids"]), "the rocks stay")
	var drawn: int = 0
	for rocks: Node in field.get_node("Asteroids").get_children():
		if rocks is MultiMeshInstance3D and (rocks as MultiMeshInstance3D).is_visible_in_tree():
			drawn += (rocks as MultiMeshInstance3D).multimesh.instance_count
	assert_eq(drawn, int(mix["asteroids"]), "and are drawn")
	var mines: MineField = field.mines()
	assert_not_null(mines, "the mines stay")
	if mines != null:
		for i: int in mines.count():
			assert_true(Factions.is_known(mines.faction_of(i)), "mine %d is a game faction's (%s)" % [i, mines.faction_of(i)])
	for k: int in StaticRows.count():
		assert_true(Factions.is_known(StaticRows.factions[k]), "static row %d is a game faction's" % k)
	assert_eq(CapitalGuns.of(main.world).mount_count(), int(mix["turrets"]) + int(mix["interceptors"]), "their guns go on")
	assert_eq(CapitalBeams.of(main.world).emitter_count(), int(mix["beams"]), "and their beams, over the game's sides")
	var launched: int = main.bench.launches()
	await _ticks(roundi(1.2 * BenchShips.LAUNCH_PERIOD_S * SimClock.ticks_per_second()))
	assert_eq(main.bench.launches(), launched, "but the carriers no longer swap the run's fighters")
	# The fighters are mortal too, near or far, so far deaths can be watched.
	var fighters: Array[Combatant] = main.ships.alive()
	assert_gt(fighters.size(), 1, "fighters are still flying")
	for c: Combatant in fighters:
		assert_false(c.damageable.invulnerable, "%s is mortal once the run is over" % c.display_name)
	assert_false(mines.relays if mines != null else true, "a mine that goes off now stays gone")
	await _assert_mines_go_off_after_the_run(mines)
	await _assert_killed_fighters_leave_play(fighters)
	await _assert_killed_capitals_leave_play()
	# The next run starts clean: nothing of this one flies in it.
	await _run("bench furball 10 1 warmup=0 seed=1 label=after_battle_test")
	assert_eq(_capitals().size(), 0, "the next run takes the capitals away")
	assert_eq(field.asteroid_count(), 0, "and the rocks")
	assert_null(field.mines(), "and the mines")
	for c: Combatant in main.ships.alive():
		assert_false(c.damageable.hull.destroyed, "the new run starts %s whole" % c.display_name)


# After the run a mine of the player's own side and an enemy's each go off when the player's side shoots it and when the
# player flies into it; a mine of its own side 30 m off, inside the trigger but not touched, stays. Each takes its whole
# group with it as a chain, and nothing beyond. Read on the console.
func _assert_mines_go_off_after_the_run(mines: MineField) -> void:
	if mines == null:
		return
	DebugConsole.flags.invulnerable = true  # the blasts would kill the player
	var side: StringName = main.combatant.faction
	var home: Vector3 = main.ship.global_position - mines.global_position  # the mines' node rides the rebases
	var own: Array[PackedInt32Array] = _lone_groups(mines, side, false, 3)
	var foe: Array[PackedInt32Array] = _lone_groups(mines, side, true, 2)
	assert_eq([own.size(), foe.size()], [3, 2], "whole groups of each side clear of the others are left after the run")
	if own.size() < 3 or foe.size() < 2:
		return
	var before: Dictionary = {}
	for key: String in ["mines.by_shot", "mines.by_touch", "mines.by_blast", "combat.mines_struck"]:
		before[key] = int(_read(key))
	var alive_before: int = mines.alive_count()
	var triggered: int = mines.by_trigger
	for group: PackedInt32Array in [own[0], foe[0]]:
		# The group's mine furthest along +Z, so the bolt flying in along -Z meets it first.
		var i: int = group[0]
		for k: int in group:
			i = k if mines.position_of(k).z > mines.position_of(i).z else i
		var bolt := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
		main.projectiles.add_child(bolt)
		bolt.configure(WeaponSpec.new())
		bolt.faction = side
		bolt.launch(mines.position_of(i) + Vector3(1.0, 0.0, 60.0), Vector3(0.0, 0.0, -600.0), SimClock.now())
		await _ticks(12)
		assert_eq(_alive_in(mines, group), 0, "a %s mine goes off when the player's side shoots it, its group with it" % mines.faction_of(i))
	for group: PackedInt32Array in [own[1], foe[1]]:
		await _hold_player_at(mines.position_of(group[0]) + Vector3(0.0, 2.0, 0.0), 4)
		assert_eq(_alive_in(mines, group), 0, "a %s mine goes off when the player flies into it, its group with it" % mines.faction_of(group[0]))
	# 30 m out from the group, beside its outermost mine.
	var centre := Vector3.ZERO
	for k: int in own[2]:
		centre += mines.position_of(k) / float(own[2].size())
	var outer: int = own[2][0]
	for k: int in own[2]:
		outer = k if mines.position_of(k).distance_to(centre) > mines.position_of(outer).distance_to(centre) else outer
	var out: Vector3 = (mines.position_of(outer) - centre).normalized()
	await _hold_player_at(mines.position_of(outer) + (out if out != Vector3.ZERO else Vector3.UP) * 30.0, 2 * MineKinds.CHECK_TICKS)
	assert_eq(_alive_in(mines, own[2]), own[2].size(), "the player's own mines 30 m off, untouched, stay")
	# The battle flies on around the mines, so the counts are at least these (its fighters may set off others meanwhile).
	var gone: int = own[0].size() + own[1].size() + foe[0].size() + foe[1].size()
	assert_gte(alive_before - mines.alive_count(), gone, "the four groups went off")
	assert_gte(int(_read("mines.by_shot")) - int(before["mines.by_shot"]), 2, "two by a shot")
	assert_gte(int(_read("combat.mines_struck")) - int(before["combat.mines_struck"]), 2, "the bolts stopped on them")
	assert_gte(int(_read("mines.by_touch")) - int(before["mines.by_touch"]), 2, "two by a touch")
	# The chain takes the rest, less any mine the battle's own shots or a second touch set off first, and any enemy mine beside
	# the one touched that sensed the player itself in the same check.
	var early: int = maxi(int(_read("mines.by_shot")) - int(before["mines.by_shot"]) - 2, 0) \
			+ maxi(int(_read("mines.by_touch")) - int(before["mines.by_touch"]) - 2, 0)
	var sensed: int = mines.by_trigger - triggered
	assert_lte(sensed, foe[1].size() - 1, "none but the touched enemy group's own")
	assert_gte(int(_read("mines.by_blast")) - int(before["mines.by_blast"]) + early + sensed, gone - 4, "the rest of each group by the chain")
	await _hold_player_beside(mines, home, 30)  # back where the fighters and capitals fly near
	DebugConsole.flags.invulnerable = false
	main.combatant.damageable.restore()


# Up to `n` whole groups of mines in play of `side` (or hostile to it), nearest the player first: mines linked by blasts, none
# of another group or a ship within two blasts of them.
func _lone_groups(mines: MineField, side: StringName, hostile: bool, n: int) -> Array[PackedInt32Array]:
	var out: Array[PackedInt32Array] = []
	var seen: Dictionary = {}
	var link_m: float = MineKinds.blast(MineKinds.PROX).radius_m + MineField.BODY_RADIUS_M
	var clear_m: float = 2.0 * MineKinds.blast(MineKinds.PROX).radius_m
	var order: Array[int] = []
	for i: int in mines.count():
		order.append(i)
	var player: Vector3 = main.ship.global_position
	order.sort_custom(func(a: int, b: int) -> bool:
		return mines.position_of(a).distance_squared_to(player) < mines.position_of(b).distance_squared_to(player))
	for i: int in order:
		if out.size() == n:
			break
		if seen.has(i) or not mines.is_alive(i) or Factions.is_hostile(mines.faction_of(i), side) != hostile:
			continue
		var group := PackedInt32Array([i])
		seen[i] = true
		var k: int = 0
		while k < group.size():
			for j: int in mines.count():
				if not seen.has(j) and mines.is_alive(j) and mines.position_of(j).distance_to(mines.position_of(group[k])) <= link_m:
					seen[j] = true
					group.append(j)
			k += 1
		var lone: bool = group.size() >= BenchLayout.MINE_GROUP_MIN
		for m: int in group:
			for j: int in mines.count():
				if lone and not group.has(j) and mines.is_alive(j) and mines.position_of(j).distance_to(mines.position_of(m)) < clear_m:
					lone = false
			for c: Combatant in main.ships.alive():
				if lone and TierDirector.flying_position(c.ship).distance_to(mines.position_of(m)) < clear_m:
					lone = false
		if lone:
			out.append(group)
	return out


func _alive_in(mines: MineField, group: PackedInt32Array) -> int:
	var alive: int = 0
	for i: int in group:
		alive += 1 if mines.is_alive(i) else 0
	return alive


# In a short battle of 300 the mines lie where the fighters fight, so AI fighters set some off (a hull's trigger or touch
# with a fighter beside the mine) and a set-off group goes off as a chain. A slow test.
func test_ai_fighters_set_off_mines_in_a_battle_of_300() -> void:
	if not SlowTests.enabled():
		pending("slow: a battle of 300 (GUT_SLOW=1)")
		return
	assert_true(_exec("bench battle 300 5 warmup=0 seed=1 label=battle_mines_test").ok)
	await _ticks(2)
	var mines: MineField = main.bench.field.mines()
	assert_not_null(mines, "the mines are laid")
	if mines == null:
		return
	var by_fighters: Array[int] = [0]
	var hulls_before: Array[int] = [mines.by_trigger + mines.by_touch]
	var chained: Array[int] = [0]
	mines.detonated.connect(func(i: int, _kind: int, _at: Vector3) -> void:
		var hulls: int = mines.by_trigger + mines.by_touch
		if hulls == hulls_before[0]:
			chained[0] += 1
			return
		hulls_before[0] = hulls
		var reach: float = MineKinds.number(MineKinds.PROX, "trigger_m") + 30.0  # a fighter's hull and a tick's flight
		for c: Combatant in main.ships.alive():
			if c != main.combatant and TierDirector.flying_position(c.ship).distance_to(mines.position_of(i)) < reach:
				by_fighters[0] += 1
				return)
	await wait_for_signal(main.bench.finished, 240.0, "the bench finishes")
	gut.p("battle 300: %d mines set off by a hull beside an AI fighter, %d by a blast" % [by_fighters[0], chained[0]])
	assert_gt(by_fighters[0], 0, "AI fighters set mines off")
	assert_gt(chained[0], 0, "and their groups went off after them")


# The player held still `offset` from `node` for `ticks` physics ticks: the place is read again each tick, since a rebase moves the
# node (the lone groups the checks fly to are far, so the way back crosses one).
func _hold_player_beside(node: Node3D, offset: Vector3, ticks: int) -> void:
	for t: int in ticks:
		main.ship.global_position = node.global_position + offset
		main.ship.linear_velocity = main.world.rest_velocity()
		main.ship.angular_velocity = Vector3.ZERO
		await _ticks(1)


# The player held still at `at` for `ticks` physics ticks.
func _hold_player_at(at: Vector3, ticks: int) -> void:
	for t: int in ticks:
		main.ship.global_position = at
		main.ship.linear_velocity = main.world.rest_velocity()  # at rest in the frame: a blast's push may have boosted it
		main.ship.angular_velocity = Vector3.ZERO
		await _ticks(1)


# After the run a fighter killed by a hit (near) or by the console (in the tier) explodes, leaves play and its row,
# and nothing takes its place.
func _assert_killed_fighters_leave_play(fighters: Array[Combatant]) -> void:
	var tier: TierDirector = TierDirector.current()
	var far: Combatant = null
	var near: Combatant = null
	for c: Combatant in fighters:
		if c.ship.is_tier_parked():
			far = c if far == null else far
		elif near == null:
			near = c
	assert_not_null(far, "a fighter flies in the tier")
	assert_not_null(near, "and one near")
	if far == null or near == null:
		return
	var destroyed: Array[Combatant] = []
	main.director.ship_destroyed.connect(func(c: Combatant, _info: HitInfo) -> void: destroyed.append(c))
	var alive_before: int = main.ships.alive().size()
	var tier_before: int = tier.tier_fighters()
	near.damageable.apply_hit(HitInfo.new(near.ship.get_instance_id(), 0, Factions.RAIDERS, near.damageable.hull.max_hp * 10.0,
			near.ship.global_position, Vector3.ZERO, 0.0, HitInfo.CAUSE_BOLT))
	assert_true(_exec('set targeting.selected "%s"' % far.display_name).ok, "the far fighter can be selected")
	var killed: ConsoleResult = _exec("kill")
	assert_true(killed.ok, "kill: %s" % killed.text())
	await _ticks(2)
	for c: Combatant in [near, far]:
		assert_true(destroyed.has(c), "%s blew up" % c.display_name)
		assert_false(main.ships.alive().has(c), "%s left play" % c.display_name)
		assert_false(c.targetable.is_active(), "%s cannot be targeted" % c.display_name)
		assert_false(c.ship.is_tier_parked(), "%s has no tier row" % c.display_name)
	assert_lte(main.ships.alive().size(), alive_before - 2, "the fighter count dropped by the two")
	assert_lte(tier.tier_fighters(), tier_before - 1, "the tier lost the far one's row")
	var alive_after: int = main.ships.alive().size()
	await _ticks(180)
	assert_false(main.ships.alive().has(near) or main.ships.alive().has(far), "they stay dead")
	assert_lte(main.ships.alive().size(), alive_after, "and no fighter came to replace them")


# The same for capitals, one shot down and one killed on the console.
func _assert_killed_capitals_leave_play() -> void:
	var living: Array[CapitalShip] = []
	for cap: CapitalShip in _capitals():
		if is_instance_valid(cap) and not cap.damageable.hull.destroyed:
			living.append(cap)
	assert_gt(living.size(), 1, "capitals are still flying")
	if living.size() < 2:
		return
	var in_play: int = main.bench.capitals_in_play()
	var shot: CapitalShip = living[0]
	var named: CapitalShip = living[1]
	shot.damageable.apply_hit(HitInfo.new(shot.get_instance_id(), 0, Factions.RAIDERS, shot.damageable.hull.max_hp * 10.0,
			shot.global_position, Vector3.ZERO, 0.0, HitInfo.CAUSE_BOLT))
	assert_true(_exec('set targeting.selected "%s"' % named.targetable.display_name).ok, "the capital can be selected")
	assert_true(_exec("kill").ok)
	await _ticks(2)
	for cap: CapitalShip in [shot, named]:
		assert_true(cap.damageable.hull.destroyed, "%s is destroyed" % cap.name)
		assert_false(cap.targetable.is_active(), "%s cannot be targeted" % cap.name)
		assert_false(cap.is_tier_parked(), "%s has no tier row" % cap.name)
	assert_lte(main.bench.capitals_in_play(), in_play - 2, "the capital count dropped by the two")
	var after: int = main.bench.capitals_in_play()
	await _ticks(120)
	assert_lte(main.bench.capitals_in_play(), after, "and none came back")


func test_a_short_typical_run_writes_its_summary() -> void:
	await _run("bench typical 58 3 warmup=0.5 seed=1 label=typical_test")
	var s: Dictionary = _summary_of("typical_test")
	assert_eq(String(s.get("layout", "")), "typical")
	var entities: Dictionary = s.get("entities", {})
	for key: String in ENTITY_KEYS:
		assert_true(entities.has(key), "the summary counts %s" % key)
	assert_eq(int(entities.get("capitals", 0)), 8)
	assert_eq(int(entities.get("turrets", 0)), 60, "the Omega's, the two Novas' and the Hyperion's")
	assert_eq(int(entities.get("sides", 0)), 2)
	assert_gt(int(entities.get("launches", 0)), 0, "the carriers launched")
	assert_eq(int(s.get("ships_max", 0)), 51, "the fighters and the player; capitals are counted apart")


func test_a_mixed_fleet_is_real_ships_of_every_kind_and_leaves_nothing_behind() -> void:
	assert_false(BenchRunner.parse_options(PackedStringArray(["hull=boxes"]))["ok"])
	assert_eq(BenchRunner.parse_options(PackedStringArray(["hull=mix"]))["arrive"], BenchRunner.ARRIVE_PLACED)
	assert_false(_exec("bench furball 10 1 hull=mix").ok, "only a battle has capitals to mix")
	var kinds: int = BenchFleet.capitals().size()  # a quarter of the ships: one of every kind
	assert_true(_exec("bench battle %d 2 warmup=0 seed=1 capitals=0.25 rocks=0 hull=mix label=mix_test" % (4 * kinds)).ok)
	await _ticks(2)
	var capitals: Array[CapitalShip] = []
	for node: Node in main.world.get_children():
		if node is CapitalShip and BenchFleet.capitals().has((node as CapitalShip).type_id):  # not the pieces a joined hull keeps ready
			capitals.append(node as CapitalShip)
	assert_eq(capitals.size(), kinds)
	assert_eq(main.ships.alive().size(), 3 * kinds, "and nothing from a hangar")
	var drums: int = 0
	var gun_pairs: int = 0
	for cap: CapitalShip in capitals:
		assert_eq(_hull_lost_to_hits(cap), 0.0, "%s holds the count, hit on its hull and on each piece that turns" % cap.type_id)
		gun_pairs += cap.gun_pairs.size()
		drums += cap.rotors.size() - cap.gun_pairs.size()
	assert_gt(drums, 0, "a drum was hit")
	assert_gt(gun_pairs, 0, "and a gun pair")
	await wait_for_signal(main.bench.finished, 120.0, "the bench finishes")
	var s: Dictionary = _summary_of("mix_test")
	assert_eq(String(s.get("aborted", "?")), "")
	var fleet: Dictionary = s.get("fleet", {})
	assert_eq(int(fleet.values().reduce(func(a: float, b: float) -> float: return a + b, 0.0)), 4 * kinds)
	for type: StringName in BenchFleet.capitals():
		assert_eq(int(fleet.get(String(type), 0)), 1, "one %s" % type)
	assert_false(BenchLayout.fleet_mix)
	assert_true(CapitalHangar.stocked_on_spawn, "hangars are stocked again")
	assert_eq(BenchFleet.keep_out.size(), 0)
	for cap: CapitalShip in capitals:
		assert_gt(_hull_lost_to_hits(cap), 0.0, "%s is mortal again" % cap.type_id)
		assert_true(Factions.is_known(cap.faction), "%s flies for a game faction" % cap.type_id)


# The hull points `cap` loses to one bolt on its hull and one on every drum, band and gun pair of it.
func _hull_lost_to_hits(cap: CapitalShip) -> float:
	var before: float = cap.damageable.hull.hp
	var bodies: Array[Damageable] = [cap.damageable]
	for rotor: CapitalRotor in cap.rotors:
		bodies.append(rotor.hull)
	for body: Damageable in bodies:
		var at: Vector3 = (body.get_parent() as Node3D).global_position
		body.apply_hit(HitInfo.new(cap.get_instance_id(), 0, &"", 50.0, at, Vector3.ZERO, 0.0, HitInfo.CAUSE_BOLT))
	return before - cap.damageable.hull.hp
