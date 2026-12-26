extends TestSteps
## The Vorlon transport (100 m) on its generated asset: it spawns from its catalog entry with one beam and four petals that stand open; closed
## they are narrower, in the picture, in what stops a shot, in the low-attention tier and in the wreck; its ring glows at rest and brightens;
## the green beams between its prongs stand from the moment it means to fire, stop shots from ahead but not from astern, on a petal too, and
## hold its healing still; its main beam fires to the side and astern, and never through the ship; it goes through a gate stern first; about
## one ship in five is red.

const TYPE: StringName = &"vorlon_destroyer"
const RADIUS_M: float = 10000.0
const CLOSED_WIDTH: float = 0.545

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


func _spawn(distance_m: float = 1000.0, label: String = "Kosh") -> CapitalShip:
	var ship: CapitalShip = CapitalShip.create(TYPE, &"vorlons", label, Vector3.ZERO)
	assert_not_null(ship, "run scripts/gen_assets.sh, then import")
	if ship != null:
		tw.world.spawn(ship, tw.world.to_universe(Vector3(0.0, 0.0, -distance_m)))
	return ship


func _petals(ship: CapitalShip) -> Array[CapitalPosedPart]:
	return ship.poses.parts


# How wide a petal's shapes are along its turn axis, m.
func _shape_width(part: CapitalPosedPart) -> float:
	var low: float = INF
	var high: float = -INF
	for node: Node in part.get_children():
		if node is CollisionShape3D:
			for p: Vector3 in ((node as CollisionShape3D).shape as ConvexPolygonShape3D).points:
				var along: float = ((node as CollisionShape3D).transform * p).dot(part.axis)
				low = minf(low, along)
				high = maxf(high, along)
	return high - low


func test_it_spawns_as_decided() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	assert_eq(ship.capital_class, &"cruiser")
	assert_eq(ship.damageable.hull.max_hp, 30000.0, "as tough as an Omega")
	assert_eq(_petals(ship).size(), 4)
	assert_false(ship.poses.is_shut(), "open unless it docks or fights")
	assert_eq(CapitalBeams.of(tw.world).beams_of(ship).size(), 1)
	assert_eq(ship.beam_focus.names.size(), 4)
	assert_not_null(ship.gather)
	assert_true(CapitalData.jump_reverse(TYPE), "through a gate stern first")
	assert_true(GateFacing.jump_axis(ship).is_equal_approx(ship.global_basis.z))
	assert_eq(ship.spec.propulsion, &"gravitic")
	assert_false(ship.spec.main_plumes, "a ring that glows, no plume")
	assert_gt(ship.spec.engine_idle_glow, 0.0, "never dark")


func test_its_petals_draw_in_as_they_close_and_so_does_what_stops_a_shot() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	var part: CapitalPosedPart = _petals(ship)[0]
	var open_m: float = _shape_width(part)
	assert_between(open_m, 23.0, 26.0)
	ship.poses.hold_closed(&"test", true)
	assert_almost_eq(_shape_width(part), CLOSED_WIDTH * open_m, 0.1, "its body, as soon as it is told")
	await _ticks(180)
	part.draw_turn(1.0)
	assert_almost_eq(part.visual_pivot.transform.basis.determinant(), part.width_at(part.angle), 1e-3)
	assert_between(part.width_at(part.angle), CLOSED_WIDTH, 1.0, "half way it is half drawn in")
	await _ticks(200)
	assert_true(ship.poses.is_settled())
	part.draw_turn(1.0)
	var drawn: Basis = part.visual_pivot.transform.basis
	assert_almost_eq((drawn * part.axis).length(), CLOSED_WIDTH, 1e-3, "narrower along its hinge")
	assert_almost_eq((drawn * Vector3.BACK).length(), 1.0, 1e-3, "and as long as it was")
	assert_almost_eq(part.global_basis.determinant(), 1.0, 1e-3, "its body is not scaled")
	assert_eq(ship.surfaces.core.surface_volume_count(part.get_instance_id()), part.shape_count)
	ship.poses.hold_closed(&"test", false)
	await _ticks(380)
	assert_almost_eq(_shape_width(part), open_m, 0.01, "open again, as it was built")


func test_a_ship_that_dies_closed_leaves_narrow_petals() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	ship.poses.hold_closed(&"test", true)
	await _ticks(380)
	var plan: CapitalBreakup = CapitalBreakup.from_ship(ship, ship.global_transform, Vector3.ZERO, Vector3.ZERO, null)
	var petal: int = plan.names.find("petal_top")
	assert_almost_eq(plan.parts[petal].drawn.basis.determinant(), CLOSED_WIDTH, 1e-3)
	assert_almost_eq(plan.poses[petal].basis.determinant(), 1.0, 1e-3)
	assert_almost_eq(plan.parts[plan.names.find("fore")].drawn.basis.determinant(), 1.0, 1e-6)


func _shot(ship: CapitalShip, toward: Vector3, at: Damageable = null) -> float:
	var hull: HullHealth = ship.damageable.hull
	var before: float = hull.hp
	var info := HitInfo.new(ship.get_instance_id(), 0, &"shadows", 100.0, ship.global_position, ship.global_basis * toward, 0.0, HitInfo.CAUSE_BOLT)
	(at if at != null else ship.damageable).apply_hit(info)
	return before - hull.hp


