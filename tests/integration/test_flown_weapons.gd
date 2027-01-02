extends TestSteps
## The weapons of a capital the player flies (Q195): only what is locked ahead fires on the trigger, a mode at a time; the weapon
## button cycles the modes the hull has; what turns by itself fires on its own; the selected target sets where shots cross.

const MODES: Dictionary = {
	&"raider_strike_carrier": [], &"ea_asimov": [], &"ea_mining_transport": [], &"ea_earthforce_one": [], &"ea_explorer": [],
	&"ea_omega": ["guns", "beams", "missiles"],
	&"ea_nova": ["guns"],
	&"ea_hyperion": ["guns", "beams", "torpedoes"],
	&"ea_warlock": ["beams", "torpedoes"],
	&"centauri_vorchan": ["guns"],
	&"centauri_vorchan_ii": ["guns"],
	&"brakiri_avioki": ["guns"], &"centauri_primus": [], &"centauri_primus_driver": ["mass driver"], &"minbari_sharlin": ["beams"],
	&"isa_whitestar": ["guns", "beams"], &"isa_victory": ["beams", "big gun"],
	&"narn_gquan": ["guns", "beams", "mines"], &"drakh_raider": ["beams"],
	&"drazi_sunhawk": ["guns", "beams", "missiles"],
	&"drazi_warbird": ["guns", "beams", "missiles"],
	&"drazi_stormfalcon": ["guns", "beams"], &"vree_xill": [],
	&"shadow_battlecrab": ["beams", "collapser"], &"shadow_battlecrab_1500": ["beams", "collapser"],
	&"shadow_battlecrab_2000": ["beams", "collapser"], &"shadow_scout": ["guns"],
	&"drakh_carrier": ["beams"], &"vorlon_destroyer": ["beams"], &"vorlon_heavy_cruiser": ["beams"],
	&"varn_exile": ["alternating", "linked"],
}
## How many mounts each mode has on each hull; the rest fire on their own.
const ON_TRIGGER: Dictionary = {
	&"ea_omega": {FlownWeapons.Mode.GUNS: 2, FlownWeapons.Mode.BEAMS: 2, FlownWeapons.Mode.MISSILES: 2, FlownWeapons.Mode.OWN: 20},
	&"ea_nova": {FlownWeapons.Mode.GUNS: 4, FlownWeapons.Mode.OWN: 10},
	&"ea_hyperion": {FlownWeapons.Mode.GUNS: 2, FlownWeapons.Mode.BEAMS: 2, FlownWeapons.Mode.MISSILES: 4, FlownWeapons.Mode.OWN: 6},
	&"ea_warlock": {FlownWeapons.Mode.BEAMS: 2, FlownWeapons.Mode.MISSILES: 2, FlownWeapons.Mode.OWN: 24},
	&"centauri_vorchan": {FlownWeapons.Mode.GUNS: 2, FlownWeapons.Mode.OWN: 6},
	&"centauri_vorchan_ii": {FlownWeapons.Mode.GUNS: 2, FlownWeapons.Mode.OWN: 6},
	&"brakiri_avioki": {FlownWeapons.Mode.GUNS: 4, FlownWeapons.Mode.OWN: 4}, &"centauri_primus": {FlownWeapons.Mode.OWN: 8},
	&"centauri_primus_driver": {FlownWeapons.Mode.OWN: 6},
	&"minbari_sharlin": {FlownWeapons.Mode.BEAMS: 4, FlownWeapons.Mode.OWN: 15},
	&"isa_whitestar": {FlownWeapons.Mode.GUNS: 4, FlownWeapons.Mode.BEAMS: 1},
	&"narn_gquan": {FlownWeapons.Mode.GUNS: 2, FlownWeapons.Mode.BEAMS: 2},
	&"drakh_raider": {FlownWeapons.Mode.BEAMS: 1}, &"vree_xill": {FlownWeapons.Mode.OWN: 15},
	&"drazi_sunhawk": {FlownWeapons.Mode.GUNS: 4, FlownWeapons.Mode.BEAMS: 1, FlownWeapons.Mode.MISSILES: 12},
	&"drazi_warbird": {FlownWeapons.Mode.GUNS: 4, FlownWeapons.Mode.BEAMS: 1, FlownWeapons.Mode.MISSILES: 12},
	&"drazi_stormfalcon": {FlownWeapons.Mode.GUNS: 8, FlownWeapons.Mode.BEAMS: 1},
	&"isa_victory": {FlownWeapons.Mode.BEAMS: 4, FlownWeapons.Mode.MAIN_GUN: 1, FlownWeapons.Mode.OWN: 19},
	&"shadow_battlecrab": {FlownWeapons.Mode.BEAMS: 1, FlownWeapons.Mode.OWN: 1},
	&"shadow_battlecrab_1500": {FlownWeapons.Mode.BEAMS: 1, FlownWeapons.Mode.OWN: 1},
	&"shadow_battlecrab_2000": {FlownWeapons.Mode.BEAMS: 1, FlownWeapons.Mode.OWN: 1},
	&"shadow_scout": {FlownWeapons.Mode.GUNS: 1},
	&"drakh_carrier": {FlownWeapons.Mode.BEAMS: 1, FlownWeapons.Mode.OWN: 6}, &"vorlon_destroyer": {FlownWeapons.Mode.BEAMS: 1},
	&"vorlon_heavy_cruiser": {FlownWeapons.Mode.BEAMS: 1},
	&"varn_exile": {FlownWeapons.Mode.GUNS: 4, FlownWeapons.Mode.OWN: 8},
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
	assert_eq(await _fired(seat, 60, true), {}, "no gun fires in the beam mode")
	assert_gt(CapitalBeams.of(main.world).lines_last, 0, "the beams are on")
	seat.weapons.switch_off()
	assert_true(_exec("spawn raider").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.ship.reset_to(seat.capital.transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 500.0, -2000.0)))
	assert_gt((await _fired(seat, 240, false)).size(), 0, "its turrets fire at a raider above its bow with the trigger free")


