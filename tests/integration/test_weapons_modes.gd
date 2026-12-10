extends WeaponsCase
## PulseCannon, the fire: the modes and their rates, the real physics loop, the muzzle flash, the weapon spec and muzzle
## count, what a bolt carries and the console.


# --- fire modes (AC7) -----------------------------------------------------------------------------------------


func test_alternating_fires_four_hertz_from_alternating_muzzles() -> void:
	_hold_fire_for(2.0)
	assert_eq(fired_muzzles, [0, 1, 0, 1, 0, 1, 0, 1] as Array[int], "8 shots in 2 s, muzzles taking turns")
	assert_eq(_bolts().size(), 8)
	for i: int in range(1, fired_times.size()):
		assert_almost_eq(fired_times[i] - fired_times[i - 1], 0.25, 1e-6, "4 Hz")


func test_alternating_shots_leave_from_their_own_muzzles() -> void:
	# The first two shots, at the ship's pose when each fired (the stand-in is not stepped by physics here).
	_hold_fire_for(0.3)
	var bolts: Array[Projectile] = _bolts()
	assert_eq(bolts.size(), 2)
	for i: int in 2:
		assert_almost_eq(bolts[i].global_position, muzzle_nodes[i].global_position, _vec_tol(1e-4), "shot %d at muzzle %d" % [i, i])
	var apart: float = muzzle_nodes[0].global_position.distance_to(muzzle_nodes[1].global_position)
	assert_gt(apart, 0.5, "the fixture's muzzles are apart")
	assert_almost_eq(bolts[0].global_position.distance_to(bolts[1].global_position), apart, 1e-4,
			"the shots are as far apart as the muzzles")


func test_linked_fires_two_hertz_from_both_muzzles_together() -> void:
	_press_weapon_next()
	_hold_fire_for(2.0)
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.LINKED)
	assert_eq(fired_muzzles, [0, 1, 0, 1, 0, 1, 0, 1] as Array[int], "4 volleys of 2 in 2 s")
	assert_eq(_bolts().size(), 8)
	var volley_times: Array[float] = []
	for i: int in range(0, fired_times.size(), 2):
		assert_almost_eq(fired_times[i], fired_times[i + 1], 1e-9, "both muzzles in the same tick")
		volley_times.append(fired_times[i])
	assert_eq(volley_times.size(), 4)
	for i: int in range(1, volley_times.size()):
		assert_almost_eq(volley_times[i] - volley_times[i - 1], 0.5, 1e-6, "2 Hz")


func test_weapon_next_cycles_modes_and_wraps() -> void:
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.ALTERNATING)
	cmd.weapon_next = true
	cannon.set_combat_command(cmd)
	_tick()
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.LINKED)
	cannon.set_combat_command(cmd)
	_tick()
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.ALTERNATING, "wraps")
	cannon.set_combat_command(cmd)
	_tick()
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.LINKED)


func test_weapon_next_is_an_edge_it_acts_once_per_command() -> void:
	cmd.weapon_next = true
	cannon.set_combat_command(cmd)
	for i: int in 5:
		_tick()  # the same command, no fresh set_combat_command
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.LINKED, "cycled once, not five times")


func test_weapon_next_without_a_command_does_nothing() -> void:
	cannon.set_combat_command(null)
	for i: int in 5:
		_tick()
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.ALTERNATING)
	assert_eq(_bolts().size(), 0)


func test_switching_mode_while_firing_never_raises_the_rate_of_fire() -> void:
	var seconds: float = 6.0
	cmd.fire = true
	for tick: int in roundi(seconds / DT):
		cmd.weapon_next = tick % 7 == 0
		cannon.set_combat_command(cmd)
		_tick()
	var ceiling: int = ceili(seconds / 0.25) + 2
	assert_true(_bolts().size() <= ceiling, "%d projectiles in %.0f s (limit %d)" % [_bolts().size(), seconds, ceiling])
	assert_gt(_bolts().size(), 16, "and it kept firing")


