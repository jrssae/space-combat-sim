class_name Station
extends Node3D
## Babylon 5 in the game (M7-T06, D74, AC5): the generated `babylon5_station_ref` (from a reference model) as a body ships fly around and
## into, placed where the system data puts the station (M6) and riding the free-falling frame with its anchor (D65), so it
## stays where it is across rebases and drifts. `FarPropHost` places and
## dresses it for the far field.
##
## - **The frame** is a kinematic body (`AnimatableBody3D`) that never moves in the station's frame; **the drum** is a second
##   one turned in `_physics_process` from the system's clock (`StationSpin`), so Jolt gives its skin the drum's speed. The
##   drum's body is a node of the World beside the station, shiftable and tied to the anchor in its own right (a group member
##   may not sit inside another), so a rebase or the frame's drift moves it once, and its motion against the anchor is only
##   its turn: a velocity rebase changes nothing of it in universe terms. A rebase teleports both bodies in Jolt
##   (`_teleport_bodies`): moved as kinematic bodies they would sweep the shift in one step, about 240 km/s at a 4 km
##   rebase, and ram whatever touched them. Both
##   are built from the manifest's `collision.pieces` (`CollisionBodies`) on the rock layer: ships collide with them, rocks
##   and bolts do not (bolts have no body; the hit sweep lands them).
## - **Hit volumes** go to the native core as the big hulls' surfaces (`StationSurfaces`), with the convex hulls they
##   are fitted to, so the hit sweep lands bolts on the shape Jolt collides with, avoidance and the fire lane go round its skin and a ship that scrapes the turning drum takes
##   a ram at the skin's speed (Q9). Each piece also carries a `Damageable` (the frame's on this node, beside the `Targetable`),
##   the two sharing one hull, whose hits go by what they strike (`StationHits`, `StationDamage`, M10-T65, Q72): a grid mount or the command or
##   reactor section in full and the hull half, anything else off its damage section (`StationSections`, Q5) and the hull.
## - **Always destructible** (Q72): the reactor at 0 or the hull at 0 destroys it (its death blast, `DestructionDirector`; a mission
##   that needs it fails), the command section at 0 or the hull below a tenth leaves a hulk. With no power its lights go out
##   (`StationLights`, the bays' and grid's lamps, the hull's glow) and its grid, launches and docking stop (`has_power`). The
##   wreck stays where it is (no break-up yet).
## - **Visuals** are the pieces' `RenderPiece`s, with the drum's on a pivot turned each frame to the body's angle.
## - Lights: the bays' red lamps (two down the main docking bay's mouth, two in the cargo bay) take `LightPicker` slots
##   (`BayLights`, M7-T25, M7-T32); M7-T18 lights the rest of the station.
## - **The defense grid** (M7-T07) is a `StationGrid` child: its mounts (`data/station/grid_mounts.json`) hang from the visuals
##   and bind to the frame and drum bodies in the core. A bolt of the station's own side stops on its hull without harm (maintainer).
##
## Console: provider and command `station` (`StationConsole`).

## A damage section took a hit: its index, name and health left.
signal section_damaged(index: int, section_name: String, health: float)
## A damage section reached zero (once per loss): a mission can fail on it (Q5).
signal section_lost(index: int, section_name: String)
## It became a hulk (M10-T65): no power from now on.
signal disabled
## It was destroyed (M10-T65): the section that blew, or "" when the hull ran out. The destruction director draws its blast.
signal station_destroyed(section: String)
## A lost section repaired above zero, or a damaged one made whole, by the maintenance bots (M7-T35).
signal section_repaired(index: int, section_name: String, health: float)

