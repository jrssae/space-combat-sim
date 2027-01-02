class_name Main
extends Node3D
## Main scene (architecture §3, M1-T15): loads the free-flight scenario, spawns the player and the nav buoys through
## World, wires camera, weapons, thruster glow and overlay, and turns one PilotCommand per physics tick into ship
## commands and UI actions. Main runs while paused (so Start can unpause); World and everything in it pause.
##
## The set-up phases live in `MainWorldSetup` and `MainHostSetup`, the scenario's ships in `ScenarioCast`, the pilot's input in
## `PlayerControls`, the HUD's and overlay's reads in `HudFeed`, and the scene's console commands in `MainConsole`.

const SCENARIO_DIR := "res://data/scenarios/"
const OVERLAY_INTERVAL_S: float = HudFeed.OVERLAY_INTERVAL_S
const SCENARIO_CHOICES: Array[StringName] = MainConsole.SCENARIO_CHOICES

## The player's hull reached zero (the ship is hidden and disabled; input is ignored until the respawn).
signal player_died
## The player is back at the scenario start with a full hull (after `DestructionDirector.RESPAWN_DELAY_S`, or `respawn`).
signal player_respawned

## What the scene's parts share. Main's members of the same names below forward to it for tests (`GameServices` documents
## them); game code uses `GameServices`. A new Main makes new services.
var services: GameServices = GameServices.new()

var raider_pool_size: int:
	get: return services.raider_pool_size
	set(value): services.raider_pool_size = value
var ally_pool_size: int:
	get: return services.ally_pool_size
	set(value): services.ally_pool_size = value
var scenario_seed: int:
	get: return services.scenario_seed
	set(value): services.scenario_seed = value
var mission_checkpoint: Dictionary:
	get: return services.mission_checkpoint
	set(value): services.mission_checkpoint = value
var input_source: InputSource:
	get: return services.input_source
	set(value): services.input_source = value
var debug_throttle: float:
	get: return services.debug_throttle
	set(value): services.debug_throttle = value
var debug_rot: Vector3:
	get: return services.debug_rot
	set(value): services.debug_rot = value
var debug_fire: bool:
	get: return services.debug_fire
	set(value): services.debug_fire = value
var player_alive: bool:
	get: return services.player_alive
	set(value): services.player_alive = value
var adapter: InputAdapter:
	get: return services.adapter
var mission: MissionRunner:
	get: return services.mission
var letterbox: Letterbox:
	get: return services.letterbox
var combatant: Combatant:
	get: return services.combatant
var ship: Ship:
	get: return services.ship
var thrusters: ThrusterVisuals:
	get: return services.thrusters
var cannon: PulseCannon:
	get: return services.cannon
var buoys: Array[NavBuoy]:
	get: return services.buoys
var pause_menu: PauseMenu:
	get: return services.pause_menu
var bench: BenchRunner:
	get: return services.bench
var comms: CommsMenuDirector:
	get: return services.comms
var target_menu: TargetMenuDirector:
	get: return services.target_menu
var encounter_director: EncounterDirector:
	get: return services.encounter_director
var ship_swap: ShipSwapHost:
	get: return services.ship_swap
var gates: JumpgateHost:
	get: return services.gates
var interactions: InteractionHost:
	get: return services.interactions
var cargo_bay: CargoBayHost:
	get: return services.cargo_bay
var far_props: FarPropHost:
	get: return services.far_props
var star_system: StarSystemHost:
	get: return services.star_system
var launches: LaunchDirector:
	get: return services.launches
var traffic: StationTraffic:
	get: return services.traffic
var docking: DockingDirector:
	get: return services.docking
var ship_docks: ShipDocks:
	get: return services.ship_docks
var autopilot_abort: AutopilotAbort:
	get: return services.autopilot_abort
var station_commands: StationCommands:
	get: return services.station_commands
var capital_orders: CapitalOrders:
	get: return services.capital_orders
var own_ship: OwnShipOrders:
	get: return services.own_ship
var tours: TourDirector:
	get: return services.tours
var flight_reference: FlightReference:
	get: return services.flight_reference
var world: WorldFrame:
	get: return services.world
var space_environment: SpaceEnvironment:
	get: return services.space_environment
