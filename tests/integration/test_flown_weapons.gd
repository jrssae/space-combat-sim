extends TestSteps
## The weapons of a capital the player flies (Q195): only what is locked ahead fires on the trigger, a mode at a time; the weapon
## button cycles the modes the hull has; what turns by itself fires on its own; the selected target sets where shots cross.

const MODES: Dictionary = {
	&"raider_strike_carrier": [], &"ea_asimov": [],
	&"ea_omega": ["guns", "beams", "missiles"],
	&"ea_nova": ["guns"],
	&"ea_hyperion": ["guns", "beams", "torpedoes"],
	&"centauri_vorchan": ["guns", "mines"],
	&"centauri_vorchan_ii": ["guns", "mines"],
	&"brakiri_avioki": ["guns"], &"centauri_primus": [], &"minbari_sharlin": ["beams"],
	&"isa_whitestar": ["guns", "beams"],
	&"shadow_battlecrab": ["beams"], &"shadow_battlecrab_1500": ["beams"], &"shadow_battlecrab_2000": ["beams"],
}
## How many mounts each mode has on each hull; the rest fire on their own.
const ON_TRIGGER: Dictionary = {
	&"ea_omega": {FlownWeapons.Mode.GUNS: 2, FlownWeapons.Mode.BEAMS: 2, FlownWeapons.Mode.MISSILES: 2, FlownWeapons.Mode.OWN: 20},
	&"ea_nova": {FlownWeapons.Mode.GUNS: 8, FlownWeapons.Mode.OWN: 6},
	&"ea_hyperion": {FlownWeapons.Mode.GUNS: 2, FlownWeapons.Mode.BEAMS: 2, FlownWeapons.Mode.MISSILES: 4, FlownWeapons.Mode.OWN: 6},
	&"centauri_vorchan": {FlownWeapons.Mode.GUNS: 2, FlownWeapons.Mode.OWN: 6},
	&"centauri_vorchan_ii": {FlownWeapons.Mode.GUNS: 2, FlownWeapons.Mode.OWN: 6},
	&"brakiri_avioki": {FlownWeapons.Mode.GUNS: 4, FlownWeapons.Mode.OWN: 4}, &"centauri_primus": {FlownWeapons.Mode.OWN: 8},
	&"minbari_sharlin": {FlownWeapons.Mode.BEAMS: 4, FlownWeapons.Mode.OWN: 15},
	&"isa_whitestar": {FlownWeapons.Mode.GUNS: 2, FlownWeapons.Mode.BEAMS: 3},
	&"shadow_battlecrab": {FlownWeapons.Mode.BEAMS: 1, FlownWeapons.Mode.OWN: 1},
	&"shadow_battlecrab_1500": {FlownWeapons.Mode.BEAMS: 1, FlownWeapons.Mode.OWN: 1},
	&"shadow_battlecrab_2000": {FlownWeapons.Mode.BEAMS: 1, FlownWeapons.Mode.OWN: 1},
}

var main: Main = null


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	if main != null:
		main.debug_fire = false


func _main(ship: StringName) -> FlownCapital:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(3)
	return main.ship as FlownCapital


func _next_mode() -> void:
	(main.input_source as FakeInputSource).hold(InputAdapter.WEAPON_NEXT)
	await _ticks(2)
	(main.input_source as FakeInputSource).release(InputAdapter.WEAPON_NEXT)
	await _ticks(2)


func _guns() -> CapitalGuns:
	return CapitalGuns.of(main.world)


# The weapons `seat`'s own guns fire within `ticks` with the trigger held as `fire` says, weapon -> shots.
func _fired(seat: FlownCapital, ticks: int, fire: bool) -> Dictionary:
	var out: Dictionary = {}
	var note := func(_at: Vector3, weapon: String, ship_id: int) -> void:
		if ship_id == seat.capital.get_instance_id():
			out[weapon] = int(out.get(weapon, 0)) + 1
	_guns().shot_fired.connect(note)
	main.debug_fire = fire
	await _ticks(ticks)
	main.debug_fire = false
	_guns().shot_fired.disconnect(note)
	return out


# Where the guided rounds in flight are, in the frame of `seat`'s capital.
func _rounds(seat: FlownCapital) -> PackedVector3Array:
	var out := PackedVector3Array()
	var to_ship: Transform3D = seat.capital.global_transform.affine_inverse() * main.world.global_transform
	var look: int = BoltMesh.look_for(seat.weapons._shown[FlownWeapons.Mode.MISSILES][0])
	var rows: PackedFloat32Array = SimCore.for_tree(get_tree()).core.bolt_transforms(look, 1.0, 1.0, Basis.IDENTITY, 0, 0.0)
	for k: int in rows.size() / 12:
		if absf(rows[12 * k]) + absf(rows[12 * k + 1]) + absf(rows[12 * k + 2]) > 0.0:  # an empty slot is all zeros
			out.append(to_ship * Vector3(rows[12 * k + 3], rows[12 * k + 7], rows[12 * k + 11]))
	return out


