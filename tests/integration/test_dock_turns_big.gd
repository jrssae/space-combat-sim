extends GutTest
## The big carriers turn hard at one moment after another of a recall (as in `test_dock_turns`), every wing out: nobody is hit until the hull
## has long steadied. That all of them come home through hard turns is `test_hangar_recall_omega`'s and `test_hangar_recall`'s.


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return FullTests.skip_reason()


func _nobody_hit(type: StringName) -> void:
	for from: float in [13.0, 20.5]:
		var turns: Array = DockTurnCase.half_turns(from, 1.5, 5)
		var end: Dictionary = await DockTurnCase.fly(self, type, turns, 42.0)
		for k: int in turns.size():
			var what: String = "%s, %s from %.1f s on" % [type, turns[k][0], turns[k][1]]
			assert_gt(int(end["out"][k]), 0, what)
			assert_eq(end["rams"][k], [], what)
			assert_eq(end["lost"][k], 0, what)


func test_an_omega() -> void:
	await _nobody_hit(&"ea_omega")


# The bow of so long a hull sweeps through a fighter at its mouth before the turn is too fast for its fighters to follow.
func test_an_omega_as_its_fighters_reach_the_mouth() -> void:
	var turns: Array = DockTurnCase.half_turns(15.6, 0.1, 9)
	var end: Dictionary = await DockTurnCase.fly(self, &"ea_omega", turns, 19.0)
	for k: int in turns.size():
		assert_eq(end["rams"][k], [], "%s from %.1f s on" % [turns[k][0], turns[k][1]])


func test_a_nova() -> void:
	await _nobody_hit(&"ea_nova")


func test_a_sharlin() -> void:
	await _nobody_hit(&"minbari_sharlin")


func test_a_gquan() -> void:
	await _nobody_hit(&"narn_gquan")