## The generated asset Babylon 5 is built from: the reference model, 20 547 m long.
const ASSET_ID: String = "babylon5_station_ref"
const DISPLAY_NAME: String = "BABYLON 5"
## The id fighters name as their home dock (`Combatant.home`, M8-T06): the scenario's `home: "babylon5"`.
const HOME_ID: StringName = &"babylon5"
## Every station in the tree, for a ship that keeps clear of a hostile one's guns (M8-T08: a raider carrier).
const GROUP: StringName = &"stations"
## The station's beacon is heard 1 000 km out, as a nav buoy's and the gate's (M3-T17, D69).
const BROADCAST_RANGE_M: float = 1.0e6
## Before the core's sync (-11), so the rows and Jolt see the drum at this tick's angle; after the frame's sample (-100).
const SPIN_PRIORITY: int = -50
## The bodies' collision kind (`CollisionLayers`): ships hit it, rocks do not, as the jumpgate.
const COLLISION_KIND: StringName = &"rock"
## The id its damage rules go by (`data/capitals/capitals.json` `station_damage`).
const DAMAGE_ID: String = "babylon5"
const PROVIDER: StringName = &"station"
const ACTIONS: Array[StringName] = [&"info", &"section", &"spin", &"goto", &"heal"]
## The bays as navigation targets (M7-T27): what the pilot reads, and what a hold of X will do there once missions fill it in.
const DOCKING_BAY_NAME: String = "BABYLON 5 DOCKING BAY"
const CARGO_BAY_NAME: String = "BABYLON 5 CARGO BAY"
## How close to a bay's mouth the hold is offered, m: the gate's 2 km request range, so every interaction reads alike.
const BAY_REACH_M: float = 2000.0

## The generated asset it was built from, kept for its life.
var asset_id: String = ASSET_ID
var hardpoints: StationHardpoints = null
## The file its grid's mounts come from (`StationHardpoints.use_grid_layout`); set before `build` to try another layout.
var grid_layout_path: String = StationHardpoints.GRID_LAYOUT_PATH
var sections: StationSections = null
## Its damage by what is hit (M10-T65): the sections', the grid mounts' and the hull's points, and whether it has power.
var damage: StationDamage = null
## The one hull both pieces' `Damageable`s share.
var hull: HullHealth = null
var spin: StationSpin = StationSpin.new()
## False holds the drum still (`station spin off`, captures).
var spinning: bool = true
var frame_body: AnimatableBody3D = null
var drum_body: AnimatableBody3D = null
var frame_hull: Damageable = null
var drum_hull: Damageable = null
var targetable: Targetable = null
## The main docking bay's and the cargo bay's navigation targets (M7-T27), at the bay mouths; placeholders until missions fill
## their interactions (docking, loading, unloading).
var docking_bay: NavPoint = null
## Whose home this station is: its docking bay takes only the fighters that name it (M8-T06).
var home_id: StringName = HOME_ID
var cargo_bay: NavPoint = null
## The defense grid (M7-T07).
var grid: StationGrid = null
## The main docking bay's inner doors, and its red lamps (M7-T25).
var airlock: StationAirlock = null
## The cargo bay's doors (the reference model's), null where the bay has none.
var cargo_doors: StationCargoDoors = null
var bay_lights: BayLights = null
var grid_lights: StationGridLights = null
## The exterior lights (M7-T18): beacons, navigation lights, bay lamps and the floods on the hull.
var station_lights: StationLights = null
## The maintenance bots (M7-T11, Q11): ambient drones on loops round the hull, in the frame's and the drum's visuals.
var bots: BotFleet = null
## The cargo pods (M7-T34): every freighter's cargo carried between it and the cargo bay, on the frame.
var cargo_pods: CargoPodFleet = null
## The pieces' visuals; the drum's turns on `drum_pivot`.
var frame_piece: RenderPiece = null
var drum_piece: RenderPiece = null
var drum_pivot: Node3D = null
## Where the drum's axis meets the station's frame (the manifest's `pivot`).
var drum_origin: Vector3 = Vector3.ZERO
var length_m: float = 0.0
## Half its hull's box along each axis of its frame (the manifest's bounds), metres.
var half_extent := Vector3.ZERO
## How close to the cargo bay's mouth its hold is offered, metres: the bays' reach around the hold point, where freighters lie
## while the pods work them.
var cargo_reach_m: float = BAY_REACH_M
## Its damage sections as boxes in its frame (`{zone, aabb}`): the HUD's damage wireframe colours by them.
var section_boxes: Array[Dictionary] = []
## The drum's turn as last set, radians.
var drum_angle: float = 0.0
## The scene that knows the player (FarPropHost sets it), for `station goto`; null in a bare test.
var services: GameServices = null
## Shapes and hit volumes per piece, for the console and tests.
var frame_shapes: int = 0
var drum_shapes: int = 0

