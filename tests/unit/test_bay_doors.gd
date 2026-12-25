extends GutTest
## The roll-up bay doors' pure rules (M10-T22, Q58): the shutter's frame, its slats as it winds up into the housing, and how
## fast it rolls.

const DOOR: Dictionary = {"name": "bay_fury_1_r_door", "position": [10.0, 5.0, 2.0], "forward": [1.0, 0.0, 0.0],
		"up": [0.0, 1.0, 0.0], "size_m": [18.0, 10.0, 0.2], "slats": 10}


func test_the_bay_comes_from_the_doors_name() -> void:
	assert_eq(BayDoors.bay_of("bay_fury_1_r_door"), "bay_fury_1_r")


func test_the_shutter_faces_out_of_the_bay_and_rolls_up() -> void:
	var f: Transform3D = BayDoors.frame(DOOR)
	assert_eq(f.origin, Vector3(10.0, 5.0, 2.0))
	assert_almost_eq(f.basis.z.dot(Vector3.RIGHT), 1.0, 1e-5, "its face looks out of the mouth")
	assert_almost_eq(f.basis.y.dot(Vector3.UP), 1.0, 1e-5, "it rolls up")


func test_a_shut_door_covers_the_mouth_with_every_slat() -> void:
	var shut: Array[Vector2] = BayDoors.slats(DOOR, 0.0)
	assert_eq(shut.size(), 10)
	assert_almost_eq(shut[0].x - 0.5 * shut[0].y, -5.0, 1e-4, "the bottom slat sits on the sill")
	assert_almost_eq(shut[9].y, 0.9, 1e-4, "a slat less its groove")


func test_opening_winds_the_slats_up_into_the_housing() -> void:
	var half: Array[Vector2] = BayDoors.slats(DOOR, 0.5)
	assert_eq(half.size(), 5, "half the slats are in the housing")
	assert_almost_eq(half[0].x - 0.5 * half[0].y, 0.0, 1e-4, "the bottom slat halfway up")
	for s: Vector2 in half:
		assert_true(s.x + 0.5 * s.y <= 5.0 + 1e-4, "nothing above the housing's lip")
	var cut: Array[Vector2] = BayDoors.slats(DOOR, 0.05)
	assert_almost_eq(cut[-1].y, 0.5, 1e-4, "the top slat is cut where it enters the housing")
	assert_true(BayDoors.slats(DOOR, 1.0).is_empty(), "open, the whole shutter is rolled up")


func test_a_dark_plate_backs_the_slats_so_no_light_shows_through() -> void:
	var shut: Vector2 = BayDoors.backing(DOOR, 0.0)
	assert_almost_eq(shut, Vector2(0.0, 10.0), Vector2.ONE * 1e-4, "shut, it backs the whole shutter")
	var half: Vector2 = BayDoors.backing(DOOR, 0.5)
	assert_almost_eq(half.x - 0.5 * half.y, 0.0, 1e-4, "half open, from the bottom slat")
	assert_almost_eq(half.x + 0.5 * half.y, 5.0, 1e-4, "to the housing's lip")
	assert_eq(BayDoors.backing(DOOR, 1.0).y, 0.0, "open, nothing")


func test_the_roll_takes_its_time_and_stops_at_the_target() -> void:
	assert_almost_eq(BayDoors.advance(0.0, 1.0, BayDoors.ROLL_SECONDS * 0.5), 0.5, 1e-5)
	assert_eq(BayDoors.advance(0.9, 1.0, 5.0), 1.0)
	assert_eq(BayDoors.advance(0.1, 0.0, 5.0), 0.0)


func test_a_hull_without_doors_lists_none() -> void:
	assert_true(BayDoors.doors_of({}).is_empty())
	assert_eq(BayDoors.doors_of({"doors": [DOOR]}).size(), 1)


