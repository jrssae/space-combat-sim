extends GutTest
## Lance weapons (M10-T58, Q122): the Minbari Nial and Flyer fire green beam pulses instead of bolts, 1.5 km long, at the
## bolts' rate and damage. The spec's rules, what a pilot aims and opens fire by, and the line `BeamDraw` shows.

const NIAL: String = "res://assets/weapons/nial_fusion.tres"
const FLYER: String = "res://assets/weapons/minbari_flyer_plasma.tres"
const VORLON: String = "res://assets/weapons/vorlon_fighter_lance.tres"
const RANGE_M: float = 1500.0


func _spec(path: String) -> WeaponSpec:
	return load(path) as WeaponSpec


func test_both_minbari_craft_fire_green_lances_of_one_and_a_half_kilometres() -> void:
	for path: String in [NIAL, FLYER]:
		var weapon: WeaponSpec = _spec(path)
		assert_true(weapon.is_lance(), path)
		assert_eq(weapon.beam_range_m, RANGE_M, path)
		assert_almost_eq(weapon.beam_on_s, 0.1, 1e-6, "%s: a short pulse" % path)
		assert_gt(weapon.bolt_color.g, 3.0 * weapon.bolt_color.r, "%s: green" % path)
		assert_gt(weapon.bolt_color.g, 3.0 * weapon.bolt_color.b, "%s: green" % path)
	assert_eq(_spec(ShipCatalog.spec_for(&"minbari_nial").weapon.resource_path), _spec(NIAL))
	assert_eq(_spec(ShipCatalog.spec_for(&"minbari_flyer").weapon.resource_path), _spec(FLYER))


# Lances, big ships' beams and whatever is added to the faction's list: each is green, and so is its core where it has a color of its own.
func test_every_minbari_beam_is_green() -> void:
	var beams: int = 0
	for faction: Dictionary in JsonFile.object_if_any("res://data/factions.json")["factions"]:
		if faction["id"] != "minbari":
			continue
		for id: String in faction["weapons"]:
			var weapon: WeaponSpec = WeaponSpec.of_weapon(StringName(id))
			if weapon.beam_kind == WeaponSpec.BEAM_NONE:
				continue
			beams += 1
			for color: Color in [weapon.bolt_color, weapon.beam_core_color, weapon.beam_flash_color]:
				if color.a > 0.0:
					assert_gt(color.g, maxf(color.r, color.b), "%s: %s" % [id, color])
	assert_gte(beams, 4, "the Sharlin's two, the Nial's and the Flyer's")


# Q122: the damage a shot and the rate are the bolts' (the numbers before the change), so each hull's damage per second holds.
func test_the_damage_and_the_rate_are_the_bolts() -> void:
	var nial: WeaponSpec = _spec(NIAL)
	assert_eq([nial.damage, nial.shot_interval_s, nial.convergence_range_m], [14.0, 0.1, 800.0])
	assert_eq([nial.capacitor_capacity, nial.capacitor_cost_per_shot], [200.0, 14.0])
	var flyer: WeaponSpec = _spec(FLYER)
	assert_eq([flyer.damage, flyer.shot_interval_s], [10.0, 0.125])
	assert_eq([flyer.capacitor_capacity, flyer.capacitor_cost_per_shot, flyer.capacitor_recharge_per_s], [200.0, 14.0, 50.0])


func test_no_other_weapon_is_a_lance() -> void:
	var lances: Array[String] = []
	for file: String in DirAccess.get_files_at(WeaponSpec.WEAPON_DIR):
		var path: String = "%s/%s" % [WeaponSpec.WEAPON_DIR, file.trim_suffix(".remap")]
		var weapon := load(path) as WeaponSpec if path.ends_with(".tres") else null
		if weapon != null and weapon.is_lance():
			lances.append(path)
	lances.sort()
	assert_eq(lances, [FLYER, NIAL, VORLON], "the other fighters keep their bolts, the capitals their own beams")
	var bolt := _spec("res://assets/weapons/pulse_cannon_ef.tres")
	assert_eq([bolt.aim_speed_mps(), bolt.aim_lifetime_s(), bolt.fire_reach_m()], [bolt.muzzle_speed_mps, bolt.lifetime_s, INF])


