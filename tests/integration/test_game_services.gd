extends TestSteps
## The services Main shares with the scene's parts: made with each Main and filled by its set-up phases, with Main's members
## forwarding to them; the tick's priorities and the set-up order as they were; and a new battle (a menu return, a restart)
## or a change of ship leaves no static or old services pointing at the battle or the hull that left.

const MAIN_SCENE: String = "res://src/game/main.tscn"
const SHUTTLE: StringName = &"ea_shuttle"
## Main's members that forward to the services, each read the same through both.
const FORWARDED: Array[StringName] = [&"raider_pool_size", &"ally_pool_size", &"scenario_seed", &"mission_checkpoint",
	&"input_source", &"adapter", &"debug_throttle", &"player_alive", &"mission", &"letterbox", &"combatant", &"ship",
	&"thrusters", &"cannon", &"buoys", &"pause_menu", &"bench", &"comms", &"target_menu", &"encounter_director", &"ship_swap",
	&"gates", &"interactions", &"cargo_bay", &"far_props", &"star_system", &"launches", &"traffic", &"docking", &"ship_docks",
	&"autopilot_abort", &"station_commands", &"capital_orders", &"own_ship", &"tours", &"flight_reference", &"world",
	&"space_environment", &"camera_rig", &"targets", &"projectiles", &"ships", &"effects", &"debris", &"audio", &"director", &"waves", &"wings", &"hud"]
## A free flight with two raiders and an ally: every node whose tick or frame priority is not 0, as
## `path|class|physics|process` (a ship made at run time, named `@...@n`, is `@`), recorded before Main moved its storage.
const PRIORITIES: Array[String] = [
	".|Main|0|0", "BenchRunner|BenchRunner|-2000000|0", "Combat/HitResolver|HitResolver|200|0",
	"Combat/RamResolver|RamResolver|210|0", "Combat/WaveDirector|WaveDirector|300|0", "Combat/WingDirector|WingDirector|290|0",
	"DockingDirector|DockingDirector|-44|0", "DockingDirector/TrafficControl|TrafficControl|-110|0", "FlightReference|FlightReference|-5|0", "LaunchDirector|LaunchDirector|-45|0",
	"PerfProbe/PerfEnd||2000000|0", "PerfProbe/PerfMark0||-11|0", "PerfProbe/PerfMark1||-8|0", "PerfProbe/PerfMark2||99|0",
	"PerfProbe/PerfMark3||101|0", "PerfProbe/PerfMark4||211|0", "SpaceEnvironment/LightRig|LightRig|0|1000",
	"SpaceEnvironment/PostEffects|PostEffects|0|1002",
	"SpaceEnvironment/ScaledSpace|ScaledSpace|0|1000", "SpaceEnvironment/SkyFollower|SkyFollower|1000|1000",
	"SpaceEnvironment|SpaceEnvironment|0|1001", "ThrustLog|ThrustLog|0|100", "World/CapitalBeams|CapitalBeams|195|0",
	"World/CapitalBrains|CapitalBrains|-5|0", "World/CapitalFlight|CapitalFlight|-1|0",
	"World/CapitalWrecks|CapitalWrecks|205|0", "World/FlightBatch|FlightBatch|-1|0", "World/FrameSample||-100|0",
	"World/FrameStep||2000001|0", "World/JumpCollapser|JumpCollapser|-20|0", "World/MassDrivers|MassDrivers|212|0", "World/PlanetImpact|PlanetImpact|205|0",
	"World/PlayerShip/Targeting|TargetingController|100|0", "World/RebaseSettler||1000000|0",
	"World/Ships/@/AiPilotDriver|AiPilotDriver|-10|0", "World/Ships/@/AiPilotDriver|AiPilotDriver|-10|0",
	"World/Ships/PlayerShip/AiPilotDriver|AiPilotDriver|-10|0", "World/Ships/PlayerShip/Targeting|TargetingController|100|0",
	"World/Ships/@/Targeting|TargetingController|100|0", "World/Ships/@/Targeting|TargetingController|100|0",
	"World/SimCore/BrainBatch|BrainBatch|-9|0", "World/SimCore|SimCore|-11|0", "World/SimCore/SimCoreOut||2000000|0",
	"World/SimCore/SimCoreStep||1|0", "World/SimCore/SimCoreTargeting||100|0",
	"World/Station/FarProp|FarProp|0|1000", "World/Station|Station|-50|0", "World/Targets/Jumpgate/FarProp|FarProp|0|1000",
	"World/TierDirector|TierDirector|-12|0", "World/VortexKeepOuts|VortexKeepOuts|-100|0", "World/VortexWalls|VortexWalls|-10|0",
	"World/Targets/Jumpgate/TrafficControl|TrafficControl|-110|0", "World/TrafficCenter|TrafficCenter|-105|0",
	"StationCommands/FighterSupport|FighterSupport|291|0", "StationTraffic/TrafficControl|TrafficControl|-110|0", "StationLoss|StationLoss|401|0",
]
## Main's children in tree order (equal priorities tick in it), as the set-up phases add them.
const MAIN_CHILDREN: String = "SpaceEnvironment,World,Combat,RenderStatus,Hud,DebugOverlay,PipelineWatch,ThrustLog,StarSystemHost," \
		+ "JumpgateHost,Interactions,CargoBay,FarPropHost,LaunchDirector,LaunchRackWing,StationTraffic,AutopilotAbort,AutopilotNotice,DockingDirector,ShipDocks," \
		+ "StationCommands,StationRepairs,StoppedShips,CapitalOrders,PlayerStanding,OwnShipOrders,TenderWelder,TourDirector,StationDeathDirector,StationLoss,FlightReference,Letterbox,ShipSwapHost,PauseMenu,PerfProbe,BenchRunner," \
		+ "LookScene,StationScene,EncounterDirector,CommsMenu,TargetMenu,NavGoto,ShaderWarmup"
