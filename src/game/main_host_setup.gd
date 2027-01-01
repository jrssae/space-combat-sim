class_name MainHostSetup
extends RefCounted
## The flight scene's later set-up phases: the station's hosts, the flight view, the pause menu, the encounters and the radial
## menus. Main runs them in order from `_ready`; each adds its nodes to the scene in the order Main's child list records.

var _services: GameServices
var _feed: HudFeed
var _rams: RamResolver


func _init(services: GameServices, feed: HudFeed, rams: RamResolver) -> void:
	_services = services
	_feed = feed
	_rams = rams


## The station's launches, traffic, docking and orders, the scenario's launch from a bay, and the tours.
func build_station_hosts(scenario: Dictionary) -> void:
	var services: GameServices = _services
	var root: Node3D = services.scene_root
	var launches := LaunchDirector.new()
	services.launches = launches
	launches.services = services
	root.add_child(launches)
	var rack_wing := LaunchRackWing.new()
	rack_wing.services = services
	launches.rack_wing = rack_wing
	root.add_child(rack_wing)
	var traffic := StationTraffic.new()
	services.traffic = traffic
	traffic.services = services
	root.add_child(traffic)
	services.autopilot_abort = AutopilotAbort.new()
	services.autopilot_abort.name = AutopilotAbort.NODE_NAME
	services.autopilot_abort.services = services
	root.add_child(services.autopilot_abort)
	services.autopilot_notice = AutopilotNotice.new()
	services.autopilot_notice.name = AutopilotNotice.NODE_NAME
	services.autopilot_notice.services = services
	root.add_child(services.autopilot_notice)
	services.docking = DockingDirector.new()
	services.docking.services = services
	root.add_child(services.docking)
	services.ship_docks = ShipDocks.new()
	services.ship_docks.services = services
	root.add_child(services.ship_docks)
	services.station_commands = StationCommands.new()
	services.station_commands.services = services
	root.add_child(services.station_commands)
	services.repairs = StationRepairs.new()
	services.repairs.services = services
	root.add_child(services.repairs)
	services.stopped_ships = StoppedShips.new()
	services.stopped_ships.services = services
	root.add_child(services.stopped_ships)
	var capital_orders := CapitalOrders.new()
	services.capital_orders = capital_orders
	capital_orders.services = services
	capital_orders.rule.per_faction.assign(scenario.get("capital_orders", {}))
	root.add_child(capital_orders)
	services.standing = PlayerStanding.new()
	services.standing.services = services
	services.standing.on = ShipSwapHost.offered_in(StringName(scenario.get("scenario_id", "")),
			not (scenario.get("mission", {}) as Dictionary).is_empty())
	root.add_child(services.standing)
	services.own_ship = OwnShipOrders.new()
	services.own_ship.services = services
	root.add_child(services.own_ship)
	services.welder = TenderWelder.new()
	services.welder.services = services
	services.welder.process_mode = Node.PROCESS_MODE_PAUSABLE  # a paused ship is not in play: it would lose the one at hand
	root.add_child(services.welder)
	if bool((scenario.get("station", {}) as Dictionary).get("reserve_traffic", false)):
		traffic.reserve_pools()  # the raids' and wings' ships are built now, not in the middle of a fight
	_warm_flashes()
	var launch_bay: String = String((scenario.get("player", {}) as Dictionary).get("launch_bay", ""))
	if not launch_bay.is_empty():
		launches.start_bay = launch_bay
		var why: String = launches.launch_from_bay(launch_bay)
		if not why.is_empty():
			push_warning("Main: the scenario starts in %s: %s" % [launch_bay, why])
	services.tours = TourDirector.new()
	services.tours.services = services
	root.add_child(services.tours)
	services.station_death = StationDeathDirector.new()
	services.station_death.services = services
	root.add_child(services.station_death)
	services.station_loss = StationLoss.new()
	services.station_loss.services = services
	root.add_child(services.station_loss)
	_start_station_traffic(scenario.get("station", {}) as Dictionary)


# The first hit and the first volley of a session cost nothing to build: every weapon color's impact flash is made now.
func _warm_flashes() -> void:
	ImpactFlash.warm(WeaponSpec.known_bolt_colors() + CapitalData.own_shot_colors())
	var flashes: MuzzleFlashPool = MuzzleFlashPool.attach(_services.world)
	if flashes != null:
		flashes.warm()


# The station's traffic the scenario asks for at the start: the maintenance bots are always there; the cargo scene, a Saturn
# backed in at the cargo bay with its cargo pods, is what `station.cargo_ferry` adds.
func _start_station_traffic(wanted: Dictionary) -> void:
	var ferry: int = int(wanted.get("cargo_ferry", 0))
	var station: Station = _services.far_props.station if _services.far_props != null else null
	if ferry <= 0 or station == null or station.cargo_pods == null or station.cargo_pods.cargo == null:
		return
	var made: ConsoleResult = station.cargo_pods.cargo.load_scene(ferry)
	if not made.ok:
		push_warning("Main: the cargo ferry did not start: %s" % made.error)


