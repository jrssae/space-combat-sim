extends RaidCase
## Every raider of a raid goes for the ship it was sent at, one that keeps silent too, and none drifts off once that ship is stopped:
## they silence its guns, then circle it.

const SILENT: StringName = &"minbari_flyer"
const RAIDERS: int = 4
## Out of the raiders' sight of the player, who waits at the middle.
const NEAR_M: float = 20000.0
## How far from the stopped ship's middle a raider still counts as with it, m.
const WITH_IT_M: float = 2500.0


# Raiders sent at the ship called "PREY", which flies at `at`, from `off` away from it and abreast of each other.
func _send(at: Vector3, off: Vector3) -> Array[Combatant]:
	var out: Array[Combatant] = []
	for i: int in RAIDERS:
		var from: Vector3 = at + off + Vector3(260.0 * i, 0.0, 0.0)
		out.append(tw.fighter(RAIDER, "RAIDER %d" % (i + 1), from, 100 + i, Basis.looking_at((at - from).normalized(), Vector3.UP), Vector3.ZERO, "",
				{"objective": "PREY"}))
	return out


static func _distances(raiders: Array[Combatant], prey: RigidBody3D) -> Array[float]:
	var at: Vector3 = TierDirector.flying_position(prey)
	var out: Array[float] = []
	out.assign(raiders.map(func(c: Combatant) -> float: return TierDirector.flying_position(c.ship).distance_to(at)))
	return out


func test_every_raider_goes_for_a_ship_that_keeps_silent_on_one_thread_and_six() -> void:
	for far: bool in [false, true]:
		var seen: Array[Array] = []
		for threads: int in [1, 6]:
			Settings.set_value(&"perf_threads", threads)
			await get_tree().physics_frame  # both worlds start on the same side of a tick
			_open(RAIDERS, 0, far)
			var at := Vector3(0.0, 0.0, -FAR_M if far else -NEAR_M)
			var prey: RigidBody3D = _prey(SILENT, at)
			var raiders: Array[Combatant] = _send(at, Vector3(0.0, 1500.0, -9000.0))
			await _seconds(3.0)
			for c: Combatant in raiders:
				assert_eq(_target_of(c), "PREY", "%s: %s" % ["far" if far else "near", c.display_name])
			var before: Array[float] = _distances(raiders, prey)
			await _seconds(6.0)
			var after: Array[float] = _distances(raiders, prey)
			for i: int in RAIDERS:
				assert_lt(after[i], before[i] - 100.0, "raider %d closes in" % (i + 1))
			seen.append(after)
		assert_eq(seen[1], seen[0], "the same places on six threads")


func test_no_raider_drifts_off_from_the_ship_it_has_stopped() -> void:
	for type: StringName in [&"ea_shuttle", &"saturn_8_transport"]:
		for far: bool in [false, true]:
			var what: String = "%s %s" % [type, "far" if far else "near"]
			_open(RAIDERS, 0, far)
			var at := Vector3(0.0, 0.0, -FAR_M if far else -NEAR_M)
			var prey: RigidBody3D = _prey(type, at)
			var raiders: Array[Combatant] = _send(at, Vector3(0.0, 400.0, -2600.0))
			for c: Combatant in raiders:
				c.damageable.invulnerable = true
			_fast()
			assert_gt(await _until(func() -> bool: return StoppedShips.cannot_move(prey), 90.0), 0.0, "%s is stopped" % what)
			await _seconds(40.0)  # the last runs end, and who was far comes back
			for look: int in 4:
				await _seconds(10.0)
				for i: int in RAIDERS:
					var state: String = String(raiders[i].driver.brain.describe().get("state", ""))
					assert_ne(state, "coast", "%s: raider %d has something to do" % [what, i + 1])
					assert_lt(_distances(raiders, prey)[i], WITH_IT_M, "%s: raider %d stays with it" % [what, i + 1])
			assert_false(_hull(prey).destroyed, "%s: they do not destroy it" % what)