## The World's named children in tree order.
const WORLD_CHILDREN: String = "CameraRig,Targets,Projectiles,Ships,Effects,Fx,Debris,Audio,SimCore,PlayerShip,FlightBatch," \
		+ "MuzzleFlashPool,CapitalWrecks,CapitalGuns,VortexTransits,Station,DrumBody,TierDirector,CapitalFlight," \
		+ "CapitalBeams,CapitalBrains,JumpCollapser,MassDrivers,FleetSpawner,VortexKeepOuts,VortexWalls,TrafficCenter,RebaseSettler,FrameSample,FrameStep,PlanetImpact"

var main: Main = null
var holder: Node = null
var _saved: Dictionary = {}


func before_each() -> void:
	get_tree().paused = false
	_saved = {"flow": Game.flow, "parent": Game.scene_parent, "ship": Settings.get_value(FreeFlightShips.SETTING)}
	Settings.set_value(FreeFlightShips.SETTING, String(ShipCatalog.PLAYER_TYPE))
	Game.flow = GameFlow.new()
	holder = Node.new()
	add_child_autofree(holder)
	Game.scene_parent = holder


func after_each() -> void:
	get_tree().paused = false
	Game.flow = _saved["flow"]
	Game.scene_parent = _saved["parent"]
	Settings.set_value(FreeFlightShips.SETTING, _saved["ship"])


