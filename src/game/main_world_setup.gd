class_name MainWorldSetup
extends RefCounted
## The flight scene's first set-up phases: the scenario and the player's start, the player and its wing, the pools, the
## combat wiring, the star system and what the scenario places, and the tick's timers. Main runs them in order from `_ready`;
## each fills the services, so the order is also the tick order of equal priorities.

var _services: GameServices
var _cast: ScenarioCast
var _feed: HudFeed
var _fx: FxPool
var _rams: RamResolver
var _is_mission: bool = false


func _init(services: GameServices, cast: ScenarioCast, feed: HudFeed, fx: FxPool, rams: RamResolver) -> void:
	_services = services
	_cast = cast
	_feed = feed
	_fx = fx
	_rams = rams


## The scenario at `path`, with what the player's start, the system and the scene's ships read from it. `fleet_choice` is the fleet
## sandbox page's (`FleetSandbox`); without one the file's own fleets come.
func read_scenario(path: String, player_ship: StringName, fleet_choice: Dictionary = {}) -> Dictionary:
	var services: GameServices = _services
	var scenario: Dictionary = ScenarioLoader.load(path)
	ScenarioLoader.resolve_random_civilian(scenario, services.scenario_seed)
	var shared_rules: CapitalMarkerRules = CapitalMarkerRules.shared()
	services.capital_rules = shared_rules.with_enabled(bool((scenario.get("hud", {}) as Dictionary).get("capital_markers", shared_rules.enabled)))
	if not bool(scenario.get("ok", false)):
		push_warning("Main: %s; spawning at the origin with no props" % scenario.get("error", "no scenario"))
	else:
		var asked_hull: bool = not player_ship.is_empty() and (ShipCatalog.has_type(player_ship) or FlownCapital.is_built(player_ship))
		if scenario["scenario_id"] == FleetSandbox.SCENARIO and (asked_hull or not fleet_choice.is_empty()):
			var why: String = FleetSandbox.fill(scenario, fleet_choice if not fleet_choice.is_empty() else FleetSandbox.defaults(),
					player_ship if asked_hull else StringName(scenario["player"]["type"]))
			if not why.is_empty():
				push_warning("Main: %s; the file's own fleets come" % why)
		Factions.apply_overrides(scenario["relations"], services.scene_id)
		var player: Dictionary = scenario["player"]
		services.spawn_position = player["position"]
		services.spawn_basis = player["basis"]
		services.start_velocity = player["velocity"]
		services.player_home = player.get("home", &"")
		services.player_hull = player.get("type", ShipCatalog.PLAYER_TYPE)
		if ShipCatalog.is_capital(services.player_hull) and not FlownCapital.is_built(services.player_hull):
			push_warning("Main: the %s is not generated (scripts/gen_assets.sh, then import); you fly a Starfury" % services.player_hull)
			services.player_hull = ShipCatalog.PLAYER_TYPE
		services.player_faction = player.get("faction", Factions.EARTH_ALLIANCE)
		services.system_id = scenario["system_id"]
		# Every position the scenario places is in its own system, the World's origin too.
		var world: WorldFrame = services.world
		world.origin = UniversePos.new(world.origin.x, world.origin.y, world.origin.z, services.system_id)
		_cast.spawns = scenario["spawns"]
		_cast.capitals = scenario["capitals"]
		_cast.fleets = scenario["fleets"]
		_cast.platforms = scenario["platforms"]
		services.scenario_routes = scenario["routes"]
		_cast.wing_entries = scenario["wings"]
		services.livery_choice = ShipSwapHost.offered_in(StringName(scenario["scenario_id"]),
				not (scenario["mission"] as Dictionary).is_empty())
		_is_mission = not (scenario["mission"] as Dictionary).is_empty()
	if not player_ship.is_empty() and (ShipCatalog.has_type(player_ship) or FlownCapital.is_built(player_ship)):
		services.player_hull = player_ship
	return scenario


## The player's ship, the wing it leads and the pool's view of it.
func build_player_and_wing() -> void:
	_spawn_ship()
	var wings: WingDirector = _services.wings
	var ships: ShipPool = _services.ships
	# The player leads wing ALPHA (architecture §16), in free flight the wing whose livery they picked; members join later. Only in a
	# Starfury or a Thunderbolt: any other hull flies alone, with no wingmen, and so does one painted for no wing.
	wings.setup(_services.world, ships)
	wings.player_flies_alone = not ShipCatalog.is_wing_hull(_services.player_hull) \
			or _services.livery_choice and FreeFlightLivery.unaffiliated(_services.player_hull)
	var picked_wing: String = FreeFlightLivery.wing_name(_services.player_hull) if _services.livery_choice else ""
	if not picked_wing.is_empty():
		wings.player_wing_name = picked_wing
	if not _cast.ai_leads_player_wing() and not wings.player_flies_alone:
		wings.create_wing(wings.player_wing_name, _services.combatant).home = _services.combatant.home  # its wingmen belong where it does
	wings.declare(_cast.wing_entries)
	ships.world = _services.world
	ships.projectiles = _services.projectiles
	ships.player = _services.ship