func test_the_bays_light_is_found_by_its_name_and_sits_in_the_doors_frame() -> void:
	var light: Dictionary = {"name": "bay_fury_1_r_light", "position": [4.0, 5.0, 2.0], "role": "bay"}
	var hp: Dictionary = {"lights": [{"name": "bay_fury_2_r_light"}, light]}
	assert_eq(BayDoors.light_of(hp, "bay_fury_1_r"), light)
	assert_true(BayDoors.light_of(hp, "bay_shuttle").is_empty(), "a bay with no light")
	assert_true(BayDoors.light_of({}, "bay_fury_1_r").is_empty())
	var at: Vector3 = BayDoors.light_offset(DOOR, light)
	assert_almost_eq(at.z, -6.0, 1e-4, "behind the shutter, in the hall")
	assert_almost_eq(BayDoors.frame(DOOR) * at, Vector3(4.0, 5.0, 2.0), Vector3.ONE * 1e-4)


func test_a_shut_door_keeps_its_bay_dark_and_the_light_grows_as_it_opens() -> void:
	assert_eq(BayDoors.light_energy(0.0), 0.0, "shut: no light leaks onto the hull")
	assert_almost_eq(BayDoors.light_energy(0.5), 0.5 * BayDoors.LIGHT_ENERGY, 1e-6)
	assert_eq(BayDoors.light_energy(1.0), BayDoors.LIGHT_ENERGY)
	assert_eq(BayDoors.light_energy(2.0), BayDoors.LIGHT_ENERGY)


func test_a_door_node_lights_its_hall_only_while_open() -> void:
	var light: Dictionary = {"name": "bay_fury_1_r_light", "position": [4.0, 5.0, 2.0], "colour": [0.75, 0.02, 0.01], "range_m": 68.0}
	var node: BayDoorNode = BayDoorNode.create(DOOR, light)
	assert_not_null(node.emitter)
	assert_eq(node.emitter.energy, 0.0, "shut by default")
	assert_eq(node.emitter.omni_range, 68.0)
	node.snap(true)
	assert_eq(node.emitter.energy, BayDoors.LIGHT_ENERGY, "open, the hall is lit red")
	node.snap(false)
	assert_eq(node.emitter.energy, 0.0)
	node.free()
	var dark: BayDoorNode = BayDoorNode.create(DOOR)
	assert_null(dark.emitter, "no light in the hardpoints, no emitter")
	dark.free()


func test_a_door_rolled_open_in_fixed_ticks_is_fully_open() -> void:
	# 60 ticks a second once left it a rounding short of 1, and the hangar, which waits for 1, launched nothing.
	for hz: float in [60.0, 120.0, 144.0, 480.0]:
		var node: BayDoorNode = BayDoorNode.create(DOOR)
		node.set_open(true)
		var ticks: int = 0
		while node.is_rolling() and ticks < 10000:
			node._physics_process(1.0 / hz)
			ticks += 1
		assert_eq(node.amount, 1.0, "fully open at %d ticks a second" % int(hz))
		node.set_open(false)
		while node.is_rolling() and ticks < 20000:
			node._physics_process(1.0 / hz)
			ticks += 1
		assert_eq(node.amount, 0.0, "and fully shut")
		node.free()


func test_a_door_rolls_on_the_physics_tick_whatever_the_frame_rate() -> void:
	# A slow frame (or a fast sim, 16 or 32 ticks a frame) must not hold the door back: the ships that wait for it fly on the
	# tick, so after every tick the door is where that much sim time has rolled it, drawn or not.
	var tick_s: float = 1.0 / 60.0
	for ticks_a_frame: int in [1, 4, 16, 32]:
		var node: BayDoorNode = BayDoorNode.create(DOOR)
		node.set_open(true)
		var ticks: int = 0
		var drawn: int = 0
		while node.is_rolling() and ticks < 1000:
			node._physics_process(tick_s)
			ticks += 1
			assert_almost_eq(node.amount, minf(float(ticks) * tick_s / BayDoors.ROLL_SECONDS, 1.0), 1e-5,
					"tick %d at %d ticks a frame" % [ticks, ticks_a_frame])
			if ticks % ticks_a_frame == 0 and node.is_processing():
				node._process(tick_s * float(ticks_a_frame))
				drawn += 1
		assert_eq(node.amount, 1.0, "open after the roll's ticks at %d ticks a frame" % ticks_a_frame)
		assert_eq(ticks, ceili(BayDoors.ROLL_SECONDS / tick_s - 1e-4), "in the roll's sim time, not its frames")
		if node.is_processing():
			node._process(tick_s)  # the next frame draws the last tick
		assert_false(node.is_processing(), "once the open door is drawn, the frames stop")
		assert_eq((node as ShutterDoorNode).slats.multimesh.visible_instance_count, BayDoors.slats(DOOR, 1.0).size(), "drawn open")
		assert_eq(drawn, ticks / ticks_a_frame, "drawn once a frame, not once a tick")
		node.free()