# A free flight built as the tests build Main.
func _main() -> Main:
	main = (load(MAIN_SCENE) as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.ally_pool_size = 1
	add_child_autofree(main)
	await _ticks(3)
	return main


# A free flight as the game builds it: through the flow's loading, put in place by `Game`.
func _game_main() -> Main:
	if Game.flow.request.is_empty():
		assert_true(Game.flow.start_loading(GameFlow.make_request(&"free_flight", &"free_flight")), "the flow loads")
	else:
		assert_true(Game.flow.start_loading(Game.flow.request), "the flow loads the same run again")
	Game.finish_loading(load(MAIN_SCENE) as PackedScene)
	await _ticks(4)
	var built := holder.get_child(0) as Main if holder.get_child_count() == 1 else null
	assert_not_null(built, "Game put a Main in place")
	assert_string_ends_with(built.services.station_death.describe(), " ready", "the station's destruction was made behind the loading screen")
	return built


# What the seven "current" statics and the AI's player static name now, by instance id (0 for none): an id, unlike a
# reference, neither keeps a freed node's place nor keeps the old player alive.
func _statics() -> Dictionary:
	var named: Dictionary = {
		&"SimCore": SimCore.current(),
		&"BrainBatch": BrainBatch.for_tree(get_tree()),
		&"TierDirector": TierDirector.current(),
		&"DestructionDirector": DestructionDirector.current(),
		&"RamResolver": RamResolver.current(),
		&"FramePasses": FramePasses.current(),
		&"AiPilotDriver.player": AiPilotDriver.player,
	}
	var ids: Dictionary = {}
	for key: StringName in named:
		ids[key] = (named[key] as Object).get_instance_id() if named[key] != null else 0
	return ids


# No static names a node of the battle that left; the scene's own statics name the new battle's nodes.
func _assert_fresh(before: Dictionary, old_world_id: int, now: Main) -> void:
	var after: Dictionary = _statics()
	for key: StringName in after:
		var id: int = after[key]
		if key != &"FramePasses" and before[key] != 0:
			assert_ne(id, before[key], "%s left with the old battle" % key)
		if id == 0:
			continue
		var node: Object = instance_from_id(id)
		if key == &"FramePasses":
			assert_eq((node as Node).get_parent(), get_tree().root, "the frame passes are the autoload, outside any battle")
		elif key == &"AiPilotDriver.player":
			assert_same(node, now.combatant if now != null else null, "the AI measures from the live player")
		else:
			assert_true(now != null and now.is_ancestor_of(node as Node), "%s is the new battle's" % key)
	if now != null:
		for key: StringName in [&"SimCore", &"TierDirector", &"DestructionDirector", &"RamResolver", &"AiPilotDriver.player"]:
			assert_ne(after[key], 0, "%s is set in the new battle" % key)
	var registry: ShiftableRegistry = ShiftableRegistry.of_tree(get_tree())
	assert_false((registry.get(&"_in_play") as Dictionary).has(old_world_id), "the registry forgot the old World")


func test_main_forwards_its_members_to_the_services() -> void:
	await _main()
	var services: GameServices = main.services
	assert_not_null(services)
	assert_same(services.scene_root, main, "the scene's root is Main, as a plain node")
	for member: StringName in FORWARDED:
		assert_true(is_same(main.get(member), services.get(member)), "%s is the services' own" % member)
	for member: StringName in [&"world", &"ships", &"camera_rig", &"wings", &"ship", &"combatant", &"gates", &"traffic",
			&"docking", &"launches", &"flight_reference", &"pause_menu", &"ship_swap", &"comms", &"target_menu", &"hits"]:
		assert_not_null(services.get(member), "the set-up filled %s" % member)
	assert_same(services.hits, main.get_node(^"Combat/HitResolver"))
	main.debug_throttle = 0.25
	assert_eq(services.debug_throttle, 0.25, "a write through Main lands in the services")
	services.scenario_seed = 77
	assert_eq(main.scenario_seed, 77, "and a write to the services reads through Main")
	assert_eq(main.player_type(), services.player_type())
	assert_eq(main.controls_locked(), services.controls_locked())
	assert_same(main.services.scenario_route("none"), null)


func test_the_services_signals_reach_mains() -> void:
	await _main()
	watch_signals(main)
	main.services.player_died.emit()
	main.services.player_respawned.emit()
	assert_signal_emitted(main, "player_died", "a death on the services is a death on Main")
	assert_signal_emitted(main, "player_respawned")


func test_tick_priorities_and_set_up_order_are_unchanged() -> void:
	await _main()
	var found: Array[String] = []
	var stack: Array[Node] = [main]
	var shipped := RegEx.create_from_string("@[A-Za-z0-9_]+@[0-9]+")
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children(true))
		if node.process_physics_priority == 0 and node.process_priority == 0 and node != main:
			continue
		var script := node.get_script() as Script
		var cls: String = node.get_class() if script == null else String(script.get_global_name())
		found.append(shipped.sub("%s|%s|%d|%d" % [main.get_path_to(node), cls, node.process_physics_priority,
				node.process_priority], "@", true))
	var expected: Array[String] = PRIORITIES.duplicate()
	expected.sort()
	found.sort()
	assert_eq(found, expected, "every tick and frame priority as before")
	var children := PackedStringArray()
	for child: Node in main.get_children(true):
		children.append(String(child.name))
	assert_eq(",".join(children), MAIN_CHILDREN, "Main's children in the set-up order")
	var world_children := PackedStringArray()
	for child: Node in main.world.get_children(true):
		if not String(child.name).begins_with("@"):
			world_children.append(String(child.name))
	assert_eq(",".join(world_children), WORLD_CHILDREN, "the World's children in the set-up order")