func test_the_green_beams_stand_while_it_means_to_fire_and_stop_shots_from_ahead() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	var bare: float = _shot(ship, Vector3.FORWARD)
	assert_gt(bare, 0.0)
	ship.gather.look(&"idle")
	assert_false(ship.gather.on)
	ship.gather.look(&"engage")
	assert_true(ship.gather.on, "before the first shot: a warning")
	assert_eq(BeamDraw.of(tw.world).gather_lines(ship).size(), 4, "one from each prong")
	for line: BeamDraw.Line in BeamDraw.of(tw.world).gather_lines(ship):
		assert_gt(line.color.g, 2.0 * maxf(line.color.r, line.color.b), "green")
	assert_almost_eq(_shot(ship, Vector3.FORWARD), 0.2 * bare, 0.01 * bare, "from ahead")
	assert_almost_eq(_shot(ship, Vector3.BACK), bare, 0.01 * bare, "from astern it stops nothing")
	assert_lt(_shot(ship, Vector3.FORWARD, ship.rotors[0].hull), 0.5 * bare, "on a petal as on the hull")
	SimClock.advance(BowShield.of_asset(String(TYPE))["hold_s"] + 0.1)
	ship.gather.look(&"idle")
	assert_false(ship.gather.on)
	assert_eq(BeamDraw.of(tw.world).gather_lines(ship).size(), 0)
	assert_almost_eq(_shot(ship, Vector3.FORWARD), bare, 0.01 * bare)


func test_its_shield_holds_its_healing_still() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	var recovery: CapitalRecovery = CapitalRecovery.of(tw.world)
	assert_false(recovery.state(ship).is_empty(), "it heals")
	ship.gather.keep(true)
	ship.gather.look(&"idle")
	assert_true(ship.gather.on, "held up without a shot")
	assert_true(recovery.state(ship)["paused"])
	ship.gather.keep(false)
	ship.gather.look(&"engage")
	assert_false(ship.gather.on, "held down in a fight")
	assert_false(recovery.state(ship)["paused"])
	ship.gather.free_again()
	ship.gather.look(&"engage")
	assert_true(ship.gather.on)
	ship.stow()
	assert_false(ship.gather.on, "out of play it has none")


func test_its_main_beam_fires_almost_any_way_but_never_through_the_ship() -> void:
	var ship: CapitalShip = _spawn(3000.0)
	ship.set_course(Vector3.ZERO, Vector3.ZERO)  # the beam comes round, not the ship
	await _ticks(5)
	var beams: CapitalBeams = CapitalBeams.of(tw.world)
	var k: int = beams.beams_of(ship)[0]
	assert_true(BeamMounts.swings_past_own_hull(beams.state(k)["mount"]))
	assert_true(((beams.state(k)["mount"] as Dictionary)["position"] as Vector3).is_equal_approx(ship.beam_focus.meeting_point))
	for way: Array in [[Vector3(1.0, 1.0, 0.0), true], [Vector3(1.0, -1.0, 0.3), true], [Vector3(0.3, 0.2, 1.0), true], [Vector3(0.0, 0.0, 1.0), false]]:
		var target: CapitalShip = CapitalShip.create(&"ea_hyperion", &"shadows", "TARGET %s" % way[0], Vector3.ZERO)
		var at: Vector3 = ship.global_position + ship.global_basis * (way[0] as Vector3).normalized() * 3000.0
		tw.world.spawn(target, tw.world.to_universe(at))
		beams.set_order(ship, target)
		var fired: bool = false
		for _i: int in 420:  # it comes round 45 degrees a second
			if fired:
				break
			await _ticks(1)
			beams.ready_now(ship)
			fired = fired or int(beams.state(k)["phase"]) == CapitalBeams.PHASE_CHARGING and int(beams.state(k)["target"]) == target.get_instance_id()
		assert_eq(fired, way[1], "toward %s" % way[0])
		beams.set_order(ship, null)
		target.queue_free()
		await _ticks(5)


## How much of the sky is free of the ship itself, seen from where the green beams meet: the petals open, then closed.
func test_most_of_the_sky_is_clear_of_its_own_hull() -> void:
	var ship: CapitalShip = _spawn(4000.0)
	await _ticks(5)
	for shut: bool in [false, true]:
		if shut:
			ship.poses.hold_closed(&"test", true)
			await _ticks(5)
		var clear: int = 0
		var clear_ahead: int = 0
		for i: int in 1000:
			var z: float = -1.0 + (2.0 * i + 1.0) / 1000.0
			var around: float = i * PI * (3.0 - sqrt(5.0))
			var way := Vector3(sqrt(1.0 - z * z) * cos(around), sqrt(1.0 - z * z) * sin(around), z)
			var from: Vector3 = ship.to_global(ship.beam_focus.meeting_point)
			var line := PhysicsRayQueryParameters3D.create(from, from + ship.global_basis * way * 300.0)
			var free: int = int(ship.get_world_3d().direct_space_state.intersect_ray(line).is_empty())
			clear += free
			clear_ahead += free if z < 0.0 else 0
		gut.p("clear of the hull, petals %s: %.1f %% of the sky, %.1f %% ahead" % ["closed" if shut else "open", clear / 10.0, clear_ahead / 5.0])
		assert_gt(clear, 600)
		assert_gt(clear_ahead, 450)


func test_about_one_in_five_is_red_and_its_petals_with_it() -> void:
	var red: int = 0
	for i: int in 200:
		red += int(HullSheenMaterial.variant_of_asset(String(TYPE), "SHIP %d" % i))
	assert_between(red, 25, 55)
	var ship: CapitalShip = _spawn(1000.0, "Ulkesh")
	assert_eq(ship.skin_variant, 1.0)
	assert_eq(_spawn(2000.0, "Kosh").skin_variant, 0.0)
