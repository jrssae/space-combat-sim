class_name TierWorld
extends RefCounted
## A small world for the low-attention tier's fire tests (M4-T22): its own physics space, the pool of raiders and allied
## Starfuries, the player at the origin, the core, the tier director, the hit resolver and the destruction
## director, so a fight runs the same way near the player or far out in the tier. Build it under a test node with `build`.

const SETTINGS: Array[StringName] = [&"sim_step",
		&"tier_radius_m", &"tier_hz", &"tier_brain_hz", &"ai_think_rate", &"perf_threads", &"friendly_fire"]

var space: SubViewport
var world: WorldFrame
var projectiles: Node3D
var pool: ShipPool
var player: Combatant
var sim: SimCore
var tier: TierDirector
var resolver: HitResolver
var destruction: DestructionDirector
## The capitals `cruiser` made.
var capitals: Array[CapitalShip] = []
## Hits that reached a hull (`hit_taken`, and a far capital's `hits_landed`) by target body id, and every hit seen, as `[target, shooter, damage]`.
var hits_by_target: Dictionary[int, int] = {}
var hits: Array = []


## The settings the tests change, read now so `restore_settings` can put them back.
static func save_settings() -> Dictionary:
	var out: Dictionary = {}
	for key: StringName in SETTINGS:
		out[key] = Settings.get_value(key)
	return out


static func restore_settings(saved: Dictionary) -> void:
	for key: StringName in saved:
		Settings.set_value(key, saved[key])


## The think rate on, as in play, and the tier at `radius_m` (0 = off).
static func set_tier(radius_m: float) -> void:
	Settings.set_value(&"ai_think_rate", true)
	Settings.set_value(&"tier_radius_m", radius_m)


## The world under `parent`, with `raiders` raiders and `allies` allied Starfuries in the pool.
func build(parent: Node, raiders: int, allies: int) -> void:
	space = SubViewport.new()
	space.own_world_3d = true
	space.world_3d = World3D.new()
	parent.add_child(space)
	world = WorldFrame.new()
	world.name = "World"
	space.add_child(world)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	pool = ShipPool.new()
	pool.name = "Ships"
	world.add_child(pool)
	pool.world = world
	pool.projectiles = projectiles
	player = ShipAssembly.build(load("res://assets/ships/starfury_aurora.tres") as ShipSpec, world, projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: "PLAYER",
		ShipAssembly.OPT_CONSOLE_OWNER: true,
	})
	world.spawn(player.ship, world.to_universe(Vector3.ZERO))
	player.damageable.invulnerable = true
	pool.player = player.ship
	if raiders > 0:
		pool.prepare(ShipPool.DEFAULT_TYPE, raiders)
	if allies > 0:
		pool.prepare(ShipPool.ALLY_TYPE, allies)
	FlightBatch.attach(world)
	sim = SimCore.attach(world)
	tier = TierDirector.attach(world, pool)
	resolver = HitResolver.new()
	resolver.name = "HitResolver"
	space.add_child(resolver)
	destruction = DestructionDirector.new()
	destruction.name = "Destruction"
	space.add_child(destruction)
	destruction.setup(world, pool, null, null, player)
	for c: Combatant in pool.all_ships():
		c.damageable.hit_taken.connect(_on_hull_hit.bind(c.ship.get_instance_id()))
		c.damageable.hits_landed.connect(_on_far_hits.bind(c.ship.get_instance_id()))


## Tears the world down (call before building another in the same test).
func free_world() -> void:
	if space != null and is_instance_valid(space):
		space.get_parent().remove_child(space)
		space.free()
	space = null