## The mission, the camera on the player, the flight reference, the letterbox and the star's light.
func build_flight_view(scenario: Dictionary) -> void:
	var services: GameServices = _services
	var root: Node3D = services.scene_root
	var world: WorldFrame = services.world
	var camera_rig: CameraRig = services.camera_rig
	var ship: Ship = services.ship
	if not (scenario.get("mission", {}) as Dictionary).is_empty():
		services.mission = MissionRunner.create(services, scenario)
	elif not str(scenario.get("enemy_objective", "")).is_empty():
		EnemyObjective.create(services, str(scenario["enemy_objective"]))
	services.follow_ship_with_camera()
	# The World keeps its origin within `auto_rebase_distance_m` (5 km, main.tscn) of the player (§14.1).
	world.focus = ship
	var flight_reference := FlightReference.new()
	services.flight_reference = flight_reference
	flight_reference.world = world
	flight_reference.ship = ship
	flight_reference.place_source = func() -> Array: return services.gates.gates
	root.add_child(flight_reference)
	# The cockpit camera follows a RemoteTransform3D, so reset its interpolation on a rebase or the jump smears.
	world.rebased.connect(func(_offset: Vector3) -> void: services.camera_rig.cockpit_pivot.reset_physics_interpolation())
	# The console carried the player to a new frame and the world shifted round it: the chase camera follows at once.
	world.focus_carried.connect(camera_rig.snap_chase)
	services.letterbox = Letterbox.new()
	root.add_child(services.letterbox)
	camera_rig.mode_changed.connect(_feed.on_camera_mode_changed)
	# Ram contact points outlive a tick; they move with the rebase.
	_rams.world = world
	# The motion blur skips the frames around a rebase and a camera cut.
	services.space_environment.post_effects.watch_world(world)
	camera_rig.view_cut.connect(services.space_environment.post_effects.note_cut)
	services.space_environment.use_star_of(services.system_id)


## The pause menu and the change of ship it offers; `objectives` is Main's objectives source.
func build_pause_menu(scenario: Dictionary, objectives: Callable) -> void:
	var services: GameServices = _services
	var root: Node3D = services.scene_root
	var pause_menu := (preload("res://src/hud/pause_menu.tscn") as PackedScene).instantiate() as PauseMenu
	services.pause_menu = pause_menu
	pause_menu.audio = services.audio
	pause_menu.objectives_source = objectives
	pause_menu.skip_source = func() -> String: return services.mission.skip_label() if services.mission != null else ""
	pause_menu.skip_taken = func() -> String: return services.mission.take_skip() if services.mission != null else "no mission"
	pause_menu.checkpoint_source = func() -> Dictionary: return services.mission.checkpoint() if services.mission != null else {}
	var ship_swap := ShipSwapHost.new()
	services.ship_swap = ship_swap
	ship_swap.name = ShipSwapHost.NODE_NAME
	ship_swap.services = services
	ship_swap.offered = ShipSwapHost.offered_in(StringName(scenario.get("scenario_id", &"")), services.mission != null)
	root.add_child(ship_swap)
	pause_menu.ship_source = ship_swap.offered_type
	pause_menu.ship_taken = ship_swap.swap_to
	pause_menu.encounters_wanted = func() -> void:
		var director: EncounterDirector = services.encounter_director
		if director != null and not director.on:
			director.enable()  # the flight began with every switch off
	# The button that closed the menu may still be down: it must not also tap a target or toggle something.
	pause_menu.resumed.connect(func() -> void: services.adapter.resync_edges(services.input_source))
	pause_menu.opened.connect(_feed.start_pause_backdrop)
	pause_menu.resumed.connect(_feed.stop_pause_backdrop)
	root.add_child(pause_menu)


## The encounter director in a scenario with an encounter pools file (`pools_path` over the scenario's own), on at once when
## the request asked for encounters.
func setup_encounters(scenario: Dictionary, pools_path: String, encounters: bool) -> void:
	var path: String = pools_path
	if path.is_empty():
		path = EncounterDirector.pools_file(StringName(scenario.get("scenario_id", &"")))
	if path.is_empty():
		return
	_services.encounter_director = EncounterDirector.create(_services, path)
	if _services.encounter_director != null and encounters:
		print("[encounters] ", _services.encounter_director.enable())


## The comms and target menus and the nav autopilot.
func build_radial_menus() -> void:
	var services: GameServices = _services
	var root: Node3D = services.scene_root
	services.comms = CommsMenuDirector.new()
	services.comms.services = services
	root.add_child(services.comms)
	services.target_menu = TargetMenuDirector.new()
	services.target_menu.services = services
	root.add_child(services.target_menu)
	services.hud.final_input = services.target_menu.fill_hud_input
	var nav_goto := NavGoto.new()
	nav_goto.name = "NavGoto"
	nav_goto.services = services
	root.add_child(nav_goto)