func _source() -> FakeInputSource:
	return main.input_source as FakeInputSource


# A shot of a point in space, 60 s long: the controls are held while it plays.
func _still_shot() -> CinematicShot:
	var key := func(t: float) -> Dictionary:
		return {"t": t, "position": {"origin": [0.0, 50.0, 0.0]}, "look_at": {"origin": [500.0, -40.0, 200.0]}}
	return CinematicShot.from_dict(&"still", {"keys": [key.call(0.0), key.call(60.0)]})["shot"]


func _tap_fire() -> void:
	_source().hold(InputAdapter.FIRE)
	await _ticks(3)
	_source().release(InputAdapter.FIRE)
	await _ticks(3)


## A press of the fire button switches the beams on, on any charge, and the next off; an empty beam goes off until a new press.
func test_a_press_switches_the_beams_on_and_the_next_off(p: StringName = use_parameters(
		[&"ea_omega", &"ea_hyperion", &"minbari_sharlin", &"isa_whitestar", &"drakh_raider", &"shadow_battlecrab"])) -> void:
	var seat: FlownCapital = await _main(p)
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	while seat.weapons.mode != FlownWeapons.Mode.BEAMS:
		await _next_mode()
	assert_eq(main._build_hud_input().beams, "off")
	await _tap_fire()
	assert_true(seat.weapons.beams_on(), "on, with the button let go")
	assert_eq(main._build_hud_input().beams, "on")
	assert_eq(beams.lines_last, beams.readiness(seat.capital, FlownWeapons.Mode.BEAMS).size(), "every beam on the trigger is lit")
	await _ticks(60)  # long enough that the few ticks after the next press do not fill it again
	await _tap_fire()
	assert_false(seat.weapons.beams_on())
	assert_eq(beams.lines_last, 0)
	var left: float = seat.weapons.readiness()
	assert_between(left, 0.5, 0.999, "a part of the charge is used")
	assert_true(main._build_hud_input().guns_ready, "any charge will do")
	await _tap_fire()
	assert_true(seat.weapons.beams_on(), "on again before it is full")
	for _i: int in 400:
		await _ticks(1)
		if not seat.weapons.beams_on():
			break
	assert_false(seat.weapons.beams_on(), "used up: off")
	assert_lt(seat.weapons.readiness(), 0.05)
	await _ticks(60)
	assert_false(seat.weapons.beams_on(), "until a new press")
	assert_eq(beams.lines_last, 0)


## The small craft with beams: a press is one beam, with nothing to switch off.
func test_a_fighters_press_fires_one_beam(p: StringName = use_parameters([&"minbari_nial", &"minbari_flyer"])) -> void:
	await _main(p)
	var shots: Array[int] = [0]
	main.cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: shots[0] += 1)
	assert_eq(main._build_hud_input().beams, "", "neither on nor off")
	await _tap_fire()
	await _ticks(30)
	assert_eq(shots[0], 1)
	_source().hold(InputAdapter.FIRE)
	await _ticks(60)
	assert_eq(shots[0], 2, "held for a second: one more")
	_source().release(InputAdapter.FIRE)
	main.queue_free()
	await _ticks(2)


