extends GutTest
## The Vorlon fighter in the game, by `ShipAssembly`: its petals close at its first shot or the first hit it takes, with its hit volumes and
## its far mesh, and open again once the fight is over; a bay keeps them closed; seen from inside, the hull is drawn whole. Its lance leaves
## the point where the beams from its four tendrils meet, which are shown while it fires, and end with a pilot's trigger.

const SPEC: String = "res://assets/ships/vorlon_fighter.tres"
const DT: float = 1.0 / 60.0

var world: WorldFrame
var craft: Combatant


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)


func _spawn(player: bool = false) -> bool:
	if not FileAccess.file_exists(ShipSpec.ASSET_ROOT.path_join("vorlon_fighter/manifest.json")):
		pending("vorlon_fighter is not generated (run scripts/gen_assets.sh first)")
		return false
	var shots := Node3D.new()
	shots.name = "Projectiles"
	world.add_child(shots)
	craft = ShipAssembly.build(load(SPEC) as ShipSpec, world, shots, {&"faction": &"vorlons", &"display_name": "VORLON", &"console_owner": player,
			&"ai": not player})
	world.spawn(craft.ship, world.to_universe(Vector3.ZERO))
	craft.ship.set_physics_process(false)
	return true


func _fold() -> WingFoldNode:
	return WingFoldNode.of(craft.ship)


# The fold's ticks for `seconds`, by hand.
func _run(seconds: float) -> void:
	_fold().set_physics_process(false)
	for k: int in ceili(seconds / DT):
		_fold()._physics_process(DT)
	_fold().set_physics_process(false)
	_fold()._process(DT)


func test_its_petals_close_in_a_fight_and_open_after_it() -> void:
	if not _spawn():
		return
	var fold: WingFoldNode = _fold()
	assert_not_null(fold, "made with the ship")
	assert_true(fold.is_spread())
	assert_true(craft.ship.hull.visible)
	var open_radius: float = craft.damageable.bounding_radius
	var open_width: float = craft.damageable.ram_bounds.size.x
	craft.cannon.shot_fired.emit(0, Vector3.ZERO)
	_run(fold.fold_s + 0.1)
	assert_true(fold.is_folded())
	assert_false(craft.ship.hull.visible, "drawn as its pieces")
	assert_lt(craft.damageable.ram_bounds.size.x, 0.65 * open_width, "what a bolt can hit closed with them")
	assert_almost_eq(craft.damageable.bounding_radius, open_radius, 2.0)
	var far := craft.ship.get_node(NodePath(HullFarMesh.NODE_NAME)) as HullFarMesh
	assert_true(far.visible, "far off its far mesh still takes over")
	assert_lt(far.mesh.get_aabb().size.x, 16.0, "closed as well")
	craft.damageable.apply_hit(HitInfo.new(craft.ship.get_instance_id(), 0, Factions.RAIDERS, 1.0))
	_run(8.0)
	assert_true(fold.is_folded(), "a hit keeps them closed")
	_run(12.0)
	assert_true(fold.is_spread())
	assert_true(craft.ship.hull.visible)
	assert_almost_eq(craft.damageable.ram_bounds.size.x, open_width, 1e-3)
	assert_gt(far.mesh.get_aabb().size.x, 24.0)


func test_a_bay_keeps_them_closed_and_its_parking_ends_the_fight() -> void:
	if not _spawn():
		return
	var fold: WingFoldNode = _fold()
	fold.snap(true)
	craft.cannon.shot_fired.emit(0, Vector3.ZERO)
	fold.set_folded(true)
	_run(20.0)
	assert_true(fold.is_folded(), "the bay's, whatever the fight")
	fold.set_folded(false)
	_run(fold.fold_s + 0.1)
	assert_true(fold.is_spread())
	craft.cannon.shot_fired.emit(0, Vector3.ZERO)
	_run(fold.fold_s + 0.1)
	craft.ship.process_mode = Node.PROCESS_MODE_DISABLED
	assert_true(fold.is_spread(), "back in its pool it is as built")


func test_the_drives_light_is_on_the_pieces_as_on_the_hull() -> void:
	if not _spawn():
		return
	var light: DriveLight = craft.thrusters.drive_light
	assert_not_null(light, "the stern's ring is painted")
	light.show_levels(PackedFloat64Array([0.7, 0.7]))
	var lit: int = 0
	for part: Node in _fold().get_children():
		var node := part as MeshInstance3D
		for i: int in node.mesh.get_surface_count():
			if node.mesh.surface_get_material(i).resource_name.begins_with("drive"):
				lit += 1
				assert_eq(node.get_active_material(i), DriveLight.lit(node.mesh.surface_get_material(i)))
				assert_almost_eq((node.get_instance_shader_parameter(DriveLight.LEVELS) as Vector4).x, 0.7, 1e-6)
	assert_eq(lit, 1, "the hull's piece alone")


