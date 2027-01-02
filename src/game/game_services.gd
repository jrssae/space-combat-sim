class_name GameServices
extends RefCounted
## What the flight scene's parts share: the player, the scene's nodes, its hosts and directors, and the run's settings. One per
## Main, made with it, so a new battle (a menu return, a restart) starts with fresh services. Main fills it in its set-up phases
## and owns every member that changes at run time (the player's ship after a change of ship), so a part reads the current
## value here instead of keeping its own copy.
##
## A part gets the services in a `services` field that Main sets before adding it, or as the first argument of its `create`.
## Main keeps forwarding properties of the same names while the parts move over.

## The player's hull reached zero (the ship is hidden and disabled; input is ignored until the respawn).
signal player_died
## The player is back at the scenario start with a full hull.
signal player_respawned
## Free flight has put the player's ship where it starts, or on its rack: at the start, and after a loss.
signal flight_started

# --- the run's settings, set before the scene enters the tree ---------------------------------------------------------

## Raiders built (parked) at load: -1 = the scenario's `pools`; 0 or more overrides it.
var raider_pool_size: int = -1
## Allied Starfuries built (parked) at load, same rule as `raider_pool_size`.
var ally_pool_size: int = -1
## Mixed into the brain seed of every ship the scenario places: the same seed flies the same fight.
var scenario_seed: int = 0
## A lost mission's checkpoint to restart from (`MissionApi.checkpoint_data`); empty for a run from the start.
var mission_checkpoint: Dictionary = {}

# --- the player ------------------------------------------------------------------------------------------------------

var combatant: Combatant = null
var ship: Ship = null
var thrusters: ThrusterVisuals = null
var cannon: PulseCannon = null
## The hull the player flies now: the scenario's `player.type`, the request's ship, or the last change of ship.
var player_hull: StringName = ShipCatalog.PLAYER_TYPE
## The side the player flies for (`player.faction`), whatever its hull.
var player_faction: StringName = Factions.EARTH_ALLIANCE
## The dock the scenario says the player belongs to (`player.home`).
var player_home: StringName = &""
## The player's ship wears the livery picked for it, and its wing's name follows (`FreeFlightLivery`): free flight only.
var livery_choice: bool = false
## False from the player's death until the respawn; input is ignored meanwhile.
var player_alive: bool = true
## The pilot's input, and what turns it into commands once per physics tick.
var input_source: InputSource = null
var adapter: InputAdapter = InputAdapter.new()
## Debug: both main pods held at this level (0..1), or both retro pods at minus it (console `throttle`).
var debug_throttle: float = 0.0
## Debug: the stick held at pitch, yaw, roll (x, y, z) and the strafe at sway, heave, each -1..1, in place of the pilot's
## (console `stick`); and the guns held firing (console `fire`).
var debug_rot: Vector3 = Vector3.ZERO
var debug_strafe: Vector2 = Vector2.ZERO
var debug_fire: bool = false

# --- the scene's nodes (main.tscn) -----------------------------------------------------------------------------------

## The flight scene's root, as a plain node: where hosts and directors made at run time are added.
var scene_root: Node3D = null
## The flight scene's instance id: what owns the scenario's faction overrides, so they end with this scene.
var scene_id: int = 0
var world: WorldFrame = null
var space_environment: SpaceEnvironment = null
var camera_rig: CameraRig = null
var targets: Node3D = null
var projectiles: Node3D = null
var ships: ShipPool = null
var effects: Node3D = null
var debris: DebrisPool = null
var audio: AudioDirector = null
var hud: Hud = null
var hits: HitResolver = null
var director: DestructionDirector = null
var waves: WaveDirector = null
var wings: WingDirector = null

# --- what the scenario placed ----------------------------------------------------------------------------------------

var buoys: Array[NavBuoy] = []
var scenario_routes: Array[Route] = []

# --- the scenario's start ----------------------------------------------------------------------------------------------

## Where and how the player starts, and respawns; the velocity is the first spawn's only (a respawn starts at rest).
var spawn_position: UniversePos = UniversePos.new()
var spawn_basis: Basis = Basis.IDENTITY
var start_velocity: Vector3 = Vector3.ZERO
## The star system the scenario flies in.
var system_id: StringName = &"local"
## Where and when the scenario is in its star system: `ScenarioFrame.resolve`'s result, empty without a system.
var frame: Dictionary = {}
## The far capital markers' rules, on as the scenario's `hud.capital_markers` says, else as the data file.
var capital_rules: CapitalMarkerRules = null

# --- hosts and directors made at set-up --------------------------------------------------------------------------------

