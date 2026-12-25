extends GutTest
## A capital told to look for its way out again does so whenever it is told: the brain's answer that is still on its way from the AI job
## was thought before that, and takes nothing back.

const TICKS: int = 31  # more than two of its thinks, and never the same place between two of them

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


func test_told_to_look_again_it_asks_again_whatever_think_is_under_way() -> void:
	for gate: Node in get_tree().get_nodes_in_group(Jumpgate.GROUP):
		gate.remove_from_group(Jumpgate.GROUP)
	var nova: CapitalShip = CapitalShip.create(&"ea_nova", Factions.EARTH_ALLIANCE, "Nova A", main.world.rest_velocity())
	assert_not_null(nova, "the Nova is generated (scripts/gen_assets.sh)")
	if nova == null:
		return
	main.world.spawn(nova, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 3000.0), main.ship.global_basis)
	var core: Object = SimCore.for_tree(get_tree()).core
	nova.damageable.hull.hp = 0.25 * nova.damageable.hull.max_hp
	core.note_hull(nova.get_instance_id(), nova.damageable.hull.hp, nova.damageable.hull.max_hp)
	await _ticks()
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	assert_eq(brains.withdraw_asks, 1, "it wants out, and there is no way")
	var silent: Array[int] = []
	for k: int in 12:  # a tick of each of its beats
		var asks: int = brains.withdraw_asks
		core.capital_set_exit(nova.get_instance_id(), 0, 0.0, 0.0, 0.0)
		await _ticks()
		if brains.withdraw_asks != asks + 1:
			silent.append(k)
	assert_eq(silent, [] as Array[int], "each time it is told so it looks for a way out once")


func _ticks() -> void:
	for t: int in TICKS:
		await get_tree().physics_frame
