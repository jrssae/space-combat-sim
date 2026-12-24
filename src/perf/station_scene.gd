class_name StationScene
extends Node
## The render comparison's second scene (M4-T27, Q24): Babylon 5's two hull pieces, drawn only (no body, no grid; the game's
## own is `Station`), the drum turning by the frame's time, 10 capital ships of the bench's fleets holding station around it,
## 80 fighters in a fight beside it (40 Earth Alliance Starfuries, 40 raiders, invulnerable like the bench's) and a planet 40 km off,
## drawn only: a 12 km body pulls nothing (D66, M6-T07). Bench-only: nothing in a scenario builds it.
##
## The player's ship is moved to a viewpoint near the station or 11 km off it, nose on the station, at rest.
##
## Console: `station_scene <near|far|off>` (M7-T06 gave `station` to the station in the game).

const FIGHTERS_PER_SIDE: int = 40
const FIGHT_BALL_M: float = 500.0
## The capitals: class (`BattleMix.FLEETS` names each side's hull), side, offset from the station's centre (m), all at rest.
const CAPITALS: Array[Dictionary] = [
	{"cls": &"carrier", "side": 0, "at": Vector3(-2600.0, 700.0, 1800.0)},
	{"cls": &"carrier", "side": 1, "at": Vector3(3200.0, -900.0, -2600.0)},
	{"cls": &"destroyer", "side": 0, "at": Vector3(-1900.0, -600.0, -1200.0)},
	{"cls": &"destroyer", "side": 0, "at": Vector3(2100.0, 1300.0, 2600.0)},
	{"cls": &"destroyer", "side": 1, "at": Vector3(3400.0, 500.0, 400.0)},
	{"cls": &"cruiser", "side": 0, "at": Vector3(-1500.0, 1400.0, 300.0)},
	{"cls": &"cruiser", "side": 0, "at": Vector3(1700.0, -1300.0, 1200.0)},
	{"cls": &"cruiser", "side": 0, "at": Vector3(-2400.0, -1500.0, 3200.0)},
	{"cls": &"cruiser", "side": 1, "at": Vector3(2600.0, 1800.0, -800.0)},
	{"cls": &"cruiser", "side": 1, "at": Vector3(1500.0, -400.0, -3600.0)},
]
const FIGHT_CENTRE: Vector3 = Vector3(800.0, 150.0, -300.0)
const VIEWS: Dictionary = {
	&"near": {"at": Vector3(1300.0, 250.0, 600.0), "look": Vector3(0.0, 0.0, -1200.0)},
	&"far": {"at": Vector3(9000.0, 3000.0, 6000.0), "look": Vector3(0.0, 0.0, 0.0)},
}
const PLANET_OFFSET: Vector3 = Vector3(-26000.0, -16000.0, -24000.0)
const PLANET_RADIUS_M: float = 12000.0
const SIDES: Array[Dictionary] = [
	{"type": ShipPool.ALLY_TYPE, "profile": "ally_starfury", "faction": Factions.EARTH_ALLIANCE},
	{"type": ShipPool.DEFAULT_TYPE, "profile": "raider", "faction": Factions.RAIDERS},
]

var services: GameServices = null
var station: Node3D = null
var planet: MeshInstance3D = null
var fighters: Array[Combatant] = []
var capitals: Array[CapitalShip] = []
## The station's centre, universe frame (null while the scene is closed).
var centre: UniversePos = null

var _drum: Node3D = null
var _drum_rad_s: float = 0.0