## The diamond stands on what the chosen beam reaches, and on nothing else: the target, led by nothing, and off it past the beam's end.
func test_the_diamond_shows_what_the_chosen_beam_reaches(p: Array = use_parameters([
		[&"ea_omega", 7000.0], [&"minbari_nial", 1500.0], [&"vorlon_fighter", 1500.0]])) -> void:
	var seat: FlownCapital = await _main(p[0])
	if seat != null:
		await _next_mode()
		assert_eq([seat.weapons.mode_name(), seat.weapons.mark_reach_m()], ["beams", p[1]])
	assert_true(_exec("spawn raider 500").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	var ahead := func(share: float) -> void: raider.ship.reset_to(
			main.ship.flown_body().global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -share * float(p[1]))))
	ahead.call(0.8)
	raider.ship.linear_velocity += main.ship.global_basis.x * 80.0
	await _ticks(2)
	assert_true(main.ship.targeting.select_id(raider.targetable.get_instance_id()))
	await _ticks(1)
	var input: HudInput = main._build_hud_input()
	assert_eq([input.marks_target, input.target_in_reach], [true, true], "in reach")
	var f: HudFrame = HudLayout.compute(input)
	assert_true(f.lead_visible)
	assert_almost_eq(f.lead_pos, HudLayout.project(input, input.target.position)["pos"] as Vector2, Vector2.ONE * 0.01, "on the target, not ahead of it")
	ahead.call(1.2)
	await _ticks(1)
	input = main._build_hud_input()
	assert_false(input.target_in_reach, "past its end")
	assert_false(HudLayout.compute(input).lead_visible)
	if seat != null:
		await _next_mode()
		ahead.call(seat.weapons.mark_reach_m() * 0.9 / float(p[1]))
		await _ticks(1)
		assert_true(HudLayout.compute(main._build_hud_input()).lead_visible, "a missile's stands on the target in its range too")
	main.queue_free()
	await _ticks(2)


## What takes the ship out of its pilot's hands switches the beams off, and a button held all through it does not light them again.
func test_a_change_of_mode_a_lock_and_going_away_switch_the_beams_off() -> void:
	var seat: FlownCapital = await _main(&"ea_omega")
	await _next_mode()
	await _tap_fire()
	assert_true(seat.weapons.beams_on())
	await _next_mode()
	assert_eq([seat.weapons.mode_name(), seat.weapons.beams_on(), CapitalBeams.of(main.world).lines_last], ["missiles", false, 0])
	await _next_mode()
	await _next_mode()
	_source().hold(InputAdapter.FIRE)
	await _ticks(3)
	assert_true(seat.weapons.beams_on())
	main.camera_rig.play_shot(_still_shot(), func(_actor: String) -> Variant: return null,
			func(at: PackedFloat64Array) -> Vector3: return Vector3(at[0], at[1], at[2]))
	await _ticks(3)
	assert_true(main.camera_rig.is_playing_shot())
	assert_false(seat.weapons.beams_on(), "off while the controls are held")
	main.camera_rig.stop_shot()
	await _ticks(5)
	assert_false(main.camera_rig.is_playing_shot())
	assert_false(seat.weapons.beams_on(), "a button held all along is no press")
	_source().release(InputAdapter.FIRE)
	await _ticks(2)
	await _tap_fire()
	assert_true(seat.weapons.beams_on())
	seat.set_away(true)
	await _ticks(3)
	seat.set_away(false)
	await _ticks(3)
	assert_false(seat.weapons.beams_on(), "it went away")


## The selected target sets where the lines cross; with none they are parallel.
func test_the_selected_target_sets_the_crossing() -> void:
	var seat: FlownCapital = await _main(&"ea_nova")
	var cap: CapitalShip = seat.capital
	assert_true(_exec("spawn raider").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.ship.reset_to(cap.transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -3500.0)))
	raider.damageable.invulnerable = true  # the pilot's shots meet on it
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
		assert_eq(lines.size(), 16, "four mounts of two barrels")
		var inward: float = lines[1].dot(cap.global_basis.x)
		assert_eq(absf(inward) > 0.001, selected, "turned in only for a target (%f)" % inward)
		var states: Array = Array(_guns().mounts_of(cap)).map(func(k: int) -> Dictionary: return _guns().state(k))
		for s: Dictionary in states:
			if FlownWeapons.mode_of_gun(s["mount"]) == FlownWeapons.Mode.GUNS:
				assert_eq(int(s["target"]), raider.ship.get_instance_id() if selected else 0, "the mount holds the pilot's target")


