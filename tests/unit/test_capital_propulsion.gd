extends GutTest
## A capital's drive as the flight step's nozzles (M10-T07, Q51): the engines become mains with stand-in retros at their places;
## a reaction hull keeps its spec, a gravitic one gets a fraction of its forward thrust backward and sideways; the broadcast
## range per class comes from the capitals' data.


func _engine(name: String, x: float) -> Dictionary:
	return {"name": name, "section": "engine", "position": [x, 0.0, 150.0], "thrust": [0.0, 0.0, -1.0],
			"exhaust": [0.0, 0.0, 1.0], "share": 0.25}


func _hardpoints(xs: Array[float]) -> Dictionary:
	var engines: Array = []
	for i: int in xs.size():
		engines.append(_engine("engine_%d" % i, xs[i]))
	return {"center_of_mass": [0.0, 1.0, 0.0], "engines": engines}


func _spec(propulsion: StringName, retro: float = 0.0, fraction: float = 0.0) -> ShipSpec:
	var spec := ShipSpec.new()
	spec.pod_main_thrust = 6.0e6
	spec.pod_retro_thrust = retro
	spec.rcs_force_max = Vector3(1.0e6, 1.0e6, 0.0)
	spec.propulsion = propulsion
	spec.gravitic_fraction = fraction
	return spec


func test_every_engine_is_a_main_with_a_stand_in_retro_at_its_place() -> void:
	var layout: ThrusterLayout = CapitalPropulsion.layout(_hardpoints([25.0, 25.0, -25.0, -25.0]))
	assert_true(layout.valid, layout.error)
	assert_eq(CapitalPropulsion.main_count(layout), 4)
	assert_eq(layout.nozzle_count(), 8, "four mains and four retros")
	assert_eq(layout.center_of_mass, Vector3(0.0, 1.0, 0.0), "about the hardpoints' centre of mass")
	for i: int in 4:
		assert_eq(layout.nozzle_positions[i + 4], layout.nozzle_positions[i], "each retro sits at its main")
		assert_eq(layout.nozzle_exhausts[i + 4], -layout.nozzle_exhausts[i], "pointing the other way")
	assert_almost_eq(layout.thrust_axis(ThrusterLayout.Group.R_MAIN).z, -2.0, 1e-6, "the mains push forward")
	assert_almost_eq(layout.thrust_axis(ThrusterLayout.Group.R_RETRO).z, 2.0, 1e-6, "the retros push aft")


func test_an_engine_on_the_centre_line_serves_both_sides() -> void:
	var layout: ThrusterLayout = CapitalPropulsion.layout(_hardpoints([0.0]))
	assert_true(layout.valid, layout.error)
	assert_eq(CapitalPropulsion.main_count(layout), 2, "listed right and left, so the step's two sides both have it")


func test_a_hull_with_no_engines_gives_no_layout() -> void:
	var layout: ThrusterLayout = CapitalPropulsion.layout({"center_of_mass": [0.0, 0.0, 0.0]})
	assert_false(layout.valid)
	assert_string_contains(layout.error, "engines")


func test_a_gravitic_hull_with_no_engines_is_its_own_drive() -> void:
	var hardpoints: Dictionary = {"center_of_mass": [4.0, 1.0, -7.0], "engines": []}
	var layout: ThrusterLayout = CapitalPropulsion.layout(hardpoints, false, true)
	assert_true(layout.valid, layout.error)
	assert_eq(CapitalPropulsion.main_count(layout), 2, "one drive, listed right and left")
	for at: Vector3 in layout.nozzle_positions:
		assert_eq(at, layout.center_of_mass, "at its middle, so its thrust never turns it")
	assert_false(CapitalPropulsion.layout(hardpoints).valid, "a reaction hull needs its engines")
	var with_engines: ThrusterLayout = CapitalPropulsion.layout(_hardpoints([25.0, -25.0]), false, true)
	assert_eq(with_engines.nozzle_positions, CapitalPropulsion.layout(_hardpoints([25.0, -25.0])).nozzle_positions, "one that has them flies on them")


