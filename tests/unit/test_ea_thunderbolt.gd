extends GutTest
## The Thunderbolt as a flown fighter: its catalogue entry, its `ShipSpec` against the Starfury's (heavier and tougher, pushes and
## turns a tenth harder, brakes the same), its nine linked guns against the loadout row, its mass and inertia against the hull they
## come from, and the wing's color on its far mesh and on the nose the pilot sees. What needs the generated asset skips without it.

const TYPE: StringName = &"ea_thunderbolt"
const LOADOUTS: String = "res://data/capitals/loadouts.json"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh first"


func _spec() -> ShipSpec:
	return ShipCatalog.spec_for(TYPE)


func _loadouts() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(LOADOUTS))


func _hardpoints() -> Dictionary:
	var path: String = ShipSpec.ASSET_ROOT.path_join("ea_thunderbolt/hardpoints.json")
	if not FileAccess.file_exists(path):
		pending("ea_thunderbolt is not generated (%s)" % GEN_ASSETS_HINT)
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path))


# How long a gun fires on a full charge, s.
func _charge_s(gun: WeaponSpec) -> float:
	return gun.capacitor_capacity / (gun.capacitor_cost_per_shot / gun.shot_interval_s - gun.capacitor_recharge_per_s)


# Damage per second a gun keeps up once its capacitor is drained.
func _sustained(gun: WeaponSpec) -> float:
	return gun.capacitor_recharge_per_s / gun.capacitor_cost_per_shot * gun.damage


func test_the_catalogue_flies_it_for_earthforce_with_a_cockpit() -> void:
	var data: ShipCatalogData = ShipCatalog.data()
	assert_eq(data.faction(TYPE), &"earth_alliance")
	assert_eq(data.role(TYPE), &"fighter")
	assert_true(data.is_pooled(TYPE))
	assert_eq(data.text(TYPE, "ai_profile"), "ally_starfury")
	assert_eq(_spec().asset_id, "ea_thunderbolt")
	assert_true(_spec().has_cockpit_interior)


func test_its_nine_guns_fire_as_one_and_weaker_than_a_starfurys_four() -> void:
	var gun: WeaponSpec = _spec().weapon
	var fury: WeaponSpec = ShipCatalog.spec_for(&"starfury_ally").weapon
	var row: Dictionary = _loadouts()["weapons"]["thunderbolt_guns"]
	assert_eq(gun, WeaponSpec.of_weapon(&"thunderbolt_guns"))
	assert_eq(gun.damage, float(row["damage"]))
	assert_true(gun.fire_linked, "all nine together until the player switches")
	# Linked, the nine leave together once a cycle; one by one they share it.
	assert_almost_eq(gun.shot_interval_s, float(row["cycle_s"]) / float(row["barrels"]), 1e-6)
	assert_lt(gun.damage / gun.shot_interval_s, fury.damage / fury.shot_interval_s, "its burst is the slower one")
	assert_lt(_sustained(gun), _sustained(fury), "and it keeps up less")
	assert_gt(gun.damage / gun.shot_interval_s, _sustained(fury), "but a burst is quicker than what a Starfury keeps up")
	assert_almost_eq(_charge_s(gun), _charge_s(fury), 0.3, "a full charge lasts as long")
	assert_eq(gun.muzzle_speed_mps, fury.muzzle_speed_mps)


func test_it_is_heavier_and_tougher_and_turns_and_pushes_a_tenth_harder() -> void:
	var bolt: ShipSpec = _spec()
	var fury: ShipSpec = ShipCatalog.spec_for(&"starfury_ally")
	assert_eq(bolt.hull_max, float(_loadouts()["hulls"][String(TYPE)]["hull"]))
	assert_gt(bolt.mass, fury.mass)
	assert_almost_eq(bolt.pod_main_thrust / bolt.mass, 1.1 * fury.pod_main_thrust / fury.mass, 0.01)
	assert_almost_eq(bolt.pod_retro_thrust / bolt.mass, fury.pod_retro_thrust / fury.mass, 0.01)
	assert_almost_eq(bolt.rcs_force_max.x / bolt.mass, fury.rcs_force_max.x / fury.mass, 0.01)
	for axis: int in 3:
		var turn_in: float = (bolt.rcs_torque_max[axis] / bolt.inertia[axis]) / (fury.rcs_torque_max[axis] / fury.inertia[axis])
		assert_almost_eq(turn_in, 1.1, 0.01, "axis %d turns in" % axis)
		assert_gt(bolt.rate_max[axis], fury.rate_max[axis], "axis %d tops out" % axis)
	assert_almost_eq(bolt.fuel_capacity_kg, 4.0 * bolt.pod_main_thrust / bolt.exhaust_velocity * 600.0, 100.0, "ten minutes of mains")


func test_its_tier_term_is_the_fitted_one() -> void:
	# Fitted against full fidelity in six-a-side fights with renegade Starfuries: the term whose losses stand in the same relation.
	assert_almost_eq(_spec().tier_hit_scale, 2.3, 1e-6)


func test_its_mass_inertia_and_guns_are_the_hulls() -> void:
	var hp: Dictionary = _hardpoints()
	if hp.is_empty():
		return
	assert_eq(_spec().mass, float(hp["mass_kg"]))
	var estimate: Array = hp["inertia_estimate_kg_m2"]
	for axis: int in 3:
		assert_almost_eq(_spec().inertia[axis], float(estimate[axis]), 0.002 * float(estimate[axis]), "inertia axis %d" % axis)
	assert_eq((hp["muzzles"] as Array).size(), int(_loadouts()["weapons"]["thunderbolt_guns"]["barrels"]))
	assert_eq(ThrusterLayout.from_dict(hp, Vector3.ZERO).error, "", "the thruster layout reads")


func test_a_wings_color_shows_from_afar_and_on_the_nose_the_pilot_sees() -> void:
	if _hardpoints().is_empty():
		return
	var section: Dictionary = MeshAssets.livery_section("ea_thunderbolt")
	var host := Node3D.new()
	add_child_autofree(host)
	var hull := MeshInstance3D.new()
	host.add_child(hull)
	var interior := MeshInstance3D.new()
	host.add_child(interior)
	var looks := ShipLooks.new()
	var beta: Livery = Livery.for_wing("beta", 3, section)
	looks.load_visuals(_spec(), hull, interior, beta, true, "BETA 3")
	var far := host.get_node_or_null(NodePath(HullFarMesh.NODE_NAME)) as MeshInstance3D
	assert_not_null(far, "it has a far mesh")
	if far != null:
		assert_true((far.mesh.surface_get_material(0) as ShaderMaterial).shader == MeshAssets.LIVERY_SHADER)
		assert_eq(far.get_instance_shader_parameter(&"livery_primary"), Livery.shader_value(beta.primary))
		assert_eq(int(far.get_instance_shader_parameter(&"livery_fields")), 0, "no number out there")
	looks.apply_hull_visuals(hull, true, false)
	assert_ne(hull.mesh, looks.hull_mesh, "the hull as its pilot sees it")
	assert_true((hull.get_active_material(0) as ShaderMaterial).shader == MeshAssets.LIVERY_SHADER, "the nose over the panel takes the wing's color")
	assert_eq(hull.get_instance_shader_parameter(&"livery_primary"), Livery.shader_value(beta.primary))
	looks.set_livery(_spec(), Livery.player(section), hull)
	assert_eq(hull.get_instance_shader_parameter(&"livery_primary"), Livery.shader_value(Livery.player(section).primary), "changed in the seat")