## The hit volumes in the native core, where hits land, and the console's tour goto.
var surfaces := StationSurfaces.new()
var hits := StationHits.new()
var tour := StationTourGoto.new()

var _held_angle: float = 0.0
var _phase: float = 0.0  # added to the clock's angle, so a drum started again goes on from where it was held
var _world: WorldFrame = null  # whose rebases teleport the bodies
var _glow: CapitalHulkLights = null  # the hull's own glow on materials of its own, dark while it has no power


func _init() -> void:
	add_to_group(WorldFrame.SHIFTABLE_GROUP)
	add_to_group(WorldFrame.ANCHORED_GROUP)
	add_to_group(GROUP)
	process_physics_priority = SPIN_PRIORITY


## Builds the bodies, hulls, marker and visuals from the generated asset `p_asset_id` (empty: `ASSET_ID`); false (nothing
## built) when it is missing or broken.
func build(p_asset_id: String = "") -> bool:
	asset_id = p_asset_id if not p_asset_id.is_empty() else ASSET_ID
	var manifest: Dictionary = MeshAssets.read_manifest(asset_id)
	var pieces: Dictionary = manifest.get("pieces", {})
	var collision: CollisionPieces = CollisionPieces.from_manifest(manifest)
	hardpoints = StationHardpoints.from_manifest(manifest)
	if not pieces.has("drum") or not pieces.has("frame") or not collision.valid or not hardpoints.valid:
		push_warning("Station: %s is not generated or is broken (%s %s); run scripts/gen_assets.sh, then import" % [asset_id,
				collision.error, hardpoints.error])
		return false
	var layout_error: String = hardpoints.use_grid_layout(asset_id, grid_layout_path)
	if not layout_error.is_empty():
		push_warning("Station: the grid's mounts did not read (%s); the station has none" % layout_error)
	length_m = float(manifest.get("length_m", 0.0))
	var low: Array = manifest.get("aabb_min", [0.0, 0.0, 0.0])
	var high: Array = manifest.get("aabb_max", [0.0, 0.0, 0.0])
	for i: int in 3:
		half_extent[i] = maxf(absf(float(low[i])), absf(float(high[i])))
	var drum_entry: Dictionary = pieces["drum"]
	var pivot: Array = drum_entry.get("pivot", [0.0, 0.0, 0.0])
	drum_origin = Vector3(float(pivot[0]), float(pivot[1]), float(pivot[2]))
	spin = StationSpin.new(float(drum_entry.get("spin_rad_s", hardpoints.spin_rad_s)))
	sections = StationSections.from_hardpoints(hardpoints)
	sections.lost.connect(_on_section_lost)
	_build_visuals(pieces)
	_build_bodies(collision)
	_build_hulls(collision)
	_build_nav_points()
	grid = StationGrid.new()
	grid.build(self)
	add_child(grid)
	_build_damage()
	airlock = StationAirlock.make(self)
	if airlock != null:
		add_child(airlock)
	cargo_doors = StationCargoDoors.make(self)
	if cargo_doors != null:
		add_child(cargo_doors)
	bay_lights = BayLights.make(self)
	if bay_lights != null:
		add_child(bay_lights)
	grid_lights = StationGridLights.make(self)
	if grid_lights != null:
		add_child(grid_lights)
	station_lights = StationLights.make(self)
	if station_lights != null:
		add_child(station_lights)
	if airlock != null and airlock.leaves != null:
		airlock.leaves.dress()  # the doors take their section's hull material, with the floods the lights just gave it
	if cargo_doors != null and cargo_doors.leaves != null:
		cargo_doors.leaves.dress()
	bots = BotFleet.new()
	if bots.build(self):
		add_child(bots)
	else:
		bots.free()
		bots = null
	cargo_pods = CargoPodFleet.new()
	cargo_pods.build(self)
	add_child(cargo_pods)
	return true


