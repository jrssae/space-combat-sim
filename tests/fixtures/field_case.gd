class_name FieldCase
extends GutTest
## The shared world of the rock and mine field tests: a world frame with a projectiles node and the bench's field, drones and
## shots to put in it, and one tick of the mines at a time on a clock the tests share.

const DRONE_SCENE: String = "res://tests/fixtures/target_drone.tscn"
const DT: float = 1.0 / 60.0
const MISSILE_MPS: float = 350.0

var world: WorldFrame
var projectiles: Node3D
var field: BenchField
var now_s: float = 0.0
var sim: SimCore


func before_each() -> void:
	ContactScan.invalidate()
	StaticRows.clear()
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	field = BenchField.attach(world)
	sim = SimCore.attach(world)  # the world's own core: the mines step on its rows
	now_s = SimClock.now() + 100.0  # ahead of the clock projectiles expire by, however long the suite has run


func after_each() -> void:
	StaticRows.clear()
	ContactScan.invalidate()
	Factions.reset()


func _drone(at: Vector3, faction: StringName = Factions.RAIDERS) -> TargetDrone:
	var drone := (load(DRONE_SCENE) as PackedScene).instantiate() as TargetDrone
	drone.faction = faction
	drone.set_physics_process(false)
	world.spawn(drone, world.to_universe(at))
	return drone


# One tick of the mines at `now_s`, on the rows as the bodies stand now: the test moves them by hand between steps.
func _step() -> void:
	sim.sync_now()
	MineField.step_all(now_s, DT)
	now_s += DT


func _resolver(hits: Array[HitInfo]) -> HitResolver:
	var resolver := HitResolver.new()
	add_child_autofree(resolver)
	resolver.set_physics_process(false)
	resolver.hit_resolved.connect(func(info: HitInfo) -> void: hits.append(info))
	return resolver


func _bolt(at: Vector3, faction: StringName = Factions.RAIDERS) -> Projectile:
	return _shot(at, faction, Projectile.KIND_BOLT, 500.0)


func _missile(at: Vector3, faction: StringName = Factions.RAIDERS) -> Projectile:
	return _shot(at, faction, Projectile.KIND_MISSILE, MISSILE_MPS)


func _shot(at: Vector3, faction: StringName, kind: StringName, speed_mps: float) -> Projectile:
	var shot := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	projectiles.add_child(shot)
	shot.configure(WeaponSpec.new())
	if kind != Projectile.KIND_BOLT:
		shot.set_kind(kind)
	shot.faction = faction
	shot.launch(at, Vector3(0.0, 0.0, speed_mps), now_s)
	shot.set_physics_process(false)
	return shot