var camera_rig: CameraRig:
	get: return services.camera_rig
var targets: Node3D:
	get: return services.targets
var projectiles: Node3D:
	get: return services.projectiles
var ships: ShipPool:
	get: return services.ships
var effects: Node3D:
	get: return services.effects
var debris: DebrisPool:
	get: return services.debris
var audio: AudioDirector:
	get: return services.audio
var director: DestructionDirector:
	get: return services.director
var waves: WaveDirector:
	get: return services.waves
var wings: WingDirector:
	get: return services.wings
var hud: Hud:
	get: return services.hud

## Overrides `settings.scenario` with a scenario file (tests). Empty = the setting.
var scenario_path: String = ""
## The sandbox starts wave 1's countdown at load. Tests that drive the waves themselves turn this off.
var waves_auto_start: bool = true
## Free-flight encounters from the start (M5-T17, D58): the menu's request sets it; every other run starts them off.
var encounters: bool = false
## Overrides the scenario's encounter pools file (tests). Empty = `data/encounters/<scenario_id>.json`, if there is one.
var encounter_pools_path: String = ""
## The hull the request puts the player in (M10-T98: the Free flight page's ship), over the scenario's `player.type`. Empty, or
## a type the catalogue does not know: the scenario's.
var player_ship: StringName = &""
## The fleet sandbox page's choice (`FleetSandbox`); empty: the scenario's own fleets.
var fleet_choice: Dictionary = {}
## Free flight from the front end starts, and respawns, with the hull's own launch (M10-T100, Q122; `start_by_hull`). Off for a
## Main a test builds, which keeps the scenario's start.
var start_by_hull: bool = false
## Whether the build ends with the shader warm-up (M9-T22): set by `Game` for a run behind the loading screen.
var warm_up: bool = false
## Set by `Game`: a loading screen is up until this is built, so what would else be made in flight, a little every frame, is made now.
var behind_screen: bool = false

## The scenario's asteroid belts (M5-T29).
var asteroid_belts: Array[AsteroidBelt] = []
## The scenario's minefields (M10-T15).
var minefields: Array[MineField] = []
## The tick's stage timers (`perf`) and the many-ships benchmark (`bench`), M4-T01.
var perf_probe: PerfProbe = null
## Pipelines compiled in play and the worst frame since (M9-T22).
var pipeline_watch: PipelineWatch = null
var shader_warmup: ShaderWarmup = null
var _built: bool = false
var _refused: bool = false  # the native library is missing: the scene never starts (M4-T37)

var _cast: ScenarioCast = ScenarioCast.new(services)
var _feed: HudFeed = HudFeed.new(services, _cast)
var _controls: PlayerControls
var _console: MainConsole

# Read by tests; each lives on the helper that owns it.
var scenario_ships: Array[Combatant]:
	get: return _cast.scenario_ships
var instructor: Combatant:
	get: return _cast.instructor
var instructor_path: BehaviourFollowPath:
	get: return _cast.instructor_path
var scenario_capitals: Array[CapitalBody]:
	get: return _cast.scenario_capitals
var status_line: String:
	get: return _feed.status_line
var overlay_refreshes: int:
	get: return _feed.overlay_refreshes
var control_lock: ControlLock:
	get: return _controls.control_lock
var turret_focus: TurretFocus:
	get: return _controls.turret_focus
var _spawn_position: UniversePos:
	get: return services.spawn_position

@onready var fx: FxPool = $World/Fx
@onready var rams: RamResolver = $Combat/RamResolver
@onready var render_status: RenderStatus = $RenderStatus
@onready var overlay: DebugOverlay = $DebugOverlay


# The services' signals are the source; Main's own still fire for whoever listens on Main.
func _init() -> void:
	services.scene_root = self
	services.scene_id = get_instance_id()
	services.player_died.connect(player_died.emit)
	services.player_respawned.connect(player_respawned.emit)
	_controls = PlayerControls.new(services, respawn)
	_console = MainConsole.new(services, _cast, asteroid_belts, respawn)


