extends FleetCase
## Carriers that come, fight and leave or die, one after another: the fighters built for one serve the next, so the ship pool never grows past
## the most craft that were in play or aboard at once, and a craft handed on is like one just built.

## What comes, one after another: each fleet's carriers.
const FLEETS: Array[Array] = [["ea_hyperion"], ["ea_nova"], ["ea_omega"], ["ea_nova", "ea_hyperion"], ["ea_omega"], ["ea_hyperion"], ["ea_nova"],
		["ea_omega"], ["ea_nova", "ea_hyperion"], ["ea_omega"]]
const FURY: StringName = &"starfury_ally"
## One with a wing's marks, one with missiles, one whose wings fold.
const HANDED_ON: Array[StringName] = [FURY, &"ea_thunderbolt", &"ea_atmo_shuttle"]

var _most: int = 0  # the most of them in play or aboard at once so far


func _carriers(types: Array) -> Dictionary:
	var capitals: Array = []
	for k: int in types.size():
		capitals.append({"type": types[k], "offset": [3000.0 * k, 0, 0]})
	return {"faction": "earth_alliance", "capitals": capitals}


# Where the `k`th fleet comes: near enough to the player that its bays work (a far carrier launches nobody), clear of the last one's wreck.
func _spot(k: int) -> Vector3:
	return Vector3(5000.0, 1500.0 * (k % 4), 0.0).rotated(Vector3.UP, 0.3 * TAU * k)


# The craft of `type` in play and aboard the carriers of `group`, now.
func _there(group: FleetGroup, type: StringName) -> int:
	var n: int = main.ships.alive(type).size()
	for ship: CapitalShip in group.hulls():
		if is_instance_valid(ship) and ship.hangar != null and not JumpCapability.is_destroyed(ship):
			n += int(ship.hangar.count_aboard().get(type, 0))
	return n


# Flies on for `seconds`, or until `done`, counting.
func _watch(group: FleetGroup, seconds: float, done: Callable = func() -> bool: return false) -> void:
	await _fly(seconds, func() -> bool:
		_most = maxi(_most, _there(group, FURY))
		return done.call())


# Whether every carrier of `group` has two of its craft or more in flight.
func _all_have_craft_out(group: FleetGroup) -> bool:
	return group.capitals.all(func(ship: CapitalShip) -> bool: return ship.hangar.out_count() > 1)


func test_ten_fleets_of_carriers_take_no_more_fighters_than_were_ever_there_at_once() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var own: int = main.ships.pool_size(FURY)
	var in_play: int = main.ships.alive(FURY).size()
	var sizes: Array[int] = []
	var nodes: Array[int] = []
	for k: int in FLEETS.size():
		var group: FleetGroup = _add(_carriers(FLEETS[k]), FleetData.PLACED, _spot(k), &"", &"hold")
		await _watch(group, 1.0)
		for ship: CapitalShip in group.capitals:
			assert_gt(ship.hangar.launch_wing(), 0, "fleet %d: %s sends a wing" % [k, ship.type_id])
		await _watch(group, 60.0, _all_have_craft_out.bind(group))
		assert_true(_all_have_craft_out(group), "fleet %d has craft out" % k)
		for ship: CapitalShip in group.capitals:
			assert_eq(ship.hangar.refused, 0, "fleet %d: no launch of %s went without a craft" % [k, ship.type_id])
			for lost: Dictionary in ship.hangar.craft_out().slice(0, 1):
				(lost["combatant"] as Combatant).damageable.kill()  # one is lost in the fight
			if k % 2 == 1:
				ship.damageable.kill()  # every other fleet dies, the rest leave
		await _watch(group, 1.0)
		FleetRelease.take_back(spawner, group)
		await _fly(0.5)
		assert_eq(main.ships.alive(FURY).size(), in_play, "fleet %d is gone" % k)
		sizes.append(main.ships.pool_size(FURY))
		nodes.append(main.ships.get_child_count())
	gut.p("own %d, most at once %d, pool after each fleet %s, ships' nodes %s" % [own, _most, sizes, nodes])
	assert_lte(sizes.back(), own + _most - in_play, "the scenario's own and no more than were there at once: %s" % [sizes])
	assert_eq(nodes.back(), nodes[2], "nor a node more once the biggest had come: %s" % [nodes])


func test_a_craft_flies_on_for_its_new_carrier_when_its_last_one_is_freed() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var hangars: Array[CapitalHangar] = []
	for k: int in 2:
		var group: FleetGroup = _add(_carriers(["ea_nova"]), FleetData.PLACED, _spot(k), &"", &"hold")
		await _fly(1.0)
		hangars.append(group.capitals[0].hangar)
		hangars[k].launch_wing()
		await _fly(60.0, func() -> bool: return hangars[k].queued_count() == 0)
		assert_eq(hangars[k].out_count(), 12, "carrier %d has its first wing out" % k)
		if k == 0:
			FleetRelease.take_back(spawner, group)
			assert_eq(hangars[0].out_count(), 0, "the first forgets those it had out")
			assert_eq(main.ships.free_count(FURY), 24, "and all its ships stand by for the next")
	await _fly(FleetRelease.FREE_AFTER_S + 5.0)
	assert_false(is_instance_valid(hangars[0]), "the first is freed")
	assert_eq(main.ships.pool_size(FURY), 24, "both flew the same ships")
	assert_eq([hangars[1].out_count(), hangars[1].count_aboard()[FURY]], [12, 12], "and the second still has every one of its own")
	assert_eq(main.ships.alive(FURY).size(), 12)


