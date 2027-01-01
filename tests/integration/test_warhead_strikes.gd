extends GutTest
## A missile's and a torpedo's warhead goes up in an explosion that is seen at every range it strikes at, a torpedo's larger than a missile's
## and both larger than any bolt's sparks, also when the round is shot down; and never in more explosions than the pool has.

const MISSILE: StringName = &"missile"
const TORPEDO: StringName = &"torpedo"
## The farthest a round strikes from the one who watches: its range and the farthest camera behind its ship.
const AWAY: Array[float] = [300.0, 1000.0, 2000.0, 4000.0, 7000.0, 12000.0]

var main: Main


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(3)


# The largest fireball drawn now on the picture, its radius in px at 1080 lines.
func _largest_px() -> float:
	var camera: Camera3D = get_viewport().get_camera_3d()
	var pool: ExplosionPool = DestructionDirector.current().explosions()
	var best: float = 0.0
	for k: int in pool.drawn().x:
		var one: Dictionary = pool.drawn_instance(true, k)
		var away: float = camera.global_position.distance_to(pool.global_transform * (one["at"] as Vector3))
		best = maxf(best, float(one["size"]) * ExplosionLod.pixels_per_radian(1080.0, camera.fov) / away)
	return best


# The most px a warhead `away` m ahead of the camera reaches in its first second.
func _strike(source: StringName, away: float, share: float = 1.0) -> float:
	var director: DestructionDirector = DestructionDirector.current()
	director.explosions().clear()
	var camera: Camera3D = get_viewport().get_camera_3d()
	director.draw_blast(BlastTable.spec(source), camera.global_position - camera.global_basis.z * away, share)
	var best: float = 0.0
	for t: int in 70:
		await get_tree().physics_frame
		best = maxf(best, _largest_px())
	return best


func test_it_is_seen_at_every_range_and_a_torpedos_is_the_larger() -> void:
	var said: PackedStringArray = []
	for away: float in AWAY:
		var small: float = await _strike(MISSILE, away)
		var large: float = await _strike(TORPEDO, away)
		said.append("%.0f m: missile %.0f px, torpedo %.0f px" % [away, small, large])
		assert_gt(small, 12.0, said[-1])
		assert_gt(large, 1.8 * small, said[-1])
	gut.p("\n".join(said))


func test_one_shot_down_goes_up_smaller_and_is_still_seen() -> void:
	for source: StringName in [MISSILE, TORPEDO]:
		var hit: float = await _strike(source, 4000.0)
		var down: float = await _strike(source, 4000.0, CapitalGuns.DOWNED_BLAST)
		assert_between(down, 0.6 * hit, 0.8 * hit, "%s: %.0f px shot down, %.0f px striking" % [source, down, hit])


func test_a_salvo_never_draws_more_than_the_pool_holds() -> void:
	var director: DestructionDirector = DestructionDirector.current()
	var at: Vector3 = get_viewport().get_camera_3d().global_position - get_viewport().get_camera_3d().global_basis.z * 3000.0
	for k: int in 2 * ExplosionPool.CAPACITY:
		director.draw_blast(BlastTable.spec(MISSILE), at + Vector3(float(k), 0.0, 0.0))
	await wait_physics_frames(2)
	assert_lte(director.explosions().drawn().x, ExplosionPool.CAPACITY)