func test_a_door_with_no_power_stays_put_and_hold_and_snap_stop_it() -> void:
	var node: BayDoorNode = BayDoorNode.create(DOOR)
	node.set_open(true)
	node._physics_process(0.6)
	var at: float = node.amount
	node.set_power(0.0)
	node.set_open(false)
	assert_true(node.is_open(), "a dark door is not told to shut")
	node.hold(0.3)
	assert_false(node.is_rolling(), "held part-way, it does not roll")
	assert_eq(node.amount, 0.3)
	node.set_power(1.0)
	node.set_open(true)
	assert_true(node.is_rolling())
	node.snap(false)
	assert_false(node.is_rolling(), "a snap stops the roll")
	assert_false(node.is_processing())
	assert_eq(node.amount, 0.0)
	assert_gt(at, 0.0)
	node.free()


func test_a_door_says_once_when_it_starts_to_open_or_shut() -> void:
	var node: BayDoorNode = BayDoorNode.create(DOOR)
	add_child_autofree(node)
	var said: Array[bool] = []
	var places: Array[Vector3] = []
	node.moving.connect(func(opening: bool, at: Vector3) -> void:
		said.append(opening)
		places.append(at))
	node.set_open(false)
	assert_eq(said, [] as Array[bool], "shut already")
	node.set_open(true)
	node.set_open(true)  # a hangar says so every tick
	assert_eq(said, [true] as Array[bool])
	assert_eq(places[0], node.global_position, "at the door")
	node._physics_process(0.3)
	node.set_open(false)
	assert_eq(said, [true, false] as Array[bool], "turned back half-way")
	node.snap(true)
	node.hold(0.5)
	node.set_power(0.0)
	node.set_open(true)
	assert_eq(said.size(), 2, "set in place, or dark: silent")


func test_a_tall_door_rolls_in_its_own_time() -> void:
	assert_almost_eq(BayDoors.roll_seconds(DOOR), BayDoors.ROLL_SECONDS, 1e-6, "a fighter bay's door")
	var tall: Dictionary = DOOR.merged({"roll_s": 8.0})
	assert_almost_eq(BayDoors.roll_seconds(tall), 8.0, 1e-6)
	assert_almost_eq(BayDoors.advance(0.0, 1.0, 2.0, BayDoors.roll_seconds(tall)), 0.25, 1e-6, "a quarter open after a quarter of its time")
	assert_almost_eq(BayDoors.advance(0.0, 1.0, BayDoors.ROLL_SECONDS), 1.0, 1e-6, "the others as before")


func test_a_steady_lamp_is_not_the_doors_to_light() -> void:
	var red: Dictionary = {"name": "bay_a_light", "position": [0.0, 0.0, 0.0], "colour": [1.0, 0.0, 0.0]}
	var white: Dictionary = {"name": "bay_b_light", "position": [0.0, 0.0, 0.0], "colour": [1.0, 1.0, 1.0], "energy": 1.2,
			"attenuation": 0.8, "steady": true}
	var hardpoints: Dictionary = {"lights": [red, white]}
	assert_eq(BayDoors.door_light_of(hardpoints, "bay_a"), red, "a fighter bay's door lights its hall as it opens")
	assert_eq(BayDoors.door_light_of(hardpoints, "bay_b"), {}, "a steady lamp stays lit, door or no door")
	assert_almost_eq(BayDoors.lamp_energy(red), BayDoors.LIGHT_ENERGY, 1e-6)
	assert_almost_eq(BayDoors.lamp_energy(white), 1.2, 1e-6, "its own energy")
	assert_almost_eq(BayDoors.lamp_attenuation(white), 0.8, 1e-6)
	assert_almost_eq(BayDoors.lamp_specular(red), LightEmitter.DEFAULT_SPECULAR, 1e-6, "a fighter bay's lamp glints as any light")
	assert_almost_eq(BayDoors.lamp_specular(white.merged({"specular": 0.0})), 0.0, 1e-6, "a soft lamp does not")
	assert_almost_eq(BayDoors.light_energy(0.5, BayDoors.lamp_energy(white)), 0.6, 1e-6)


