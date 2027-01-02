extends GutTest
## The capital guns and launchers as data (M10-T14, D12.9): every capital bolt, missile and torpedo weapon in
## `data/capitals/loadouts.json` has its `WeaponSpec` with the loadouts' numbers, no weapon keeps the dropped `push` trait and the
## Brakiri carry only pulse lasers and interceptors (Q56), and `CapitalGunMounts` reads the built hulls' mounts: the Omega's
## turrets and launchers, the Nova's fixed forward and aft guns (Q71), the Hyperion's fixed heavies and torpedoes with its damage
## scale (Q54).

const LOADOUTS: String = "res://data/capitals/loadouts.json"
const GUN_KINDS: Array[String] = ["bolt_light", "bolt_medium", "bolt_heavy", "bolt_fixed", "missile", "torpedo"]


func _loadouts() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(LOADOUTS)) as Dictionary


func _hardpoints(type_id: String) -> Dictionary:
	var path: String = "res://assets/generated/%s/hardpoints.json" % type_id
	if not FileAccess.file_exists(path):
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary


func test_every_capital_gun_and_launcher_in_the_loadouts_has_a_spec_with_its_numbers() -> void:
	var count: int = 0
	var weapons: Dictionary = _loadouts()["weapons"]
	for id: String in weapons:
		var row: Dictionary = weapons[id]
		var kind: String = str(row["kind"])
		if not GUN_KINDS.has(kind):
			continue
		count += 1
		var spec: WeaponSpec = WeaponSpec.of_weapon(StringName(id))
		assert_not_null(spec, "%s has assets/weapons/%s.tres" % [id, id])
		if spec == null:
			continue
		assert_eq(spec.weapon_id, StringName(id), id)
		assert_eq(spec.beam_kind, WeaponSpec.BEAM_NONE, id)
		assert_eq(spec.role, StringName(str(row["role"])), id)
		assert_eq(spec.damage, float(row["damage"]), id)
		assert_eq(spec.shot_interval_s, float(row["cycle_s"]), id)
		assert_eq(spec.muzzle_speed_mps, float(row["speed_mps"]), id)
		assert_eq(spec.turret_range_m, float(row["range_m"]), id)
		assert_eq(spec.barrels, int(row.get("barrels", 1)), id)
		assert_eq(spec.barrels_in_turn, bool(row.get("barrels_in_turn", false)), id)
		assert_eq(spec.shot_spacing_s(), float(row["cycle_s"]) / (float(row["barrels"]) if row.has("barrels_in_turn") else 1.0), id)
		assert_eq([spec.launch_apart_s, spec.press_apart_s], [float(row.get("apart_s", 0.0)), float(row.get("press_apart_s", 0.0))], id)
		assert_eq([spec.uneven, spec.uneven_clumps], [float(row.get("uneven", 0.0)), int(row.get("uneven_clumps", 0))], id)
		assert_eq(spec.burst_shots, int(row.get("burst", 1)), id)
		assert_eq(spec.weapon_trait, StringName(str(row.get("trait", ""))), id)
		var warhead: int = {"missile": WeaponSpec.WARHEAD_MISSILE, "torpedo": WeaponSpec.WARHEAD_TORPEDO}.get(kind, WeaponSpec.WARHEAD_NONE)
		assert_eq(spec.warhead, warhead, "%s's warhead" % id)
		if warhead != WeaponSpec.WARHEAD_NONE:
			assert_eq(spec.toughness, int(row.get("toughness", 1)), id)
			assert_eq([spec.speed_up_s, spec.launch_speed_mps, spec.launch_turn_rad_s, spec.launch_straight_m],
					[float(row.get("speed_up_s", 0.0)), float(row.get("launch_mps", 0.0)), float(row.get("launch_turn_rad_s", 0.0)),
					float(row.get("straight_m", 0.0))], id)
			if row.has("speed_up_s"):
				assert_eq([spec.missile_turn_rad_s, spec.lifetime_s], [float(row["turn_rad_s"]), float(row["flight_s"])], id)
	assert_eq(count, 34, "every capital gun and launcher kind of every faction")