# How far ahead of `cap` the lines of what is on the trigger in weapon mode `mode` cross on its middle line for `target`, m, each barrel's
# or lens's.
func _crossings(cap: CapitalShip, mode: FlownWeapons.Mode, target: Node3D) -> Array[float]:
	var into: Transform3D = cap.global_transform.affine_inverse()
	var lines: PackedVector3Array = _guns().crossing_lines(cap, target) if mode == FlownWeapons.Mode.GUNS \
			else CapitalBeams.of(main.world).crossing_lines(cap, target)
	var out: Array[float] = []
	for k: int in range(0, lines.size(), 2):
		var at: Vector3 = into * lines[k]
		var way: Vector3 = into.basis * lines[k + 1]
		if absf(at.x) > 1.0:
			out.append(INF if absf(way.x) < 1e-6 else -(at.z - at.x / way.x * way.z))
	return out


## A raider flying round the ship at one distance, from dead ahead to abeam, leaves the crossing where it is, and the sight with it.
func test_the_crossing_is_at_the_targets_distance_wherever_it_flies(
		p: Array = use_parameters([[&"brakiri_avioki", "guns"], [&"ea_omega", "guns"], [&"ea_omega", "beams"]])) -> void:
	var seat: FlownCapital = await _main(p[0])
	var cap: CapitalShip = seat.capital
	while seat.weapons.mode_name() != p[1]:
		await _next_mode()
	assert_true(_exec("spawn raider").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	assert_true(seat.targeting.select_id(raider.targetable.get_instance_id()))
	for deg: float in [0.0, 30.0, 60.0, 85.0, 170.0]:
		var at: Vector3 = Vector3(0.0, 0.0, -3000.0).rotated(Vector3.UP, deg_to_rad(deg))
		raider.ship.reset_to(cap.global_transform * Transform3D(Basis(Vector3.UP, deg_to_rad(deg + 90.0)), at))
		await _ticks(60)
		var away: float = raider.ship.global_position.distance_to(cap.global_position)
		var crossings: Array[float] = _crossings(cap, seat.weapons.mode, raider.ship)
		assert_gt(crossings.size(), 1)
		for m: float in crossings:
			if deg < 90.0:
				assert_almost_eq(m, away, 30.0, "%s, %s: %.0f degrees off the bow" % [p[0], p[1], deg])
			else:
				assert_eq(m, INF, "one astern: parallel")
		if deg < 90.0:
			assert_almost_eq(seat.weapons.crossing(), Vector2(away, 1.0), Vector2(30.0, 0.001), "the sight is told the same")
			var local: Vector3 = cap.global_transform.affine_inverse() * seat.weapons.sight_point()
			assert_almost_eq(local, Vector3(0.0, 0.0, -away), Vector3(0.1, 0.1, 30.0), "on the bow's line")
		else:
			assert_eq(seat.weapons.crossing(), Vector2.ZERO)


## Shots at a raider that flees meet at it when they arrive, a beam where it is; taking it and losing it slides the sight, never throws it.
func test_the_crossing_leads_a_raider_that_flees_and_the_sight_slides_onto_it(
		p: Array = use_parameters([[&"ea_nova", "guns"], [&"ea_omega", "beams"]])) -> void:
	var seat: FlownCapital = await _main(p[0])
	var cap: CapitalShip = seat.capital
	while seat.weapons.mode_name() != p[1]:
		await _next_mode()
	assert_true(_exec("spawn raider").ok)
	await _ticks(2)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	raider.ship.reset_to(cap.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -3000.0)))
	raider.ship.set_assist(false)
	raider.ship.linear_velocity = cap.linear_velocity - cap.global_basis.z * 300.0
	await _ticks(2)
	var last: Vector3 = _sight(seat)
	for k: int in 120:
		if k == 0:
			assert_true(seat.targeting.select_id(raider.targetable.get_instance_id()))
		elif k == 80:
			seat.targeting.clear_selection()
		await _ticks(1)
		var sight: Vector3 = _sight(seat)
		# On the screen it moves as 1 / its distance does.
		assert_lt(absf(1.0 / sight.length() - 1.0 / last.length()), 0.00015, "tick %d: no jump" % k)
		last = sight
		if k == 70:
			var away: float = raider.ship.global_position.distance_to(cap.global_position)
			var spec: WeaponSpec = seat.weapons.lead_spec()
			for m: float in _crossings(cap, seat.weapons.mode, raider.ship):
				var flight_s: float = (m - 400.0) / spec.aim_speed_mps() if spec != null else 0.0
				var there: float = away + (raider.ship.linear_velocity - cap.linear_velocity).length() * flight_s
				assert_almost_eq(m, there, 60.0, "%s: at the raider when the shot arrives" % [p])
				assert_true(spec == null or m > away + 400.0, "well past where it is now")
	assert_almost_eq(last, Vector3(0.0, 0.0, -seat.weapons._shots_reach_m()), Vector3.ONE * 0.5, "back on the nose axis, at the end of their reach")