func test_a_steady_lamp_is_lit_beside_its_door_and_a_door_lit_one_is_not() -> void:
	var hardpoints: Dictionary = {"bays": [{"name": "bay_a"}, {"name": "bay_b"}],
			"doors": [DOOR.merged({"name": "bay_a_door"}, true), DOOR.merged({"name": "bay_b_door"}, true)],
			"lights": [{"name": "bay_a_light", "position": [0.0, 0.0, 0.0], "colour": [1.0, 0.0, 0.0], "range_m": 40.0},
					{"name": "bay_b_light", "position": [1.0, 2.0, 3.0], "colour": [1.0, 1.0, 1.0], "range_m": 90.0, "energy": 1.2, "steady": true}]}
	var hull := Node3D.new()
	add_child_autofree(hull)
	var lamps: CapitalBayLamps = CapitalBayLamps.make(hull, hardpoints)
	assert_not_null(lamps)
	if lamps == null:
		return
	autofree(lamps)
	assert_eq(lamps.emitters.size(), 1, "only the steady one: the other is its door's")
	assert_eq(lamps.emitters[0].offset, Vector3(1.0, 2.0, 3.0))
	assert_almost_eq(lamps.emitters[0].energy, 1.2, 1e-6)
	assert_true(lamps.emitters[0].interior_only, "it lights the hall, not the hull")
	lamps.set_level(0.5)
	assert_almost_eq(lamps.emitters[0].energy, 0.6, 1e-6, "it dims from its own energy")


func test_a_carriers_doors_stand_open_while_craft_fly_and_a_while_after() -> void:
	assert_true(CarrierBayDoors.open_with(1, 0.0), "a craft launching or coming home")
	assert_true(CarrierBayDoors.open_with(0, CarrierBayDoors.LINGER_S - 0.1), "just after the last one")
	assert_false(CarrierBayDoors.open_with(0, CarrierBayDoors.LINGER_S), "shut once it has been quiet a while")
	assert_false(CarrierBayDoors.open_with(0, INF), "shut from the start")


func test_a_door_takes_its_own_colour_and_a_lit_hall_lights_its_inner_face() -> void:
	assert_eq(BayDoors.colour_of(DOOR), BayDoors.SLAT_COLOR, "a fighter bay's pale steel")
	var steel: Dictionary = DOOR.merged({"colour": [0.36, 0.4, 0.46]})
	assert_eq(BayDoors.colour_of(steel), Color(0.36, 0.4, 0.46))
	var plain: BayDoorNode = BayDoorNode.create(DOOR)
	var lit: BayDoorNode = BayDoorNode.create(steel, {}, true)
	autofree(plain)
	autofree(lit)
	var slats: StandardMaterial3D = ((lit as ShutterDoorNode).slats.multimesh.mesh as BoxMesh).material as StandardMaterial3D
	assert_eq(slats.albedo_color, Color(0.36, 0.4, 0.46))
	assert_ne((((plain as ShutterDoorNode).slats.multimesh.mesh as BoxMesh).material as StandardMaterial3D).albedo_color, slats.albedo_color, "the others keep theirs")
	var inner: MeshInstance3D = lit.get_node(^"Backing") as MeshInstance3D
	assert_eq(inner.layers, LightRig.INTERIOR_LAYER, "its inner face is in the hall's light alone")
	assert_eq((inner.mesh as BoxMesh).material, slats, "in the slats' colour")
	var dark: MeshInstance3D = plain.get_node(^"Backing") as MeshInstance3D
	assert_eq(dark.layers & LightRig.INTERIOR_LAYER, 0, "a door whose hall goes dark keeps its dark plate")


const BLIND: Dictionary = {"name": "bay_aft_door", "kind": "blind", "position": [0.0, 0.0, 0.0], "forward": [0.0, 0.0, 1.0],
		"up": [0.0, 1.0, 0.0], "size_m": [70.0, 90.0, 1.6], "slats": 9, "widths_m": [50.0, 64.0, 70.0, 70.0, 70.0, 70.0, 68.0, 64.0, 56.0], "bar_m": [4.6, 5.0]}


