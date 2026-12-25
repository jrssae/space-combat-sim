extends GutTest
## A capital in a fight keeps its helm through velocity rebases: the brain's answer that is still on its way from the AI job was
## thought in the old frame, and does not send the ship off at the rebase's own speed.

const DV := Vector3(0.0, 0.0, 1500.0)
const BEATS: int = 12

var main: Main


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


func _capital(type: StringName, faction: StringName, ahead_m: float) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, String(type), main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position + Vector3(0.0, 6000.0, -ahead_m)), Basis.IDENTITY)
	return cap


# The fastest its helm wants to go against the place within the next `ticks`, m/s.
func _fastest(cap: CapitalShip, ticks: int) -> float:
	var most: float = 0.0
	for t: int in ticks:
		await get_tree().physics_frame
		most = maxf(most, (cap.cruise_velocity - main.world.rest_velocity()).length())
	return most


func test_a_velocity_rebase_at_any_beat_of_its_brain_leaves_its_course_alone() -> void:
	var omega: CapitalShip = _capital(&"ea_omega", Factions.EARTH_ALLIANCE, 0.0)
	var foe: CapitalShip = _capital(&"minbari_sharlin", Factions.RAIDERS, 14000.0)
	if omega == null or foe == null:
		return
	foe.set_course(Vector3.FORWARD, main.world.rest_velocity())
	var before: float = await _fastest(omega, 60)
	assert_between(before, 1.0, 500.0, "it closes in at its own pace")
	var wild := PackedStringArray()
	for k: int in BEATS:
		main.world.boost(DV if k % 2 == 0 else -DV)
		var fastest: float = await _fastest(omega, 2 * BEATS + 1)
		if fastest > before + 100.0:
			wild.append("%d: %.0f m/s" % [k, fastest])
	assert_eq(wild, PackedStringArray(), "a rebase is no order to go faster")