# Where the sight stands, in the ship's frame.
func _sight(seat: FlownCapital) -> Vector3:
	return seat.capital.global_transform.affine_inverse() * seat.weapons.sight_point()


## The trigger alone fires the launchers: with nothing selected two presses send a round ahead from each of the Omega's, one in each side.
func test_missiles_fly_ahead_with_nothing_selected() -> void:
	var seat: FlownCapital = await _main(&"ea_omega")
	await _next_mode()
	await _next_mode()
	assert_eq(seat.weapons.mode_name(), "missiles")
	assert_eq(seat.targeting.selected_id(), 0)
	await _tap_fire()
	await _tap_fire()
	assert_lt(seat.weapons.readiness(), 1.0, "the pause between two")
	await _ticks(20)
	assert_eq(_guns().missiles_launched, 2, "one from each side")
	assert_eq(seat.weapons.tubes(), Vector3i(2, 4, 38))
	await _ticks(300)  # out of the tubes in the sides, then round to the bow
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
	await _tap_fire()
	await _tap_fire()
	await _ticks(20)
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
	assert_eq(_guns().missiles_launched, 1, "one a press, however long it is held")


func test_mines_drop_astern_on_the_trigger() -> void:
	var seat: FlownCapital = await _main(&"narn_gquan")
	while seat.weapons.mode_name() != "mines":
		await _next_mode()
	var field: MineField = MineField.battle(main.world)
	var before: int = int(field.rows.alive_count())
	await _ticks(60)
	assert_eq(int(field.rows.alive_count()), before, "none by itself")
	assert_almost_eq(seat.weapons.readiness(), 1.0, 0.001)
	main.debug_fire = true
	await _ticks(3)
	main.debug_fire = false
	assert_gt(int(field.rows.alive_count()), before, "a drop")
	var cap: CapitalShip = seat.capital
	for slot: int in field.capacity:
		if field.is_alive(slot):
			var info: Array = field.rows.info(slot)
			var away: Vector3 = (info[5] as Vector3) - (cap.linear_velocity - main.world.rest_velocity())
			assert_almost_eq((away * cap.global_basis).z, 22.0, 3.0, "it falls behind the ship, %s" % away)
			assert_gt((((info[4] as Vector3) + field.global_position) * cap.global_transform).z, 0.0, "from its stern")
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


## A Drazi hawk's twelve racks are one weapon: a press is one missile, however long it is held, and the next press the next one.
func test_a_press_is_one_missile_on_a_drazi_hawk(type: StringName = use_parameters([&"drazi_sunhawk", &"drazi_warbird"])) -> void:
	var seat: FlownCapital = await _main(type)
	while seat.weapons.mode_name() != "missiles":
		await _next_mode()
	assert_eq(seat.weapons.readiness(), 1.0)
	var launched := func() -> int: return _guns().missiles_launched
	_source().hold(InputAdapter.FIRE)
	await _ticks(3)
	assert_eq(launched.call(), 1, "one goes at once")
	assert_lt(seat.weapons.readiness(), 0.2, "the gauge fills up for the next")
	await _ticks(150)
	assert_eq(launched.call(), 1, "and none follows while it is held")
	assert_eq(seat.weapons.readiness(), 1.0)
	_source().release(InputAdapter.FIRE)
	await _ticks(2)
	for k: int in 3:
		await _tap_fire()
		await _ticks(70)
		assert_eq(launched.call(), 2 + k)