func test_its_lance_leaves_the_point_where_four_beams_meet() -> void:
	if not _spawn(true):
		return
	var cmd := CombatCommand.new()
	cmd.fire_tapped = true
	craft.cannon.set_combat_command(cmd)
	SimClock.advance(DT)
	craft.cannon.step(SimClock.now())
	var draw: BeamDraw = BeamDraw.of(world)
	assert_not_null(draw)
	var lines: Array[BeamDraw.Line] = draw.gather_lines(craft.ship)
	assert_eq(lines.size(), 4)
	assert_eq(draw.lance_count(), 1)
	var tips: Array = craft.ship.get_hardpoints().raw["emitters"]
	var meeting: Vector3 = craft.ship.get_muzzle_transforms()[0].origin
	for k: int in 4:
		var tip: Array = tips[k]["position"]
		assert_true(lines[k].to.is_equal_approx(craft.ship.transform * Vector3(tip[0], tip[1], tip[2])), "from a tendril's tip")
		assert_true(lines[k].from.is_equal_approx(craft.ship.transform * meeting))
	assert_gt(lines[0].flash_m, 0.0, "the ball of light where they meet")
	assert_true(craft.damageable.bow_shield.is_up(), "and its shield stands with them")
	draw._process(1.0)
	assert_eq(draw.lance_count(), 0, "the lance is a pulse")
	assert_eq(draw.gather_lines(craft.ship).size(), 4, "its beams stand until the next")
	craft.cannon.set_combat_command(cmd)
	assert_true(draw.gather_lines(craft.ship).is_empty(), "the trigger ends them")
	assert_false(craft.damageable.bow_shield.is_up())


# The way the lance of a tap on the pilot's trigger is drawn, in the ship's frame, and the World line it struck along.
func _lance_way(cmd: CombatCommand) -> Vector3:
	var keys: Array[int] = [0]
	var note := func(_muzzle: int, shot: Projectile) -> void: keys[0] = shot.get_instance_id()
	craft.cannon.projectile_fired.connect(note)
	craft.cannon.reset_gate()
	craft.cannon.set_combat_command(cmd)
	SimClock.advance(DT)
	craft.cannon.step(SimClock.now())
	craft.cannon.projectile_fired.disconnect(note)
	var line: PackedVector3Array = BeamDraw.of(world).lance_line(keys[0])
	return (craft.ship.global_basis.inverse() * (line[1] - line[0])).normalized()


func test_the_pilots_lance_swings_to_the_selected_target_near_the_nose_and_the_sight_with_it() -> void:
	if not _spawn(true):
		return
	var cmd := CombatCommand.new()
	cmd.fire_tapped = true
	var muzzle: Vector3 = craft.ship.get_muzzle_transforms()[0].origin
	var spot: Array[Variant] = [null]
	craft.cannon.swing_to = func() -> Variant: return spot[0]
	for row: Array in [[0.0, true], [8.0, true], [14.5, true], [15.5, false], [170.0, false]]:
		var way: Vector3 = Vector3.FORWARD.rotated(Vector3(0.6, 0.8, 0.0), deg_to_rad(row[0]))
		spot[0] = craft.ship.global_transform * (muzzle + 900.0 * way)
		var wanted: Vector3 = way if row[1] else Vector3.FORWARD
		assert_lt(rad_to_deg(_lance_way(cmd).angle_to(wanted)), 0.05, "%.1f degrees off the nose" % row[0])
		var sight: Vector3 = craft.ship.global_transform.affine_inverse() * craft.cannon.sight_point()
		assert_lt(rad_to_deg(sight.angle_to(wanted)), 0.8, "the sight shows it")
	spot[0] = null
	assert_lt(rad_to_deg(_lance_way(cmd).angle_to(Vector3.FORWARD)), 0.05, "none selected: ahead")
	assert_false(craft.cannon.swings())


## A computer's fighter keeps its aim: its lance leaves along the nose whatever it has selected.
func test_a_computers_lance_does_not_swing() -> void:
	if not _spawn():
		return
	craft.cannon.swing_to = func() -> Variant: return craft.ship.global_transform * Vector3(100.0, 0.0, -900.0)
	assert_false(craft.cannon.swings())


func test_from_inside_the_hull_is_drawn_whole() -> void:
	if not _spawn(true):
		return
	craft.cannon.shot_fired.emit(0, Vector3.ZERO)
	_run(_fold().fold_s + 0.1)
	craft.ship.set_cockpit_interior_visible(true)
	_fold()._process(DT)
	assert_eq(craft.ship.hull.visible, craft.ship.is_cockpit_interior_visible())