func test_each_hull_has_the_modes_its_weapons_make() -> void:
	for type: StringName in MODES:
		var cap: CapitalShip = CapitalShip.create(type, ShipCatalog.data().faction(type), "T", Vector3.ZERO)
		var weapons := FlownWeapons.new(cap)
		assert_eq(Array(weapons.mode_names()), MODES[type], "%s's modes" % type)
		var counts: Dictionary = {}
		for m: Dictionary in CapitalGunMounts.of_hardpoints(cap.hardpoints(), type):
			var mode: int = FlownWeapons.mode_of_gun(m)
			counts[mode] = int(counts.get(mode, 0)) + 1
		for m: Dictionary in BeamMounts.of_hardpoints(cap.hardpoints(), type):
			var mode: int = FlownWeapons.mode_of_beam(m)
			counts[mode] = int(counts.get(mode, 0)) + 1
		assert_eq(counts, ON_TRIGGER.get(type, {}), "%s: mounts by mode" % type)
		cap.free()
	for type: StringName in FreeFlightShips.types():
		assert_true(MODES.has(type) or not ShipCatalog.is_capital(type), "%s is in this test's table" % type)


func test_the_weapon_button_cycles_the_modes_and_the_hud_names_them() -> void:
	var seat: FlownCapital = await _main(&"ea_omega")
	var seen: Array[String] = []
	for _i: int in 4:
		seen.append(main._build_hud_input().fire_mode)
		await _next_mode()
	assert_eq(seen, ["guns", "beams", "missiles", "guns"] as Array[String])
	assert_true(main._build_hud_input().armed)
	assert_string_contains(_exec("state flown_weapons").text(), "guns, beams, missiles")
	assert_eq(seat.weapons.mode_name(), "beams")


func test_the_locked_guns_fire_only_on_the_trigger() -> void:
	for type: StringName in [&"ea_omega", &"ea_nova", &"centauri_vorchan", &"brakiri_avioki"]:
		var seat: FlownCapital = await _main(type)
		var locked: Array[String] = []
		for m: Dictionary in CapitalGunMounts.of_hardpoints(seat.capital.hardpoints(), type):
			if FlownWeapons.mode_of_gun(m) == FlownWeapons.Mode.GUNS and not locked.has(str(m["weapon"])):
				locked.append(str(m["weapon"]))
		assert_eq(await _fired(seat, 60, false), {}, "%s: nothing without the trigger or an enemy" % type)
		var fired: Dictionary = await _fired(seat, 20, true)
		assert_eq(fired.keys(), locked, "%s: its locked guns, nothing selected" % type)
		main.queue_free()
		await _ticks(2)
	assert_push_error_count(0)


func test_a_turret_fires_by_itself_and_the_beam_mode_leaves_the_guns_quiet() -> void:
	var seat: FlownCapital = await _main(&"ea_omega")
	await _next_mode()
	assert_eq(await _fired(seat, 240, true), {}, "no gun fires in the beam mode")
	assert_gt(CapitalBeams.of(main.world).lines_last, 0, "the beams are on")
	assert_true(_exec("spawn raider").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.ship.reset_to(seat.capital.transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 500.0, -2000.0)))
	assert_gt((await _fired(seat, 240, false)).size(), 0, "its turrets fire at a raider above its bow with the trigger free")


## The selected target sets where the lines cross; with none they are parallel.
func test_the_selected_target_sets_the_crossing() -> void:
	var seat: FlownCapital = await _main(&"ea_nova")
	var cap: CapitalShip = seat.capital
	assert_true(_exec("spawn raider").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.ship.reset_to(cap.transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -3500.0)))
	await _ticks(2)
	for selected: bool in [false, true]:
		if selected:
			assert_true(seat.targeting.select_id(raider.targetable.get_instance_id()))
		else:
			seat.targeting.clear_selection()
		await _ticks(200)
		main.debug_fire = true
		await _ticks(2)
		main.debug_fire = false
		var lines: PackedVector3Array = _guns().crossing_lines(cap, raider.ship if selected else null)
		assert_eq(lines.size(), 32, "eight mounts of two barrels")
		var inward: float = lines[1].dot(cap.global_basis.x)
		assert_eq(absf(inward) > 0.001, selected, "turned in only for a target (%f)" % inward)
		var states: Array = Array(_guns().mounts_of(cap)).map(func(k: int) -> Dictionary: return _guns().state(k))
		for s: Dictionary in states:
			if FlownWeapons.mode_of_gun(s["mount"]) == FlownWeapons.Mode.GUNS:
				assert_eq(int(s["target"]), raider.ship.get_instance_id() if selected else 0, "the mount holds the pilot's target")


