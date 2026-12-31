extends GutTest
## Whose turn it is behind the main menu: bays and flybys alternate whatever the order, the bays come in rounds of all four in an order
## that is new each time, and that holds past a view that cannot be built and over a mission.

const SEEDS: int = 200


func _turns(first: StringName, from_seed: int) -> MenuViewTurns:
	var rng := RandomNumberGenerator.new()
	rng.seed = from_seed
	return MenuViewTurns.new(first, false, rng)


# The views shown from the first on, `count` after it, passing over the `broken` ones.
func _walk(turns: MenuViewTurns, count: int, broken: Array[StringName] = []) -> Array[StringName]:
	var out: Array[StringName] = []
	for k: int in count + 1:
		for id: StringName in turns.opening():
			if not broken.has(id):
				turns.show(id)
				out.append(id)
				break
	return out


static func _only(seen: Array[StringName], bays: bool) -> Array[StringName]:
	return seen.filter(func(id: StringName) -> bool: return MenuViewPick.is_bay(id) == bays)


func test_bays_and_flybys_alternate_in_whole_rounds() -> void:
	for from_seed: int in SEEDS:
		var first: StringName = MenuViewPick.IDS[from_seed % MenuViewPick.IDS.size()]
		var seen: Array[StringName] = _walk(_turns(first, from_seed), 32)
		assert_eq(seen[0], first)
		var wrong: PackedStringArray = []
		for k: int in range(1, seen.size()):
			if MenuViewPick.is_bay(seen[k]) == MenuViewPick.is_bay(seen[k - 1]):
				wrong.append("%s then %s" % [seen[k - 1], seen[k]])
		var bays: Array[StringName] = _only(seen, true)
		for k: int in range(1, bays.size()):
			if bays[k] == bays[k - 1]:
				wrong.append("%s twice running" % bays[k])
		for k: int in range(0, bays.size() - 3, 4):
			for id: StringName in MenuViewPick.BAYS:
				if not bays.slice(k, k + 4).has(id):
					wrong.append("round %d without %s" % [k / 4, id])
		var flybys: Array[StringName] = _only(seen, false)
		for k: int in range(1, flybys.size()):
			if flybys[k] == flybys[k - 1]:
				wrong.append("%s twice running" % flybys[k])
		assert_eq(wrong, PackedStringArray(), "seed %d: %s" % [from_seed, seen])


func test_every_launch_and_every_round_has_an_order_of_its_own() -> void:
	var orders: Dictionary = {}
	var flybys_first: Dictionary = {}
	var same_again: int = 0
	for from_seed: int in SEEDS:
		var seen: Array[StringName] = _walk(_turns(MenuViewPick.HALL_ALPHA, from_seed), 15)
		var bays: Array[StringName] = _only(seen, true)
		orders[str(bays.slice(0, 4))] = true
		same_again += int(bays.slice(0, 4) == bays.slice(4, 8))
		flybys_first[seen[1]] = int(flybys_first.get(seen[1], 0)) + 1
	assert_eq(orders.size(), 6, "after Alpha the other three come in every order there is")
	assert_lt(same_again, SEEDS / 5, "the next round is shuffled anew")
	for id: StringName in MenuViewPick.FLYBYS:
		assert_gt(int(flybys_first.get(id, 0)), SEEDS / 4, "%s is often the first" % id)


func test_the_next_view_is_known_ahead() -> void:
	var turns: MenuViewTurns = _turns(MenuViewPick.SEASON_4, 7)
	turns.show(MenuViewPick.SEASON_4)
	for _k: int in 20:
		var ahead: StringName = turns.following()[0]
		assert_eq(turns.following()[0], ahead, "asking changes nothing")
		assert_eq(turns.opening()[0], ahead, "a player back from a mission sees it too")
		turns.show(ahead)


func test_a_view_that_cannot_be_built_leaves_the_bays_apart() -> void:
	for from_seed: int in SEEDS:
		var broken: StringName = MenuViewPick.IDS[from_seed % MenuViewPick.IDS.size()]
		var seen: Array[StringName] = _walk(_turns(MenuViewPick.HALL_ALPHA, from_seed), 24, [broken])
		var bays: Array[StringName] = _only(seen, true)
		var wrong: int = 0
		for k: int in range(1, seen.size()):
			wrong += int(MenuViewPick.is_bay(seen[k]) == MenuViewPick.is_bay(seen[k - 1]))
		for k: int in range(1, bays.size()):
			wrong += int(bays[k] == bays[k - 1])
		assert_eq(wrong, 0, "seed %d without %s: %s" % [from_seed, broken, seen])
		for id: StringName in MenuViewPick.BAYS:
			assert_true(id == broken or bays.has(id), "%s is seen" % id)


func test_a_view_asked_for_stays() -> void:
	var turns := MenuViewTurns.new(MenuViewPick.HALL_ZETA, true)
	assert_eq(turns.opening(), [MenuViewPick.HALL_ZETA] as Array[StringName])
	turns.show(MenuViewPick.HALL_ZETA)
	assert_eq(turns.opening(), [MenuViewPick.HALL_ZETA] as Array[StringName])
	assert_eq(turns.following(), [MenuViewPick.HALL_ZETA] as Array[StringName])


func test_the_order_leaves_the_games_random_numbers_alone() -> void:
	seed(706)
	var expected: int = randi()
	seed(706)
	_walk(MenuViewTurns.at_launch([]), 20)
	assert_eq(randi(), expected)
	randomize()