func test_a_restart_builds_new_services_and_leaves_no_static_on_the_old_battle() -> void:
	var first: Main = await _game_main()
	var old_services: WeakRef = weakref(first.services)
	var old_world_id: int = first.world.get_instance_id()
	var before: Dictionary = _statics()
	first = null
	var second: Main = await _game_main()  # the pause menu's Restart and the debrief's Retry load the run again
	assert_null(old_services.get_ref(), "nothing keeps the old battle's services")
	assert_eq(holder.get_child_count(), 1, "only the new battle is in the scene")
	assert_same(second.services.ship, second.ship)
	_assert_fresh(before, old_world_id, second)


# The scene's helpers that wire Callables into objects they own (sequencers, shot directors): a cycle through them would keep
# the old battle's services alive past a restart.
func test_a_restart_frees_the_camera_helpers_and_their_shot_sequencers() -> void:
	var first: Main = await _game_main()
	var docking: DockingDirector = first.docking
	assert_true(docking.is_node_ready() and docking.passage != null, "the docking director is in the scene and wired")
	var held: Dictionary = {
		"the services": weakref(first.services),
		"the docking camera": weakref(docking.camera), "its shot sequencer": weakref(docking.camera.shots),
		"the docking lane": weakref(docking.lane), "the docking passage": weakref(docking.passage),
		"the player's docking leg": weakref(docking.player_leg), "the docking wingmen": weakref(docking.wingmen),
		"the gate's camera": weakref(first.gates.camera), "its shot director": weakref(first.gates.camera.shots),
		"the launch camera": weakref(first.launches.camera), "the launch wings": weakref(first.launches.wings),
		"the ship's looks": weakref(first.ship._looks),
		"the plumes' nozzle lights": weakref(first.thrusters._nozzle_lights),
		"the tier's parking": weakref((first.world.get_node(NodePath(TierDirector.NODE_NAME)) as TierDirector)._parking),
		"the hit sweep's rocks": weakref(first.services.hits._statics), "the ram sweep's rocks": weakref(first.rams._statics),
		"the bench's ships": weakref(first.bench._ships),
	}
	docking = null
	first = null
	await _game_main()
	for what: String in held:
		assert_null((held[what] as WeakRef).get_ref(), "nothing keeps %s of the old battle" % what)


func test_a_menu_return_builds_new_services_and_leaves_no_static_on_the_old_battle() -> void:
	var first: Main = await _game_main()
	var old_services: WeakRef = weakref(first.services)
	var old_world_id: int = first.world.get_instance_id()
	var before: Dictionary = _statics()
	first = null
	Game.show_front_end()
	await _ticks(4)
	assert_null(old_services.get_ref(), "nothing keeps the old battle's services")
	assert_false(holder.get_child(0) is Main, "the front end replaced the battle")
	_assert_fresh(before, old_world_id, null)
	var second: Main = await _game_main()
	assert_same(second.services.combatant, second.combatant)
	_assert_fresh(before, old_world_id, second)


func test_a_change_of_ship_leaves_one_owner_of_the_player() -> void:
	await _main()
	var services: GameServices = main.services
	var old: Combatant = main.combatant
	var before: Dictionary = _statics()
	assert_eq(main.ship_swap.swap_to(SHUTTLE), "")
	assert_same(main.services, services, "the same battle keeps its services")
	assert_false(is_same(services.combatant, old), "the services hold the new hull")
	for member: StringName in [&"combatant", &"ship", &"thrusters", &"cannon"]:
		assert_true(is_same(main.get(member), services.get(member)), "%s has one owner" % member)
	assert_eq(services.player_type(), SHUTTLE)
	assert_same(services.ships.player, services.ship, "the pool")
	assert_same(services.director.player, services.combatant, "the destruction director")
	assert_same(services.flight_reference.ship, services.ship, "the flight reference")
	assert_same(AiPilotDriver.player, services.combatant, "the AI's player static")
	await _ticks(2)
	var after: Dictionary = _statics()
	for key: StringName in [&"SimCore", &"TierDirector", &"DestructionDirector", &"RamResolver"]:
		assert_eq(after[key], before[key], "%s stays: the battle did not change" % key)
