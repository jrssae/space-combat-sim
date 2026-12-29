extends GutTest
## EAS Jack-in-the-Box under the threading rules (architecture §17.13): the bait ship on the civilian profile among six AI raiders opens
## its pods, is ordered on one target, loses a pod, ceases fire and fires at will again, and its turrets, every ship's row and command
## and all hits are the same byte for byte each tick with one thread and six, and with the AI job threaded and delayed.

const TICKS: int = 840
const LOST: String = "pod_1r"
## When each thing happens (a tick), and what it is.
const SCRIPT: Dictionary[int, StringName] = {5: &"open", 360: &"target", 480: &"lose", 560: &"cease", 700: &"will"}
## The bolts already on their way when an order lands are given this long, ticks.
const SETTLE: int = 60
const AROUND: Array[Vector3] = [Vector3(0.0, 160.0, 1100.0), Vector3(900.0, 200.0, -600.0), Vector3(-1000.0, -150.0, 100.0),
		Vector3(100.0, 900.0, 300.0), Vector3(700.0, -500.0, 500.0), Vector3(-600.0, 300.0, -900.0)]


func test_open_pods_a_lost_pod_and_every_order_run_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _fight(&"threaded", 1)
	assert_eq(one["state"], GunPods.State.OPEN, "the pods stand open")
	for phase: String in ["open", "target", "lose", "will"]:
		assert_gt(int(one["shots"].get(phase, 0)), 0, "the turrets fire (%s)" % phase)
	assert_gt(int(one["on_target"]), 1, "ordered on a target, several guns aim at it at once")
	assert_eq(int(one["held"]), 0, "none fires under a cease fire")
	assert_eq(int(one["left"]), 3, "a pod is gone")
	for other: Array in [[&"threaded", 6], [&"delayed", 6]]:
		var run: Dictionary = await _fight(other[0], other[1])
		for key: String in ["turrets", "rows", "commands", "hits"]:
			var first: int = _first_difference(one[key], run[key])
			assert_eq(first, -1, "%s, %s: the same bits every tick (first difference at tick %d)" % [other, key, first])


func _fight(mode: StringName, threads: int) -> Dictionary:
	await get_tree().process_frame
	await get_tree().physics_frame
	var scene: TurretScene = TurretScene.build(self, mode, threads)
	var bait: Combatant = scene.ship(&"saturn_4_bait", Factions.EARTH_ALLIANCE, "EAS Jack-in-the-Box", Vector3.ZERO,
			{"type": "ai", "profile": "civilian"}, 3, true)
	bait.damageable.invulnerable = true
	var raiders: Array[Combatant] = []
	for at: Vector3 in AROUND:
		raiders.append(scene.ship(&"raider_fighter", Factions.RAIDERS, "RAIDER %d" % (raiders.size() + 1), at, {"type": "ai", "profile": "raider"},
				21 + raiders.size(), false, Basis.looking_at(-at.normalized(), Vector3.UP)))
		raiders.back().damageable.invulnerable = true  # six to shoot at to the end
	scene.attach()
	var pods: GunPods = bait.gun_pods
	var focus := TurretFocus.new()
	var out: Dictionary = {"turrets": PackedInt64Array(), "rows": PackedInt64Array(), "commands": PackedInt64Array(), "hits": PackedInt64Array(),
			"shots": {}, "held": 0, "on_target": 0}
	var phase: String = ""
	var since: int = 0
	var seen: int = 0
	for t: int in TICKS:
		if SCRIPT.has(t):
			phase = String(SCRIPT[t])
			since = t
			match SCRIPT[t]:
				&"open":
					pods.order_open(true)
				&"target":
					focus.standing_id = raiders[1].ship.get_instance_id()
				&"lose":
					pods.hurt(LOST, pods.pod_max)
				&"cease":
					focus.standing_id = 0
					pods.hold_fire(true)
				&"will":
					pods.hold_fire(false)
		pods.push()
		focus.step(bait, false, scene.sim)
		var before: int = scene.shots_total()
		await get_tree().physics_frame
		var fired: int = _guns_shots(scene, bait)
		out["shots"][phase] = int(out["shots"].get(phase, 0)) + scene.shots_total() - before
		if phase == "target":
			out["on_target"] = maxi(out["on_target"], bait.turrets.filter(func(m: TurretMount) -> bool:
				return int(scene.state(m)["aimed_at"]) == focus.standing_id).size())
		if phase == "cease" and t == since + SETTLE:
			out["held"] = -fired
		elif t + 1 == int(SCRIPT.find_key(&"will")):
			out["held"] += fired
		out["turrets"].append(int(scene.sim.core.turret_digest()))
		out["rows"].append(int(scene.sim.core.rows_digest()))
		out["commands"].append(int(scene.sim.core.commands_digest()))
		out["hits"].append(hash(_by_place(scene, scene.hits.slice(seen))))
		seen = scene.hits.size()
	out["state"] = pods.state()
	out["left"] = pods.left()
	gut.p("%s, %d threads: shots by phase %s, %d hits" % [mode, threads, out["shots"], scene.hits.size()])
	await scene.free_scene(get_tree())
	return out


# What the ship's own guns fired so far, its interceptor left out: that one works under every order.
func _guns_shots(scene: TurretScene, bait: Combatant) -> int:
	var n: int = 0
	for m: TurretMount in bait.turrets:
		n += int(scene.state(m)["shots"]) if m.grid_kind != TurretMount.SHIP_BATTERY else 0
	return n


# Hits with each ship named by its place in the scene: instance ids differ between runs.
static func _by_place(scene: TurretScene, landed: Array) -> Array:
	var ids: Array = scene.ships.map(func(c: Combatant) -> int: return c.ship.get_instance_id())
	return landed.map(func(h: Array) -> Array: return [ids.find(int(h[0])), ids.find(int(h[1])), h[2]])


static func _first_difference(a: PackedInt64Array, b: PackedInt64Array) -> int:
	for i: int in mini(a.size(), b.size()):
		if a[i] != b[i]:
			return i
	return -1 if a.size() == b.size() else mini(a.size(), b.size())