# The pilot and the HUD lead with a shot that crosses the whole reach in one tick and goes no farther.
func test_a_lance_is_aimed_with_next_to_no_lead_and_ends_at_its_reach() -> void:
	var weapon: WeaponSpec = _spec(NIAL)
	assert_almost_eq(weapon.aim_speed_mps() * weapon.aim_lifetime_s(), RANGE_M, 1e-6)
	assert_eq(weapon.fire_reach_m(), RANGE_M)
	var target_velocity := Vector3(300.0, 0.0, 0.0)
	var near: Dictionary = InterceptMath.solve(Vector3.ZERO, Vector3.ZERO, Vector3(0.0, 0.0, -1400.0), target_velocity,
			weapon.aim_speed_mps(), weapon.aim_lifetime_s())
	assert_true(bool(near["ok"]), "inside its reach")
	assert_lt((near["lead_point"] as Vector3).distance_to(Vector3(0.0, 0.0, -1400.0)), 5.0, "a crossing target is led by its move in one tick at most")
	var bolt: Dictionary = InterceptMath.solve(Vector3.ZERO, Vector3.ZERO, Vector3(0.0, 0.0, -1400.0), target_velocity,
			weapon.muzzle_speed_mps, weapon.lifetime_s)
	assert_gt((bolt["lead_point"] as Vector3).distance_to(Vector3(0.0, 0.0, -1400.0)), 400.0, "where its bolts were led by hundreds of metres")
	var far: Dictionary = InterceptMath.solve(Vector3.ZERO, Vector3.ZERO, Vector3(0.0, 0.0, -1600.0), Vector3.ZERO,
			weapon.aim_speed_mps(), weapon.aim_lifetime_s())
	assert_false(bool(far["ok"]), "no solution past its reach")


# The AI's rule: a pilot never opens fire from beyond its lance's reach, whatever its tactics say; a bolt's tactics hold.
func test_a_pilot_opens_fire_only_within_the_lances_reach() -> void:
	var tactics := load("res://assets/ai/starfury_tactics.tres") as RaiderTactics
	assert_gt(tactics.fire_range_m, RANGE_M, "the Minbari pilots' tactics reach farther than the lance")
	const FIRE_RANGE: int = 4
	assert_eq(AiPilot.native_tactics(tactics, _spec(NIAL).fire_reach_m())[FIRE_RANGE], RANGE_M)
	assert_eq(AiPilot.native_tactics(tactics)[FIRE_RANGE], tactics.fire_range_m, "a bolt gun's is untouched")
	var close := load("res://assets/ai/raider_tactics.tres") as RaiderTactics
	assert_eq(AiPilot.native_tactics(close, RANGE_M)[FIRE_RANGE], close.fire_range_m, "tactics inside the reach are kept")
	var a: PackedFloat64Array = AiPilot.native_tactics(tactics, RANGE_M)
	var b: PackedFloat64Array = AiPilot.native_tactics(tactics)
	a[FIRE_RANGE] = b[FIRE_RANGE]
	assert_eq(a, b, "nothing else changes")


func test_a_lance_is_drawn_riding_with_its_ship_until_its_pulse_ends() -> void:
	var world := Node3D.new()
	add_child_autofree(world)
	var ship := Node3D.new()
	ship.position = Vector3(10.0, 0.0, 0.0)
	world.add_child(ship)
	ship.reset_physics_interpolation()
	var draw: BeamDraw = BeamDraw.attach(world)
	draw.set_process(false)
	draw.add_lance(-7, ship, Vector3(1.0, 0.0, -2.0), Vector3(1.0, 0.0, -1502.0), Color(0.8, 3.0, 0.45), 0.35, 0.1)
	assert_eq(draw.lance_count(), 1)
	assert_eq(draw.lance_line(-7), PackedVector3Array([Vector3(11.0, 0.0, -2.0), Vector3(11.0, 0.0, -1502.0)]))
	ship.position = Vector3(10.0, 5.0, 0.0)
	ship.reset_physics_interpolation()
	draw._process(0.05)
	assert_eq(draw.lance_line(-7)[0], Vector3(11.0, 5.0, -2.0), "the line left its muzzle and stays on it")
	assert_eq(draw.shown(WeaponSpec.BEAM_PULSED), 2, "a glow and a core in the capitals' pulse batch")
	assert_true(draw.stop_lance(-7, Vector3(11.0, 5.0, -902.0)), "the resolver says where it struck")
	assert_eq(draw.lance_line(-7)[1], Vector3(11.0, 5.0, -902.0), "it is drawn no farther")
	assert_false(draw.stop_lance(-8, Vector3.ZERO), "an unknown shot is no lance")
	draw._process(0.06)
	assert_eq(draw.lance_count(), 0, "gone after its tenth of a second")
	assert_eq(draw.shown(WeaponSpec.BEAM_PULSED), 0)


