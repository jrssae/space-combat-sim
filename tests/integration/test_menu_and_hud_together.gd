extends TestSteps
## The target menu, the tender's autopilot and the own wing in one flight: beside a neutral people's hurt warship the wing
## stands under ALLIES and the warship in its people's military section, the HUD names the ship at hand, and the pilot's wing
## forms up again in the fighter after it.

const STARFURY: StringName = &"starfury_aurora"
const TENDER: StringName = &"ea_construction_tender"
const GQUAN: StringName = &"narn_gquan"

var main: Main = null
var _saved: Variant = null
var _saved_liveries: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	_saved_liveries = Settings.get_value(FreeFlightLivery.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, String(STARFURY))
	Settings.set_value(FreeFlightLivery.SETTING, "")
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 0
	main.ally_pool_size = 12
	add_child_autofree(main)
	await _ticks(3)


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(FreeFlightShips.SETTING, _saved)
	Settings.set_value(FreeFlightLivery.SETTING, _saved_liveries)
	Factions.reset()


func _alpha_out() -> Array[Combatant]:
	var wing: Wing = main.wings.player_wing()
	wing.resize(3)
	main.wings.replenish()
	for member: Combatant in wing.members():
		member.ship.global_position = main.ship.global_transform * wing.slot_offset(wing.slot_of(member))
		member.ship.linear_velocity = main.ship.linear_velocity
		member.ship.reset_physics_interpolation()
	await _ticks(2)
	return wing.members()


# Takes three tenths off every plain section of `cap`.
func _hurt(cap: CapitalShip) -> void:
	for section: CapitalSection in cap.damage.sections.values():
		if section.kind == "structure":
			cap.damageable.hull.apply(cap.damage.hit_part(section.name, 0.3 * section.max_hp))


# The tender 8 m off the hull above the neutral warship's back, its nose on it.
func _beside(cap: CapitalShip) -> void:
	var out: Vector3 = cap.global_basis.y
	var found: WeldWork = WeldWork.nearest_on(cap, cap.global_position + out * 2000.0)
	var basis := Basis.looking_at(-out, cap.global_basis.z)
	main.ship.reset_to(Transform3D(basis, found.piece.global_transform * found.point + out * 8.0 - basis * WeldWork.tool_of(TENDER)))
	main.ship.linear_velocity = cap.linear_velocity
	await _ticks(20)


# The number on the first ring's slice `label`, "" with no such slice.
func _count(label: String) -> String:
	for slot: Dictionary in main.target_menu.menu.radial.slots():
		if str(slot["label"]) == label:
			return str(slot["sub"])
	return ""


func test_a_neutral_warship_the_tender_and_the_own_wing() -> void:
	var wingmen: Array[Combatant] = await _alpha_out()
	assert_eq(wingmen.size(), 3)
	assert_true(_exec("capital spawn %s 4000" % GQUAN).ok)
	await _ticks(3)
	var cap: CapitalShip = CapitalFlight.of(main.world).ships()[0]
	assert_eq(main.ship_swap.swap_to(TENDER, ""), "")
	await _ticks(2)
	_hurt(cap)
	await _beside(cap)

	var input: HudInput = main._build_hud_input()
	assert_false(input.at_hand.is_empty(), "the ship at hand has its name and bar")
	assert_not_null(HudLayout.compute(input).at_hand)
	assert_eq(main.autopilot_abort.offered(), AutopilotAbort.GRAPPLE)

	assert_eq(main.target_menu.open(), "")
	assert_eq(_count("NARN MILITARY"), "1", "the warship alone")
	assert_eq(_count("ALLIES"), str(wingmen.size() + 1), "the wing left in space, and the station")
	await _ticks(5)
	input = main._build_hud_input()
	assert_eq(input.at_hand.get("name"), cap.targetable.display_name, "it stays at hand behind the open menu")
	var f: HudFrame = HudLayout.compute(input)
	gut.p("below the crosshair %s, bars at ships and sections %d" % [f.at_hand != null, f.repair_marks.size()])
	assert_true(f.at_hand != null or not f.repair_marks.is_empty(), "with one bar or the other")
	main.target_menu.close()

	assert_eq(main.ship_swap.swap_to(STARFURY, ""), "")
	await _ticks(5)
	assert_eq(main.wings.player_wing().members().size(), wingmen.size(), "the wing is the pilot's again")
	assert_eq(main._build_hud_input().at_hand, {}, "a fighter has no ship at hand")


func test_the_menu_does_not_loosen_the_grapple() -> void:
	assert_true(_exec("capital spawn %s 4000" % GQUAN).ok)
	await _ticks(3)
	var cap: CapitalShip = CapitalFlight.of(main.world).ships()[0]
	assert_eq(main.ship_swap.swap_to(TENDER, ""), "")
	await _ticks(2)
	_hurt(cap)
	await _beside(cap)
	var grapple: TenderGrapple = main.services.welder.grapple
	assert_eq(grapple.start(), "")
	for i: int in 2400:
		if grapple.state != TenderGrapple.State.APPROACH:
			break
		await _ticks(1)
	assert_eq(grapple.state_text(), "grappled", grapple.notice)
	assert_eq(main.target_menu.open(), "")
	await _ticks(60)
	assert_eq(grapple.state_text(), "grappled", "behind the open menu: " + grapple.notice)
	main.target_menu.close()
	await _ticks(5)
	assert_eq(grapple.state_text(), "grappled", "and after it: " + grapple.notice)