# Refuses to start without the native library (M4-T37): says why, stops the scene and exits with 1.
func _enter_tree() -> void:
	var why: String = NativeLib.refusal()
	if why.is_empty():
		# Each battle starts at sim time 0, also a scene loaded again in the same process (the `scenario` command), so its
		# timers round as a first run's do (M4-T37). Before the children enter, so none reads the old time.
		SimClock.reset()
		_fresh_world()
		return
	_refused = true
	process_mode = Node.PROCESS_MODE_DISABLED
	push_error(why)
	if DisplayServer.get_name() != "headless":
		OS.alert(why, AppIdentity.DISPLAY_NAME)
	get_tree().quit(1)


# Each battle gets a physics space of its own (M10-T85 follow-up): Jolt's results hang on the order its bodies were made in,
# which a space reused by a scene loaded again in the same process no longer repeats, so two overlapping hulls pushed apart
# there came out differently. The world's environments carry over.
func _fresh_world() -> void:
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return
	var old: World3D = viewport.find_world_3d()
	var fresh := World3D.new()
	if old != null:
		fresh.environment = old.environment
		fresh.fallback_environment = old.fallback_environment
		fresh.camera_attributes = old.camera_attributes
	viewport.world_3d = fresh


# The set-up phases fill the services in order; that order is also the tick order of equal priorities, so it stays.
func _ready() -> void:
	_bind_scene_nodes()
	if _refused:
		return
	_begin_build()
	var setup := MainWorldSetup.new(services, _cast, _feed, fx, rams)
	var hosts := MainHostSetup.new(services, _feed, rams)
	var scenario: Dictionary = setup.read_scenario(resolved_scenario_path(), player_ship, fleet_choice)
	setup.build_player_and_wing()
	var pool_count: int = setup.fill_pools(scenario)
	setup.wire_combat(scenario, pool_count, waves_auto_start, _on_player_destroyed, respawn, player_respawned)
	setup.build_world_hosts(scenario, asteroid_belts, minefields)
	hosts.build_station_hosts(scenario)
	hosts.build_flight_view(scenario)
	hosts.build_pause_menu(scenario, objectives)
	perf_probe = setup.setup_perf()
	hosts.setup_encounters(scenario, encounter_pools_path, encounters)
	hosts.build_radial_menus()
	_finish_ready()


# The scene's own nodes, into the services before anything reads them.
func _bind_scene_nodes() -> void:
	services.world = $World
	services.space_environment = $SpaceEnvironment
	services.camera_rig = $World/CameraRig
	services.targets = $World/Targets
	services.projectiles = $World/Projectiles
	services.ships = $World/Ships
	services.effects = $World/Effects
	services.debris = $World/Debris
	services.audio = $World/Audio
	services.hud = $Hud
	services.hits = $Combat/HitResolver
	services.director = $Combat/DestructionDirector
	services.waves = $Combat/WaveDirector
	services.wings = $Combat/WingDirector
	_feed.overlay = overlay
	_feed.render_status = render_status


# Main runs while paused and the World does not; the pipelines are watched and the pilot's input wired from here.
func _begin_build() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	pipeline_watch = PipelineWatch.new()
	pipeline_watch.name = "PipelineWatch"
	add_child(pipeline_watch)
	add_child(ThrustLog.new(services))
	_controls.setup_input()


# The console, the hull's own launch, then the shader warm-up once the children's deferred work is done.
func _finish_ready() -> void:
	_console.register(self)
	if start_by_hull:
		services.start_with_hull_launch()
	shader_warmup = ShaderWarmup.new()
	shader_warmup.name = "ShaderWarmup"
	add_child(shader_warmup)
	# Last, after what the children deferred, with everything the run can show built: the pipelines compile while the loading
	# screen is still the frame on screen.
	_finish_build.call_deferred()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	Factions.end_overrides(services.scene_id)  # the scenario's relations end with it
	MeshAssets.clear_manifests()


# The shader warm-up when asked for (M9-T22); the pipelines and frames of play are counted from here.
func _finish_build() -> void:
	if behind_screen:
		services.station_death.make_at_load()
	if warm_up:
		shader_warmup.run(self, ShaderLedger.FLIGHT)
	pipeline_watch.restart(&"warm_up" if shader_warmup.result == "done" else &"load")
	_built = true


## Main is built and warmed up: the next frame is the first in flight (`LoadWatch`, M9-T31).
func loading_done() -> bool:
	return _built


func _physics_process(delta: float) -> void:
	_controls.step(delta)