## The visuals `FarProp` shrinks and fades into its dot (`FarPropHost.dress_station`).
func far_visuals() -> Array[Node3D]:
	return [frame_piece, drum_pivot] as Array[Node3D]


func _ready() -> void:
	add_to_group(TargetCategories.LAUNCH_BASES)  # the fighters it launches name it home; the target menu pins it in ALLIES
	surfaces.register(get_tree(), get_instance_id(), drum_body, spin.rate_rad_s if spinning else 0.0, damage.bridge_box() if damage != null else null)
	var destruction: DestructionDirector = DestructionDirector.current()
	if destruction != null:
		destruction.watch_station(self)  # its death blast, and a mission that needs it fails (M10-T65)
	StationConsole.register(self)
	_world = WorldFrame.of(self)
	if _world != null and not _world.rebased.is_connected(_teleport_bodies):
		_world.rebased.connect(_teleport_bodies)
	# The drum's body joins the World beside the station: at once when the spawner calls `place_drum_body`, else once the
	# World is free to take a child.
	place_drum_body.call_deferred()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if _world != null and is_instance_valid(_world) and _world.rebased.is_connected(_teleport_bodies):
		_world.rebased.disconnect(_teleport_bodies)
	_world = null
	surfaces.clear(get_instance_id(), drum_body)
	if drum_body != null and is_instance_valid(drum_body) and drum_body.is_inside_tree():
		drum_body.queue_free()


func _notification(what: int) -> void:
	# A station freed before it was ever placed takes its drum's body with it.
	if what == NOTIFICATION_PREDELETE and drum_body != null and is_instance_valid(drum_body) and not drum_body.is_inside_tree():
		drum_body.free()


## Puts the drum's body in the World beside the station (call after spawning it; `_ready` does it a frame late otherwise).
func place_drum_body() -> void:
	var parent: Node = get_parent()
	if not is_inside_tree() or parent == null or drum_body == null or drum_body.is_inside_tree():
		return
	# Placed before it joins, so Jolt first sees it where it belongs, never across whatever lies at its local pivot.
	drum_angle = _angle_now()
	drum_body.transform = transform * Transform3D(Basis(Vector3.BACK, drum_angle), drum_origin)
	parent.add_child(drum_body, true)
	set_drum_angle(drum_angle)
	drum_body.reset_physics_interpolation()


func _physics_process(_delta: float) -> void:
	set_drum_angle(_angle_now())


func _process(_delta: float) -> void:
	if drum_pivot == null:
		return
	drum_pivot.transform = Transform3D(Basis(Vector3.BACK, visual_angle(Engine.get_physics_interpolation_fraction())), drum_origin)


## The drum's angle as drawn `fraction` of the way through the frame's tick: between the body's last two angles, as the
## interpolated ships beside it and riding it are drawn (M7-T08: a launching fighter rides the drum).
func visual_angle(fraction: float) -> float:
	if not spinning:
		return drum_angle
	return fposmod(drum_angle + spin.rate_rad_s * (fraction - 1.0) * SimClock.tick_s(), TAU)


## Turns the drum's body (and its picture) to `angle` radians about +Z.
func set_drum_angle(angle: float) -> void:
	drum_angle = angle
	if drum_body != null and drum_body.is_inside_tree() and is_inside_tree():
		drum_body.global_transform = global_transform * Transform3D(Basis(Vector3.BACK, angle), drum_origin)
	if drum_pivot != null:
		drum_pivot.transform = Transform3D(Basis(Vector3.BACK, angle), drum_origin)


