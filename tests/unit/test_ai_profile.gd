extends GutTest
## AiProfile (M3-T06, architecture §16 D34): the shipped profiles in `assets/ai/` load and validate, carry the plan's
## selection numbers, and give allies, raiders and the instructor their characters; the Starfury's tactics fit its gun.

const SELECTION_IDS: Array[StringName] = [&"attack", &"evade", &"retreat", &"idle"]


func _weapon(ship_path: String) -> WeaponSpec:
	return (load(ship_path) as ShipSpec).weapon


func test_every_shipped_profile_loads_and_validates() -> void:
	assert_eq(AiProfile.PATHS.keys(), [&"ally_starfury", &"raider", &"instructor", &"civilian", &"training_drone", &"civilian_armed",
			&"narn_fighter", &"centauri_fighter", &"minbari_fighter", &"drazi_fighter", &"brakiri_fighter", &"vorlon_fighter", &"shadow_fighter"])
	for profile_name: StringName in AiProfile.PATHS:
		var profile: AiProfile = AiProfile.load_named(profile_name)
		assert_not_null(profile, String(profile_name))
		assert_eq(profile.validate(), "", String(profile_name))
		for id: StringName in SELECTION_IDS:
			assert_true(profile.weights.has(id), "%s names a weight for %s" % [profile_name, id])
		assert_not_null(profile.tactics, String(profile_name))


func test_the_selection_numbers_are_the_plans() -> void:
	for profile_name: StringName in AiProfile.PATHS:
		var profile: AiProfile = AiProfile.load_named(profile_name)
		assert_eq(profile.stickiness, 0.15, String(profile_name))
		assert_eq(profile.min_dwell_s, 1.0, String(profile_name))
		assert_eq(profile.emergency_margin, 0.4, String(profile_name))


func test_allies_retreat_below_a_quarter_hull_and_raiders_fight_to_the_death() -> void:
	var ally: AiProfile = AiProfile.load_named(&"ally_starfury")
	assert_eq(ally.retreat_below, 0.25)
	assert_gt(ally.weight(&"retreat"), 0.0)
	assert_true(ally.fires)
	assert_eq(AiProfile.load_named(&"raider").retreat_below, 0.0)


func test_the_narn_fighter_pilot_flies_about_as_well_as_an_allied_starfury_and_presses_harder() -> void:
	# M10-T38 (Q102): the Frazi's pilot is the Starfury pilot's equal in skill, a little keener to attack and slower to quit.
	var narn: AiProfile = AiProfile.load_named(&"narn_fighter")
	var ally: AiProfile = AiProfile.load_named(&"ally_starfury")
	assert_eq(narn.skill, ally.skill)
	assert_eq(narn.aim_error_deg, ally.aim_error_deg)
	assert_eq(narn.tactics, ally.tactics, "the same gun runs")
	assert_gt(narn.aggression, ally.aggression)
	assert_lt(narn.retreat_below, ally.retreat_below)
	assert_true(narn.fires)


func test_the_centauri_fighter_pilot_flies_as_well_as_an_allied_starfury_and_evades_more_readily() -> void:
	# M10-T38 (Q102): the Sentri's pilot is the Starfury pilot's equal in skill and nerve, quicker to jink out of a gun run.
	var centauri: AiProfile = AiProfile.load_named(&"centauri_fighter")
	var ally: AiProfile = AiProfile.load_named(&"ally_starfury")
	assert_eq(centauri.skill, ally.skill)
	assert_eq(centauri.aim_error_deg, ally.aim_error_deg)
	assert_eq(centauri.tactics, ally.tactics, "the same gun runs")
	assert_eq(centauri.aggression, ally.aggression)
	assert_eq(centauri.retreat_below, ally.retreat_below)
	assert_gt(centauri.weight(&"evade"), ally.weight(&"evade"))
	assert_true(centauri.fires)