func _spawn_ship() -> void:
	var services: GameServices = _services
	var built: Combatant = services.build_player(services.player_hull)
	services.world.spawn(built.ship, services.spawn_position, services.spawn_basis)
	built.ship.linear_velocity = services.start_velocity + services.world.rest_velocity()  # the scenario's velocity is against the place
	services.adopt_player(built, services.player_hull)


## The parked ships (their break-up chunks: `GameServices.look_after_pool`) and the player's chunks. Returns the raiders' pool
## size, which turns the waves on.
func fill_pools(scenario: Dictionary) -> int:
	var ships: ShipPool = _services.ships
	var debris: DebrisPool = _services.debris
	var pool_count: int = _pool_count(scenario, ShipPool.DEFAULT_TYPE, _services.raider_pool_size)
	if pool_count > 0:
		ships.prepare(ShipPool.DEFAULT_TYPE, pool_count)
	var ally_count: int = _pool_count(scenario, ShipPool.ALLY_TYPE, _services.ally_pool_size)
	if ally_count > 0:
		ships.prepare(ShipPool.ALLY_TYPE, ally_count)
	# The player can die in any scenario.
	debris.prepare(ShipCatalog.PLAYER_TYPE)
	if _services.player_hull != ShipCatalog.PLAYER_TYPE:
		debris.prepare(_services.player_hull)
	_prepare_other_pools(scenario)
	return pool_count


# How many ships of `type` to build: the override when it is 0 or more, else the scenario's `pools` entry (0 when it has none).
static func _pool_count(scenario: Dictionary, type: StringName, override_count: int) -> int:
	if override_count >= 0:
		return override_count
	return int((scenario.get("pools", {}) as Dictionary).get(type, 0))


# The scenario's pools of every other type (the civilians).
func _prepare_other_pools(scenario: Dictionary) -> void:
	var pools: Dictionary = scenario.get("pools", {})
	for type: StringName in pools:
		if type == ShipPool.DEFAULT_TYPE or type == ShipPool.ALLY_TYPE or int(pools[type]) <= 0:
			continue
		_services.ships.prepare(type, int(pools[type]))


## The HUD's input, deaths and respawns, sparks, sounds and the waves. Main's death handler, respawn and signal come in.
func wire_combat(scenario: Dictionary, pool_count: int, auto_start: bool, on_player_destroyed: Callable, respawn: Callable,
		player_respawned: Signal) -> void:
	var services: GameServices = _services
	var hud: Hud = services.hud
	var director: DestructionDirector = services.director
	var waves: WaveDirector = services.waves
	var feed: HudFeed = _feed
	hud.input_provider = feed.build_hud_input
	hud.screens = services.ship.cockpit_screens
	director.setup(services.world, services.ships, services.debris, services.effects, services.combatant)
	# Hits, rams, explosions and debris throw their sparks from one fixed pool.
	services.hits.fx = _fx
	_rams.fx = _fx
	director.fx = _fx
	services.debris.fx = _fx
	director.player_destroyed.connect(on_player_destroyed)
	director.respawn_due.connect(respawn)
	_wire_audio()
	services.look_after_pool()
	waves.status_sink = func(line: String) -> void: feed.status_line = line
	waves.wings = services.wings
	waves.setup(services.world, services.ships, services.combatant, scenario if pool_count > 0 else {}, director, auto_start)
	player_respawned.connect(waves.on_player_respawned)
	# Downed wingmen are replaced when the next wave starts.
	waves.wave_started.connect(services.wings.on_wave_started)


# Gun sounds and engine hums for the player's ship, and the combat events (hits, explosions, warnings).
func _wire_audio() -> void:
	var audio: AudioDirector = _services.audio
	audio.connect_combat(_services.hits, _services.director, _services.combatant)
	audio.watch_capital_guns(CapitalGuns.attach(_services.world))  # the capitals' interceptor pulses
	audio.watch_ship(_services.combatant)