func test_a_reaction_hull_flies_its_spec_as_it_is() -> void:
	var with_retros: ShipSpec = _spec(CapitalPropulsion.REACTION, 3.0e6)
	assert_same(CapitalPropulsion.flight_spec(with_retros, 4), with_retros)
	assert_true(CapitalPropulsion.has_retros(with_retros))
	assert_false(CapitalPropulsion.has_retros(_spec(CapitalPropulsion.REACTION, 0.0)), "no room for retros: it flips")
	assert_false(CapitalPropulsion.is_gravitic(with_retros))
	var weak: ShipSpec = _spec(CapitalPropulsion.REACTION, 6.0e5)
	assert_false(CapitalPropulsion.has_retros(weak), "a tenth of the mains is no brake: it turns about")
	assert_true(CapitalPropulsion.has_weak_retros(weak))
	assert_false(CapitalPropulsion.has_weak_retros(with_retros))


func test_a_gravitic_hull_pushes_a_fraction_of_its_forward_thrust_along_every_other_axis() -> void:
	var spec: ShipSpec = _spec(CapitalPropulsion.GRAVITIC, 0.0, 0.4)
	var flown: ShipSpec = CapitalPropulsion.flight_spec(spec, 4)
	assert_ne(flown, spec, "a copy: the shared resource is untouched")
	assert_eq(spec.pod_retro_thrust, 0.0)
	assert_almost_eq(flown.pod_retro_thrust, 0.4 * 6.0e6, 1.0, "backward: the fraction of each main")
	assert_almost_eq(flown.rcs_force_max.x, 0.4 * 4.0 * 6.0e6, 1.0, "sideways: the fraction of the whole forward thrust")
	assert_almost_eq(flown.rcs_force_max.y, 0.4 * 4.0 * 6.0e6, 1.0)
	assert_true(CapitalPropulsion.has_retros(spec), "it never needs to flip")


func test_broadcast_range_of_warships_and_civilian_hulls_from_the_data() -> void:
	CapitalData.reload()
	assert_almost_eq(CapitalData.broadcast_range_m(false), 1.0e5, 1e-3, "warships 100 km, as an allied fighter")
	assert_almost_eq(CapitalData.broadcast_range_m(true), 25000.0, 1e-3, "civilian hulls as far as the sensors see")


func test_a_refit_keeps_the_power_it_was_made_with() -> void:
	var hardpoints: Dictionary = _hardpoints([25.0, -25.0])
	var spec: ShipSpec = _spec(CapitalPropulsion.REACTION)
	var damage: CapitalDamage = CapitalDamage.build(CapitalSections.new(), hardpoints, 1.0e6)
	var stages: HulkStages = HulkStages.from_rules(1)
	var drive := CapitalPropulsion.new()
	drive.full_layout = CapitalPropulsion.layout(hardpoints)
	drive.refit(hardpoints, damage, stages, spec)
	assert_eq(drive.fitted_power, damage.power(), "whole: the reactors'")
	assert_gt(drive.fitted_power, 0.0)
	damage.is_disabled = true
	drive.refit(hardpoints, damage, stages, spec)
	assert_eq(drive.fitted_power, 1.0, "winding down: what it had before the loss")
	stages.finish()
	drive.refit(hardpoints, damage, stages, spec)
	assert_eq(drive.fitted_power, 0.0, "cold")


func test_the_live_engines_keep_their_thrust_as_built_when_one_side_is_lost() -> void:
	var hardpoints: Dictionary = _hardpoints([25.0, 25.0, -25.0, -25.0])
	var both: Dictionary = CapitalPropulsion.live_layout(hardpoints, PackedStringArray(["engine_0", "engine_2"]))
	assert_true((both["layout"] as ThrusterLayout).valid)
	assert_eq(CapitalPropulsion.main_count(both["layout"]), 2, "one a side, as built")
	assert_eq(both["nozzle_scale"], 1.0)
	var port: Dictionary = CapitalPropulsion.live_layout(hardpoints, PackedStringArray(["engine_2", "engine_3"]))
	var layout: ThrusterLayout = port["layout"]
	assert_true(layout.valid, "the port pair alone still makes a layout (M10-T08)")
	assert_eq(CapitalPropulsion.main_count(layout), 4, "each listed on both sides")
	assert_almost_eq(float(port["nozzle_scale"]) * 4.0, 2.0, 1e-9, "at half thrust a nozzle: the two engines' thrust")
	for i: int in 4:
		assert_lt(layout.nozzle_positions[i].x, 0.0, "at the port engines' places")
	var centre: Dictionary = CapitalPropulsion.live_layout(_hardpoints([0.0, 25.0, -25.0]), PackedStringArray(["engine_0"]))
	assert_eq(centre["nozzle_scale"], 1.0, "a centre-line engine already counts on both sides")
	var none: Dictionary = CapitalPropulsion.live_layout(hardpoints, PackedStringArray())
	assert_false((none["layout"] as ThrusterLayout).valid, "no live engine")
	assert_eq(none["nozzle_scale"], 0.0)