func test_the_minbari_fighter_pilot_flies_as_well_as_an_allied_starfury_and_holds_on_longer() -> void:
	# M10-T39 (Q106): the Nial's edge is its ship, not its pilot: the Starfury pilot's skill, aim and gun runs, a little slower
	# to break off.
	var minbari: AiProfile = AiProfile.load_named(&"minbari_fighter")
	var ally: AiProfile = AiProfile.load_named(&"ally_starfury")
	assert_eq(minbari.skill, ally.skill)
	assert_eq(minbari.aim_error_deg, ally.aim_error_deg)
	assert_eq(minbari.tactics, ally.tactics, "the same gun runs")
	assert_eq(minbari.aggression, ally.aggression)
	assert_lt(minbari.retreat_below, ally.retreat_below)
	assert_true(minbari.fires)


func test_the_drazi_fighter_pilot_flies_as_well_as_an_allied_starfury_and_brawls() -> void:
	# M10-T39 (Q106): the Sky Serpent's pilot is the Starfury pilot's equal in skill and aim, pressing harder and slower to jink.
	var drazi: AiProfile = AiProfile.load_named(&"drazi_fighter")
	var ally: AiProfile = AiProfile.load_named(&"ally_starfury")
	assert_eq(drazi.skill, ally.skill)
	assert_eq(drazi.aim_error_deg, ally.aim_error_deg)
	assert_eq(drazi.tactics, ally.tactics, "the same gun runs")
	assert_gt(drazi.aggression, ally.aggression)
	assert_lt(drazi.weight(&"evade"), ally.weight(&"evade"))
	assert_true(drazi.fires)


func test_the_ancients_fighter_pilots_press_on_longer_than_an_allied_starfurys() -> void:
	var ally: AiProfile = AiProfile.load_named(&"ally_starfury")
	for id: StringName in [&"vorlon_fighter", &"shadow_fighter"]:
		var pilot: AiProfile = AiProfile.load_named(id)
		assert_eq(pilot.skill, ally.skill, id)
		assert_eq(pilot.aim_error_deg, ally.aim_error_deg, id)
		assert_gt(pilot.aggression, ally.aggression, id)
		assert_lt(pilot.retreat_below, ally.retreat_below, id)
		assert_true(pilot.fires, id)
	assert_eq(AiProfile.load_named(&"vorlon_fighter").tactics, ally.tactics, "the Vorlons fly the same gun runs")
	# The Shadow fighter's ball is slow and its ship fast: it passes faster and circles nearer.
	var shadow: RaiderTactics = AiProfile.load_named(&"shadow_fighter").tactics
	assert_gt(shadow.max_speed_mps, ally.tactics.max_speed_mps)
	assert_gt(shadow.closing_far_mps, ally.tactics.closing_far_mps)
	assert_lte(shadow.circle_far_m, ally.tactics.circle_near_m)


func test_the_brakiri_fighter_pilot_flies_as_well_as_an_allied_starfury_and_guards_its_thin_hull() -> void:
	var brakiri: AiProfile = AiProfile.load_named(&"brakiri_fighter")
	var ally: AiProfile = AiProfile.load_named(&"ally_starfury")
	assert_eq(brakiri.skill, ally.skill)
	assert_eq(brakiri.aim_error_deg, ally.aim_error_deg)
	assert_eq(brakiri.tactics, ally.tactics, "the same gun runs")
	assert_lt(brakiri.aggression, ally.aggression)
	assert_gt(brakiri.retreat_below, ally.retreat_below, "it breaks off sooner")
	assert_gt(brakiri.weight(&"evade"), ally.weight(&"evade"))
	assert_true(brakiri.fires)


func test_the_instructor_never_attacks_retreats_or_fires() -> void:
	var instructor: AiProfile = AiProfile.load_named(&"instructor")
	assert_eq(instructor.weight(&"attack"), 0.0)
	assert_eq(instructor.retreat_below, 0.0)
	assert_false(instructor.fires)