## After a rebase moved the nodes by `-offset`: each body is put in Jolt where its last step left it, moved by the shift, as
## a teleport (static for the moment it is placed), then given the pose its node now asks for as its kinematic target. So
## the shift adds no velocity: the drum's skin keeps its spin and the frame stays at rest against the anchor.
func _teleport_bodies(offset: Vector3) -> void:
	for body: AnimatableBody3D in [frame_body, drum_body]:
		if body == null or not body.is_inside_tree():
			continue
		var rid: RID = body.get_rid()
		var was: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
		PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(was.basis, was.origin - offset))
		PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_KINEMATIC)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, body.global_transform)


## Starts or stops the drum (`station spin`); stopped, its skin is still to a ship that touches it.
func set_spinning(on: bool) -> void:
	if on == spinning:
		return
	_held_angle = drum_angle
	if on:
		_phase = drum_angle - spin.angle_at(_system_time())
	spinning = on
	if drum_body != null:
		surfaces.set_drum_rate(drum_body.get_instance_id(), spin.rate_rad_s if on else 0.0)


## How fast the turn of a station's drum carries its skin at `at` (World), zero for any other `body`.
static func drum_turn_at(body: Node3D, at: Vector3) -> Vector3:
	var marker := body.get_meta(Targetable.SPEAKS_FOR) as Node if body != null and body.has_meta(Targetable.SPEAKS_FOR) else null
	var station := marker.get_parent() as Station if marker != null else null
	if station == null or station.drum_body != body or not station.spinning:
		return Vector3.ZERO
	return (body.global_basis.z * station.spin.rate_rad_s).cross(at - body.global_position)


## Where the pieces of `surfaces.radar_hull` are now, World frame.
func radar_places() -> Array[Transform3D]:
	return [global_transform, drum_body.global_transform]


## The point of its hull nearest to `from` (both World): where the player's instruments count the distance to it from.
func nearest_hull(from: Vector3) -> Vector3:
	return surfaces.radar_hull.nearest(radar_places(), from) if surfaces != null and surfaces.radar_hull != null else global_position


## A point given in `body`'s frame (`drum` or `frame`, as the hardpoints name them), in the World now.
func to_world(point: Vector3, body: String) -> Vector3:
	return global_transform * StationHardpoints.to_station(point, body, drum_origin, drum_angle)


## How far from its middle a line along the world direction `direction` leaves its hull's box, metres: where something sent
## "this far off the station" starts counting.
func clear_reach(direction: Vector3) -> float:
	var local: Vector3 = global_basis.inverse() * direction.normalized()
	var reach: float = INF
	for i: int in 3:
		if absf(local[i]) > 1e-6:
			reach = minf(reach, half_extent[i] / absf(local[i]))
	return reach if reach != INF else 0.0


## The station's centre in the universe frame.
func universe_position() -> UniversePos:
	var world: WorldFrame = WorldFrame.of(self)
	return world.to_universe(global_position) if world != null else UniversePos.new()


## A hit of `amount` on damage section `index` itself (the console's, no mount struck), by the rules a shot's takes (Q72): the
## command or reactor section in full and the hull half, any other off the section and the hull. True when it lost the section.
func damage_section(index: int, amount: float) -> bool:
	return hits.damage_section(index, amount)


## Whether it has power: neither a hulk nor destroyed (Q72). Without it nothing fires, launches or docks, and its lights are out.
func has_power() -> bool:
	return damage == null or damage.has_power()


func is_destroyed() -> bool:
	return damage != null and damage.is_destroyed


## Adds `amount` to damage section `index` (a maintenance bot's work, M7-T35); a lost section comes back above zero and can be
## lost again.
func repair_section(index: int, amount: float) -> void:
	hits.repair_section(index, amount)