# `hardpoints` with braking engines of its own below its bow: {name: [x, share, section]}.
func _with_retros(hardpoints: Dictionary, retros: Dictionary) -> Dictionary:
	var out: Dictionary = hardpoints.duplicate()
	out[RetroEngines.KEY] = retros.keys().map(func(name: String) -> Dictionary:
		return {"name": name, "section": retros[name][2], "position": [retros[name][0], -60.0, -400.0], "thrust": [0.0, 0.0, 1.0],
				"exhaust": [0.0, 0.0, -1.0], "share": retros[name][1]})
	return out


func test_braking_engines_of_its_own_take_the_stand_ins_place() -> void:
	var plain: Dictionary = _hardpoints([25.0, 25.0, -25.0, -25.0])
	var layout: ThrusterLayout = CapitalPropulsion.layout(_with_retros(plain, {"r": [14.0, 0.5, "chin"], "l": [-14.0, 0.5, "chin"]}))
	assert_true(layout.valid, layout.error)
	for i: int in 4:
		assert_eq(layout.nozzle_positions[i], CapitalPropulsion.layout(plain).nozzle_positions[i], "the mains stay")
		assert_eq(layout.nozzle_positions[i + 4], Vector3(14.0 * signf(layout.nozzle_positions[i].x), -60.0, -400.0), "each side brakes on its own")
		assert_eq(layout.nozzle_exhausts[i + 4], Vector3.FORWARD)
	assert_almost_eq(layout.thrust_axis(ThrusterLayout.Group.R_RETRO).z, 2.0, 1e-6)


func test_unequal_sides_push_from_the_middle_of_all_their_retros() -> void:
	var places: Dictionary = RetroEngines.places(_with_retros(_hardpoints([25.0, -25.0]), {"r": [12.0, 0.75, "chin"], "l": [-12.0, 0.25, "chin"]}))
	assert_eq(places["right"], places["left"])
	assert_almost_eq(float(places["right"]["position"][0]), 6.0, 1e-6, "nearer the stronger one")
	var one: Dictionary = RetroEngines.places(_with_retros(_hardpoints([25.0, -25.0]), {"l": [-12.0, 0.5, "chin"]}))
	assert_almost_eq(float(one["right"]["position"][0]), -12.0, 1e-6, "one left: both sides of the step push from it")
	assert_eq(RetroEngines.places(_hardpoints([25.0, -25.0])), {}, "a hull without any has its stand-ins")


func test_a_refit_brakes_on_the_retros_whose_sections_stand() -> void:
	var hardpoints: Dictionary = _with_retros(_hardpoints([25.0, 25.0, -25.0, -25.0]), {"r": [14.0, 0.5, "chin_r"], "l": [-14.0, 0.5, "chin_l"]})
	var box: Dictionary = {"kind": "structure", "hull_share": 0.1, "aabb_min": [-20.0, -90.0, -400.0], "aabb_max": [20.0, -30.0, -300.0]}
	var damage: CapitalDamage = CapitalDamage.from_entries({"chin_r": box, "chin_l": box}, hardpoints, 1.0e6)
	var spec: ShipSpec = _spec(CapitalPropulsion.REACTION, 3.0e6)
	var drive := CapitalPropulsion.new()
	drive.full_layout = CapitalPropulsion.layout(hardpoints)
	var braking := func() -> float:
		var fitted: Dictionary = drive.refit(hardpoints, damage, HulkStages.from_rules(1), spec)
		return float(CapitalPropulsion.main_count(fitted["layout"])) * (fitted["flight_spec"] as ShipSpec).pod_retro_thrust / drive.fitted_power
	assert_almost_eq(float(braking.call()), 4.0 * 3.0e6, 1.0)
	damage.hit_part("engine:engine_0", 1e9)
	assert_almost_eq(float(braking.call()), 4.0 * 3.0e6, 1.0, "a main engine lost costs no braking")
	damage.hit_part("chin_r", 1e9)
	assert_almost_eq(float(braking.call()), 2.0 * 3.0e6, 1.0, "one retro left: half")
	damage.hit_part("chin_l", 1e9)
	assert_eq(float(braking.call()), 0.0, "none left")
