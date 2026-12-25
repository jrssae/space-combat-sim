extends GutTest
## The light in the Shadow fighter's snout (`SnoutLight`): dim at rest, swelling over the last moments of the gun's recharge, at its
## fullest as the ball leaves, gone behind it, and dim again once the ship stops firing; only a hull whose skin has such a light gets one.

const CYCLE_S: float = 1.5


func test_it_swells_before_a_shot_and_dies_away_after_it() -> void:
	assert_eq(SnoutLight.level_at(0.0, INF, CYCLE_S), 0.0, "at rest it is dim, though the gun is ready")
	assert_eq(SnoutLight.level_at(CYCLE_S, 0.0, CYCLE_S), 1.0, "as the ball leaves")
	assert_lt(SnoutLight.level_at(CYCLE_S - 0.3, 0.3, CYCLE_S), 0.2, "it dies away behind the ball")
	assert_eq(SnoutLight.level_at(0.8, 0.7, CYCLE_S), 0.0, "dim between two shots")
	assert_between(SnoutLight.level_at(0.3, 1.2, CYCLE_S), 0.3, 0.7, "it gathers for the next")
	assert_eq(SnoutLight.level_at(0.0, CYCLE_S, CYCLE_S), 1.0, "ready")
	assert_eq(SnoutLight.level_at(0.0, CYCLE_S + 2.0, CYCLE_S), 0.0, "and dim again when no shot comes")


func test_only_a_skin_with_a_light_gets_one() -> void:
	var ship := Node3D.new()
	add_child_autofree(ship)
	var cannon := PulseCannon.new()
	ship.add_child(cannon)
	assert_null(SnoutLight.join(ship, cannon, [_hull(0.0)] as Array[MeshInstance3D]))
	var lit: MeshInstance3D = _hull(0.35)
	var light: SnoutLight = SnoutLight.join(ship, cannon, [_hull(0.0), lit] as Array[MeshInstance3D])
	assert_not_null(light)
	cannon.shot_fired.emit(0, Vector3.ZERO)
	light._process(0.0)
	assert_almost_eq(light.level(), 1.0, 1e-3)
	assert_almost_eq(float(lit.get_instance_shader_parameter(ShadowSkinMaterial.SHOT)), 1.0, 1e-3)


func _hull(energy: float) -> MeshInstance3D:
	var skin := ShaderMaterial.new()
	skin.shader = ShadowSkinMaterial.SHADER
	skin.set_shader_parameter(SnoutLight.ENERGY, energy)
	var box := BoxMesh.new()
	box.material = skin
	var out := MeshInstance3D.new()
	out.mesh = box
	add_child_autofree(out)
	return out
