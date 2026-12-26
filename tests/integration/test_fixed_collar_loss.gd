extends DockCase
## A docking collar that is part of the hull (the Asimov's and the mining transport's four, the Hyperion's one) goes with the section that
## holds it, as the White Star's hidden one does: a craft on it or on its lane is free and unhurt, one on its way there is told why, nobody
## is sent to it any more, and the ship waits for none of them.

const FIXED: Array[StringName] = [&"ea_asimov", &"ea_hyperion", &"ea_mining_transport"]
const LOST: String = "the docking collar is lost"


# What a craft asking for a collar of `cap` is told once they are gone; a ship without its bridge has no power either.
static func _refused(cap: CapitalShip) -> String:
	return "Host has no power" if cap.is_hulk() else "Host has lost its docking collar"


func test_a_craft_on_the_collar_drifts_free_and_nobody_comes_after(type: StringName = use_parameters(FIXED)) -> void:
	var cap: CapitalShip = await spawn_ship(type)
	if cap == null:
		return
	assert_null(cap.dock.collars.nodes[0], "its collar is part of the hull")
	var mated: Combatant = put(cap, 0)
	var why: Array[String] = []
	var coming: Combatant = main.ship_docks.send_craft(cap.dock, &"ea_shuttle", mini(1, cap.dock.ports.collar_count() - 1), why)
	assert_not_null(coming, "a second one is sent (it waits where there is one collar): %s" % [why])
	if mated == null or coming == null:
		return
	await fly(1.0)
	assert_eq([cap.dock.docked_count(), cap.dock.entries().size()], [1, 2])
	var said: Dictionary[Ship, String] = {}
	cap.dock.gave_up.connect(func(craft: Ship, reason: String) -> void: said[craft] = reason)
	var section: String = cap.dock.collars._sections[0]
	blow(cap, section)
	assert_true(cap.damage.sections[section].lost(), "%s is shot off" % section)
	await wait_physics_frames(3)
	assert_eq(cap.dock.entries().size(), 0, "the ship holds nobody")
	assert_eq(said, {coming.ship: LOST} as Dictionary[Ship, String], "the one on its way is told why")
	for c: Combatant in [mated, coming] as Array[Combatant]:
		assert_false(c.driver.in_passage, "its pilot has it")
		assert_false(c.ship.get_collision_exceptions().has(cap), "and it is solid again")
	assert_eq([cap.dock.collars.holds_ship(), DockCollars.clear_to_jump(cap), cap.dock.collars.cast_offs], [false, true, 0], "nobody to wait for")
	assert_eq(cap.dock.refusal(mated.ship), _refused(cap))
	assert_null(main.ship_docks.send_craft(cap.dock, &"ea_shuttle", 0, why), "nobody is sent to it")
	assert_eq(why, [_refused(cap)] as Array[String])
	assert_eq(cap.dock.free_count(), 0)
	await fly(10.0)
	assert_eq([mated.damageable.hull.fraction(), coming.damageable.hull.fraction()], [1.0, 1.0], "without a scratch")
	assert_false(touches(cap, mated.ship), "clear of the hull")


func test_a_craft_on_its_way_in_or_out_on_the_lane_is_free_too(out_m: float = use_parameters([4.0, 60.0])) -> void:
	var cap: CapitalShip = await spawn_ship(&"ea_asimov")
	if cap == null:
		return
	var leaving: Combatant = put(cap, 0)
	var coming: Combatant = put(cap, 1, out_m)
	if leaving == null or coming == null:
		return
	assert_eq(cap.dock.undock(leaving.ship), "")
	await fly(0.5)
	assert_eq(cap.dock.entries().size(), 2)
	blow(cap, "face")
	await wait_physics_frames(3)
	assert_eq(cap.dock.entries().size(), 0)
	await fly(10.0)
	for c: Combatant in [leaving, coming] as Array[Combatant]:
		assert_eq(c.damageable.hull.fraction(), 1.0, "unhurt")
		assert_false(touches(cap, c.ship))


func test_whole_again_it_takes_craft_again() -> void:
	var cap: CapitalShip = await spawn_ship(&"ea_mining_transport")
	if cap == null:
		return
	var section: CapitalSection = cap.damage.sections["face"]
	section.state = CapitalSection.State.DESTROYED
	assert_eq(cap.dock.refusal_for("ea_shuttle", true), "Host has lost its docking collar")
	section.state = CapitalSection.State.INTACT
	assert_eq(cap.dock.refusal_for("ea_shuttle", true), "")
	assert_eq(cap.dock.free_count(), 4)


func test_every_collar_names_a_section_of_its_hull() -> void:
	for type: StringName in collar_hulls():
		var cap: CapitalShip = await spawn_ship(type)
		if cap == null:
			return
		for port: int in cap.dock.ports.collar_count():
			assert_true(cap.damage.sections.has(cap.dock.collars._sections[port]), "%s: %s" % [type, cap.dock.ports.names[port]])
		cap.leave_play()