## The trigger alone fires the launchers: with nothing selected both of the Omega's, one in each side, send their rounds ahead.
func test_missiles_fly_ahead_with_nothing_selected() -> void:
	var seat: FlownCapital = await _main(&"ea_omega")
	await _next_mode()
	await _next_mode()
	assert_eq(seat.weapons.mode_name(), "missiles")
	assert_eq(seat.targeting.selected_id(), 0)
	main.debug_fire = true
	await _ticks(20)
	main.debug_fire = false
	assert_eq(_guns().missiles_launched, 2, "one from each side")
	assert_lt(seat.weapons.readiness(), 1.0, "then they reload")
	await _ticks(100)
	var rounds: PackedVector3Array = _rounds(seat)
	assert_eq(rounds.size(), 2)
	for at: Vector3 in rounds:
		assert_lt(at.z, 0.0, "ahead: %s" % at)
		assert_lt(absf(at.x) + absf(at.y), absf(at.z), "along the bow: %s" % at)


## A selected enemy is what they steer for, wherever it lies: off the beam or astern.
func test_missiles_steer_for_the_selected_enemy_astern() -> void:
	var seat: FlownCapital = await _main(&"ea_omega")
	await _next_mode()
	await _next_mode()
	assert_true(_exec("spawn raider ai 2500").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.ship.global_position = seat.capital.global_transform * Vector3(200.0, 0.0, 3500.0)
	raider.ship.set_physics_process(false)
	await _ticks(2)
	assert_true(seat.targeting.select_id(raider.targetable.get_instance_id()))
	main.debug_fire = true
	await _ticks(20)
	main.debug_fire = false
	assert_eq(_guns().missiles_launched, 2, "away, though it lies astern of both launchers")
	await _ticks(60)
	var before: PackedVector3Array = _rounds(seat)
	await _ticks(60)
	var after: PackedVector3Array = _rounds(seat)
	assert_gt(after.size(), 0)
	assert_eq(after.size(), before.size())
	for k: int in after.size():
		assert_gt(after[k].z, before[k].z, "flying aft: %s to %s" % [before[k], after[k]])


## The Hyperion's torpedoes are a mode of the trigger too.
func test_torpedoes_fire_with_nothing_selected() -> void:
	var seat: FlownCapital = await _main(&"ea_hyperion")
	await _next_mode()
	await _next_mode()
	assert_eq(seat.weapons.mode_name(), "torpedoes")
	assert_eq(int(_guns().missiles_launched), 0, "none by themselves")
	main.debug_fire = true
	await _ticks(20)
	main.debug_fire = false
	assert_gt(_guns().missiles_launched, 0)


func test_the_vorchan_drops_its_mines_on_the_trigger() -> void:
	var seat: FlownCapital = await _main(&"centauri_vorchan")
	await _next_mode()
	assert_eq(seat.weapons.mode_name(), "mines")
	var field: MineField = MineField.battle(main.world)
	var before: int = int(field.rows.alive_count())
	await _ticks(60)
	assert_eq(int(field.rows.alive_count()), before, "none by itself")
	assert_almost_eq(seat.weapons.readiness(), 1.0, 0.001)
	main.debug_fire = true
	await _ticks(3)
	main.debug_fire = false
	assert_gt(int(field.rows.alive_count()), before, "a drop")
	assert_lt(seat.weapons.readiness(), 0.1, "then it reloads")


## An AI's ship of the same hull keeps everything on its own.
func test_an_ai_ship_has_nothing_on_a_trigger() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	assert_true(_exec("capital spawn ea_omega 6000").ok)
	await _ticks(5)
	var cap: CapitalShip = null
	for node: Node in get_tree().get_nodes_in_group(CapitalShip.GROUP):
		if (node as CapitalShip).type_id == &"ea_omega":
			cap = node as CapitalShip
	assert_not_null(cap)
	assert_null(cap.pilot)
	main.debug_fire = true
	await _ticks(30)
	main.debug_fire = false
	for k: int in _guns().mounts_of(cap):
		assert_eq(int(_guns().state(k)["shots"]), 0, "the player's trigger is not its own")
