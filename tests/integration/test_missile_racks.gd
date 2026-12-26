extends GutTest
## The Thunderbolt's missiles in the real main scene: one more choice of the player's weapon switch, each hanging under the wing until it
## is fired at the selected target; the HUD counts them; empty racks are passed by; a repair in the dock hangs none back, a new ship has them all; a
## capital's interceptors shoot them down. The kernel's own rules are `capital_gun_kernels/tests/racked.rs`; brains': `test_missile_rack_threads`.

const TYPE: StringName = &"ea_thunderbolt"
const ROUNDS: int = 6
const SPEED_UP: float = 4.0
## The raiders stand this far above the nose, m: a marker buoy lies dead ahead, and a missile would strike it.
const CLEAR_M: float = 700.0

var main: Main
var source: FakeInputSource
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.player_ship = TYPE
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	DebugConsole.flags.invulnerable = false


func _rack() -> MissileRack:
	return main.combatant.missiles


func _skipped() -> bool:
	if _rack() == null or _rack().multimesh.mesh == null:
		pending("%s's missile is not generated (scripts/gen_assets.sh)" % TYPE)
		return true
	return false


func _press(action: StringName) -> void:
	source.hold(action)
	await wait_physics_frames(2)
	source.hold(action, 0.0)
	await wait_physics_frames(2)


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


# A raider capital of `type`, `ahead_m` along the player's nose, a little above it, broadside on, holding still and holding its fire, but for its
# interceptors when they are `awake`.
func _raider(type: StringName, ahead_m: float, awake: bool) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, Factions.RAIDERS, "Raider", rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	var basis: Basis = nose.rotated(nose.y, 0.5 * PI)
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m + nose.y * CLEAR_M), basis)
	cap.set_course(-basis.z, rest)
	CapitalBeams.of(main.world).hold(cap, true)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	guns.hold(cap, true)
	guns.hold_interceptors(cap, not awake)
	cap.damageable.invulnerable = true
	return cap


func _select(cap: CapitalShip) -> void:
	await wait_physics_frames(4)
	for node: Node in cap.find_children("*", "Targetable", true, false):
		if main.ship.targeting.select_id(node.get_instance_id()):
			return
	fail_test("the raider can be selected")


func test_the_switch_reaches_them_all_six_leave_and_only_a_new_ship_has_them_again() -> void:
	if _skipped():
		return
	var cap: CapitalShip = _raider(&"ea_omega", 2500.0, false)
	if cap == null:
		return
	await _select(cap)
	var rack: MissileRack = _rack()
	var cannon: PulseCannon = main.combatant.cannon
	assert_eq([rack.left, rack.multimesh.visible_instance_count], [ROUNDS, ROUNDS], "one at every station")
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.LINKED, "its nine guns together to begin with")
	await _press(&"weapon_next")
	assert_true(rack.selected, "after the linked guns come the missiles")
	await _press(&"weapon_next")
	assert_false(rack.selected, "and after them the guns again")
	assert_eq(cannon.gate.mode, PulseCannonGate.Mode.ALTERNATING)
	await _press(&"weapon_next")
	await _press(&"weapon_next")
	assert_true(rack.selected, "round the switch once more")

	var struck: Array[int] = [0]
	cap.section_hit.connect(func(_section: String, info: HitInfo) -> void:
		struck[0] += 1 if info.shooter_id == main.ship.get_instance_id() else 0)
	var bolts: Array[int] = [0]
	cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: bolts[0] += 1)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	for k: int in ROUNDS:
		assert_eq(guns.racks.launched, k, "a round for each press, and none for holding on")
		source.hold(&"fire")
		await _fly(MissileRack.RELOAD_S + 0.3)
		source.hold(&"fire", 0.0)
		await wait_physics_frames(2)
		assert_eq([rack.left, rack.multimesh.visible_instance_count], [ROUNDS - 1 - k, ROUNDS - 1 - k], "one less under the wings")
	assert_eq(guns.racks.launched, ROUNDS)
	assert_eq(bolts[0], 0, "no gun fires while the missiles are chosen, nor for the press that sent the last one")
	assert_false(rack.selected, "empty: the trigger is the guns' again")
	await _fly(12.0, func() -> bool: return struck[0] >= ROUNDS)
	assert_gte(struck[0], ROUNDS, "every one finds the selected target and its warhead lands")

	for k: int in 2:
		await _press(&"weapon_next")
		assert_false(rack.selected, "the switch passes empty racks by")
	DockingPassage._restore(main.combatant)
	assert_eq([rack.left, rack.multimesh.visible_instance_count], [0, 0], "the dock has none for it")
	main.respawn()
	assert_eq([rack.left, rack.multimesh.visible_instance_count], [ROUNDS, ROUNDS], "a new ship has them all")
	if cannon.gate.mode != PulseCannonGate.Mode.LINKED:
		await _press(&"weapon_next")
	await _press(&"weapon_next")
	assert_true(rack.selected, "and the switch reaches them again")
	await _press(&"fire")
	assert_eq(rack.left, ROUNDS - 1, "ready at once")


func test_the_hud_counts_them_and_the_console_refills() -> void:
	if _skipped():
		return
	var input: HudInput = main._build_hud_input()
	assert_eq([input.missiles_left, input.missiles_chosen], [ROUNDS, false])
	assert_string_ends_with(HudLayout.compute(input).charge_text, "MSL %d" % ROUNDS, "counted beside the guns' charge")
	await _press(&"weapon_next")
	await _press(&"fire")
	input = main._build_hud_input()
	assert_eq([input.missiles_left, input.missiles_chosen, input.fire_mode], [ROUNDS - 1, true, MissileRack.MODE_NAME])
	assert_eq(HudLayout.compute(input).charge_text, "MISSILES  %d" % (ROUNDS - 1))
	assert_lt(input.charge_fraction, 1.0, "the bar is the next one's")
	assert_eq(input.weapon_speed_mps, 0.0, "a guided round shows no lead")
	var told: ConsoleResult = DebugConsole.registry.execute("missiles refill")[0]
	assert_true(told.ok, "the console hangs them back")
	assert_eq(_rack().left, ROUNDS)


func test_a_capitals_interceptors_shoot_them_down() -> void:
	if _skipped():
		return
	var cap: CapitalShip = _raider(&"ea_omega", 2500.0, true)
	if cap == null:
		return
	await _select(cap)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	guns.reset_stats()
	await _press(&"weapon_next")
	for k: int in ROUNDS:
		await _press(&"fire")
		await _fly(MissileRack.RELOAD_S)
	await _fly(12.0, func() -> bool: return guns.downed[2] > 0)
	gut.p("six missiles at an Omega: %d launched, %d shot down" % [guns.racks.launched, guns.downed[2]])
	assert_eq(guns.racks.launched, ROUNDS)
	assert_gt(guns.downed[2], 0, "its batteries take one at least")