## The star system and the World's anchor, the gates, interactions, cargo bay and far props, and what the scenario places;
## the belts and minefields go into Main's own lists.
func build_world_hosts(scenario: Dictionary, belts: Array[AsteroidBelt], minefields: Array[MineField]) -> void:
	var services: GameServices = _services
	var root: Node3D = services.scene_root
	var world: WorldFrame = services.world
	var star_system := StarSystemHost.new()
	services.star_system = star_system
	star_system.name = "StarSystemHost"
	star_system.setup(services.system_id)
	star_system.world = world
	root.add_child(star_system)
	_anchor_world(scenario)
	var gates := JumpgateHost.new()
	services.gates = gates
	gates.name = JumpgateHost.NODE_NAME
	gates.services = services
	root.add_child(gates)
	services.interactions = InteractionHost.new()
	services.interactions.name = InteractionHost.NODE_NAME
	services.interactions.services = services
	root.add_child(services.interactions)
	services.cargo_bay = CargoBayHost.new()
	services.cargo_bay.name = CargoBayHost.NODE_NAME
	services.cargo_bay.services = services
	root.add_child(services.cargo_bay)
	var far_props := FarPropHost.new()
	services.far_props = far_props
	far_props.name = FarPropHost.NODE_NAME
	far_props.services = services
	far_props.grid_layout = StringName((scenario.get("station", {}) as Dictionary).get("defense_grid", StationGridLayouts.DEFAULT))
	root.add_child(far_props)
	var frame: Dictionary = services.frame
	if bool(frame.get("standin", false)):
		far_props.place_station(ScenarioFrame.place_in_scene(frame, star_system.system, ScenarioFrame.DEFAULT_PLACE,
				world.epoch_s))
	if bool(scenario.get("ok", false)):
		_spawn_props(scenario["props"])
		for entry: Dictionary in scenario["jumpgates"]:
			_offer_jump(gates.place(entry, star_system.system, frame))
		_spawn_belts(scenario["belts"], belts)
		_spawn_minefields(scenario["minefields"], minefields)
	_cast.spawn_ships()


# The World anchors where the scenario says: on a place's rail with the scenario's origin beside it, or on an orbit, with the
# system time starting at the scenario's epoch (seeded from the run's seed when it asks). A scenario the system cannot place
# rides the station's rail, as one with no anchor does.
func _anchor_world(scenario: Dictionary) -> void:
	var services: GameServices = _services
	var world: WorldFrame = services.world
	var system: StarSystem = services.star_system.system
	if not system.is_valid():
		return
	var spawn: UniversePos = services.spawn_position
	var start := PackedFloat64Array([spawn.x, spawn.y, spawn.z])
	var spec: Dictionary = scenario.get("frame", ScenarioFrame.default_spec())
	var resolved: Dictionary = ScenarioFrame.resolve(spec, system, services.scenario_seed, start, -services.spawn_basis.z)
	if not bool(resolved["ok"]):
		push_warning("Main: %s; the World rides %s's rail" % [resolved["error"], ScenarioFrame.DEFAULT_PLACE])
		resolved = ScenarioFrame.resolve(ScenarioFrame.default_spec(), system, services.scenario_seed, start, -services.spawn_basis.z)
		if not bool(resolved["ok"]):
			return
	services.frame = resolved
	services.star_system.frame = resolved
	world.epoch_s = float(resolved["epoch_s"])
	if resolved["kind"] == ScenarioFrame.KIND_PLACE:
		world.anchor_on_rail(system, resolved["id"], resolved["offset"])
	else:
		world.anchor_in_orbit(system, resolved["id"], resolved["state"])


# A gate's interaction is the player's jump through it: offered while it is targeted and no jump runs, within the gate's
# request range (2 km at rest, more closing fast); farther out the HUD says how close to come and the hold does nothing.
func _offer_jump(gate: Jumpgate) -> void:
	if gate == null:
		return
	var services: GameServices = _services
	gate.targetable.interaction = TargetInteraction.new(&"jump", GateJumpPrompt.LABEL,
			func() -> String: return services.gates.start_jump(gate),
			func() -> bool: return services.gates.targeted_gate() == gate and not services.gates.jump.is_active(), GateJumpRequest.range_m())
	gate.targetable.interaction.reach = func() -> float: return services.gates.request_range_m(gate)  # farther out closing fast
	gate.targetable.interaction.ruled_out = func() -> String: return services.gates.hull_refusal(gate)


