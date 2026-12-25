extends GutTest
## What a carrier that swings round does not touch (`CarrierSpare`): a craft coming home, by its hull and by the parts that turn on it.


func test_neither_the_hull_nor_its_turning_parts_touch_a_craft_coming_home_until_it_is_let_go() -> void:
	var world := WorldFrame.new()
	add_child_autofree(world)
	var cap: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.EARTH_ALLIANCE, "SPARE", Vector3.ZERO)
	world.spawn(cap, world.to_universe(Vector3.ZERO))
	var craft: Ship = Ship.create(load("res://assets/ships/starfury_aurora.tres") as ShipSpec, world)
	world.spawn(craft, world.to_universe(Vector3(0.0, 2000.0, 0.0)))
	assert_gt(cap.rotors.size(), 0, "it has turning parts")
	var entry: Dictionary = {"ship": craft, "flying": true, "returning": true}
	var held: Dictionary = {craft.get_instance_id(): entry}
	for again: int in 2:
		CarrierSpare.apart(held, cap)
	assert_eq(craft.get_collision_exceptions().size(), 1 + cap.rotors.size(), "the hull and each turning part")
	for rotor: CapitalRotor in cap.rotors:
		assert_has(craft.get_collision_exceptions(), rotor)
	craft.remove_collision_exception_with(cap)  # the dock's own part, as it lets go
	CarrierSpare.together(craft, entry, {})
	assert_eq(craft.get_collision_exceptions().size(), 0, "and it touches them all again")