func test_the_cooldown_carries_over_a_mode_switch() -> void:
	cmd.fire = true
	_tick()  # ALTERNATING shot, 0.25 s cooldown
	assert_eq(_bolts().size(), 1)
	cmd.weapon_next = true
	cannon.set_combat_command(cmd)
	cmd.weapon_next = false
	for i: int in 10:  # 0.167 s
		_tick()
	assert_eq(_bolts().size(), 1, "still cooling after the switch")
	for i: int in 5:  # 0.25 s after the shot
		_tick()
	assert_eq(_bolts().size(), 3, "the linked volley comes when the old cooldown ends, not a fresh 0.5 s later")


func test_releasing_the_trigger_stops_the_fire() -> void:
	_hold_fire_for(0.5)
	var count: int = _bolts().size()
	cmd.fire = false
	cannon.set_combat_command(cmd)
	for i: int in 120:
		_tick()
	assert_eq(_bolts().size(), count)


func test_an_unwired_cannon_keeps_its_first_shot() -> void:
	var loose := PulseCannon.new()
	add_child_autofree(loose)
	loose.set_physics_process(false)
	loose.set_combat_command(cmd)
	cmd.fire = true
	loose.step(SimClock.now())  # nothing to shoot from: no spawn, and no error
	assert_eq(loose.gate.cooldown_remaining(SimClock.now()), 0.0, "the gate was not spent")


# --- through the real physics loop ----------------------------------------------------------------------------


func test_physics_process_drives_the_cannon() -> void:
	cannon.set_physics_process(true)
	cmd.fire = true
	cannon.set_combat_command(cmd)
	for i: int in 4:
		await get_tree().physics_frame
	assert_eq(_bolts().size(), 1, "the first shot came out on the first tick, then the (frozen) clock holds the cooldown")
	SimClock.advance(0.3)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_eq(_bolts().size(), 2, "and the next once the cooldown has passed")
	assert_eq(fired_muzzles, [0, 1] as Array[int])


# --- muzzle flash ---------------------------------------------------------------------------------------------


func _flash_under(muzzle: Node3D) -> MuzzleFlash:
	for child: Node in muzzle.get_children():
		if child is MuzzleFlash:
			return child as MuzzleFlash
	return null


func test_each_muzzle_has_a_hidden_flash_quad() -> void:
	for muzzle: Node3D in muzzle_nodes:
		var flash: MuzzleFlash = _flash_under(muzzle)
		assert_not_null(flash, "flash under %s" % muzzle.name)
		assert_false(flash.visible)
		assert_false(flash.is_active())
		assert_true(flash.mesh is QuadMesh)
		assert_eq(flash.mesh.surface_get_material(0).resource_path, MATERIAL_DIR + "muzzle_flash.tres")


func test_a_shot_flashes_its_muzzle_for_50_ms() -> void:
	cmd.fire = true
	_tick()
	var flash: MuzzleFlash = _flash_under(muzzle_nodes[0])
	assert_true(flash.visible and flash.is_active())
	assert_false(_flash_under(muzzle_nodes[1]).visible, "only the muzzle that fired")
	var start_scale: float = flash.scale.x
	flash.advance(0.025)
	assert_true(flash.visible, "still showing at 25 ms")
	assert_gt(flash.scale.x, start_scale, "growing")
	flash.advance(0.024)
	assert_true(flash.visible, "still showing at 49 ms")
	flash.advance(0.002)
	assert_false(flash.visible, "gone after 50 ms")
	assert_false(flash.is_active())


func test_a_linked_volley_flashes_both_muzzles() -> void:
	cannon.gate.cycle_mode()
	cmd.fire = true
	_tick()
	for muzzle: Node3D in muzzle_nodes:
		assert_true(_flash_under(muzzle).visible)


func test_the_flash_rides_with_the_ship() -> void:
	cmd.fire = true
	_tick()
	var flash: MuzzleFlash = _flash_under(muzzle_nodes[0])
	assert_almost_eq(flash.global_position, muzzle_nodes[0].global_position, _vec_tol(1e-4))
	body.global_position += Vector3(100.0, 0.0, 0.0)
	assert_almost_eq(flash.global_position, muzzle_nodes[0].global_position, _vec_tol(1e-4), "a child of the muzzle")


func test_setup_again_replaces_the_flashes() -> void:
	cannon.setup(body, muzzle_nodes, projectiles_node)
	for muzzle: Node3D in muzzle_nodes:
		var flashes: int = 0
		for child: Node in muzzle.get_children():
			if child is MuzzleFlash:
				flashes += 1
		assert_eq(flashes, 1, "one live flash under %s" % muzzle.name)


