extends TestSteps
## Things tied to the World's anchor while the local frame flies on (above 2 000 m/s it does so by itself): the core's row
## of a buoy moves with the anchor, so a ship that crosses it between two ticks' places still rams it and a bolt still hits
## it, and every reader of the row takes the speed `Targetable.get_target_velocity` gives.

const DRONE_SCENE: String = "res://tests/fixtures/target_drone.tscn"
## The frame flies this much faster than the anchor: 50 m a tick, many times the buoy's and the drone's size.
const FRAME_MPS: float = 3000.0
## How far on along its way the buoy starts, m, over the 50 m of one tick.
const STARTS: Array[float] = [0.0, 10.0, 20.0, 30.0, 40.0]

var world: WorldFrame
var projectiles: Node3D
var resolver: HitResolver
var rams: RamResolver
var _ram_backup: bool = true


func before_each() -> void:
	_ram_backup = bool(Settings.get_value(&"ram_damage"))
	Settings.set_value(&"ram_damage", true)
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	resolver = HitResolver.new()
	add_child_autofree(resolver)
	rams = RamResolver.new()
	rams.world = world
	add_child_autofree(rams)
	await _ticks(2)
	world.boost(Vector3(0.0, 0.0, -FRAME_MPS))  # taken at the end of a tick, where every mover is of one instant
	await _ticks(2)


func after_each() -> void:
	Settings.set_value(&"ram_damage", _ram_backup)


func _buoy(at: Vector3) -> NavBuoy:
	var buoy: NavBuoy = NavBuoy.create("NAV TEST")
	world.spawn(buoy, world.to_universe(at))
	return buoy


func _drone(at: Vector3) -> TargetDrone:
	var drone := (load(DRONE_SCENE) as PackedScene).instantiate() as TargetDrone
	drone.mass = 48000.0  # a fighter's, so the buoy takes the blow
	world.spawn(drone, world.to_universe(at))
	return drone


# The core's row velocity of `body` (NAN with no row).
func _row_velocity(body: Node3D) -> Vector3:
	var hulls: Array = SimCore.current().core.hull_columns()
	var at: int = (hulls[0] as PackedInt64Array).find(body.get_instance_id())
	return (hulls[4] as PackedVector3Array)[at] if at >= 0 else Vector3.ONE * NAN


func test_a_buoys_row_moves_with_the_anchor_as_its_marker_says() -> void:
	var buoy: NavBuoy = _buoy(Vector3(500.0, 0.0, -5000.0))
	await _ticks(2)
	var rest: Vector3 = world.anchored_velocity()
	assert_almost_eq(rest, Vector3(0.0, 0.0, FRAME_MPS), Vector3.ONE * 0.01, "the frame flies on")
	assert_eq(_row_velocity(buoy), buoy.targetable.get_target_velocity())
	assert_eq(_row_velocity(buoy), rest)


func test_a_ship_that_crosses_a_buoy_between_two_ticks_rams_it() -> void:
	for start: float in STARTS:
		var drone: TargetDrone = _drone(Vector3.ZERO)
		var buoy: NavBuoy = _buoy(Vector3(0.0, 0.0, -225.0 + start))
		for i: int in 10:
			await _ticks(1)
		assert_true(buoy.damageable.hull.destroyed, "started %.0f m on: rammed at %.0f m/s" % [start, FRAME_MPS])
		drone.free()
		buoy.free()
		await _ticks(1)


func test_a_bolt_that_meets_a_buoy_between_two_ticks_hits_it() -> void:
	var weapon := WeaponSpec.new()
	weapon.damage = 10.0
	weapon.lifetime_s = 5.0
	var hits: Array[int] = []
	resolver.hit_resolved.connect(func(info: HitInfo) -> void: hits.append(info.target_id))
	for start: float in STARTS:
		var buoy: NavBuoy = _buoy(Vector3(0.0, 0.0, -225.0 + start))
		await _ticks(1)
		SimCore.current().add_bolt(Vector3(0.0, 0.0, 20.0), Vector3(0.0, 0.0, -400.0), Factions.RAIDERS, 0, weapon, SimClock.now())
		await _ticks(10)
		assert_true(hits.has(buoy.get_instance_id()), "started %.0f m on: hit" % start)
		buoy.free()
		await _ticks(1)