func test_no_push_trait_and_the_brakiri_carry_pulse_lasers_and_interceptors_only() -> void:
	var data: Dictionary = _loadouts()
	assert_false((data["traits"] as Array).has("push"), "Q56 dropped the push trait")
	var weapons: Dictionary = data["weapons"]
	for id: String in weapons:
		assert_ne(str((weapons[id] as Dictionary).get("trait", "")), "push", id)
		if str((weapons[id] as Dictionary)["faction"]) == "brakiri":
			assert_true(["bolt_heavy", "bolt_medium", "interceptor", "mine_prox", "fighter_gun"].has(str(weapons[id]["kind"])),
					"%s is a pulse laser, an interceptor, a mine or the Falkosi's gun" % id)
	var avioki: Dictionary = data["hulls"]["brakiri_avioki"]
	assert_eq(avioki["weapons"], {"brakiri_pulse_laser_heavy": 4.0, "brakiri_pulse_laser": 4.0}, "only the model's guns (Q187)")
	assert_eq(avioki["interceptors"], {}, "the model shows none")
	assert_eq(Factions.table().weapons(&"brakiri").has(&"brakiri_graviton_beam"), false)


func test_the_omegas_turrets_and_launchers() -> void:
	var hp: Dictionary = _hardpoints("ea_omega")
	if hp.is_empty():
		pending("the Omega is not generated (scripts/gen_assets.sh)")
		return
	var mounts: Array[Dictionary] = CapitalGunMounts.of_hardpoints(hp, &"ea_omega")
	var by_weapon: Dictionary = {}
	for m: Dictionary in mounts:
		by_weapon[m["weapon"]] = int(by_weapon.get(m["weapon"], 0)) + 1
	assert_eq(by_weapon, {"ea_plasma_heavy": 4, "ea_pulse_medium": 14, "ea_missile": 2}, "the loadout, beams and interceptors left out")
	var crossing: Array[String] = []
	for m: Dictionary in mounts:
		var packed: PackedFloat64Array = m["packed"]
		assert_eq(packed.size(), CapitalGunMounts.SPEC_LEN, m["name"])
		if m["kind"] == "missile":
			assert_true(m["on_axis"], "a launcher rests on its cells' axis")
			assert_eq(m["half_deg"], CapitalGunMounts.MISSILE_ARC_HALF_DEG, "its rounds climb out and turn")
			assert_eq(packed[0], 1.0, "a launcher")
		elif m.has("crossing_m"):
			crossing.append(str(m["name"]))
			assert_eq(m["section"], "bow", "lost with the pods' section")
			assert_true(m["on_axis"], "locked ahead")
			assert_eq(m["half_deg"], 0.0, "no swing")
			assert_eq(m["pick_half_deg"], CapitalGunMounts.FIXED_PICK_MARGIN_DEG, "it holds a target the helm is turning onto")
		else:
			assert_false(m["on_axis"], "a turret lies on its base")
			assert_eq(m["half_deg"], 100.0, "%s covers 10 deg below its base" % m["name"])
			assert_eq(m["pick_half_deg"], m["half_deg"])
			assert_gt(float(m["barrel_m"]), 0.0)
	crossing.sort()
	assert_eq(crossing, ["pulse_bow_l", "pulse_bow_r"], "the bow pods' own guns, the only ones locked ahead")


## Every hull with missile or torpedo launchers says how many tubes each has and how many rounds a tube it brings.
func test_every_launcher_has_its_tubes_and_rounds() -> void:
	var carried: Dictionary = {}
	for id: String in _loadouts()["hulls"]:
		for m: Dictionary in CapitalGunMounts.of_hardpoints(_hardpoints(id), StringName(id)):
			if m["kind"] == "missile":
				var sum: Vector2i = carried.get(id, Vector2i.ZERO)
				carried[id] = sum + Vector2i(m["tubes"], int(m["tubes"]) * int(m["rounds_a_tube"]))
				assert_gt(int(m["rounds_a_tube"]), 0, id)
	assert_eq(carried, {"ea_omega": Vector2i(4, 40), "ea_hyperion": Vector2i(4, 40), "ea_warlock": Vector2i(12, 48), "ea_aegis": Vector2i(4, 40),
			"drazi_sunhawk": Vector2i(12, 60), "drazi_warbird": Vector2i(12, 60), "narn_defense_platform": Vector2i(26, 26)})


