extends FleetCase
## The Shadows, and the Drakh with them, attack every craft near them that is not on their side (`FactionTable.hunts`, `CapitalData.hunts_m`), in the real scene: a freighter of no
## side that passes a battlecrab, a scout, a wing of their fighters or a Drakh ship is fired at and flees, one that passes an Omega flies on, and one of their
## friends is spared.

const AT: Vector3 = Vector3(30000.0, 9000.0, 0.0)
const PASSES_M: float = 3000.0

var _tier_backup: Variant = null


func before_each() -> void:
	super()
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 60000.0)  # every ship here a real body


func after_each() -> void:
	Settings.set_value(&"tier_radius_m", _tier_backup)
	super()


# A freighter for each of `sides` that flies past AT, each farther off than the last: the hits each took within `seconds`, or until all of `until`
# were hit, whether each ran, and what `group` fired at.
func _pass_by(fleet: Dictionary, faction: StringName, sides: Array[StringName], seconds: float, until: Array[StringName] = []) -> Dictionary:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var group: FleetGroup = _add(fleet, FleetData.PLACED, AT, faction, &"free")
	var ships: Array[Ship] = []
	var pilots: Array[AiPilot] = []
	for k: int in sides.size():
		var from: Vector3 = AT + Vector3(-800.0, 0.0, -PASSES_M - 900.0 * k)
		var freighter: FleetGroup = _add({"wings": [{"type": "saturn_3_freighter", "count": 1, "offset": [0, 0, 0]}]}, FleetData.PLACED, from, sides[k])
		await wait_physics_frames(2)
		var c: Combatant = freighter.live_craft()[0]
		var route := Route.new()
		route.name = "ONWARD"
		route.pace = Route.PACE_NONE
		route.cruise_mps = 60.0
		route.add(main.world.to_universe(c.ship.global_position + Vector3(40000.0, 0.0, 0.0)))
		pilots.append(WingBriefing.pilot_of(c))
		pilots[k].context.guard_post = null
		pilots[k].context.guard_name = ""
		BehaviourFollowPath.attach(pilots[k], route)
		c.damageable.hull.max_hp = 1.0e9
		c.damageable.hull.hp = 1.0e9
		ships.append(c.ship)
	var lost: Callable = func(k: int) -> float: return 1.0e9 - Damageable.of(ships[k]).hull.hp
	var ran: Dictionary[StringName, bool] = {}
	await _fly(seconds, func() -> bool:
		for k: int in sides.size():
			if pilots[k].current != null and pilots[k].current.id == &"retreat":
				ran[sides[k]] = true
		return not until.is_empty() and until.all(func(side: StringName) -> bool: return lost.call(sides.find(side)) > 0.0 and ran.has(side)))
	var out: Dictionary = {"ran": ran, "lost": {}, "target": 0}
	for k: int in sides.size():
		out["lost"][sides[k]] = lost.call(k)
	if not group.capitals.is_empty():
		out["target"] = CapitalBrains.of(main.world).brain_state(group.capitals[0])["target"]
	gut.p("%s of %s, freighters of %s: %s" % [fleet, faction, sides, out])
	return out


func _one(type: String) -> Dictionary:
	return {"capitals": [{"type": type, "offset": [0, 0, 0], "fighters": 0}]}


func test_a_freighter_that_passes_a_battlecrab_is_attacked_and_flees_and_a_friends_is_spared() -> void:
	var went: Dictionary = await _pass_by(_one("shadow_battlecrab"), &"shadows", [&"drakh", &"neutral"], 60.0, [&"neutral"])
	assert_gt(float(went["lost"][&"neutral"]), 0.0, "it is fired at")
	assert_true(went["ran"].has(&"neutral"), "and flees")
	assert_eq(float(went["lost"][&"drakh"]), 0.0, "the nearer one is on their side")


# Alone with it: a freighter of no side is an enemy of the Drakh too, and frightens theirs.
func test_a_friends_freighter_passes_a_battlecrab_in_peace() -> void:
	var went: Dictionary = await _pass_by(_one("shadow_battlecrab"), &"shadows", [&"drakh"], 60.0)
	assert_eq(float(went["lost"][&"drakh"]), 0.0)
	assert_false(went["ran"].has(&"drakh"))


func test_the_same_freighter_passes_an_omega_in_peace() -> void:
	var went: Dictionary = await _pass_by(_one("ea_omega"), Factions.EARTH_ALLIANCE, [&"neutral"], 60.0)
	assert_eq(float(went["lost"][&"neutral"]), 0.0)
	assert_false(went["ran"].has(&"neutral"))
	assert_eq(went["target"], 0, "her captain has no target")


func test_a_scout_attacks_it_too() -> void:
	var went: Dictionary = await _pass_by(_one("shadow_scout"), &"shadows", [&"neutral"], 90.0, [&"neutral"])
	assert_gt(float(went["lost"][&"neutral"]), 0.0)


func test_and_so_does_a_wing_of_their_fighters() -> void:
	var wing: Dictionary = {"wings": [{"type": "shadow_fighter", "count": 3, "offset": [0, 0, 0]}]}
	var went: Dictionary = await _pass_by(wing, &"shadows", [&"drakh", &"neutral"], 90.0, [&"neutral"])
	assert_gt(float(went["lost"][&"neutral"]), 0.0)
	assert_eq(float(went["lost"][&"drakh"]), 0.0)


func test_a_drakh_carrier_attacks_it_and_spares_the_shadows() -> void:
	var went: Dictionary = await _pass_by(_one("drakh_carrier"), &"drakh", [&"shadows", &"neutral"], 60.0, [&"neutral"])
	assert_gt(float(went["lost"][&"neutral"]), 0.0, "it is fired at")
	assert_true(went["ran"].has(&"neutral"), "and flees")
	assert_eq(float(went["lost"][&"shadows"]), 0.0, "the nearer one is on their side")


func test_so_does_a_drakh_raider() -> void:
	var went: Dictionary = await _pass_by(_one("drakh_raider"), &"drakh", [&"neutral"], 90.0, [&"neutral"])
	assert_gt(float(went["lost"][&"neutral"]), 0.0)


func test_a_drakh_ship_goes_for_a_craft_as_far_off_as_its_own_beam_reaches() -> void:
	for hull: String in ["drakh_carrier", "drakh_raider"]:
		var reach: float = 0.0
		for weapon: String in CapitalData.hull_entry(hull)["weapons"]:
			reach = maxf(reach, float(CapitalData.weapon_entry(weapon)["range_m"]))
		assert_eq(CapitalData.hunts_m(StringName(hull), &"drakh"), reach, hull)
		assert_eq(CapitalData.hunts_m(StringName(hull), Factions.EARTH_ALLIANCE), 0.0, "flown by anybody else it spares them")