var star_system: StarSystemHost = null
var gates: JumpgateHost = null
var interactions: InteractionHost = null
var cargo_bay: CargoBayHost = null
var far_props: FarPropHost = null
var launches: LaunchDirector = null
var traffic: StationTraffic = null
var autopilot_abort: AutopilotAbort = null
var autopilot_notice: AutopilotNotice = null
var docking: DockingDirector = null
var ship_docks: ShipDocks = null
var station_commands: StationCommands = null
var repairs: StationRepairs = null
var stopped_ships: StoppedShips = null
var capital_orders: CapitalOrders = null
## Whoever holds the radio panel and queue that every `CommsOrders` shares.
var radio: CommsOrders = null
## How the factions stand to the player himself.
var standing: PlayerStanding = null
var own_ship: OwnShipOrders = null
var welder: TenderWelder = null
var tours: TourDirector = null
## The station's destruction: its break-up and its camera shots.
var station_death: StationDeathDirector = null
## The run's end when the station is lost.
var station_loss: StationLoss = null
## The running mission, or null: free flight and the sandbox have none.
var mission: MissionRunner = null
## The objectives the target menu, the HUD and the pause menu show: the mission's, or free flight's events'.
var objectives: ObjectiveSource = ObjectiveSource.new()
var flight_reference: FlightReference = null
var letterbox: Letterbox = null
var ship_swap: ShipSwapHost = null
var pause_menu: PauseMenu = null
var bench: BenchRunner = null
## The fleets of the scene: the scenario's `fleets` and the console's.
var fleets: FleetSpawner = null
## Free-flight encounters: null in a scenario without an encounter pools file.
var encounter_director: EncounterDirector = null
var comms: CommsMenuDirector = null
var target_menu: TargetMenuDirector = null


## The hull the player flies now.
func player_type() -> StringName:
	return player_hull


## What the pilot used last, the pad before there is an input source.
func pilot_device() -> InputSource.Device:
	return input_source.device if input_source != null else InputSource.Device.PAD


## `action`'s control as the device the pilot used last has it now, marked for its symbol (`ControlSymbols`): what a prompt tells the pilot
## to press.
func control_mark(action: StringName) -> String:
	return ControlSymbols.of_actions(PackedStringArray([action]), pilot_device())


## The running mission holds the player's controls, or a gate jump does, or the player is on a Cobra bay's rack, or it is
## docking: the ship flies on without them.
func controls_locked() -> bool:
	return (mission != null and mission.api != null and mission.api.controls_locked) or autopilot_has_ship() \
			or (station_loss != null and station_loss.on)


## The game flies the player's ship for him: a gate jump, a launch, a docking, a cargo visit or his own ship's jump.
func autopilot_has_ship() -> bool:
	return (gates != null and gates.locks_controls()) \
			or (launches != null and launches.locks_controls()) or (docking != null and docking.locks_controls()) \
			or (ship_docks != null and ship_docks.locks_controls()) or (cargo_bay != null and cargo_bay.locks_controls()) \
			or (own_ship != null and own_ship.locks_controls())


## The boxes of the text on the picture that no comms line may cover (`CommsPanel.keep_clear`): the station tour's caption and the
## control check's hint.
func text_on_picture() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if is_instance_valid(tours):
		out.append_array(tours.caption_boxes())
	if is_instance_valid(mission) and mission.hint != null and mission.hint.is_showing():
		out.append(mission.hint.box())
	if is_instance_valid(mission) and mission.shows_clock():
		out.append(HudClock.box(scene_root.get_viewport().get_visible_rect().size))
	return out


## The names of the menu entries on the way to the entry `entry` of `kind` (`MenuPath`), as the menus would open now; empty while
## none leads there.
func menu_path(kind: String, entry: String) -> PackedStringArray:
	if not player_alive or ship == null:
		return PackedStringArray()
	var payload: Variant = MenuPath.payload_of(kind, entry)
	if payload != null:
		return comms.path_to(payload) if comms != null else PackedStringArray()
	return target_menu.path_to(entry, kind == MenuPath.OBJECTIVE) if target_menu != null else PackedStringArray()


## Whether the player looks out of the cabin now: the cockpit view, and no film playing.
func sees_the_cabin() -> bool:
	return camera_rig != null and camera_rig.mode == CameraRig.Mode.COCKPIT and not camera_rig.is_playing_shot()


## The radio line on the picture now (window pixels), an empty rect with none.
func radio_plate() -> Rect2:
	var spoken: Rect2 = mission.comms.plate_now() if is_instance_valid(mission) and mission.comms != null else Rect2()
	return spoken if spoken.has_area() or not is_instance_valid(radio) else radio.plate_now()


## Where the camera looks while an autopilot flies the player's ship, a world point, or null when none does: the one place
## that knows every autopilot leg, in the order Main flies them.
func autopilot_look_point() -> Variant:
	if not player_alive or ship == null:
		return null
	var point: Variant = gates.autopilot_look_point() if gates != null else null
	if point == null and own_ship != null:
		point = own_ship.autopilot_look_point()
	if point == null and docking != null:
		point = docking.autopilot_look_point()
	if point == null and ship_docks != null and ship_docks.player_visit() != null:
		var dock: ShipDock = ship_docks.dock_of(ship)
		point = dock.look_point_for(ship) if dock != null else null
	if point == null and cargo_bay != null:
		point = cargo_bay.autopilot_look_point()
	if point == null and launches != null:
		point = launches.autopilot_look_point()
	if point == null and repairs != null:
		point = repairs.autopilot.look_point()
	return point