func test_the_novas_four_fixed_pulse_cannons_fire_ahead_and_ten_swivel() -> void:
	var hp: Dictionary = _hardpoints("ea_nova")
	if hp.is_empty():
		pending("the Nova is not generated (scripts/gen_assets.sh)")
		return
	var mounts: Array[Dictionary] = CapitalGunMounts.of_hardpoints(hp, &"ea_nova")
	assert_eq(mounts.size(), 14, "the 4 interceptor pairs are not guns")
	var ahead: int = 0
	var swivels: Array[String] = []
	for m: Dictionary in mounts:
		assert_eq((m["packed"] as PackedFloat64Array)[3], 2.0, "two guns at each place")
		if m["weapon"] == "ea_pulse_cannon_swivel":
			swivels.append(str(m["name"]))
			assert_false(m["on_axis"], "a turret")
			var arc: Dictionary = m["arc"]
			assert_almost_eq(absf((m["axis"] as Vector3).y), 1.0, 1e-5, "it turns round an upright axis")
			assert_almost_eq((m["zero"] as Vector3).x, signf((m["position"] as Vector3).x), 1e-5, "its arc's middle abeam, away from the ship")
			assert_eq(arc["half_deg"], 90.0, "from dead ahead to dead astern")
			assert_eq(arc["max_elevation_deg"], 0.0 if String(m["name"]).begins_with("pulse_hangar") else 45.0, "the hinged pairs stay level")
			assert_gt(float(m["barrel_m"]), 90.0, "its bolts leave from the muzzles, about 97 m from the turning axis")
			assert_eq((m["packed"] as PackedFloat64Array)[2], 0.75 * WeaponSpec.of_weapon(&"ea_pulse_cannon_fixed").damage, "75 % power")
			continue
		assert_eq(m["weapon"], "ea_pulse_cannon_fixed")
		assert_true(m["on_axis"], "fixed to the hull's axis")
		assert_eq(m["half_deg"], 0.0, "no traverse")
		assert_eq(m["pick_half_deg"], CapitalGunMounts.FIXED_PICK_MARGIN_DEG, "it holds a target the helm is turning onto")
		ahead += 1 if (m["axis"] as Vector3).is_equal_approx(Vector3.FORWARD) else 0
	assert_eq(ahead, 4, "every fixed pair faces the bow")
	swivels.sort()
	assert_eq(swivels, ["pulse_aft_low_l", "pulse_aft_low_r", "pulse_aft_top_l", "pulse_aft_top_r",
			"pulse_fore_low_l", "pulse_fore_low_r", "pulse_fore_top_l", "pulse_fore_top_r", "pulse_hangar_l", "pulse_hangar_r"])


func test_a_turret_turns_all_the_way_round_and_tilts_below_level() -> void:
	for up: float in [1.0, -1.0]:
		var entry: Dictionary = {
			"name": "turret", "kind": "turret", "position": [169.0, 78.0 * up, 78.0], "rig_up": [0.0, up, 0.0],
			"arc": {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": [-6.0, 24.0]},
		}
		var m: Dictionary = CapitalGunArcs.of_entry(entry)
		var arc: Dictionary = m["arc"]
		assert_eq(m["axis"], Vector3(0.0, up, 0.0))
		assert_true((m["zero"] as Vector3).is_equal_approx(Vector3.FORWARD), "measured from dead ahead")
		assert_almost_eq(float(arc["half_deg"]), 180.0, 1e-6)
		assert_almost_eq(float(arc["rest_deg"]), 0.0, 1e-6, "at rest it points ahead")
		assert_almost_eq(float(m["half_deg"]), 96.0, 1e-6, "its floor is 6 degrees below level")
		assert_almost_eq(float(arc["max_elevation_deg"]), 24.0, 1e-6)
		var axis: Vector3 = m["cone_axis"]
		for bearing: float in [0.0, 90.0, 180.0, 270.0]:
			var level: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(bearing))
			assert_lt(rad_to_deg(axis.angle_to(level)), float(m["cone_half_deg"]), "the brain knows it bears all round, at %d" % bearing)
		assert_gt(rad_to_deg(axis.angle_to(Vector3(0.0, -up, 0.0))), float(m["cone_half_deg"]), "but not through the ship")