func test_the_starfury_tactics_fit_its_gun_and_differ_from_the_raiders() -> void:
	var ally: RaiderTactics = AiProfile.load_named(&"ally_starfury").tactics
	var raider: RaiderTactics = AiProfile.load_named(&"raider").tactics
	assert_eq(raider.resource_path, BrainFactory.DEFAULT_TACTICS_PATH, "raiders keep the M2 tactics")
	assert_eq(ally.resource_path, AiProfile.STARFURY_TACTICS_PATH)
	var starfury_gun: WeaponSpec = _weapon("res://assets/ships/starfury_aurora.tres")
	var raider_gun: WeaponSpec = _weapon("res://assets/ships/raider_delta_v.tres")
	assert_lt(ally.fire_range_m, starfury_gun.muzzle_speed_mps * starfury_gun.lifetime_s, "inside the bolt's reach")
	assert_lt(raider.fire_range_m, raider_gun.muzzle_speed_mps * raider_gun.lifetime_s)
	assert_gt(ally.fire_range_m, raider.fire_range_m, "1 000 m/s bolts reach further")
	assert_gt(ally.circle_near_m, 0.0)
	assert_lt(ally.circle_near_m, ally.fire_range_m)


func test_a_weight_the_profile_does_not_name_is_one() -> void:
	var profile := AiProfile.new()
	assert_eq(profile.weight(&"formation"), 1.0, "behaviours added later work in every profile until one opts out")
	profile.weights[&"formation"] = 0.25
	assert_eq(profile.weight(&"formation"), 0.25)


func test_validate_names_the_bad_field() -> void:
	var cases: Array[Array] = [
		[func(p: AiProfile) -> void: p.weights[&"attack"] = -0.1, "weights.attack"],
		[func(p: AiProfile) -> void: p.weights[&"evade"] = 1.5, "weights.evade"],
		[func(p: AiProfile) -> void: p.stickiness = -0.1, "stickiness"],
		[func(p: AiProfile) -> void: p.min_dwell_s = -1.0, "min_dwell_s"],
		[func(p: AiProfile) -> void: p.emergency_margin = -0.5, "emergency_margin"],
		[func(p: AiProfile) -> void: p.retreat_below = 1.5, "retreat_below"],
		[func(p: AiProfile) -> void: p.cruise_mps = 0.0, "cruise_mps"],
		[func(p: AiProfile) -> void: p.aim_error_deg = -1.0, "aim_error_deg"],
		[func(p: AiProfile) -> void: p.tactics = null, "tactics"],
		[func(p: AiProfile) -> void: p.weights[&"idle"] = 0.0, "weights.idle must be above 0"],
	]
	assert_eq(_valid_profile().validate(), "")
	for case: Array in cases:
		var profile: AiProfile = _valid_profile()
		(case[0] as Callable).call(profile)
		assert_string_contains(profile.validate(), String(case[1]))


# A fresh profile that validates (the loaded ones are cached resources: tests must not edit them).
func _valid_profile() -> AiProfile:
	var profile := AiProfile.new()
	profile.weights = {&"attack": 1.0, &"evade": 1.0, &"retreat": 1.0, &"idle": 1.0}
	profile.tactics = load(BrainFactory.DEFAULT_TACTICS_PATH) as RaiderTactics
	return profile


func test_an_unknown_profile_name_loads_nothing() -> void:
	assert_null(AiProfile.load_named(&"pirate"))


func test_the_armed_civilian_runs_like_a_civilian_and_fights_one_pursuer() -> void:
	# M10 Q97 (the Minbari Flyer): the Saturn civilians' flight, a little more aggressive.
	var plain: AiProfile = AiProfile.load_named(&"civilian")
	var armed: AiProfile = AiProfile.load_named(&"civilian_armed")
	assert_eq(armed.retreat_within_m, plain.retreat_within_m, "it runs from a hostile at the civilians' range")
	assert_eq(armed.weight(&"retreat"), 1.0)
	assert_eq(plain.fight_odds, 0, "a plain civilian only runs")
	assert_eq(armed.fight_odds, 1, "it turns on one pursuer")
	assert_true(armed.fires and armed.weight(&"attack") > 0.0, "and can fight")
	assert_false(plain.fires)
	assert_gt(armed.aggression, plain.aggression, "slightly more aggressive")
	assert_lt(armed.aggression, AiTemperament.BALANCED, "but no fighter pilot")
	assert_eq(AiPilot.native_profile(armed)[-1], 1.0, "the native brain is told the odds")
	armed = armed.duplicate() as AiProfile
	armed.fight_odds = -1
	assert_string_contains(armed.validate(), "fight_odds")
