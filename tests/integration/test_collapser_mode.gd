extends GateQueueCase
## The vortex collapser as a weapon mode of the battlecrab the player flies, on the real main scene: the weapon button picks it, the fire button
## sends the ball to the opening the selected ship goes out by (its own point, another ship's, the gate's vortex), and the HUD's row says why not.

const CRAB: StringName = &"shadow_battlecrab"

var collapser: JumpCollapser


func _fly_crab(local: Vector3) -> void:
	await _start(CRAB, local)
	main.combatant.damageable.invulnerable = true
	main.ship.targeting.clear_selection()
	CapitalBeams.of(main.world).hold(_crab(), true)
	collapser = JumpCollapser.of(main.world)


func _crab() -> CapitalShip:
	return (main.ship as FlownCapital).capital


func _press(action: StringName, from_keyboard: bool = false) -> void:
	(main.input_source as FakeInputSource).hold(action, 1.0, from_keyboard)
	await _ticks(2)
	(main.input_source as FakeInputSource).release(action)
	await _ticks(2)


# The HUD's row, read anew.
func _row() -> Dictionary:
	await _ticks(int(OwnShipOrders.STATUS_EVERY_S * 60.0) + 2)
	return main._build_hud_input().ship_rows[-1]


func _raider(label: String, at: Vector3) -> CapitalStandin:
	var ship: CapitalStandin = CapitalStandin.create(&"cruiser", Factions.RAIDERS, label, main.world.rest_velocity())
	main.world.spawn(ship, main.world.to_universe(_crab().global_transform * at), _crab().global_basis)
	return ship


# `ship`'s own way out, `ahead_m` before its bow.
func _open_point(ship: CapitalStandin, ahead_m: float) -> JumpVortex:
	var bow: Vector3 = -ship.global_basis.z
	var xform := Transform3D(Basis.looking_at(-bow, ship.global_basis.y), ship.global_position + bow * ahead_m)
	var point: JumpVortex = CapitalBrains.of(main.world)._jump_pool().open_with(xform, VortexFit.new(150.0, 400.0),
			JumpVortex.Direction.DEPARTURE, JumpPointPool.BY_RULE, ship)
	point.hold_range_m = 1.0e6
	return point


func test_the_buttons_fire_it_at_the_targets_own_point_which_collapses() -> void:
	await _fly_crab(Vector3(9000.0, 5000.0, -9000.0))
	var prey: CapitalStandin = _raider("PREY", Vector3(0.0, 0.0, -4000.0))
	await _ticks(10)
	assert_true(main.ship.targeting.select_by_name("PREY"))
	var point: JumpVortex = _open_point(prey, 400.0)
	await _press(InputAdapter.FIRE)
	assert_eq(collapser.shots().size(), 0, "the beams are chosen")
	await _press(InputAdapter.WEAPON_NEXT, true)
	var input: HudInput = main._build_hud_input()
	assert_eq([(main.ship as FlownCapital).weapons.mode_name(), input.fire_mode], ["collapser", "collapser"])
	assert_string_starts_with(str((await _row())["state"]), "READY   JUMP POINT 4.")
	await _press(InputAdapter.FIRE)
	assert_eq(collapser.shots().size(), 1)
	if collapser.shots().is_empty():
		return
	assert_same(collapser.shots()[0].vortex, point)
	assert_eq((await _row())["state"], "CHARGES")
	await _fly(20.0, func() -> bool: return collapser.collapses > 0)
	assert_eq([collapser.fired_count, collapser.hits, collapser.collapses], [1, 1, 1])
	assert_string_starts_with(str((await _row())["state"]), "RECHARGES 5")
	await _press(InputAdapter.FIRE)
	assert_eq(collapser.shots().size(), 0, "not before it is ready again")
	await _press(InputAdapter.WEAPON_NEXT)
	assert_eq((main.ship as FlownCapital).weapons.mode_name(), "beams", "and round again")