# --- weapon spec and muzzle count (M2-T02) --------------------------------------------------------------------


func _four_muzzle_cannon(weapon: WeaponSpec) -> PulseCannon:
	var four: Array[Node3D] = []
	for i: int in 4:
		var marker := Marker3D.new()
		marker.name = "ExtraMuzzle%d" % i
		marker.position = Vector3(float(i) - 1.5, 0.0, -2.0)
		body.add_child(marker)
		four.append(marker)
	var four_cannon := PulseCannon.new()
	four_cannon.name = "FourCannon"
	body.add_child(four_cannon)
	four_cannon.set_physics_process(false)
	four_cannon.setup(body, four, projectiles_node, weapon)
	return four_cannon


func test_a_four_muzzle_cannon_cycles_all_four_muzzles() -> void:
	var weapon := WeaponSpec.new()
	weapon.shot_interval_s = 0.2
	var four_cannon: PulseCannon = _four_muzzle_cannon(weapon)
	var combat := CombatCommand.new()
	combat.fire = true
	four_cannon.set_combat_command(combat)
	var seen: Array[int] = []
	four_cannon.projectile_fired.connect(func(index: int, _p: Projectile) -> void: seen.append(index))
	for i: int in 90:
		SimClock.advance(DT)
		four_cannon.step(SimClock.now())
	assert_eq(seen.slice(0, 8), [0, 1, 2, 3, 0, 1, 2, 3])


func test_a_linked_four_muzzle_cannon_fires_all_four_every_four_intervals() -> void:
	var weapon := WeaponSpec.new()
	weapon.shot_interval_s = 0.2
	var four_cannon: PulseCannon = _four_muzzle_cannon(weapon)
	four_cannon.gate.cycle_mode()
	var combat := CombatCommand.new()
	combat.fire = true
	four_cannon.set_combat_command(combat)
	var seen: Array[int] = []
	four_cannon.projectile_fired.connect(func(index: int, _p: Projectile) -> void: seen.append(index))
	SimClock.advance(DT)
	four_cannon.step(SimClock.now())
	assert_eq(seen, [0, 1, 2, 3], "the first volley on the press")
	assert_almost_eq(four_cannon.gate.cooldown_remaining(SimClock.now()), 0.8, 1e-6)


func test_the_weapon_spec_sets_speed_lifetime_and_look() -> void:
	var weapon := WeaponSpec.new()
	weapon.muzzle_speed_mps = 250.0
	weapon.lifetime_s = 2.0
	weapon.bolt_length_m = 3.0
	weapon.bolt_radius_m = 0.1
	var fast: PulseCannon = _four_muzzle_cannon(weapon)
	assert_eq(fast.muzzle_speed_mps, 250.0)
	var combat := CombatCommand.new()
	combat.fire = true
	fast.set_combat_command(combat)
	SimClock.advance(DT)
	fast.step(SimClock.now())
	var bolt: Projectile = _bolts()[0]
	assert_eq(bolt.lifetime_s, 2.0)
	assert_almost_eq(bolt.velocity.length(), (body.linear_velocity + -body.global_basis.z * 250.0).length(), 1e-3)
	var mesh := bolt.get_node("Bolt").get("mesh") as ArrayMesh
	assert_same(mesh, Projectile.bolt_mesh(3.0, 0.1), "the spec's look")
	assert_almost_eq(mesh.get_aabb().size.x, 2.0 * BoltShape.head_radius(0.1), 1e-5)
	assert_almost_eq(mesh.get_aabb().size.y, BoltShape.total_length(3.0, 0.1), 1e-5)
	assert_not_null(mesh.surface_get_material(0), "falls back to the pulse bolt material")


func test_bolts_of_one_look_share_a_mesh() -> void:
	var a: ArrayMesh = Projectile.bolt_mesh(1.5, 0.05)
	var b: ArrayMesh = Projectile.bolt_mesh(1.5, 0.05)
	var c: ArrayMesh = Projectile.bolt_mesh(2.0, 0.05)
	assert_same(a, b)
	assert_ne(a, c)


func test_a_cannon_without_a_spec_uses_the_m1_numbers() -> void:
	assert_eq(cannon.muzzle_speed_mps, 1000.0)
	assert_eq(cannon.gate.interval_s, 0.25)
	assert_eq(cannon.gate.capacitor.capacity, WeaponCapacitor.DEFAULT_CAPACITY)


