extends HangarRecallCase
## The Vorlon heavy cruiser's six fighters: the skin of its side lobes opens for them, three a side, their petals folded; the whole wing goes out,
## comes home and goes out again with nobody scratched, and the skin closes without a trace each time.

const TYPE: StringName = &"vorlon_heavy_cruiser"


func _openings() -> Vector2:
	return cap.hull_piece.skin_opening


func _open_doors() -> int:
	return cap.bay_doors.values().filter(func(door: BayDoorNode) -> bool: return door.amount > 0.0).size()


# Until the last door has shut and been drawn so.
func _shut() -> void:
	await _fly(40.0, func() -> bool: return _open_doors() == 0)
	for _i: int in 3:
		await get_tree().process_frame


func test_the_whole_wing_goes_out_comes_home_and_goes_out_again() -> void:
	await _start(TYPE)
	assert_eq(_openings(), Vector2.ZERO, "nothing shows at rest")
	assert_eq(cap.hangar.fighters_aboard(), 6)
	for k: int in 2:
		assert_eq(wings.launch(), 6, "round %d" % k)
		var widest: Array[Vector2] = [Vector2.ZERO]
		await _fly(240.0, func() -> bool:
			widest[0] = widest[0].max(_openings())
			return not cap.hangar.is_launching())
		assert_eq(widest[0], Vector2.ONE, "both sides opened")
		assert_eq(cap.hangar.out_count(), 6, "all six out")
		await _shut()
		assert_eq(_openings(), Vector2.ZERO, "the skin closes behind them")
		await _fly(40.0, func() -> bool: return wings.formed_up().x == wings.formed_up().y)
		assert_true(bool(wings.give(-1, Order.RECALL)["ok"]))
		await _fly(300.0, func() -> bool: return cap.hangar.out_count() == 0)
		assert_eq([cap.hangar.fighters_aboard(), cap.hangar.out_count()], [6, 0], "round %d: every one is home" % k)
		await _shut()
		assert_eq(_openings(), Vector2.ZERO)
	assert_eq(rams, PackedStringArray(), "none scratched")


func test_they_leave_with_their_petals_folded() -> void:
	await _start(TYPE)
	assert_eq(wings.launch(), 6)
	var seen: Array[int] = [0]
	var unfolded: Array[int] = [0]
	await _fly(120.0, func() -> bool:
		for craft: Ship in _craft_in_a_mouth():
			seen[0] += 1
			unfolded[0] += int(not WingFoldNode.of(craft).is_folded())
		return not cap.hangar.is_launching())
	assert_gt(seen[0], 0, "fighters passed the openings")
	assert_eq(unfolded[0], 0, "every one folded until it was clear")


# The craft within a craft's length of an opening, on their way through it.
func _craft_in_a_mouth() -> Array[Ship]:
	var out: Array[Ship] = []
	for entry: Dictionary in cap.hangar.craft_out():
		var craft: Ship = entry["ship"]
		var at: Vector3 = cap.to_local(craft.global_position)
		for door: BayDoorNode in cap.bay_doors.values():
			if at.distance_to(door.position) < 20.0:
				out.append(craft)
	return out
