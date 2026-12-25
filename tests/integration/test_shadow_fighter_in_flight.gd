extends GutTest
## The Shadow fighter in the game, by `ShipAssembly`: its shot leaves the snout as one round ball, the light in the snout swells before each
## shot on the hull and its far mesh alike, nothing of its drive shows, and its pilot sees the skin from within.

const SPEC: String = "res://assets/ships/shadow_fighter.tres"
const DT: float = 1.0 / 60.0

var world: WorldFrame
var craft: Combatant


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)


func _spawn(player: bool) -> bool:
	if not FileAccess.file_exists(ShipSpec.ASSET_ROOT.path_join("shadow_fighter/manifest.json")):
		pending("shadow_fighter is not generated (run scripts/gen_assets.sh first)")
		return false
	var shots := Node3D.new()
	shots.name = "Projectiles"
	world.add_child(shots)
	craft = ShipAssembly.build(load(SPEC) as ShipSpec, world, shots, {&"faction": &"shadows", &"display_name": "SHADOW", &"console_owner": player,
			&"ai": not player})
	world.spawn(craft.ship, world.to_universe(Vector3.ZERO))
	craft.ship.set_physics_process(false)
	return true


func _light() -> SnoutLight:
	return craft.ship.get_node_or_null(^"SnoutLight") as SnoutLight


func test_its_snout_lights_up_before_each_shot_near_and_far() -> void:
	for player: bool in [true, false]:
		if not _spawn(player):
			return
		var light: SnoutLight = _light()
		assert_not_null(light, "made with the ship")
		if light == null:
			return
		light.set_process(false)
		light._process(DT)
		assert_eq(light.level(), 0.0, "dim until it fights")
		craft.cannon.shot_fired.emit(0, Vector3.ZERO)
		light._process(DT)
		assert_almost_eq(light.level(), 1.0, 0.05)
		var lit: int = 0
		for node: Node in craft.ship.find_children("*", "MeshInstance3D", true, false):
			var level: Variant = (node as MeshInstance3D).get_instance_shader_parameter(ShadowSkinMaterial.SHOT)
			if level != null and float(level) > 0.9:
				lit += 1
		assert_eq(lit, 2, "the hull and its far mesh")
		craft.ship.free()


func test_its_ball_leaves_the_snout() -> void:
	if not _spawn(true):
		return
	var cmd := CombatCommand.new()
	cmd.fire = true
	cmd.fire_pressed = true
	var from: Array[Vector3] = []
	craft.cannon.shot_fired.connect(func(_muzzle: int, at: Vector3) -> void: from.append(at))
	craft.cannon.set_combat_command(cmd)
	SimClock.advance(DT)
	craft.cannon.step(SimClock.now())
	assert_eq(from.size(), 1)
	if from.is_empty():
		return
	var nose: float = (craft.ship.hull.mesh.get_aabb()).position.z
	var local: Vector3 = craft.ship.global_transform.affine_inverse() * from[0]
	assert_between(nose - local.z, 1.25, 2.0, "the ball, 1.3 m in radius, just clears the rim")
	assert_almost_eq(local.x, 0.0, 1e-3)


func test_no_part_of_the_drive_shows() -> void:
	if not _spawn(false):
		return
	assert_null(craft.thrusters.drive_light)
	assert_eq(craft.ship.find_children("*", "Light3D", true, false).size(), 0)


func test_its_pilot_sees_the_skin_from_within() -> void:
	if not _spawn(true):
		return
	craft.ship.set_cockpit_interior_visible(true)
	var skin := craft.ship.hull.get_active_material(0) as ShaderMaterial
	assert_eq(skin.shader == ShadowSkinMaterial.INSIDE_SHADER, craft.ship.is_cockpit_interior_visible())
	craft.ship.set_cockpit_interior_visible(false)
	assert_same((craft.ship.hull.get_active_material(0) as ShaderMaterial).shader, ShadowSkinMaterial.SHADER)