func _input(event: InputEvent) -> void:
	_controls.input(event)


func _process(delta: float) -> void:
	_controls.update_mouse_capture()
	_feed.update_overlay(delta)
	_feed.update_bracket()


## Rebuilds the overlay's text when it is due (tests).
func update_overlay(delta: float) -> void:
	_feed.update_overlay(delta)


## Everything the overlay shows.
func snapshot() -> Dictionary:
	return _feed.snapshot()


## This frame's `HudInput` (tests).
func _build_hud_input() -> HudInput:
	return _feed.build_hud_input()


## The HUD's reference point, in universe coordinates.
func reference_point() -> UniversePos:
	return _feed.reference_point()


## Whether a ship is leading a route right now.
func route_active() -> bool:
	return _cast.route_active()


## Forwards to `GameServices.ensure_pool`.
func ensure_pool(type: StringName, count: int) -> int:
	return services.ensure_pool(type, count)


## Forwards to `GameServices.ensure_free`.
func ensure_free(type: StringName, count: int) -> int:
	return services.ensure_free(type, count)


## Forwards to `GameServices.controls_locked`.
func controls_locked() -> bool:
	return services.controls_locked()


## Forwards to `GameServices.autopilot_look_point`.
func autopilot_look_point() -> Variant:
	return services.autopilot_look_point()


## Forwards to `GameServices.player_type`.
func player_type() -> StringName:
	return services.player_type()


## The scenario file in use: `scenario_path`, else the one `settings.scenario` names.
func resolved_scenario_path() -> String:
	if not scenario_path.is_empty():
		return scenario_path
	return SCENARIO_DIR + String(Settings.get_value(&"scenario")) + ".json"


## Back to the scenario start, at rest, with a full hull (Back / Backspace / `respawn`, and the respawn after a death).
func respawn() -> void:
	world.return_home()  # the start is measured on the home rail (M7-T71)
	services.welder.grapple.end()  # first: they give the pilot's flight assist back
	services.repairs.autopilot.end()
	ship.process_mode = Node.PROCESS_MODE_INHERIT
	ship.visible = true
	ship.reset_to(Transform3D(services.spawn_basis, world.universe_to_local(services.spawn_position)))
	combatant.damageable.restore()
	own_ship.forget()
	ship.running_lights = true  # lit at spawn; the wing follows
	for buoy: NavBuoy in buoys:
		buoy.restore()
	director.cancel_respawn()  # Back while dead: the death's own respawn must not follow
	gates.cancel_jump("respawn")
	docking.cancel_player("respawn")
	ship_docks.cancel_player("respawn")
	cargo_bay.cancel_player("respawn")
	StationCall.set_out(ship, services.player_hull)  # the look and the cargo state go back to the hull as built
	if wings != null:
		wings.regroup(wings.player_wing())  # the wing flies back to the respawned player (M8-T17)
	_cast.restart_lessons()
	combatant.rearm()
	combatant.cannon.reset_flashes()
	thrusters.reset()  # the dead ship's last burn does not fade out at the start
	ship.set_flight_command(FlightCommand.new())
	ship.set_combat_command(CombatCommand.let_go())
	adapter.reset()
	camera_rig.snap_chase()
	var was_dead: bool = not player_alive
	player_alive = true
	if was_dead:
		services.player_respawned.emit()
	if start_by_hull:
		services.start_with_hull_launch()
	if ship is FlownCapital:
		_clear_round(2.0 * (ship as FlownCapital).bounding_radius())


# Its own last wreck may lie where a big ship starts: that and its explosions leave play.
func _clear_round(reach_m: float) -> void:
	if CapitalWrecks.of(world) != null:
		CapitalWrecks.of(world).clear_round(ship.global_position, reach_m)
	if ExplosionPool.of(services.effects) != null:
		ExplosionPool.of(services.effects).clear_round(ship.global_position, reach_m)


## Every objective of the running mission or of free flight's event (`ObjectiveSource`): the pause menu's objectives source.
func objectives() -> Array[Dictionary]:
	return services.objectives.snapshot()


func _on_player_destroyed(_info: HitInfo) -> void:
	player_alive = false
	services.player_died.emit()


func set_paused(paused: bool) -> void:
	get_tree().paused = paused