func test_two_carriers_at_once_have_a_ship_for_each_craft_aboard_and_others_take_none_of_them() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var ships: ShipPool = main.ships
	assert_eq(ships.reserve(FURY, 2), 2, "two for whoever asks")
	var one := PoolHolder.new({FURY: 3})
	var two := PoolHolder.new({FURY: 4})
	ships.hold_for(one)
	ships.hold_for(two)
	assert_eq([ships.ready_for_holders(), ships.ready_for_holders()], [7, 0], "each has its own, once")
	assert_eq([ships.free_count(FURY), ships.parked_count(FURY)], [2, 9])
	var loose: Array[Combatant] = [_taken(null), _taken(null)]
	assert_null(_taken(null), "a third would be a carrier's")
	two.aboard[FURY] -= 1
	assert_not_null(_taken(two), "which has it")
	assert_eq(ships.ready_for_holders(), 0, "those in flight are not built again")
	ships.release(loose[0])
	assert_eq(ships.free_count(FURY), 1, "one of the two is back for the next who asks")
	ships.let_go_of(one)
	assert_eq(ships.free_count(FURY), 4, "a carrier that is gone leaves its ships")
	var three := PoolHolder.new({FURY: 3})
	ships.hold_for(three)
	assert_eq(ships.ready_for_holders(), 0, "to the next one")
	assert_eq(ships.free_count(FURY), 1)


# A ship of `type` out of the pool beside the player, one of `holder`'s when there is one.
func _taken(holder: Object, type: StringName = FURY, called: String = "ALPHA 7") -> Combatant:
	return main.ships.acquire(called, main.world.to_universe(main.ship.global_position + Vector3(900.0, 0.0, 0.0)), Basis.IDENTITY,
			main.world.rest_velocity(), AiPilot.new(), type, holder)


# All of `c` that its last life could have changed.
func _state(c: Combatant) -> Dictionary:
	var fold: WingFoldNode = WingFoldNode.of(c.ship)
	return {"name": c.display_name, "side": c.faction, "shown side": c.targetable.transponder, "hull": c.damageable.hull.fraction(),
			"zones": c.damageable.zone_severities(), "marks": c.ship.livery.describe() if c.ship.livery != null else "none",
			"missiles": c.missiles.left if c.missiles != null else -1, "fleet wing": c.get_meta(FleetWings.WING_META, ""), "home": c.home,
			"wings folded": fold.amount if fold != null else 0.0, "lights": c.ship.running_lights, "exempt": c.ship.tier_exempt}


# A life that leaves its traces on `c`.
func _live(c: Combatant) -> void:
	HangarCraft.give_faction(c, Factions.RAIDERS)
	c.targetable.disguise_as(&"narn_regime")
	c.ship.set_livery(null)
	c.set_meta(FleetWings.WING_META, "REDS")
	c.home = &"b5"
	c.ship.running_lights = false
	c.ship.tier_exempt = true
	if c.missiles != null:
		c.missiles.left = 0
	var fold: WingFoldNode = WingFoldNode.attach(c.ship)
	if fold != null:
		fold.snap(true)
	var hit := HitInfo.new()
	hit.damage = 10.0
	c.damageable.apply_hit(hit)


func test_a_craft_handed_on_is_like_one_just_built() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var ships: ShipPool = main.ships
	for type: StringName in HANDED_ON:
		var one := PoolHolder.new({type: 1})
		ships.hold_for(one)
		ships.ready_for_holders()
		var c: Combatant = _taken(one, type)
		var fresh: Dictionary = _state(c)
		main.services.wings.join("REDS", c)
		if type == &"ea_thunderbolt":
			assert_gt(c.missiles.left, 0)
		_live(c)
		var used: Dictionary = _state(c)
		assert_ne(used, fresh, "%s has lived" % type)
		ships.release(c)
		ships.let_go_of(one)
		var next := PoolHolder.new({type: 1})
		ships.hold_for(next)
		assert_eq(ships.ready_for_holders(), 0, "%s: the next carrier needs none built" % type)
		assert_eq(_taken(next, type), c, "%s: it has this one, within the same tick" % type)
		assert_eq(_state(c), fresh, "%s: as good as new" % type)
		for wing: Wing in main.services.wings.wings:
			assert_false(wing.leader == c or wing.members().has(c), "%s: and in none of its last life's wings" % type)
		ships.release(c)
		ships.let_go_of(next)