## Every section, the hull and its power whole again (the console's heal).
func heal() -> void:
	if damage != null:
		damage.restore()
	elif sections != null:
		sections.restore()
	if frame_hull != null:
		frame_hull.restore()
		frame_hull.zones.set_capacities(sections.max_health)
	_set_power(true)


func _angle_now() -> float:
	return fposmod(spin.angle_at(_system_time()) + _phase, TAU) if spinning else _held_angle


# The system's clock (M6-T09: the scenario's epoch plus sim time), or sim time alone outside a world.
func _system_time() -> float:
	var world: WorldFrame = WorldFrame.of(self) if is_inside_tree() else null
	return world.system_time() if world != null else SimClock.now()


func _build_visuals(pieces: Dictionary) -> void:
	var dir: String = ShipSpec.ASSET_ROOT.path_join(asset_id)
	frame_piece = RenderPiece.new()
	frame_piece.name = "Frame"
	frame_piece.build(dir, pieces["frame"])
	add_child(frame_piece)
	drum_pivot = Node3D.new()
	drum_pivot.name = "DrumPivot"
	drum_pivot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # turned each frame, not each tick
	drum_pivot.position = drum_origin
	add_child(drum_pivot)
	drum_piece = RenderPiece.new()
	drum_piece.name = "Drum"
	drum_piece.build(dir, pieces["drum"])
	drum_pivot.add_child(drum_piece)


func _build_bodies(collision: CollisionPieces) -> void:
	var frame_entry: Dictionary = collision.piece("frame")
	var drum_entry: Dictionary = collision.piece("drum")
	frame_body = CollisionBodies.build(frame_entry, true) as AnimatableBody3D
	frame_body.name = "FrameBody"
	drum_body = CollisionBodies.build(drum_entry, true) as AnimatableBody3D
	drum_body.name = "DrumBody"
	drum_body.position = drum_origin
	drum_body.add_to_group(WorldFrame.SHIFTABLE_GROUP)
	drum_body.add_to_group(WorldFrame.ANCHORED_GROUP)
	for body: AnimatableBody3D in [frame_body, drum_body]:
		# The script places them each tick: what it sets is where Jolt moves them, with the speed that takes.
		body.sync_to_physics = false
		body.collision_layer = CollisionLayers.layer_of(COLLISION_KIND)
		body.collision_mask = CollisionLayers.mask_of(COLLISION_KIND)
	add_child(frame_body)
	frame_shapes = (frame_entry["shapes"] as Array).size()
	drum_shapes = (drum_entry["shapes"] as Array).size()


func _build_hulls(collision: CollisionPieces) -> void:
	var frame_volumes: Array[HitShape] = collision.piece("frame")["hit_volumes"]
	var drum_volumes: Array[HitShape] = collision.piece("drum")["hit_volumes"]
	frame_hull = StationSurfaces.hull(frame_volumes, &"station")
	frame_hull.name = "Hull"
	add_child(frame_hull)
	drum_hull = StationSurfaces.hull(drum_volumes, &"")
	drum_hull.name = "Hull"
	drum_body.add_child(drum_hull)
	frame_hull.zones.set_capacities(sections.max_health)
	frame_hull.hit_router = hits.route.bind(StationHardpoints.FRAME)
	drum_hull.hit_router = hits.route.bind(StationHardpoints.DRUM)
	surfaces.fill(collision, frame_volumes, drum_volumes)
	targetable = Targetable.new()
	targetable.name = "Targetable"
	targetable.display_name = DISPLAY_NAME
	targetable.faction = Factions.EARTH_ALLIANCE
	targetable.kind = Targetable.Kind.PROP
	targetable.station = true
	targetable.broadcast_range_m = BROADCAST_RANGE_M
	add_child(targetable)
	drum_body.set_meta(Targetable.SPEAKS_FOR, targetable)  # the drum's guns fire for the station (M7-T10)
	section_boxes = StationSurfaces.section_boxes(sections, drum_origin)