func test_a_hinge_only_tilts_and_rests_raised() -> void:
	var entry: Dictionary = {"name": "gun", "kind": "turret", "position": [9.0, 38.0, -434.0], "rig_up": [0.0, 1.0, 0.0],
			"arc": {"from_deg": 0.0, "to_deg": 0.0, "rest_deg": 0.0, "tilt_deg": [-5.0, 40.0], "rest_tilt_deg": 12.0}}
	var m: Dictionary = CapitalGunArcs.of_entry(entry)
	assert_eq([m["axis"], m["zero"]], [Vector3.UP, Vector3.FORWARD])
	var rows: Object = NativeLib.instantiate(&"ScsCapitalGuns")
	rows.add_owner(1, PackedInt64Array([1]))
	var packed: PackedFloat64Array = CapitalGunMounts.packed(WeaponSpec.of_weapon(&"ea_plasma_heavy"), 1.0, 8.0)
	var index: int = int(rows.add_mount(1, Vector3.ZERO, m["axis"], m["zero"], m["half_deg"], m["pick_half_deg"], m["on_axis"], 50.0, packed, Color.WHITE))
	rows.set_mount_arc(index, 0.0, 40.0, 0.0, -1, 0.0, 0.0, 0.0, 0.0)
	for tilt: float in [12.0, 60.0, -30.0]:
		rows.set_mount_rest_tilt(index, tilt)
		assert_almost_eq(rad_to_deg((rows.arc_poses(1) as PackedFloat64Array)[1]), clampf(tilt, -5.0, 40.0), 1e-6, "it rests there, inside its swing")