func _ready() -> void:
	DebugConsole.registry.register_command(ConsoleCommand.new(&"station_scene",
			"Open the render comparison's station scene and put the player near it or far from it, or close it",
			[ConsoleArg.enum_required(&"view", [&"near", &"far", &"off"])]), _cmd_station, self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _process(delta: float) -> void:
	if _drum != null:
		_drum.rotate_object_local(Vector3.BACK, _drum_rad_s * delta)


func is_open() -> bool:
	return centre != null


## Builds the scene around a point 3 km ahead of the player (once), then moves the player to `view`. False when the station asset
## is missing.
func open(view: StringName) -> bool:
	if not is_open() and not _build():
		return false
	place_player(view)
	return true


## Takes everything down again and gives the fighters back to the pool.
func close() -> void:
	for c: Combatant in fighters:
		if is_instance_valid(c) and c.ship.is_inside_tree():
			services.ships.release(c)
	fighters.clear()
	var nodes: Array[Node3D] = [station, planet]
	nodes.append_array(capitals)
	for node: Node3D in nodes:
		if node != null and is_instance_valid(node):
			node.get_parent().remove_child(node)
			node.queue_free()
	capitals.clear()
	_drum = null
	station = null
	planet = null
	centre = null


## Puts the player's ship at the view's place, at rest, nose on the view's target.
func place_player(view: StringName) -> void:
	if not is_open() or not services.player_alive or not VIEWS.has(view):
		return
	services.world.return_home()  # the scene's place is measured on the home rail (M7-T71)
	var spec: Dictionary = VIEWS[view]
	var at: Vector3 = services.world.universe_to_local(centre.plus_local(spec["at"]))
	var target: Vector3 = services.world.universe_to_local(centre.plus_local(spec["look"]))
	services.ship.reset_to(Transform3D(Basis.looking_at((target - at).normalized(), Vector3.UP), at))
	services.ship.linear_velocity = Vector3.ZERO
	services.ship.angular_velocity = Vector3.ZERO


func _build() -> bool:
	var anchor: UniversePos = services.world.to_universe(services.ship.global_position - services.ship.global_basis.z * 3000.0)
	station = _make_station()
	if station == null:
		return false
	centre = anchor
	services.world.spawn(station, centre, Basis.IDENTITY, services.world)
	planet = _make_planet()
	services.world.spawn(planet, centre.plus_local(PLANET_OFFSET), Basis.IDENTITY, services.world)
	_spawn_capitals()
	_spawn_fighters()
	return true


# Babylon 5's frame and drum as its asset has them; null when it was not generated.
func _make_station() -> Node3D:
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID)
	var pieces: Dictionary = manifest.get("pieces", {})
	if not pieces.has("drum") or not pieces.has("frame"):
		push_warning("StationScene: %s is not generated (run scripts/gen_assets.sh, then import)" % Station.ASSET_ID)
		return null
	var dir: String = ShipSpec.ASSET_ROOT.path_join(Station.ASSET_ID)
	var made := Node3D.new()
	made.name = "Station"
	made.add_to_group(WorldFrame.SHIFTABLE_GROUP)
	made.add_to_group(WorldFrame.ANCHORED_GROUP)
	var frame := RenderPiece.new()
	frame.build(dir, pieces["frame"])
	made.add_child(frame)
	_drum = Node3D.new()
	_drum.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # turned each frame, not each tick
	var pivot: Array = (pieces["drum"] as Dictionary).get("pivot", [0.0, 0.0, 0.0])
	_drum.position = Vector3(float(pivot[0]), float(pivot[1]), float(pivot[2]))
	_drum_rad_s = float((pieces["drum"] as Dictionary).get("spin_rad_s", 0.0))
	made.add_child(_drum)
	var drum := RenderPiece.new()
	drum.build(dir, pieces["drum"])
	_drum.add_child(drum)
	return made


func _spawn_capitals() -> void:
	var rest: Vector3 = services.world.rest_velocity()
	for row: Dictionary in CAPITALS:
		var side: int = row["side"]
		var type: StringName = BattleMix.FLEETS[side][String(row["cls"])]
		var cap: CapitalShip = CapitalShip.create(type, SIDES[side]["faction"], "STATION CAPITAL %d" % (capitals.size() + 1), rest)
		if cap == null:
			push_error("StationScene: %s could not be built" % type)
			continue
		BenchShips.empty_hangar(cap)
		cap.damageable.invulnerable = true
		services.world.spawn(cap, centre.plus_local(row["at"]), Basis.IDENTITY)
		cap.set_course(Vector3.ZERO, rest)
		capitals.append(cap)


func _spawn_fighters() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 27
	for side: int in SIDES.size():
		var row: Dictionary = SIDES[side]
		services.ensure_pool(row["type"], FIGHTERS_PER_SIDE + services.ships.alive(row["type"]).size())
		var side_centre: Vector3 = FIGHT_CENTRE + Vector3(0.0, 0.0, -350.0 if side == 0 else 350.0)
		for i: int in FIGHTERS_PER_SIDE:
			var offset: Vector3 = side_centre + Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * FIGHT_BALL_M
			var at: UniversePos = centre.plus_local(offset)
			var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": row["profile"]}, at, 2700 + side * 100 + i)
			if not bool(made["ok"]):
				continue
			var facing: Vector3 = (FIGHT_CENTRE - offset).normalized()
			var prefix: String = ShipPool.ALLY_NAME_PREFIX if row["type"] == ShipPool.ALLY_TYPE else ShipPool.NAME_PREFIX
			var first: int = ShipPool.ALLY_FIRST_NUMBER if row["type"] == ShipPool.ALLY_TYPE else 1
			var placed: Combatant = services.ships.acquire(services.ships.next_name(prefix, first), at, Basis.looking_at(facing, Vector3.UP),
					Vector3.ZERO, made["brain"] as PilotBrain, row["type"])
			if placed == null:
				continue
			placed.damageable.invulnerable = true
			if placed.faction != StringName(row["faction"]):
				BenchRunner.set_faction(placed, row["faction"])
			fighters.append(placed)


func _make_planet() -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radius = PLANET_RADIUS_M
	sphere.height = 2.0 * PLANET_RADIUS_M
	sphere.radial_segments = 128
	sphere.rings = 64
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.62, 0.36, 0.22)
	material.roughness = 1.0
	sphere.material = material
	var node := MeshInstance3D.new()
	node.name = "Planet"
	node.mesh = sphere
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_to_group(WorldFrame.SHIFTABLE_GROUP)
	node.add_to_group(WorldFrame.ANCHORED_GROUP)
	return node


func _cmd_station(args: Dictionary) -> ConsoleResult:
	var view: StringName = StringName(args[&"view"])
	if view == &"off":
		close()
		return ConsoleResult.line("station scene closed")
	if not open(view):
		return ConsoleResult.failure("the babylon5_station_ref asset is not generated (run scripts/gen_assets.sh, then import)")
	return ConsoleResult.line("station scene: %s view, %d fighters, %d capitals" % [view, fighters.size(), capitals.size()])