# The bays' navigation targets, at their mouths: the docking bay's on the drum's axis, so the drum's turn never moves it.
func _build_nav_points() -> void:
	var dock: Dictionary = hardpoints.main_docking_bay
	var cargo: Dictionary = hardpoints.cargo_bay
	docking_bay = NavPoint.make(DOCKING_BAY_NAME, TargetInteraction.new(&"dock", "DOCK", Callable(), Callable(), BAY_REACH_M),
			BROADCAST_RANGE_M)
	docking_bay.position = (dock.get("main_docking_bay_mouth", Vector3.ZERO) as Vector3) + drum_origin
	docking_bay.class_text = "Docking bay"
	docking_bay.wire = DockWires.key(asset_id, "main_docking_bay")
	docking_bay.home_id = home_id
	add_child(docking_bay)
	# The cargo bay's mouth: its entry brought forward to the front of its clear room (the entry lies deep inside, at the back).
	var entry: Vector3 = cargo.get("cargo_bay_entry", Vector3.ZERO)
	var inward: Vector3 = (cargo.get("cargo_bay_hold_forward", Vector3.BACK) as Vector3).normalized()
	if cargo.has("cargo_bay_clear_min"):
		entry -= inward * maxf((entry - (cargo["cargo_bay_clear_min"] as Vector3)).dot(inward), 0.0)
	cargo_reach_m = BAY_REACH_M + entry.distance_to(cargo.get("cargo_bay_hold", entry) as Vector3)
	cargo_bay = NavPoint.make(CARGO_BAY_NAME, TargetInteraction.new(&"cargo", "CARGO", Callable(), Callable(), cargo_reach_m),
			BROADCAST_RANGE_M)
	cargo_bay.position = entry
	cargo_bay.class_text = "Cargo bay"
	cargo_bay.wire = DockWires.key(asset_id, "cargo_bay")
	add_child(cargo_bay)


# Its damage by what is hit (M10-T65): the sections and the grid's mounts under one hull, which both pieces share.
func _build_damage() -> void:
	var rules: Dictionary = CapitalData.station_rules(DAMAGE_ID)
	damage = StationDamage.make(sections, grid.health if grid != null else null, rules.get("section_kinds", {}) as Dictionary,
			rules.get("section_toughness", {}) as Dictionary)
	if grid != null:
		damage.mount_out = grid.knock_out
	damage.disabled.connect(_on_disabled)
	damage.destroyed.connect(_on_destroyed)
	hull = HullHealth.new(damage.hull_max)
	hits.setup(sections, damage, hull, frame_hull, self, drum_body, section_damaged, section_repaired)
	if frame_hull != null:
		frame_hull.hull = hull
		frame_hull.set_landing(Damageable.LANDING_STATION, damage.ledger, sections.body_code(StationHardpoints.FRAME))
		if not frame_hull.hits_landed.is_connected(hits.landed):
			frame_hull.hits_landed.connect(hits.landed)
	if drum_hull != null:
		drum_hull.hull = hull
		drum_hull.set_landing(Damageable.LANDING_STATION, damage.ledger, sections.body_code(StationHardpoints.DRUM))
		if not drum_hull.hits_landed.is_connected(hits.landed):
			drum_hull.hits_landed.connect(hits.landed)


## Its death blast and where it goes off (World frame), `[BlastSpec, Vector3]`: the section that blew, else its reactor, else its centre.
func death_blast() -> Array:
	var rule: Array = CapitalData.station_rules(DAMAGE_ID).get("blast", ["dreadnought", CapitalSection.REACTOR]) as Array
	var spec: BlastSpec = BlastTable.section(StringName(str(rule[0])), str(rule[1]))
	var index: int = sections.index_of(damage.blown) if damage != null and not damage.blown.is_empty() else -1
	if index < 0 and damage != null:
		index = damage.kinds.find(CapitalSection.REACTOR)
	var centre: Vector3 = global_position
	if index >= 0:
		var box: AABB = sections.sections[index]["aabb"]
		spec = spec.sized(spec.fireball_m, (box.size.x + box.size.y + box.size.z) / 6.0) if spec != null else null
		centre = to_world(box.get_center(), String(sections.sections[index]["body"]))
	return [spec, centre]


