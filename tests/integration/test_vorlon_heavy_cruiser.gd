extends TestSteps
## The Vorlon heavy cruiser (1 528 m) on its generated asset: it spawns as decided, with four claws that never move; its green beams meet midway
## between the claws' tips, warn, and stop shots from ahead; its main beam goes almost any way from there and never through the ship; its
## scoops glow at rest and brighten; it goes through a gate stern first; about one ship in five is red. Its fighters are in
## `test_vorlon_heavy_cruiser_wing.gd`.

const TYPE: StringName = &"vorlon_heavy_cruiser"
const RADIUS_M: float = 20000.0

var tw: TierWorld
var _saved: Dictionary = {}


func before_each() -> void:
	_saved = TierWorld.save_settings()
	Factions.reset()
	TierWorld.set_tier(RADIUS_M)
	tw = TierWorld.new()
	tw.build(self, 0, 0)


func after_each() -> void:
	tw.free_world()
	TierWorld.restore_settings(_saved)
	Factions.reset()


func _spawn(distance_m: float = 3000.0, label: String = "Kosh Naranek") -> CapitalShip:
	var ship: CapitalShip = CapitalShip.create(TYPE, &"vorlons", label, Vector3.ZERO)
	assert_not_null(ship, "run scripts/gen_assets.sh, then import")
	if ship != null:
		tw.world.spawn(ship, tw.world.to_universe(Vector3(0.0, 0.0, -distance_m)))
	return ship


func test_it_spawns_as_decided() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	assert_eq(ship.capital_class, &"capital")
	assert_eq(ship.damageable.hull.max_hp, 120000.0)
	assert_null(ship.poses, "nothing on it changes its pose")
	assert_eq(ship.rotors.size(), 0, "and nothing turns")
	assert_eq(ship.hull_piece.sections.sections.size(), 3, "drawn in three sections")
	assert_eq(ship.beam_focus.names.size(), 4, "one emitter a claw")
	assert_not_null(ship.gather)
	assert_eq(ship.hangar.fighters_aboard(), 6)
	assert_null(ship.dock, "no visitor docks with it")
	assert_true(CapitalData.jump_reverse(TYPE), "through a gate stern first")
	assert_true(GateFacing.jump_axis(ship).is_equal_approx(ship.global_basis.z))
	assert_eq(ship.spec.propulsion, &"gravitic")
	assert_false(ship.spec.main_plumes, "scoops that glow, no plume")
	assert_gt(ship.spec.engine_idle_glow, 0.0, "never dark")


func test_the_green_beams_meet_in_the_middle_between_the_claws_ends() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	var middle: Vector3 = Vector3.ZERO
	for line: PackedVector3Array in _gather_ends(ship):
		middle += 0.25 * line[0]
	assert_lt(middle.distance_to(ship.beam_focus.meeting_point), 3.0, "not ahead of them")
	assert_true(((CapitalBeams.of(tw.world).state(CapitalBeams.of(tw.world).beams_of(ship)[0])["mount"] as Dictionary)["position"] as Vector3)
			.is_equal_approx(ship.beam_focus.meeting_point), "and the main beam starts there")


# The emitters, each with the meeting point, in the hull's frame.
func _gather_ends(ship: CapitalShip) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for entry: Dictionary in ship._hardpoints["emitters"]:
		var at: Array = entry["position"]
		out.append(PackedVector3Array([Vector3(float(at[0]), float(at[1]), float(at[2])), ship.beam_focus.meeting_point]))
	return out


func _shot(ship: CapitalShip, toward: Vector3) -> float:
	var hull: HullHealth = ship.damageable.hull
	var before: float = hull.hp
	ship.damageable.apply_hit(HitInfo.new(ship.get_instance_id(), 0, &"shadows", 100.0, ship.global_position, ship.global_basis * toward, 0.0, HitInfo.CAUSE_BOLT))
	return before - hull.hp


func test_the_four_beams_warn_and_shield_it_from_ahead() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	var bare: float = _shot(ship, Vector3.FORWARD)
	assert_gt(bare, 0.0)
	ship.gather.look(&"engage")
	assert_true(ship.gather.on, "before the first shot")
	var lines: Array[BeamDraw.Line] = BeamDraw.of(tw.world).gather_lines(ship)
	assert_eq(lines.size(), 4)
	for line: BeamDraw.Line in lines:
		assert_gt(line.color.g, 2.0 * maxf(line.color.r, line.color.b), "green")
	assert_almost_eq(_shot(ship, Vector3.FORWARD), 0.2 * bare, 0.01 * bare, "from ahead")
	assert_almost_eq(_shot(ship, Vector3.BACK), bare, 0.01 * bare, "from astern it stops nothing")


func test_a_red_ships_drive_shines_in_its_own_shade() -> void:
	for named: Array in [["Kosh Naranek", 0.0], ["Ulkesh Naranek", 1.0]]:
		var ship: CapitalShip = _spawn(3000.0, named[0])
		await _ticks(2)
		assert_eq(ship.skin_variant, named[1])
		var lit: int = 0
		for node: MeshInstance3D in ship.hull_piece.outside_nodes():
			for material: ShaderMaterial in DriveLight.materials_of(node.mesh):
				lit += 1
				var light: Vector3 = material.get_shader_parameter(DriveLight.VARIANT_LIGHT)
				assert_gt(light.x, 3.0 * light.y, "ember, where the paint is yellow")
				assert_eq(node.get_instance_shader_parameter(DriveLight.VARIANT), named[1], "%s: %s" % [named[0], node.name])
		assert_gt(lit, 1, "near and far")
		ship.queue_free()
		await _ticks(2)


