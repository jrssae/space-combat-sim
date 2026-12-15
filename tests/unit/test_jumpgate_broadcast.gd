extends GutTest
## The jumpgate prop (M6-T14, AC8): its beacon is heard 1 000 km out as a nav buoy's is, it locks on as a prop, and its vortex
## and points come from the generated hardpoints.

var _holder: Node3D


func before_each() -> void:
	_holder = Node3D.new()
	add_child_autofree(_holder)


func _gate() -> Jumpgate:
	var gate: Jumpgate = Jumpgate.create("JUMPGATE")
	_holder.add_child(gate)
	return gate


func test_the_gate_broadcasts_to_1000_km() -> void:
	var gate: Jumpgate = _gate()
	assert_eq(gate.targetable.broadcast_range_m, 1.0e6)
	assert_eq(gate.targetable.broadcast_range_m, NavBuoy.BROADCAST_RANGE_M, "as far as a nav beacon")
	assert_true(Targetable.broadcasters().has(gate.targetable), "listed with the broadcasters the AI hears")
	assert_eq(gate.targetable.kind, Targetable.Kind.PROP)
	assert_eq(gate.targetable.display_name, "JUMPGATE")


func test_the_player_can_select_it_from_999_km_but_not_1001() -> void:
	var gate: Jumpgate = _gate()
	var system := TargetingSystem.new()
	system.set_candidates([gate.targetable.to_target_info()] as Array[TargetInfo])
	assert_eq(system.in_range(gate.global_position + Vector3(0.0, 0.0, 999000.0)).size(), 1)
	assert_eq(system.in_range(gate.global_position + Vector3(0.0, 0.0, 1001000.0)).size(), 0)


func test_its_points_and_vortex_come_from_the_hardpoints() -> void:
	var gate: Jumpgate = _gate()
	assert_almost_eq(gate.radius_m, gate.fit.mouth_radius_m, 0.1, "ships pass within the vortex's rim")
	assert_between(gate.radius_m, 700.0, 800.0, "inside the top and bottom arms, 800 m out")
	assert_gt(gate.fit.mouth_half_width_m, gate.radius_m, "the mouth is an ellipse, wider than tall")
	assert_eq(gate.arrival_forward, Vector3.FORWARD, "arrivals leave along -Z")
	assert_eq(gate.departure_forward, Vector3.BACK, "departures fly in along +Z")
	assert_lt(gate.departure_point.z, -1000.0, "the departure point is well in front")
	assert_eq(gate.activation_glows.multimesh.instance_count, 44, "a glow per fin-station lamp (40) and per back end (4)")
	assert_gt(gate.collision_body.get_child_count(), 40, "a box per truss and fin")
	assert_almost_eq(gate.vortex.position.z, gate.fit.mouth_z_m, 0.01, "the mouth at the arms' front ends")
	assert_almost_eq(gate.fit.depth_m, 1200.0, 0.01, "the funnel runs back to their back ends")
	assert_false(gate.vortex.is_in_group(WorldFrame.SHIFTABLE_GROUP), "it moves with the gate")
	assert_false(gate.vortex.is_active())
	assert_true(gate.open_vortex(JumpVortex.Direction.ARRIVAL))
	assert_false(gate.open_vortex(JumpVortex.Direction.DEPARTURE), "one direction per opening")
	gate.vortex.advance(0.3)
	gate.update_activation()
	assert_true(gate.activation_glows.visible, "the lamps always burn")
	assert_gt(gate.activation_level(0), GateActivation.HOLD_LEVEL, "the front station has flashed")
	assert_eq(gate.activation_level(4), GateActivation.STEADY_LEVEL, "the back one has not yet")
	gate.vortex.update_visuals()
	assert_false(gate.vortex.funnel.visible, "no funnel during the activation")
	gate.vortex.advance(gate.vortex.timing.open_at_s - 0.3)
	assert_true(gate.vortex.is_open_for(JumpVortex.Direction.ARRIVAL))
	gate.vortex.update_visuals()
	gate.update_activation()
	assert_true(gate.vortex.funnel.visible)
	assert_eq(gate.activation_level(0), GateActivation.STEADY_LEVEL, "the lamps back to their steady burn once it is open")
	assert_eq(gate.vortex.funnel.scale, Vector3(gate.fit.mouth_half_width_m, gate.fit.mouth_radius_m, gate.fit.depth_m))
	gate.vortex.close()
	gate.vortex.advance(VortexTiming.CLOSE_S + 0.01)
	gate.vortex.update_visuals()
	assert_eq(gate.vortex.phase_name(), "end_flash", "folded back to the centre, it flashes there")
	assert_false(gate.vortex.funnel.visible, "no funnel left in the closing flash")
	assert_true(gate.vortex.flash_quad.visible)
	gate.vortex.advance(VortexTiming.END_FLASH_S)
	assert_false(gate.vortex.is_active(), "gone once the flash is out")
	assert_false(gate.vortex.funnel.visible)


func test_a_budgeted_gate_brings_its_waiting_ships_through_a_few_a_tick() -> void:
	# After M6-T23: the bench's gate spreads a wave over ticks; with no budget every waiting ship comes through at once.
	var gate: Jumpgate = _gate()
	var placed: Array[int] = [0]
	assert_true(gate.open_vortex(JumpVortex.Direction.ARRIVAL))
	gate.vortex.advance(gate.vortex.timing.open_at_s + 0.01)
	assert_true(gate.vortex.is_open_for(JumpVortex.Direction.ARRIVAL))
	for i: int in 3:
		gate.traffic.ask_arrival(func() -> void: placed[0] += 1)
	assert_eq(placed[0], 3, "no budget: each through as soon as asked")
	gate.arrivals_per_tick = 4
	await get_tree().physics_frame
	for i: int in 10:
		gate.traffic.ask_arrival(func() -> void: placed[0] += 1)
	assert_eq(placed[0], 3 + 4, "four this tick")
	assert_eq(gate.pending_arrivals(), 6, "the rest wait")
	await get_tree().physics_frame  # this resumes as a tick starts, before the gate's step in it
	await get_tree().physics_frame
	assert_eq(placed[0], 3 + 8, "four more the next")
	await get_tree().physics_frame
	assert_eq(placed[0], 3 + 10, "and the last two")
	assert_eq(gate.arrived, 13)