## The player's ship of `type`, built but not yet in the world (the first spawn, and a change of ship).
func build_player(type: StringName) -> Combatant:
	if ShipCatalog.is_capital(type):
		return _build_flown_capital(type)
	var built: Combatant = ShipAssembly.build(ShipCatalog.spec_for(type), world, projectiles, {
		ShipAssembly.OPT_FACTION: player_faction,
		ShipAssembly.OPT_DISPLAY_NAME: "PLAYER",
		ShipAssembly.OPT_CONSOLE_OWNER: true,
	})
	# Heard like an allied Starfury: the player is part of the wing the allies broadcast for.
	built.targetable.broadcast_range_m = ShipPool.ALLY_BROADCAST_RANGE_M
	built.home = player_home
	built.home_assigned = player_home != &""
	if livery_choice:
		built.ship.livery = FreeFlightLivery.paint(type, FreeFlightLivery.chosen(type))  # drawn when the hull is built
	StationCall.set_out(built.ship, type)  # a Saturn sets out loaded, as its hull shows
	return built


# A capital for the player: heard as far as its class broadcasts. Null when its asset is not generated.
func _build_flown_capital(type: StringName) -> Combatant:
	var built: Combatant = FlownCapital.build(type, world, player_faction, "PLAYER")
	if built == null:
		return null
	built.home = player_home
	built.home_assigned = player_home != &""
	return built


## Points the camera at the player's ship: third person only in a hull with no cockpit.
func follow_ship_with_camera() -> void:
	camera_rig.setup(ship, ship.cockpit_anchor, ship.get_chase_offset(), ship.set_cockpit_interior_visible)
	camera_rig.fit_hull(ship.has_cockpit(), ship.chase_look_ahead_m(), ship.chase_outline(), ship.chase_distance_m())


## Makes `next` the player's ship here; `ShipSwapHost` points the rest of the scene at it.
func adopt_player(next: Combatant, type: StringName) -> void:
	combatant = next
	ship = next.ship
	thrusters = next.thrusters
	cannon = next.cannon
	player_hull = type


## The Cobra arm the player's fighter leaves from: its own wing's where the livery names one, else `usual` (the station's data).
func launch_arm(usual: String) -> String:
	var own: String = wings.player_wing_name.to_lower() if livery_choice and wings != null and not wings.player_flies_alone else ""
	return own if LaunchDirector.WINGS.has(own) else usual


## Free flight's start for the hull flying: a Starfury or a Thunderbolt launches from a Cobra bay, any other hull that fits
## the main docking bay launches out of it, and a bigger one starts off the docking sphere. With Babylon 5 hostile to him, far out of
## its reach. "" or why not.
func start_with_hull_launch() -> String:
	var why: String = _launch_by_hull()
	flight_started.emit()
	return why


func _launch_by_hull() -> String:
	if standing != null and standing.station_hostile():
		standing.place_away()  # Babylon 5 would fire on him in its bay
		return ""
	var why: String = ""
	match DockingBayFit.launch_of(player_hull):
		DockingBayFit.Launch.COBRA_BAY:
			why = launches.launch_player(launch_arm(docking.relaunch_wing), docking.relaunch_door, false)
		DockingBayFit.Launch.DOCKING_BAY:
			why = docking.launch_player_from_bay()
		_:
			why = docking.place_player_outside()
	if not why.is_empty():
		push_warning("Main: free flight starts where the scenario does: %s" % why)
	return why


## Has every ship of the pool, those it has now and those anybody has it build later, heard, broken up and watched: it dies and
## leaves play like any other. Once, when sounds and deaths are wired.
func look_after_pool() -> void:
	for pooled: Combatant in ships.all_ships():
		_look_after(pooled)
	ships.built.connect(_look_after)


func _look_after(pooled: Combatant) -> void:
	debris.prepare(ships.type_of(pooled))
	audio.watch_ship(pooled)
	director.watch(pooled)


## Has the pool keep at least `count` ships of `type` beside those the carriers hold. Returns how many were built.
func ensure_pool(type: StringName, count: int) -> int:
	return ships.reserve(type, count)


## Grows the pool of `type` until `count` of it are free. Returns how many were built (0 when enough are free).
func ensure_free(type: StringName, count: int) -> int:
	return ships.make_free(type, count)


## The scenario's route called `route_name`, or null (a mission sends a ship on to another of its routes).
func scenario_route(route_name: String) -> Route:
	for route: Route in scenario_routes:
		if route.name == route_name:
			return route
	return null