func _spawn_props(props: Array) -> void:
	var world: WorldFrame = _services.world
	var targets: Node3D = _services.targets
	for entry: Dictionary in props:
		if StringName(entry["type"]) == DisplayModel.TYPE:
			world.spawn(DisplayModel.create(String(entry["asset"]), String(entry["name"])), entry["position"], Basis.IDENTITY, targets)
			continue
		if StringName(entry["type"]) != &"nav_buoy":
			push_warning("Main: unknown prop type '%s'" % entry["type"])
			continue
		var buoy: NavBuoy = NavBuoy.create(String(entry["name"]), entry["velocity"])
		world.spawn(buoy, entry["position"], Basis.looking_at(entry["forward"]), targets)
		_services.buoys.append(buoy)
		_services.director.watch_buoy(buoy)


# The scenario's asteroid belts, each laid out from its seed and built as static rows.
func _spawn_belts(entries: Array, belts: Array[AsteroidBelt]) -> void:
	var world: WorldFrame = _services.world
	var shape_count: int = maxi(AsteroidBelt.shapes().size(), 1)
	for i: int in entries.size():
		var entry: Dictionary = entries[i]
		var belt := AsteroidBelt.new()
		belt.name = "Belt%d" % i
		world.spawn(belt, entry["centre"])
		belt.add_to_group(WorldFrame.ANCHORED_GROUP)
		var layout: BeltLayout = BeltLayout.place(entry, shape_count)
		if layout.shortfall > 0:
			push_warning("Belt%d: %d of %d rocks did not fit the box with the gap asked for" % [i, layout.shortfall, entry["count"]])
		belt.build(layout, world.get_world_3d().space, world)
		world.rebased.connect(belt.on_rebased)
		world.drifted.connect(belt.on_rebased)
		belts.append(belt)


# The scenario's minefields: each laid out from its entry's seed and built as placed mines round its anchor.
func _spawn_minefields(fields: Array, minefields: Array[MineField]) -> void:
	for entry: Dictionary in fields:
		var plan: MineFieldPlan = MineFieldPlan.place(entry["entry"])
		if plan.shortfall > 0:
			push_warning("Minefield %s: %d mines found no room with the gap asked for" % [entry["entry"].get("id", "?"), plan.shortfall])
		var field: MineField = MineField.spawn_in(_services.world, entry["anchor"], true)
		field.build(plan.rows)
		minefields.append(field)


## The tick's stage timers and the benchmark; both pause with the world. Returns the stage timers.
func setup_perf() -> PerfProbe:
	var services: GameServices = _services
	var root: Node3D = services.scene_root
	var world: WorldFrame = services.world
	TierDirector.attach(world, services.ships)  # the low-attention tier: far ships as core rows
	CapitalFlight.attach(world)  # capital ships fly here, and its `capital` console is in every flight scene
	CapitalBeams.attach(world)  # their beams fire here, and its `beam` console is in every flight scene
	CapitalGuns.attach(world)  # their guns and launchers fire here, and its `gun` console is in every flight scene
	CapitalBrains.attach(world).calls.by_default = not _is_mission  # their brains think here, and its `capbrain` console is in every flight scene
	JumpCollapser.attach(world)  # the Shadows' shot into a jump point, and its `collapser` console is in every flight scene
	MassDrivers.attach(world).seed_value = services.scenario_seed  # rocks thrown at planets, and its `driver` console is in every flight scene
	_cast.spawn_capitals()
	_cast.spawn_platforms()
	services.fleets = FleetSpawner.attach(services)  # its `fleet` console is in every flight scene
	for entry: Dictionary in _cast.fleets:
		services.fleets.add(entry)
	services.fleets.set_off()
	var perf_probe := PerfProbe.new()
	perf_probe.name = "PerfProbe"
	perf_probe.process_mode = Node.PROCESS_MODE_PAUSABLE
	perf_probe.world = world
	perf_probe.hits = services.hits
	perf_probe.rams = _rams
	perf_probe.ships_in_play = func() -> int: return services.ships.in_use_count() + (1 if services.player_alive else 0)
	root.add_child(perf_probe)
	var bench := BenchRunner.new()
	services.bench = bench
	bench.name = "BenchRunner"
	bench.process_mode = Node.PROCESS_MODE_PAUSABLE
	bench.services = services
	bench.probe = perf_probe
	perf_probe.counts = bench.counts
	root.add_child(bench)
	# The look sheets' scene.
	var look_scene := LookScene.new()
	look_scene.name = "LookScene"
	look_scene.services = services
	root.add_child(look_scene)
	# The render comparison's station scene, closed until `station_scene near|far`.
	var station_scene := StationScene.new()
	station_scene.name = "StationScene"
	station_scene.process_mode = Node.PROCESS_MODE_PAUSABLE
	station_scene.services = services
	root.add_child(station_scene)
	return perf_probe
