extends GutTest
## The light a glowing bolt throws on the hull it leaves (`ShotLights`): it flies ahead with the bolt in the ship's frame, fades as the
## bolt gets clear, and nothing is left running after it.

var _world: Node3D
var _ship: Node3D
var _lights: ShotLights


func before_each() -> void:
	_world = add_child_autofree(Node3D.new())
	var rig := LightRig.new()
	var star := DirectionalLight3D.new()
	star.name = "KeyStar"
	rig.add_child(star)
	_world.add_child(rig)
	_ship = Node3D.new()
	_world.add_child(_ship)
	_ship.global_transform = Transform3D(Basis(Vector3.UP, 1.0), Vector3(500.0, 0.0, 0.0))
	_lights = ShotLights.attach(_world)
	_lights.set_process(false)


func _spec(light_m: float) -> WeaponSpec:
	var spec := WeaponSpec.new()
	spec.muzzle_speed_mps = 1000.0
	spec.bolt_color = Color(0.5, 2.0, 1.0)
	spec.bolt_light_m = light_m
	spec.bolt_light_energy = 10.0
	return spec


func test_the_light_flies_with_the_bolt_and_goes_out() -> void:
	var way: Vector3 = -_ship.global_basis.z
	_lights.shot(_ship, _ship.global_position + way * 20.0, way, _spec(50.0))
	var one: LightEmitter = _lights.shots[0].emitter
	assert_almost_eq(one.offset, Vector3(0.0, 0.0, -20.0), Vector3.ONE * 0.01, "at the muzzle")
	assert_eq(one.color, Color(0.25, 1.0, 0.5), "the bolt's color")
	assert_eq(LightRig.of(_world).candidate_count(), 1)
	_lights._process(0.05)
	assert_almost_eq(one.offset, Vector3(0.0, 0.0, -70.0), Vector3.ONE * 0.01, "on with the bolt")
	assert_between(one.energy, 0.1, 9.9, "fading")
	_lights._process(0.2)
	assert_eq(_lights.shots.size(), 0)
	assert_eq(LightRig.of(_world).candidate_count(), 0)
	assert_false(_lights.is_processing(), "nothing runs while no light is out")


func test_a_bolt_without_a_light_makes_none_and_a_volley_keeps_to_its_share() -> void:
	_lights.shot(_ship, Vector3.ZERO, Vector3.FORWARD, _spec(0.0))
	assert_eq(_lights.shots.size(), 0)
	for k: int in ShotLights.LIGHTS + 3:
		_lights.shot(_ship, Vector3.ZERO, Vector3.FORWARD, _spec(50.0))
	assert_eq(_lights.shots.size(), ShotLights.LIGHTS)
	assert_eq(LightRig.of(_world).candidate_count(), ShotLights.LIGHTS)


func test_a_ship_that_is_gone_takes_its_lights_along() -> void:
	_lights.shot(_ship, Vector3.ZERO, Vector3.FORWARD, _spec(50.0))
	_ship.free()
	_lights._process(0.001)
	assert_eq(_lights.shots.size(), 0)