## A hit volume back in `Hardpoints.collision`'s form, for `Damageable.setup`.
static func volume_entry(v: HitShape) -> Dictionary:
	return StationSurfaces.volume_entry(v)


## Hit volumes as the core's surfaces take them (`StationSurfaces.pack_volumes`).
static func pack_volumes(volumes: Array[HitShape]) -> PackedFloat64Array:
	return StationSurfaces.pack_volumes(volumes)


## The convex hulls behind the hit volumes, as the core's surfaces take them (`StationSurfaces.pack_hulls`).
static func pack_hulls(shapes: Array[Dictionary], volumes: Array[HitShape]) -> PackedFloat64Array:
	return StationSurfaces.pack_hulls(shapes, volumes)


func _on_disabled() -> void:
	_set_power(false)
	disabled.emit()


func _on_destroyed(section: String) -> void:
	_set_power(false)
	station_destroyed.emit(section)


# Power on or off: the grid, every light (the points and floods, the bays' and the grid's lamps, the hull's own glow) and, through
# `has_power`, its launches and docking.
func _set_power(on: bool) -> void:
	if grid != null:
		grid.set_powered(on)
	if station_lights != null:
		station_lights.set_shown(on)
	if bay_lights != null:
		bay_lights.powered = on
	var lamps: Array[LightEmitter] = []
	if bay_lights != null:
		lamps.append_array(bay_lights.emitters)
	if grid_lights != null:
		lamps.append_array(grid_lights.emitters)
	for emitter: LightEmitter in lamps:
		if not on:
			emitter.set_meta(&"_powered_energy", emitter.energy)
			emitter.energy = 0.0
		elif emitter.has_meta(&"_powered_energy"):
			emitter.energy = float(emitter.get_meta(&"_powered_energy"))
	if not on and _glow == null:
		_glow = CapitalHulkLights.collect([frame_piece, drum_pivot] as Array[Node])
		_glow.apply(0.0)
	elif on and _glow != null:
		_glow.release()
		_glow = null


func _on_section_lost(index: int) -> void:
	section_lost.emit(index, String(sections.sections[index]["name"]))


## The console's `station goto`: the player at tour point `point_name`, or once a launch under way lets go.
func goto_tour_point(point_name: String) -> ConsoleResult:
	return tour.go(point_name, services, hardpoints, _place_at_tour_point)


# Rests the player at the tour point against what is near it: on the drum, the drum's own motion there.
func _place_at_tour_point(point_name: String) -> void:
	var point: Dictionary = hardpoints.tour(point_name)
	if point.is_empty() or services == null or not services.player_alive:
		return
	services.world.return_home()  # the frame back on the station's rail first (M7-T71)
	var body: String = String(point["body"])
	var at: Vector3 = to_world(point["position"], body)
	var look: Vector3 = to_world(point["look_at"], body)
	var up: Vector3 = Vector3.UP if absf((look - at).normalized().dot(Vector3.UP)) < 0.98 else Vector3.BACK
	services.ship.reset_to(Transform3D(Basis.looking_at((look - at).normalized(), up), at))
	var world: WorldFrame = WorldFrame.of(self)
	var rest: Vector3 = world.rest_velocity() if world != null else Vector3.ZERO
	if body == StationHardpoints.DRUM and spinning:
		var radius: Vector3 = Vector3.BACK.cross(StationHardpoints.to_station(point["position"], body, drum_origin, drum_angle) - drum_origin)
		rest += global_transform.basis * (radius * spin.rate_rad_s)
	services.ship.linear_velocity = rest
	services.ship.angular_velocity = Vector3.ZERO