func test_a_floor_by_bearing_is_the_same_on_every_side_of_the_ship() -> void:
	for up: float in [1.0, -1.0]:
		for side: float in [1.0, -1.0]:
			var m: Dictionary = CapitalGunArcs.of_entry({
				"name": "pair", "kind": "interceptor", "position": [75.0 * side, 70.0 * up, 0.0], "rig_up": [0.0, up, 0.0],
				"arc": {"from_deg": 0.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": [-10.0, 45.0], "floor_deg": [[0.0, -5.0], [8.0, -10.0], [180.0, -2.5]]},
			})
			var points: PackedFloat64Array = (m["arc"] as Dictionary)["floor_deg"]
			assert_eq(points.size(), 6)
			for k: int in 3:
				var bearing: float = [0.0, 8.0, 180.0][k]
				var toward: Vector3 = CapitalGunArcs.turned(m["axis"], m["zero"], deg_to_rad(points[2 * k])) * Vector3.FORWARD
				assert_almost_eq(toward, Vector3(side * sin(deg_to_rad(bearing)), 0.0, -cos(deg_to_rad(bearing))), Vector3.ONE * 1e-4)
				assert_eq(points[2 * k + 1], [-5.0, -10.0, -2.5][k])


func test_a_gun_that_tilts_below_level_starts_level() -> void:
	var rows: Object = NativeLib.instantiate(&"ScsCapitalGuns")
	var packed: PackedFloat64Array = CapitalGunMounts.packed(WeaponSpec.of_weapon(&"ea_pulse_cannon_fixed"), 1.0, 40.0)
	rows.add_owner(1, PackedInt64Array([1]))
	for lowest: float in [-6.0, 0.0, 10.0]:
		var index: int = int(rows.add_mount(1, Vector3.ZERO, Vector3.UP, Vector3.FORWARD, 90.0 - lowest, 90.0 - lowest, false, 0.0, packed, Color.WHITE))
		rows.set_mount_arc(index, 90.0, 45.0, 30.0, -1, 0.0, 0.0, 0.0, 0.0)
	var poses: PackedFloat64Array = rows.arc_poses(1)
	assert_eq(poses.size(), 6)
	for k: int in 3:
		assert_almost_eq(rad_to_deg(poses[2 * k]), 30.0, 1e-6, "at its rest")
		assert_almost_eq(rad_to_deg(poses[2 * k + 1]), [0.0, 0.0, 10.0][k], 1e-6, "level, or its lowest where that is above")


func test_the_hyperions_heavies_are_hinged_and_its_damage_scale_takes_its_anti_capital_weapons() -> void:
	var hp: Dictionary = _hardpoints("ea_hyperion")
	if hp.is_empty():
		pending("the Hyperion is not generated (scripts/gen_assets.sh)")
		return
	var scale: float = float(CapitalData.hull_entry("ea_hyperion")["damage_scale"])
	for m: Dictionary in CapitalGunMounts.of_hardpoints(hp, &"ea_hyperion"):
		var spec: WeaponSpec = m["spec"]
		var packed: PackedFloat64Array = m["packed"]
		match str(m["weapon"]):
			"ea_plasma_heavy":
				var arc: Dictionary = m["arc"]
				assert_true(m["on_axis"], "the roof cannons never turn: the helm aims them")
				assert_eq([arc["half_deg"], 90.0 - float(m["half_deg"]), arc["max_elevation_deg"], arc["rest_tilt_deg"]], [0.0, -4.0, 41.0, 12.0],
						"they tilt through 45 degrees")
				assert_eq([m["cone_axis"], m["cone_half_deg"]], [Vector3.FORWARD, 0.0], "locked ahead, for the brain")
				assert_eq(FlownWeapons.mode_of_gun(m), FlownWeapons.Mode.GUNS, "on its pilot's trigger")
				assert_almost_eq(packed[2], spec.damage * scale, 1e-9, "Q54's scale on an anti-capital gun")
			"ea_torpedo":
				assert_eq(m["half_deg"], 125.0, "its tubes stand upright: their cone reaches below level")
				assert_eq(int(packed[16]), WeaponSpec.WARHEAD_TORPEDO)
				assert_almost_eq(packed[2], spec.damage * scale, 1e-9)
			_:
				assert_eq(packed[2], spec.damage, "%s is not anti-capital: unscaled" % m["weapon"])


func test_a_mount_naming_no_gun_spec_is_left_out() -> void:
	var hp: Dictionary = {"weapons": [{"name": "x", "kind": "turret", "weapon": "no_such_gun", "position": [0, 0, 0]},
			{"name": "y", "kind": "missile", "weapon": "ea_pulse_medium", "position": [0, 0, 0]}]}
	assert_eq(CapitalGunMounts.of_hardpoints(hp, &"capital_test_cruiser").size(), 0, "an unknown weapon, and a gun named as a launcher")


func test_a_turret_on_a_face_that_looks_dead_ahead_counts_its_bearings_from_where_it_rests() -> void:
	var turning: Dictionary = CapitalGunArcs.of_entry({"rig_up": [0, 0, -1], "forward": [0, 1, 0], "position": [4, 20, -60],
			"arc": {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": [-5.0, 80.0]}})
	assert_almost_eq((turning["arc"]["rest"] as Vector3), Vector3.UP, Vector3.ONE * 1e-5)
	assert_eq(turning["cone_axis"], Vector3.FORWARD, "everything over the face it stands on")
	assert_almost_eq(-CapitalGunArcs.turned(turning["axis"], turning["zero"], deg_to_rad(turning["arc"]["rest_deg"])).z, Vector3.UP, Vector3.ONE * 1e-5)


func test_a_pod_of_tubes_turns_all_the_way_round_its_stud() -> void:
	var mounts: Array[Dictionary] = CapitalGunMounts.of_hardpoints(_hardpoints("ea_aegis"), &"ea_aegis")
	var pods: Array[Dictionary] = mounts.filter(func(m: Dictionary) -> bool: return str(m["kind"]) == "missile")
	assert_eq(pods.size(), 2)
	for pod: Dictionary in pods:
		assert_almost_eq(absf((pod["axis"] as Vector3).x), 1.0, 1e-6, "about its stud, straight out to the side")
		assert_eq([(pod["arc"] as Dictionary)["launch_deg"], (pod["arc"] as Dictionary)["half_deg"]], [60.0, 180.0])
	assert_almost_eq(absf(CapitalGunArcs.launchers_turn_about(mounts).x), 1.0, 1e-6)
	for m: Dictionary in mounts:
		if str(m["name"]) == "plasma_1":
			assert_almost_eq((m["axis"] as Vector3).distance_to(Vector3.FORWARD), 0.0, 1e-6, "a turret on the shoulder turns about the way the ship looks")
