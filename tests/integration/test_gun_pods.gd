extends GutTest
## The guns in the cargo pods of EAS Jack-in-the-Box (`GunPods`): shut they neither aim nor fire while the flank turrets go for the
## hostiles in reach and the interceptor works, open every turret does, a pod shot off takes its two turrets with it, open or shut, and
## raiders take the ship for a freighter until its pods open.

const BAIT: StringName = &"saturn_4_bait"
const RAIDER: StringName = &"raider_fighter"
const STARBOARD := Vector3(500.0, 30.0, 0.0)
const PORT := Vector3(-500.0, 30.0, 0.0)

var scene: TurretScene = null
var bait: Combatant = null
var pods: GunPods = null
var body: int = 0


func after_each() -> void:
	if scene != null:
		await scene.free_scene(get_tree())
	scene = null


func _open(raiders: Array[Vector3] = []) -> Array[Combatant]:
	scene = TurretScene.build(self, &"threaded", 1)
	bait = scene.ship(BAIT, Factions.EARTH_ALLIANCE, "EAS Jack-in-the-Box", Vector3.ZERO, {}, 1, true)
	pods = bait.gun_pods
	body = bait.ship.get_instance_id()
	var out: Array[Combatant] = []
	for at: Vector3 in raiders:
		out.append(scene.ship(RAIDER, Factions.RAIDERS, "RAIDER %d" % (out.size() + 1), at))
	scene.attach()
	await _ticks(2)
	return out


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _in_pods() -> Array[TurretMount]:
	return bait.turrets.filter(func(m: TurretMount) -> bool: return not m.pod.is_empty())


func _outside() -> Array[TurretMount]:
	return bait.turrets.filter(func(m: TurretMount) -> bool: return m.pod.is_empty() and m.grid_kind == 0)


func _shots(mounts: Array[TurretMount]) -> int:
	return mounts.reduce(func(sum: int, m: TurretMount) -> int: return sum + int(scene.state(m)["shots"]), 0)


func _aiming(mounts: Array[TurretMount]) -> int:
	return mounts.filter(func(m: TurretMount) -> bool: return int(scene.state(m)["aimed_at"]) != 0).size()


# `ticks` ticks with `attacker` known to have fired on the ship; the most turrets of `mounts` that aimed at once.
func _under_fire(attacker: Combatant, ticks: int, mounts: Array[TurretMount]) -> int:
	var most: int = 0
	for i: int in ticks:
		scene.sim.note_hit(body, attacker.ship.get_instance_id())
		await get_tree().physics_frame
		most = maxi(most, _aiming(mounts))
	return most


func _opened() -> void:
	assert_true(pods.order_open(true))
	for i: int in 600:
		await get_tree().physics_frame
		if pods.state() == GunPods.State.OPEN:
			return


# A bolt that lands amidships on pod `pod`.
func _hit(pod: String, damage: float) -> void:
	for entry: Dictionary in FreighterCargo.chunk_boxes(bait.ship):
		if String(entry["name"]) == pod:
			var at: Vector3 = bait.ship.global_transform * (entry["box"] as AABB).get_center()
			bait.damageable.apply_hit(HitInfo.new(bait.damageable.get_instance_id(), 0, Factions.RAIDERS, damage, at, Vector3.ZERO, 0.0,
					HitInfo.CAUSE_BOLT))


func test_the_ship_has_eight_turrets_in_four_pods_two_on_its_flanks_and_an_interceptor() -> void:
	await _open()
	assert_not_null(pods)
	assert_eq(_in_pods().size(), 8)
	assert_eq(_outside().size(), 2)
	assert_eq(bait.turrets.filter(func(m: TurretMount) -> bool: return m.grid_kind == TurretMount.SHIP_BATTERY).size(), 1)
	assert_eq([pods.count(), pods.left()], [4, 4])
	assert_eq(pods.state(), GunPods.State.SHUT)
	for m: TurretMount in bait.turrets:
		assert_gte(m.slot(), 0, "%s is in the core" % m.mount_name)
	assert_eq(FreighterCargo.cargo_names(bait.ship).size(), 0, "nobody unloads pods with guns inside")


func test_shut_the_guns_in_the_pods_neither_aim_nor_fire_while_the_flanks_fire() -> void:
	var raiders: Array[Combatant] = await _open([STARBOARD, PORT])
	scene.sim.core.set_turret_focus(body, raiders[1].ship.get_instance_id())  # the trigger held, too
	assert_eq(await _under_fire(raiders[0], 360, _in_pods()), 0, "none aims")
	assert_eq(_shots(_in_pods()), 0, "none fires")
	assert_gt(_shots(_outside()), 0, "the flank turrets do")
	assert_eq(pods.state(), GunPods.State.SHUT, "no attacker opens them")


func test_shut_the_flanks_go_for_a_hostile_that_never_fired_unless_they_hold_their_fire() -> void:
	await _open([STARBOARD, PORT])
	await _ticks(300)  # they turn first
	assert_true(_outside().all(func(m: TurretMount) -> bool: return int(scene.state(m)["shots"]) > 0), "each flank at will")
	assert_eq(_shots(_in_pods()), 0)
	pods.hold_fire(true)
	await _ticks(5)
	var before: int = scene.shots_total()
	await _ticks(300)
	assert_eq(scene.shots_total(), before, "a cease fire")