## A pooled fighter of `type` at `at` (World-local, m) with an AI brain of `profile` seeded `seed_value`, its temperament
## (skill, aggression) as given or the profile's.
func fighter(type: StringName, display_name: String, at: Vector3, seed_value: int, basis: Basis = Basis.IDENTITY,
		velocity: Vector3 = Vector3.ZERO, profile: String = "", temperament: Dictionary = {}) -> Combatant:
	var chosen: String = profile if profile != "" else ("ally_starfury" if type == ShipPool.ALLY_TYPE else "raider")
	var spec: Dictionary = {"type": "ai", "profile": chosen}
	spec.merge(temperament, true)  # e.g. {"skill": "regular", "aggression": "balanced"}: the same on both sides
	var brain: PilotBrain = BrainFactory.from_behaviour(spec, world.to_universe(at), seed_value)["brain"] as PilotBrain
	return pool.acquire(display_name, world.to_universe(at), basis, velocity, brain, type)


## A real cruiser (a Hyperion with nothing aboard) of `faction` at `at` (World-local, m), called `display_name`, on course at
## `velocity`; or the capital of catalogue type `type`.
func cruiser(faction: StringName, display_name: String, at: Vector3, velocity: Vector3 = Vector3.ZERO,
		type: StringName = &"ea_hyperion", facing: Basis = Basis.IDENTITY) -> CapitalShip:
	var cap: CapitalShip = place_capital(world, type, faction, display_name, at, velocity, facing)
	capitals.append(cap)
	cap.damageable.hit_taken.connect(_on_hull_hit.bind(cap.get_instance_id()))
	cap.damageable.hits_landed.connect(_on_far_hits.bind(cap.get_instance_id()))
	return cap


## Takes the capitals out of play.
func free_capitals() -> void:
	for cap: CapitalShip in capitals:
		cap.free()
	capitals.clear()


## A real capital of catalogue type `type` in `p_world` at `at` (World-local, m), turned to `facing`, nothing aboard, on course
## at `velocity`; null when its hull is not generated.
static func place_capital(p_world: WorldFrame, type: StringName, faction: StringName, display_name: String, at: Vector3,
		velocity: Vector3 = Vector3.ZERO, facing: Basis = Basis.IDENTITY) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, display_name, velocity)
	if cap == null:
		push_error("%s is not generated (scripts/gen_assets.sh)" % type)
		return null
	BenchShips.empty_hangar(cap)
	p_world.spawn(cap, p_world.to_universe(at), facing)
	cap.set_course(Vector3.ZERO, velocity)
	return cap


## Whether `cap`'s captain has given its fight up: by the rule for a lost fight, or its brain on the way out.
static func has_given_up(cap: CapitalShip) -> bool:
	var brains: CapitalBrains = CapitalBrains.of(cap.world)
	return brains.retreat.has_broken_off(cap) or StringName(brains.brain_state(cap).get("state", &"")) == &"withdraw"


## Mean hull lost by `ships` (0 whole, 1 destroyed or released).
static func mean_hull_loss(ships: Array[Combatant]) -> float:
	if ships.is_empty():
		return 0.0
	var lost: float = 0.0
	for c: Combatant in ships:
		lost += 1.0 if c.damageable.hull.destroyed else 1.0 - c.damageable.hull.fraction()
	return lost / float(ships.size())


## The hull left on a side (destroyed ships count 0).
static func hull_left(ships: Array[Combatant]) -> float:
	var left: float = 0.0
	for c: Combatant in ships:
		left += 0.0 if c.damageable.hull.destroyed else c.damageable.hull.fraction()
	return left


func _on_hull_hit(info: HitInfo, id: int) -> void:
	if info.cause == HitInfo.CAUSE_BOLT:
		hits_by_target[id] = int(hits_by_target.get(id, 0)) + 1
		hits.append([id, info.shooter_id, info.damage])


# A far capital's rolled hits land as one summary a tick instead (`FarCapitalFire`).
func _on_far_hits(summary: HitSummary, id: int) -> void:
	if summary.cause == HitInfo.CAUSE_BOLT:
		hits_by_target[id] = int(hits_by_target.get(id, 0)) + summary.hits
		hits.append([id, summary.last_shooter, summary.damage])