func test_an_unregistered_cannon_leaves_the_console_alone() -> void:
	var quiet := PulseCannon.new()
	body.add_child(quiet)
	quiet.setup(body, muzzle_nodes, projectiles_node)
	body.remove_child(quiet)
	quiet.free()
	assert_true(DebugConsole.registry.has_provider(&"weapons"), "the registered cannon's provider is untouched")


# --- what a bolt carries for hit detection (M2-T03) -----------------------------------------------------------


func test_a_bolt_knows_its_shooter_faction_damage_and_radius() -> void:
	cannon.setup(body, muzzle_nodes, projectiles_node, null, false, Factions.RAIDERS)
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	assert_eq(bolt.shooter_id, body.get_instance_id())
	assert_eq(bolt.faction, Factions.RAIDERS)
	assert_eq(bolt.damage, WeaponSpec.new().damage)
	assert_eq(bolt.hit_radius_m, WeaponSpec.new().hit_radius_m)
	assert_true(bolt.is_in_group(Projectile.GROUP))


func test_last_step_is_zero_until_the_first_tick_then_velocity_times_delta() -> void:
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	assert_eq(bolt.last_step, Vector3.ZERO, "no tick yet")
	bolt._physics_process(DT)
	assert_almost_eq(bolt.last_step, bolt.velocity * DT, _vec_tol(1e-4))


func test_spend_retires_a_bolt_once() -> void:
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	assert_false(bolt.is_spent())
	bolt.spend()
	bolt.spend()
	assert_true(bolt.is_spent())
	assert_true(bolt.is_queued_for_deletion())


# --- console --------------------------------------------------------------------------------------------------


func test_console_provider_is_registered_with_a_writable_mode() -> void:
	var provider: ConsoleStateProvider = DebugConsole.registry.get_provider(&"weapons")
	assert_not_null(provider, "weapons provider")
	assert_eq(Array(provider.keys()), [&"mode", &"cooldown_s", &"charge"])  # `charge`: M2-T14, see test_weapon_charge.gd
	assert_true(provider.is_writable(&"mode"))
	assert_false(provider.is_writable(&"cooldown_s"))


func test_console_mode_reads_and_writes() -> void:
	assert_eq(_console("get weapons.mode").lines, PackedStringArray(["weapons.mode = alternating"]))
	var result: ConsoleResult = _console("set weapons.mode linked")
	assert_true(result.ok, result.text())
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.LINKED)
	assert_eq(_console("get weapons.mode").lines, PackedStringArray(["weapons.mode = linked"]))
	result = _console("set weapons.mode alternating")
	assert_true(result.ok, result.text())
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.ALTERNATING)


func test_console_mode_rejects_an_unknown_value() -> void:
	var result: ConsoleResult = _console("set weapons.mode burst")
	assert_false(result.ok)
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.ALTERNATING, "unchanged")


func test_console_mode_follows_weapon_next() -> void:
	cmd.weapon_next = true
	cannon.set_combat_command(cmd)
	_tick()
	assert_eq(_console("get weapons.mode").lines, PackedStringArray(["weapons.mode = linked"]))


func test_console_cooldown_counts_down_and_is_read_only() -> void:
	assert_eq(DebugConsole.registry.read("weapons.cooldown_s")["value"], 0.0, "ready")
	cmd.fire = true
	_tick()
	cmd.fire = false
	assert_almost_eq(float(DebugConsole.registry.read("weapons.cooldown_s")["value"]), 0.25, 1e-9)
	SimClock.advance(0.1)
	assert_almost_eq(float(DebugConsole.registry.read("weapons.cooldown_s")["value"]), 0.15, 1e-9)
	assert_string_contains(_console("get weapons.cooldown_s").lines[0], "weapons.cooldown_s = 0.15")
	var result: ConsoleResult = _console("set weapons.cooldown_s 0")
	assert_false(result.ok)
	assert_string_contains(result.error, "read-only")


func test_console_entries_leave_with_the_cannon() -> void:
	body.remove_child(cannon)
	assert_null(DebugConsole.registry.get_provider(&"weapons"), "provider unregistered on exit")
	cannon.free()
	cannon = null