# The corners of a half slat's plate and of its bar's face, in the door's frame.
func _corners(half: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var bar: Vector2 = BayDoors.blind_bar(BLIND)
	for x: float in [0.0, 1.0]:
		for side: float in [-0.5, 0.5]:
			out.append(half * Vector3(x, side, -0.8))
			out.append(half * Vector3(x, side, 0.8))
			out.append(half * Vector3(x, side * bar.x, 0.8 + bar.y))
	return out


func test_a_shut_blind_covers_its_mouth_without_a_gap() -> void:
	assert_true(BayDoors.is_blind(BLIND))
	assert_false(BayDoors.is_blind(DOOR), "a roll-up door is none")
	var halves: Array[Transform3D] = BayDoors.blind_halves(BLIND, 0.0)
	assert_eq(halves.size(), 18, "two halves to a slat")
	for i: int in 9:
		var port: Transform3D = halves[2 * i]
		var starboard: Transform3D = halves[2 * i + 1]
		assert_almost_eq(port * Vector3.RIGHT, starboard * Vector3.RIGHT, Vector3.ONE * 1e-3, "the halves meet in the middle")
		assert_almost_eq((port * Vector3.ZERO).x, -0.5 * float((BLIND["widths_m"] as Array)[i]), 1e-3, "hinged at the slat's own end")
		assert_almost_eq((port * Vector3(0.0, 0.5, 0.0)).y, -45.0 + 10.0 * float(i + 1), 1e-3, "up to the next slat")
		assert_almost_eq((port * Vector3.BACK).z, 1.0, 1e-3, "the bars look out")
		assert_almost_eq((starboard * Vector3.BACK).z, 1.0, 1e-3)


func test_an_open_blind_lies_along_the_halls_walls() -> void:
	var halves: Array[Transform3D] = BayDoors.blind_halves(BLIND, 1.0)
	for i: int in halves.size():
		var edge: float = 0.5 * float((BLIND["widths_m"] as Array)[i / 2])
		for corner: Vector3 in _corners(halves[i]):
			assert_true(absf(corner.x) > edge - 6.0, "slat %d leaves the middle free" % i)
			assert_true(corner.z < 0.01, "and lies inside the hall")


func test_a_blinds_slats_turn_edge_on_before_they_swing() -> void:
	var turned: Array[Transform3D] = BayDoors.blind_halves(BLIND, BayDoors.BLIND_TURNED)
	for i: int in turned.size():
		assert_almost_eq((turned[i] * Vector3.RIGHT).x, 0.0, 1e-3, "still across the mouth")
		var face: Vector3 = turned[i].basis.z.normalized()
		assert_true(absf(face.z) < 0.2, "edge-on to the sky")


func test_a_blinds_slats_never_touch_as_it_opens() -> void:
	for step: int in 41:
		var halves: Array[Transform3D] = BayDoors.blind_halves(BLIND, float(step) / 40.0)
		for i: int in range(0, halves.size() - 2, 2):
			var up: Vector3 = halves[i].basis.y.normalized()
			var next: Vector3 = halves[i + 2].origin - halves[i].origin
			var apart: float = next.dot(halves[i].basis.z.normalized())
			var where: String = "slat %d at %.2f" % [i / 2, float(step) / 40.0]
			assert_true(absf(next.dot(up)) > 9.8 or absf(apart) > 1.6, "the plates, " + where)
			assert_true(absf(next.dot(up)) > 7.3 or absf(apart) > 6.6, "a bar and the next plate, " + where)


func test_a_blind_door_node_keeps_every_half_and_lights_its_hall() -> void:
	var light: Dictionary = {"name": "bay_aft_light", "position": [0.0, 0.0, -50.0], "colour": [0.7, 0.8, 1.0], "range_m": 200.0, "energy": 9.0}
	var node: BayDoorNode = BayDoorNode.create(BLIND, light)
	assert_eq((node as BlindDoorNode).slats.multimesh.instance_count, 18)
	assert_eq(node.emitter.energy, 0.0, "shut: dark")
	node.snap(true)
	assert_true(node.visible, "its slats stay in the picture, folded aside")
	assert_eq(node.emitter.energy, 9.0)
	assert_eq(node.get_child_count(), 1, "its slats alone, no dark plate: they leave no groove")
	node.free()