func test_a_target_that_flies_to_a_friends_point_draws_the_shot_there() -> void:
	await _fly_crab(Vector3(9000.0, 5000.0, -9000.0))
	var opener: CapitalStandin = _raider("OPENER", Vector3(3000.0, 0.0, -5000.0))
	var nearer: CapitalStandin = _raider("NEARER", Vector3(0.0, 1500.0, -2500.0))
	var prey: CapitalStandin = _raider("PREY", Vector3(3000.0, 600.0, -3500.0))
	await _ticks(10)
	var point: JumpVortex = _open_point(opener, 400.0)
	_open_point(nearer, 400.0)
	CarrierJumps.attach(main.world).send_through_point(prey, point, func(_b: Node3D) -> void: pass)
	assert_true(main.ship.targeting.select_by_name("PREY"))
	await _press(InputAdapter.WEAPON_NEXT)
	await _press(InputAdapter.FIRE, true)
	assert_eq(collapser.shots().size(), 1)
	if collapser.shots().size() == 1:
		assert_same(collapser.shots()[0].vortex, point, "its friend's, not the nearest")


func test_a_target_that_leaves_by_the_gate_draws_the_shot_into_its_vortex() -> void:
	await _fly_crab(Vector3(4000.0, 2500.0, -1500.0))
	var ship: Ship = _freighter("prey", Vector3(0.0, 0.0, -2500.0))
	await _ticks(10)
	assert_true(main.ship.targeting.select_id(Targetable.of(ship).get_instance_id()))
	await _press(InputAdapter.WEAPON_NEXT)
	assert_eq((await _row())["state"], "GATE NOT OPEN")
	await _press(InputAdapter.FIRE)
	assert_eq(collapser.shots().size(), 0)
	await _fly(100.0, func() -> bool: return gate.vortex.is_active())
	assert_string_starts_with(str((await _row())["state"]), "READY   GATE ")
	await _press(InputAdapter.FIRE)
	assert_eq(collapser.shots().size(), 1)
	await _fly(60.0, func() -> bool: return collapser.collapses > 0)
	assert_eq(collapser.collapses, 1)
	assert_gt(gate.out_left_s(), 25.0, "the gate is out of action")


func test_the_row_says_why_it_cannot_be_fired_and_the_button_fires_nothing() -> void:
	await _fly_crab(Vector3(9000.0, 5000.0, -9000.0))
	assert_ne(str((await _row_or_none()).get("label", "")), "COLLAPSER", "no row while the beams are chosen")
	await _press(InputAdapter.WEAPON_NEXT)
	assert_eq([(await _row())["label"], (await _row())["state"]], ["COLLAPSER", "NO TARGET"])
	await _press(InputAdapter.FIRE)
	var prey: CapitalStandin = _raider("PREY", Vector3(0.0, 0.0, -9000.0))
	await _ticks(10)
	assert_true(main.ship.targeting.select_by_name("PREY"))
	assert_eq((await _row())["state"], "TARGET USES NO JUMP POINT")
	await _press(InputAdapter.FIRE)
	_open_point(prey, 400.0)
	assert_eq((await _row())["state"], "OUT OF REACH   9.4 OF 9 KM")
	await _press(InputAdapter.FIRE)
	assert_eq([collapser.shots().size(), collapser.fired_count], [0, 0])


func _row_or_none() -> Dictionary:
	await _ticks(2)
	var rows: Array[Dictionary] = main._build_hud_input().ship_rows
	return rows[-1] if not rows.is_empty() else {}


func test_a_key_and_a_pad_button_reach_the_mode_and_its_trigger() -> void:
	for action: StringName in [InputAdapter.WEAPON_NEXT, InputAdapter.FIRE]:
		var kinds: Array[String] = []
		for event: InputEvent in InputMap.action_get_events(action):
			kinds.append("pad" if event is InputEventJoypadButton or event is InputEventJoypadMotion else "hand")
		assert_true(kinds.has("pad") and kinds.has("hand"), "%s: %s" % [action, kinds])