func test_a_capitals_beam_runs_from_its_ship_to_what_it_struck_while_both_move() -> void:
	var world := Node3D.new()
	add_child_autofree(world)
	var bodies: Array[Node3D] = []
	for z: float in [0.0, -1000.0]:
		var body := Node3D.new()
		body.position = Vector3(0.0, 0.0, z)
		world.add_child(body)
		body.reset_physics_interpolation()
		bodies.append(body)
	var draw: BeamDraw = BeamDraw.attach(world)
	draw.set_process(false)
	var hit := BeamDraw.Line.new(Vector3(0.0, 1.0, -5.0), Vector3(0.0, 0.0, -990.0), Color.GREEN, 2.0, Color.YELLOW)
	hit.ride(bodies[0], bodies[1], draw)
	var miss := BeamDraw.Line.new(Vector3(0.0, 1.0, -5.0), Vector3(0.0, 1.0, -8000.0), Color.GREEN, 2.0)
	miss.ride(bodies[0], null, draw)
	hit.flash_m = 9.0
	draw.add_line(hit)
	draw.set_lines([miss])
	bodies[0].position = Vector3(30.0, 0.0, 0.0)
	bodies[1].position = Vector3(0.0, 40.0, -1000.0)
	for body: Node3D in bodies:
		body.reset_physics_interpolation()
	draw._process(0.05)
	assert_eq([hit.from, hit.to], [Vector3(30.0, 1.0, -5.0), Vector3(0.0, 40.0, -990.0)], "each end on its own body")
	assert_eq([miss.from, miss.to], [Vector3(30.0, 1.0, -5.0), Vector3(30.0, 1.0, -8000.0)], "one that struck nothing swings with its ship")
	assert_eq(draw.flashes_shown, 1, "a flash at the start of the one that has it")
	assert_eq(hit.core, Color.YELLOW, "a core of its own color")
	assert_gt(minf(miss.core.r, miss.core.b), 2.0, "or a whitened one")
	bodies[1].free()
	draw._process(0.05)
	assert_eq(hit.to, Vector3(0.0, 40.0, -990.0), "what it struck is gone: that end stays")


func test_a_capitals_pulse_still_lasts_its_own_time() -> void:
	var world := Node3D.new()
	add_child_autofree(world)
	var draw: BeamDraw = BeamDraw.attach(world)
	draw.set_process(false)
	draw.add_pulse(Vector3.ZERO, Vector3(0.0, 0.0, -5000.0), Color(1.0, 0.2, 0.2), 3.0)
	draw._process(0.3)
	assert_eq(draw.shown(WeaponSpec.BEAM_PULSED), 2, "still fading at 0.3 s")
	draw._process(0.2)
	assert_eq(draw.shown(WeaponSpec.BEAM_PULSED), 0, "gone past `PULSE_S`")


# A fighter that goes back to its pool, into the low-attention tier or out of the game while its beams gather takes them along.
func test_gathering_beams_go_with_their_ship() -> void:
	for freed: bool in [false, true]:
		var world: Node3D = add_child_autofree(Node3D.new())
		var draw: BeamDraw = BeamDraw.attach(world)
		var ship := RigidBody3D.new()
		world.add_child(ship)
		draw.add_gather(ship, PackedVector3Array([Vector3(3.0, 0.0, -5.0), Vector3(-3.0, 0.0, -5.0)]), Vector3(0.0, 0.0, -9.0), _spec(VORLON), 3.0)
		draw._process(0.1)
		assert_eq(draw.pulsed_shown, 4, "two beams, a glow and a core each")
		if freed:
			ship.free()
		else:
			ship.visible = false
		draw._process(0.1)
		assert_eq(draw.pulsed_shown, 0, "freed" if freed else "put away")
		assert_eq(draw.flashes_shown, 0)
