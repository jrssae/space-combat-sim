class_name StandinsCase
extends GutTest
## The shared world of the battle stand-ins' tests: a world frame with a projectiles node and the stand-in director,
## drones and capitals to put in it, and one stand-in tick at a time on a clock the tests share.

const DRONE_SCENE: String = "res://tests/fixtures/target_drone.tscn"
const DT: float = 1.0 / 60.0

var world: WorldFrame
var projectiles: Node3D
var standins: StandinDirector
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
	standins = StandinDirector.new()
	standins.name = "Standins"
	standins.world = world
	standins.projectiles = projectiles
	world.add_child(standins)
	standins.set_physics_process(false)  # stepped by hand
	sim = SimCore.for_tree(get_tree())  # the world's own core (M4-T42): the weapons step on its rows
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


func _capital(at: Vector3, faction: StringName = Factions.EARTH_ALLIANCE, cls: StringName = &"cruiser") -> CapitalStandin:
	return standins.add_capital(cls, faction, "TEST %s" % cls, world.to_universe(at), Basis.IDENTITY, Vector3.ZERO)


func _bolts(faction: StringName = &"") -> Array[Projectile]:
	var out: Array[Projectile] = []
	for node: Node in projectiles.get_children():
		var bolt := node as Projectile
		if bolt != null and not bolt.is_spent() and (faction == &"" or bolt.faction == faction):
			out.append(bolt)
	return out


# One stand-in tick at `now_s` with a fresh scan; returns how many bolts the turrets fired.
func _step() -> int:
	var before: int = _bolts().size()
	sim.sync_now()  # the rows as the bodies stand now: the test moves them by hand between steps
	MineField.step_all(now_s, DT)  # the core's own step does it in play (`SimCore.step_now`, M10-T15)
	standins.step(DT, now_s)
	standins.pull_native_state()  # the turrets' nodes show the rows' state, as the tests read it
	now_s += DT
	return _bolts().size() - before


func _hostile_bolt(at: Vector3, faction: StringName = Factions.RAIDERS) -> Projectile:
	var bolt := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	projectiles.add_child(bolt)
	bolt.configure(WeaponSpec.new())
	bolt.faction = faction
	bolt.launch(at, Vector3(0.0, 0.0, 500.0), now_s)
	bolt.set_physics_process(false)
	return bolt
