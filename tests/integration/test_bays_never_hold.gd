extends DockCase
## No hull with a bay waits for the craft in it, calm or in a fight: with a visitor resting in its berth or on its way out, and with its
## own fighters leaving, it takes its course at once.


func test_it_turns_at_once_whoever_uses_its_bay(type: StringName = use_parameters(bay_hulls())) -> void:
	var cap: CapitalShip = await spawn_ship(type)
	if cap.dock != null:
		for port: int in range(cap.dock.ports.collar_count(), cap.dock.ports.count()):
			var fits: Array = Array(cap.dock.ports.crafts[port]).filter(func(craft: String) -> bool:
				return cap.dock.refusal_for(ShipCatalog.entry_text(StringName(craft), "asset"), false, port).is_empty())
			if not cap.dock.is_taken(port) and not fits.is_empty():
				var guest: Combatant = put(cap, port, 0.0, StringName(fits[0]))
				if guest != null:
					cap.dock._mate(cap.dock._entry_of(guest.ship))
	if cap.hangar != null:
		cap.hangar.stock_from_loadout()
		cap.hangar.launch_fighters(0, 4)
	await fly(1.0)
	var busy: bool = cap.hangar != null and cap.hangar.is_launching() or cap.dock != null and cap.dock.docked_count() > 0
	var before: Basis = cap.global_basis
	cap.set_course(before.y, main.world.rest_velocity() + before.y * 50.0)
	var held: Array[int] = [0]
	var watch: Callable = func() -> bool:
		held[0] += 1 if cap.stands_open() else 0
		return false
	await fly(2.0, watch)
	gut.p("%s: busy %s, %.1f deg in 2 s" % [type, busy, turned_deg(cap, before)])
	assert_gt(turned_deg(cap, before), 1.0, "calm")
	hit(cap)
	await fly(2.0, watch)
	assert_eq(held[0], 0, "nothing holds it")


func test_its_brain_flies_on_while_its_fighters_launch() -> void:
	var cap: CapitalShip = await spawn_ship(&"ea_omega")
	cap.release_helm()
	cap.hangar.stock_from_loadout()
	var foe: CapitalShip = CapitalShip.create(&"ea_omega", Factions.RAIDERS, "Foe", main.world.rest_velocity())
	foe.tier_exempt = true
	main.world.spawn(foe, main.world.to_universe(cap.global_position + cap.global_basis.x * 14000.0), cap.global_basis)
	var states: Dictionary[StringName, bool] = {}
	var turned: Array[float] = [0.0]
	var before: Basis = cap.global_basis
	await fly(12.0, func() -> bool:
		if cap.hangar.is_launching():
			states[CapitalBrains.of(main.world).brain_state(cap).get("state", &"")] = true
			turned[0] = maxf(turned[0], turned_deg(cap, before))
		return false)
	assert_false(states.is_empty(), "it launched")
	assert_does_not_have(states, &"launch", "no state of its own for that: %s" % [states])
	assert_gt(turned[0], 5.0, "it comes round to its enemy meanwhile")
