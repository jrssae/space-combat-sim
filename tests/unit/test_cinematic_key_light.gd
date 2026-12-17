extends GutTest
## CinematicKeyLight (M8-T29, shared with the launches): a key light on the sun's side of a shot's subject ship and a rim from
## behind, following the ship while the shots play, gone when they end; the strength is data.

var ship: Node3D


func before_each() -> void:
	ship = Node3D.new()
	add_child_autofree(ship)
	ship.global_position = Vector3(100.0, 0.0, 0.0)


func test_it_lights_the_ship_from_the_sun_and_goes_when_detached() -> void:
	var light := CinematicKeyLight.new()
	assert_false(light.is_attached())
	light.attach(ship, Vector3(0.0, 0.0, 1.0))
	assert_true(light.is_attached())
	assert_eq(light.subject(), ship)
	var key := ship.get_node_or_null(^"CinematicKey") as OmniLight3D
	var rim := ship.get_node_or_null(^"CinematicRim") as OmniLight3D
	assert_not_null(key)
	assert_not_null(rim, "the data turns the rim on")
	assert_gt(key.global_position.z - ship.global_position.z, 10.0, "the key sits toward the sun")
	assert_lt(rim.global_position.z - ship.global_position.z, -10.0, "the rim behind")
	assert_almost_eq(key.light_energy, float(CinematicKeyLight.load_settings()["key"]["energy"]), 1e-6, "the data's strength")
	ship.global_position = Vector3(500.0, 0.0, 0.0)
	light.update(Vector3(1.0, 0.0, 0.0))
	assert_gt(key.global_position.x, 510.0, "it follows the ship and the sun")
	light.detach()
	assert_false(light.is_attached())
	await get_tree().process_frame
	assert_null(ship.get_node_or_null(^"CinematicKey"), "gone with the shots")
	assert_null(ship.get_node_or_null(^"CinematicRim"))


func test_attaching_again_or_to_another_ship_keeps_one_pair_of_lights() -> void:
	var light := CinematicKeyLight.new({"key": {"energy": 2.0}, "rim": {"enabled": false}})
	light.attach(ship)
	light.attach(ship)
	assert_eq(ship.get_children().size(), 1, "one key, no rim when the data turns it off")
	var other := Node3D.new()
	add_child_autofree(other)
	light.attach(other)
	await get_tree().process_frame
	assert_eq(ship.get_children().size(), 0, "moved to the new subject")
	assert_eq(light.subject(), other)
	light.detach()


func test_on_the_subject_layer_alone_it_never_brightens_what_stands_round_the_ship() -> void:
	var mesh := MeshInstance3D.new()
	ship.add_child(mesh)
	var plating := MeshInstance3D.new()  # the hull beside it
	add_child_autofree(plating)
	var settings: Dictionary = {"subject_only": true, "key": {"energy": 1.0}, "rim": {"enabled": false}}
	var light := CinematicKeyLight.new(settings)
	light.attach(ship)
	var key := ship.get_node(^"CinematicKey") as OmniLight3D
	assert_eq(key.light_cull_mask, LightRig.SUBJECT_LAYER, "the key lights the subject's layer alone")
	assert_ne(mesh.layers & LightRig.SUBJECT_LAYER, 0, "the ship's meshes are on it")
	assert_eq(mesh.layers & 1, 1, "beside their own layer")
	assert_eq(plating.layers & LightRig.SUBJECT_LAYER, 0, "nothing round it is")
	var swapped_in := MeshInstance3D.new()
	ship.add_child(swapped_in)
	light.update()
	assert_ne(swapped_in.layers & LightRig.SUBJECT_LAYER, 0, "a mesh that comes later joins")
	var second := CinematicKeyLight.new(settings)
	second.attach(ship)
	light.detach()
	assert_ne(mesh.layers & LightRig.SUBJECT_LAYER, 0, "held while another key light still lights it")
	second.detach()
	assert_eq(mesh.layers & LightRig.SUBJECT_LAYER, 0, "off it with the last")
	assert_eq(mesh.layers & 1, 1, "its own layer kept")


func test_a_large_hull_is_lit_from_outside_it_and_wholly_in_reach() -> void:
	var light := CinematicKeyLight.new({"key": {"distance_m": 45.0, "radii": 3.0, "range_m": 120.0}, "rim": {"enabled": false}})
	light.attach(ship, Vector3(0.0, 0.0, 1.0))
	var key := ship.get_node(^"CinematicKey") as OmniLight3D
	assert_almost_eq(key.global_position.z - ship.global_position.z, 45.0, 1e-3, "a fighter-sized subject: its distance_m")
	assert_almost_eq(light.distance_m({"distance_m": 45.0, "radii": 3.0}, 0.0), 45.0, 1e-6, "no radius, no reach past it")
	light.detach()
	var big := _Hull.new()
	add_child_autofree(big)
	light.attach(big, Vector3(0.0, 0.0, 1.0))
	key = big.get_node(^"CinematicKey") as OmniLight3D
	assert_almost_eq(key.global_position.z - big.global_position.z, 600.0, 1e-3, "three bounding radii out of a 200 m hull")
	assert_gte(key.omni_range, 600.0 + 200.0, "its range reaches the far side")
	light.detach()


func test_the_shipped_light_shines_on_the_subject_alone() -> void:
	assert_true(CinematicKeyLight.new().subject_only(), "a strong key may not light the hull or hall round the ship")


class _Hull:
	extends Node3D

	func bounding_radius() -> float:
		return 200.0