## A ship in the low-attention tier is drawn from its row while its body stands parked: its green beams go with what is drawn.
func test_the_green_beams_warn_on_the_far_model_too(params: Array = use_parameters([[TYPE], [&"vorlon_destroyer"]])) -> void:
	TierWorld.set_tier(6000.0)
	var ship: CapitalShip = CapitalShip.create(params[0], &"vorlons", "Kosh Naranek", Vector3(60.0, 0.0, 0.0))
	tw.world.spawn(ship, tw.world.to_universe(Vector3(0.0, 0.0, -11000.0)))
	for _i: int in 120:
		if ship.is_tier_parked():
			break
		await _ticks(1)
	assert_true(ship.is_tier_parked(), "11 km out it is a far model")
	var parked: Vector3 = ship.global_position
	ship.gather.keep(true)
	ship.gather.look(&"idle")
	var draw: BeamDraw = BeamDraw.of(tw.world)
	assert_not_null(draw)
	if draw == null:
		return
	await _ticks(120)
	draw._process(0.0)
	var lines: Array[BeamDraw.Line] = draw.gather_lines(ship)
	assert_eq(lines.size(), 4, "still shown two seconds later")
	var row: Transform3D = TierDirector.row_pose(ship)[0]
	assert_gt(row.origin.distance_to(parked), 50.0, "it flew on")
	for line: BeamDraw.Line in lines:
		assert_lt(line.from.distance_to(row * ship.beam_focus.meeting_point), 5.0, "where the far model is drawn")
	ship.gather.keep(false)
	ship.gather.look(&"idle")
	assert_eq(draw.gather_lines(ship).size(), 0)


func test_its_beam_is_the_transports_but_larger() -> void:
	var great := load("res://assets/weapons/ancient_lance.tres") as WeaponSpec
	var small := load("res://assets/weapons/ancient_lance_small.tres") as WeaponSpec
	assert_eq(great.bolt_color, small.bolt_color, "the same green")
	assert_gt(great.damage, 1.5 * small.damage)
	assert_gt(great.beam_width_m, 2.0 * small.beam_width_m)
	assert_eq(great.turret_traverse_deg_s, small.turret_traverse_deg_s, "it comes round as fast")


func test_its_main_beam_fires_almost_any_way_but_never_through_the_ship() -> void:
	var ship: CapitalShip = _spawn(6000.0)
	ship.set_course(Vector3.ZERO, Vector3.ZERO)  # the beam comes round, not the ship
	await _ticks(5)
	var beams: CapitalBeams = CapitalBeams.of(tw.world)
	var k: int = beams.beams_of(ship)[0]
	assert_true(BeamMounts.swings_past_own_hull(beams.state(k)["mount"]))
	for way: Array in [[Vector3(1.0, 1.0, 0.0), true], [Vector3(0.6, 0.6, 1.0), true], [Vector3(0.0, 0.0, 1.0), false]]:
		var target: CapitalShip = CapitalShip.create(&"ea_hyperion", &"shadows", "TARGET %s" % way[0], Vector3.ZERO)
		tw.world.spawn(target, tw.world.to_universe(ship.global_position + ship.global_basis * (way[0] as Vector3).normalized() * 5000.0))
		beams.set_order(ship, target)
		var fired: bool = false
		for _i: int in 420:
			if fired:
				break
			await _ticks(1)
			beams.ready_now(ship)
			fired = int(beams.state(k)["phase"]) == CapitalBeams.PHASE_CHARGING and int(beams.state(k)["target"]) == target.get_instance_id()
		assert_eq(fired, way[1], "toward %s" % way[0])
		beams.set_order(ship, null)
		target.queue_free()
		await _ticks(5)


## How much of the sky is free of the ship itself, seen from where the green beams meet.
func test_most_of_the_sky_is_clear_of_its_own_hull() -> void:
	var ship: CapitalShip = _spawn(4000.0)
	await _ticks(5)
	var clear: int = 0
	for i: int in 1000:
		var z: float = -1.0 + (2.0 * i + 1.0) / 1000.0
		var around: float = i * PI * (3.0 - sqrt(5.0))
		var way := Vector3(sqrt(1.0 - z * z) * cos(around), sqrt(1.0 - z * z) * sin(around), z)
		var from: Vector3 = ship.to_global(ship.beam_focus.meeting_point)
		var line := PhysicsRayQueryParameters3D.create(from, from + ship.global_basis * way * 3000.0)
		clear += int(ship.get_world_3d().direct_space_state.intersect_ray(line).is_empty())
	gut.p("clear of the hull: %.1f %% of the sky" % (clear / 10.0))
	assert_gt(clear, 800)


func test_about_one_in_five_is_red() -> void:
	var red: int = 0
	for i: int in 200:
		red += int(HullSheenMaterial.variant_of_asset(String(TYPE), "SHIP %d" % i))
	assert_between(red, 25, 55)
	assert_eq(_spawn(3000.0, "Ulkesh Naranek").skin_variant, 1.0)
	assert_eq(_spawn(9000.0).skin_variant, 0.0)