func test_open_every_turret_goes_for_a_hostile_that_never_fired_and_shut_again_the_pods_fall_silent() -> void:
	await _open([STARBOARD, PORT])
	assert_true(pods.order_open(true))
	assert_eq(pods.state(), GunPods.State.OPENING)
	assert_eq(_shots(_in_pods()), 0)
	await _ticks(480)
	assert_eq(pods.state(), GunPods.State.OPEN)
	assert_gt(_shots(_in_pods()), 0, "the guns in the pods fire")
	assert_gt(_shots(_outside()), 0, "and those on the flanks")
	assert_true(pods.order_open(false))
	await _ticks(300)
	assert_eq(pods.state(), GunPods.State.SHUT)
	var before: int = _shots(_in_pods())
	await _ticks(200)
	assert_eq(_shots(_in_pods()), before)
	assert_eq(_aiming(_in_pods()), 0)


func test_under_a_cease_fire_only_the_held_trigger_fires_the_guns() -> void:
	var raiders: Array[Combatant] = await _open([STARBOARD, PORT])
	pods.hold_fire(true)
	await _opened()
	await _ticks(300)
	assert_eq(scene.shots_total(), 0)
	assert_gt(_aiming(bait.turrets), 0, "they track")
	scene.sim.core.set_turret_focus(body, raiders[0].ship.get_instance_id())
	await _ticks(240)
	assert_gt(scene.shots_total(), 0, "at what the pilot points them at")
	scene.sim.core.set_turret_focus(body, 0)
	await _ticks(5)
	var before: int = scene.shots_total()
	await _ticks(200)
	assert_eq(scene.shots_total(), before)
	pods.hold_fire(false)
	await _ticks(200)
	assert_gt(scene.shots_total(), before, "at will again")


func test_a_pod_shot_off_takes_its_two_turrets_open_or_shut_until_the_ship_is_whole() -> void:
	await _open([STARBOARD, PORT])
	for open: bool in [false, true]:
		if open:
			await _opened()
		var lost: Array = []
		var heard: Callable = func(pod: String) -> void: lost.append(pod)
		pods.pod_lost.connect(heard)
		var mass: float = bait.ship.mass
		var hull: float = bait.damageable.hull.hp
		_hit("pod_1r", pods.pod_max * 0.5)
		assert_eq(pods.left(), 4, "half shot it stays on")
		assert_almost_eq(hull - bait.damageable.hull.hp, pods.pod_max * 0.25, 0.01, "the hull takes half of it")
		_hit("pod_1r", pods.pod_max * 0.5)
		assert_eq(lost, ["pod_1r"])
		assert_eq(pods.left(), 3)
		await _ticks(3)
		var gone: Array[TurretMount] = _in_pods().filter(func(m: TurretMount) -> bool: return m.pod == "pod_1r")
		assert_eq(gone.size(), 2)
		var fired: int = _shots(gone)
		assert_true(gone.all(func(m: TurretMount) -> bool: return m.knocked_out and not m.visible))
		assert_lt(bait.ship.mass, mass, "the ship is lighter")
		await _ticks(200)
		assert_eq(_shots(gone), fired, "they fire no more")
		pods.pod_lost.disconnect(heard)
		bait.damageable.restore()
		await _ticks(3)
		assert_eq(pods.left(), 4)
		assert_false(pods.ordered_open, "a new ship keeps its secret")
		assert_almost_eq(bait.ship.mass, mass, 1.0)
		assert_true(gone.all(func(m: TurretMount) -> bool: return not m.knocked_out and m.visible))


func test_with_every_pod_gone_no_order_opens_them_and_it_is_a_freighter_again() -> void:
	await _open()
	await _opened()
	for pod: String in pods.hp.keys():
		pods.hurt(pod, 1.0e6)
	assert_eq(pods.left(), 0)
	assert_false(pods.order_open(true))
	assert_true(SimCore._civilians.has(body))


func test_raiders_take_it_for_a_freighter_until_the_pods_open() -> void:
	await _open()
	assert_true(SimCore._civilians.has(body))
	assert_eq(Array(scene.sim.core.craft_parts(body)).size(), 2, "with a drive to shoot out")
	pods.order_open(true)
	assert_false(SimCore._civilians.has(body), "a warship")
	assert_eq(Array(scene.sim.core.craft_parts(body)).size(), 0, "to fight, not to stop")
	pods.order_open(false)
	assert_true(SimCore._civilians.has(body))
	assert_eq(Array(scene.sim.core.craft_parts(body)).size(), 2)


func test_the_interceptor_stops_a_bolt_on_its_way_to_the_ship_with_the_pods_shut() -> void:
	await _open([Vector3(0.0, 1200.0, 0.0)])
	pods.hold_fire(true)
	var weapon: WeaponSpec = (load("res://assets/weapons/raider_plasma.tres") as WeaponSpec).duplicate()
	weapon.lifetime_s = 6.0
	var hits: int = 0
	for i: int in 6:
		scene.sim.add_bolt(Vector3(0.0, 1300.0, 40.0), Vector3(0.0, -500.0, 0.0), Factions.RAIDERS, 1, weapon, SimClock.now())
		await _ticks(180)
	hits = scene.hits.filter(func(h: Array) -> bool: return int(h[0]) == body).size()
	var battery: TurretMount = bait.turrets.filter(func(m: TurretMount) -> bool: return m.grid_kind == TurretMount.SHIP_BATTERY)[0]
	assert_gt(int(scene.state(battery)["shots"]), 0, "it fires")
	assert_lt(hits, 3, "and most of them never land")
	var before: int = int(scene.state(battery)["shots"])
	scene.sim.add_bolt(Vector3(900.0, 900.0, 0.0), Vector3(0.0, -500.0, 0.0), Factions.RAIDERS, 1, weapon, SimClock.now())
	await _ticks(180)
	assert_eq(int(scene.state(battery)["shots"]), before, "a bolt that flies past is let by")
