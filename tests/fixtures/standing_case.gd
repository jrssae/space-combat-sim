class_name StandingCase
extends TestSteps
## Test fixture: the real free-flight scene for the tests of the player's standing, with ships to put before him and hits that count as
## his own shots.

const EA: StringName = Factions.EARTH_ALLIANCE
const SIDE: StringName = PlayerStanding.SIDE
const NARN_SHIP: StringName = &"narn_gquan"
const CENTAURI_SHIP: StringName = &"centauri_primus"
const EARTH_SHIP: StringName = &"ea_omega"

var main: Main
var standing: PlayerStanding
var _press: int = 0


func before_each() -> void:
	get_tree().paused = false
	await _main()


func after_each() -> void:
	if is_instance_valid(main):
		main.debug_fire = false
	DebugConsole.flags.invulnerable = false


func _main(path: String = ScenarioLoader.FREE_FLIGHT_PATH) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = path
	main.scenario_seed = 5
	main.encounters = false
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.ally_pool_size = 6
	add_child_autofree(main)
	await _ticks(3)
	standing = main.services.standing


# A warship `ahead_m` ahead of the player, held still, its bow his way or toward him.
func _capital(type: StringName, ahead_m: float, side_m: float = 0.0, faces_him: bool = false) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var faction: StringName = StringName(ShipCatalog.entry_text(type, "faction"))
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %d" % [type, int(ahead_m)], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	var basis: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - basis.z * ahead_m + basis.x * side_m),
			basis.rotated(basis.y, PI) if faces_him else basis)
	cap.set_course(basis.z if faces_him else -basis.z, rest)
	await _ticks(2)
	return cap


# The player presses his trigger once, with `target` selected (null: nothing), and one bolt of it takes `share` of `hull`'s ship.
func _hit(hull: Damageable, share: float, target: Targetable = null) -> void:
	if target != null:
		assert_true(main.ship.targeting.select_id(target.get_instance_id()), "it can be selected")
	else:
		main.ship.targeting.clear_selection()
	_press += 1
	standing.trigger.shots.press = _press
	standing.trigger.shots.left(-_press, main.ship.targeting.selected_id(), standing.trigger.bout(), SimClock.now())
	var victim: Targetable = PlayerStanding.victim_of(hull)
	var info := HitInfo.new(hull.body().get_instance_id(), main.ship.flown_body().get_instance_id(), standing.own_side(),
			share * PlayerStanding._full_hull(victim, hull), hull.body().global_position, Vector3.ZERO, 900.0)
	info.shot = -_press
	hull.apply_hit(info)


# The sim clock moves on by `seconds` with nothing else.
func _wait(seconds: float) -> void:
	SimClock.advance(seconds)


func _pool_of(case: String) -> Array:
	return (standing.calls._cases[case] as Array).map(func(e: Dictionary) -> String: return e["text"])


# Whether the last call is one of `case`'s lines.
func _said(case: String) -> bool:
	for text: String in _pool_of(case):
		var pattern: String = text.replace("{you}", "Starfury").replace("{ship}", "*")
		pattern = pattern[0].to_upper() + pattern.substr(1)
		if standing.last_line.match(pattern) or standing.last_line.matchn(text.replace("{you}", "*").replace("{ship}", "*")):
			return true
	return false


func _with_wingman() -> Combatant:
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, main.world.to_universe(main.ship.global_position), 3)
	var mate: Combatant = main.ships.acquire("ALPHA 2", main.world.to_universe(main.ship.global_position + Vector3(120.0, 0.0, 60.0)),
			main.ship.global_basis, main.world.rest_velocity(), made["brain"] as PilotBrain, ShipPool.ALLY_TYPE)
	var wing: Wing = main.wings.player_wing()
	if wing == null:
		wing = main.wings.create_wing("Alpha", main.combatant)
	assert_gte(main.wings.add_member(wing, mate), 0, "it flies with him")
	return mate
