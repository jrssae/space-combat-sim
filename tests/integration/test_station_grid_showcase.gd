extends GutTest
## The defense grid's showcase on the reference Babylon 5 (`StationGridShowcase`): four deployable turrets beside the grid's 17
## mounts, stowed until called out, which answer to the showcase alone (the grid's switch leaves them be and they join no
## fight: each shoots only at the target it is told); each fires as its kind does (each of the small turret's two guns a pair at a
## time, left then right; the rapid gun's four barrels in turn; the heavy gun's charged burst; the interceptor's pulses, a barrel at a
## time, at what comes in); and the models follow the core. The console's side is `test_station_grid_showcase_console`.

const RAIDER: StringName = &"raider_fighter"
## Where the practice target waits: aft of the row and above it, in the station frame's own coordinates.
const TARGET_AT: Vector3 = Vector3(0.0, 1500.0, -7700.0)
const TICK_S: float = 1.0 / 60.0

var scene: TurretScene
var station: Station
var showcase: StationGridShowcase
var _tick: int = 0


func after_each() -> void:
	if scene != null:
		await scene.free_scene(get_tree())
	scene = null
	station = null
	showcase = null
	get_tree().paused = false
	ContactScan.invalidate()


# The station alone in a turret scene, bound to the core, the grid holding fire; false (pending) without the station or
# the turret models.
func _start() -> bool:
	await get_tree().process_frame
	await get_tree().physics_frame
	scene = TurretScene.build(self, &"threaded", 1)
	station = Station.new()
	station.name = "Station"
	if not station.build():
		station.free()
		station = null
		pending("the babylon5_station_ref asset is not generated")
		return false
	scene.world.spawn(station, scene.world.to_universe(Vector3.ZERO))
	station.set_spinning(false)
	showcase = station.grid.showcase
	if showcase == null:
		pending("the showcase's turret models are not generated")
		return false
	scene.attach()
	TurretMount.rebind_all()
	await _ticks(2)
	return true


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame
		_tick += 1


func _until(done: Callable, limit_ticks: int) -> bool:
	for i: int in limit_ticks:
		if done.call():
			return true
		await _ticks(1)
	return bool(done.call())


# A raider hull no hit harms, at rest where the row can lay every gun on it, and (`told`) every turret told it is its target.
func _practice_target(told: bool = true) -> Combatant:
	var raider: Combatant = scene.ship(RAIDER, Factions.RAIDERS, "TARGET", station.frame_piece.global_transform * TARGET_AT)
	raider.damageable.invulnerable = true
	if told:
		for m: TurretMount in showcase.mounts:
			m.take_only(raider.ship.get_instance_id())
	return raider


# Every shot of `m` from now on, as [tick, barrel].
func _record(m: TurretMount) -> Array:
	var shots: Array = []
	m.shot_fired.connect(func(_at: Vector3) -> void: shots.append([_tick, m.last_barrel]))
	return shots


func _ready_to_fire(m: TurretMount) -> bool:
	return bool(m.rig_state().get("ready", false))


func test_the_showcase_is_four_turrets_beside_the_17_mounts_and_starts_stowed() -> void:
	if not await _start():
		return
	assert_eq(Array(showcase.names()), ["small", "rapid", "interceptor", "heavy"])
	assert_eq(station.grid.mounts.size(), 17, "the grid's mounts are as they were")
	var kinds: Array[int] = [StationGrid.Kind.LIGHT, StationGrid.Kind.RAPID, StationGrid.Kind.INTERCEPTOR, StationGrid.Kind.HEAVY]
	for i: int in showcase.mounts.size():
		var m: TurretMount = showcase.mounts[i]
		assert_false(station.grid.mounts.has(m), "%s is not one of the grid's" % m.mount_name)
		assert_gt(m.slot(), -1, "%s holds a core slot" % m.mount_name)
		assert_eq(int(scene.sim.core.turret_kind(m.slot())), kinds[i], "%s's kind in the core" % m.mount_name)
		var state: Dictionary = m.rig_state()
		assert_eq(float(state["deploy"]), 0.0, "%s starts behind its doors" % m.mount_name)
		assert_false(bool(state["ready"]))
		assert_true(bool(state["stows"]))
	var slots: PackedInt32Array = scene.sim.core.grid_points()[0]
	assert_eq(slots.size(), 17, "the showcase's turrets are no points an attacker aims at")
	assert_eq(showcase.out_count(), 0)
	assert_string_contains(showcase.text(), "SC1 small (stowed, 0 shots)")
	assert_string_contains(String(DebugConsole.registry.read("grid.showcase")["value"]), "SC4 heavy (stowed")


func test_a_stowed_turret_holds_fire_and_called_out_it_opens_fires_and_stows_again() -> void:
	if not await _start():
		return
	_practice_target()
	var small: TurretMount = showcase.mount("small")
	var rapid: TurretMount = showcase.mount("rapid")
	await _ticks(180)
	assert_eq(small.shots + rapid.shots, 0, "stowed, they hold fire with a raider in reach")
	assert_eq(int(scene.state(small)["target"]), 0, "and hold no target")
	assert_eq(showcase.deploy(true), 4)
	await _ticks(30)
	var opening: float = float(rapid.rig_state()["deploy"])
	assert_between(opening, 0.05, 0.95, "the rapid gun is on its way out")
	assert_eq(rapid.shots, 0, "and does not fire until it is out")
	assert_string_contains(showcase.text(), "SC2 rapid (opening")
	assert_true(await _until(func() -> bool: return _ready_to_fire(small) and _ready_to_fire(rapid),
			ceili(rapid.rig.deploy_s / TICK_S) + 30), "out within their deployment times")
	assert_true(await _until(func() -> bool: return small.shots > 0 and rapid.shots > 0, 240), "out, both fire")
	assert_gt(station.grid.readouts()[6], 0, "the rapid gun's shots are counted as rapid fire")
	assert_eq(showcase.deploy(false, "rapid"), 1)
	# Called in, it lays its barrels back to rest and folds away; nothing leaves it after the call.
	var fired: int = rapid.shots
	assert_true(await _until(func() -> bool: return float(rapid.rig_state()["deploy"]) <= 0.0, 600), "the rapid gun stows")
	assert_eq(rapid.shots, fired, "called in, it fires no more")
	assert_almost_eq(float(scene.state(rapid)["azimuth"]), 0.0, 1e-3, "it folds away with its barrels at rest")
	var before: int = small.shots
	await _ticks(120)
	assert_gt(small.shots, before, "the small turret, left out, fires on")
	assert_eq(rapid.shots, fired)


func test_the_showcase_joins_no_fight_and_the_grids_switch_leaves_it_be() -> void:
	if not await _start():
		return
	var raider: Combatant = _practice_target(false)
	station.grid.set_free(Factions.RAIDERS, true)
	assert_eq(showcase.deploy(true), 4)
	var rapid: TurretMount = showcase.mount("rapid")
	assert_true(await _until(func() -> bool: return _ready_to_fire(rapid) and _ready_to_fire(showcase.mount("heavy")), 300))
	await _ticks(240)
	for m: TurretMount in showcase.mounts:
		assert_eq(m.shots, 0, "%s: out, the grid weapons free and a raider in reach, it holds fire" % m.mount_name)
		assert_eq(int(scene.state(m)["target"]), 0, "%s holds no target" % m.mount_name)
	# The grid's own switch neither stows the showcase nor stops it.
	station.grid.set_on(false)
	await _ticks(30)
	assert_eq(showcase.out_count(), 4, "grid off leaves the showcase out")
	assert_eq(float(rapid.rig_state()["deploy"]), 1.0)
	rapid.take_only(raider.ship.get_instance_id())
	assert_true(await _until(func() -> bool: return rapid.shots > 0, 240), "told its target, it fires with the grid off")
	assert_eq(showcase.mount("small").shots, 0, "the others, told nothing, do not")
	showcase.deploy(false)
	station.grid.set_on(true)
	await _ticks(30)
	assert_eq(showcase.out_count(), 0, "grid on calls none of them out")
	assert_lt(float(rapid.rig_state()["deploy"]), 1.0, "the rapid gun goes on stowing")
	rapid.take_only(TurretMount.ONLY_NOTHING)


func test_each_of_the_small_turrets_two_guns_fires_its_left_pair_then_its_right_every_half_second() -> void:
	if not await _start():
		return
	_practice_target()
	var small: TurretMount = showcase.mount("small")
	# Every shot as [tick, barrel, where the bolt left, where the flash shows].
	var shots: Array = []
	small.shot_fired.connect(func(at: Vector3) -> void:
		var holder: Node3D = small.rig.barrel_holder(small.last_barrel)
		shots.append([_tick, small.last_barrel, at, holder.global_transform * small.rig.barrel_muzzle(small.last_barrel)]))
	showcase.deploy(true, "small")
	assert_true(await _until(func() -> bool: return shots.size() >= 36, 900), "four seconds of fire")
	# Barrels count head by head: 0 to 3 on the first gun, 4 to 7 on the second; each gun's first two are its left pair. Each
	# gun fires a pair every half second, left then right, on its own beat: 4 bolts a second a gun, 8 a casemate.
	for gun: int in 2:
		var volleys: Array = _gun_volleys(shots, gun)
		assert_gte(volleys.size(), 8, "gun %d fires" % (gun + 1))
		for i: int in mini(volleys.size(), 8):
			var pair: int = i % 2
			assert_eq(volleys[i][1], [pair * 2, pair * 2 + 1],
					"gun %d volley %d: its %s pair, two bolts together" % [gun + 1, i + 1, "left" if pair == 0 else "right"])
		for i: int in range(1, mini(volleys.size(), 8)):
			assert_eq(int(volleys[i][0] - volleys[i - 1][0]), 30,
					"gun %d volley %d comes half a second after its last" % [gun + 1, i + 1])
	# The flash shows on the head and at the barrel the bolt left from.
	assert_ne(small.rig.barrel_holder(0), small.rig.barrel_holder(4), "each gun its own head")
	for shot: Array in shots:
		assert_lt((shot[2] as Vector3).distance_to(shot[3]), 0.5, "barrel %d flashes where its bolt left" % int(shot[1]))


func test_the_rapid_gun_fires_one_barrel_at_a_time_round_its_four_six_a_second() -> void:
	if not await _start():
		return
	_practice_target()
	var rapid: TurretMount = showcase.mount("rapid")
	var shots: Array = _record(rapid)
	showcase.deploy(true, "rapid")
	assert_true(await _until(func() -> bool: return shots.size() >= 25, 900), "four seconds of fire")
	for i: int in 24:
		assert_eq(int(shots[i][1]), i % 4, "shot %d leaves barrel %d" % [i, i % 4])
	assert_almost_eq(float(shots[24][0] - shots[0][0]) * TICK_S, 4.0, 1e-6, "twenty-four shots in four seconds")
	for i: int in range(1, 25):
		assert_eq(int(shots[i][0] - shots[i - 1][0]), 10, "one shot at a time, a sixth of a second apart")


func test_the_heavy_gun_charges_before_each_shot_of_its_burst_of_three() -> void:
	if not await _start():
		return
	_practice_target()
	var heavy: TurretMount = showcase.mount("heavy")
	var shots: Array = _record(heavy)
	showcase.deploy(true, "heavy")
	# The charge the lens showed in the ticks before each shot.
	var charged: Array[float] = []
	var peak: float = 0.0
	var seen: int = 0
	for i: int in 900:
		await _ticks(1)
		if shots.size() > seen:
			seen = shots.size()
			charged.append(peak)
			peak = 0.0
		peak = maxf(peak, float(heavy.rig_state()["charge"]))
		if seen >= 3:
			break
	assert_eq(shots.size(), 3, "a burst of three")
	for k: int in charged.size():
		assert_gt(charged[k], 0.5, "the lens glowed before shot %d" % (k + 1))
	assert_almost_eq(float(shots[2][0] - shots[0][0]) * TICK_S, 0.7, 0.04, "the burst's shots 0.35 s apart")
	assert_eq(int(shots[0][1]), 0, "from its one muzzle")
	assert_eq(station.grid.readouts()[1], 3, "counted as heavy shots")
	# Then it recharges: quiet from the burst's last shot until the next burst's first charge begins.
	var charge_from: int = -1
	for i: int in 700:
		await _ticks(1)
		if charge_from < 0 and float(heavy.rig_state()["charge"]) > 0.0:
			charge_from = _tick - 1
		if shots.size() > 3:
			break
	assert_eq(shots.size(), 4, "the next burst begins")
	assert_almost_eq(float(charge_from - int(shots[2][0])) * TICK_S, 8.25, 0.04, "8.25 s of quiet after the burst's last shot")
	assert_almost_eq(float(shots[3][0] - shots[0][0]) * TICK_S, 9.25, 0.04, "a burst every 9.25 s")


func test_the_interceptor_meets_what_comes_in_one_barrel_at_a_time_and_stowed_lets_it_by() -> void:
	if not await _start():
		return
	var interceptor: TurretMount = showcase.mount("interceptor")
	var shots: Array = _record(interceptor)
	var frame: Transform3D = station.frame_piece.global_transform
	var over: Vector3 = frame * (interceptor.position + Vector3(0.0, 900.0, 300.0))
	var down: Vector3 = (frame * interceptor.position - over).normalized() * 350.0
	var own: int = showcase.get_instance_id()
	interceptor.take_only(own)
	_missile(over, down, own)
	await _ticks(60)
	assert_eq(interceptor.shots, 0, "stowed, it fires at nothing")
	showcase.deploy(true, "interceptor")
	assert_true(await _until(func() -> bool: return _ready_to_fire(interceptor), 200))
	_missile(over, down, 1)
	await _ticks(120)
	assert_eq(interceptor.shots, 0, "a raider's missile at the station is not its to take: it joins no fight")
	showcase.stand_down(true)  # as with a console target: the station's own batteries leave these to it
	for i: int in 6:
		_missile(over + frame.basis * Vector3(-30.0 + 12.0 * i, 0.0, 0.0), down, own)
	assert_true(await _until(func() -> bool: return shots.size() >= 5, 240), "it fires at the missiles")
	# The barrels in turn, the left side's two first, one pulse every quarter of a second.
	for i: int in 5:
		assert_eq(int(shots[i][1]), i % 4, "pulse %d leaves barrel %d alone" % [i + 1, i % 4])
	for i: int in range(1, 5):
		assert_eq(int(shots[i][0] - shots[i - 1][0]), 15, "pulse %d a quarter of a second after the one before" % (i + 1))
	await _ticks(240)
	assert_gt(station.grid.readouts()[3], 0, "missiles shot down")
	showcase.stand_down(false)
	interceptor.take_only(TurretMount.ONLY_NOTHING)
	var fired: int = interceptor.shots
	_missile(over, down, own)
	await _ticks(120)
	assert_eq(interceptor.shots, fired, "told to take nothing, it lets its own by too")


func test_the_interceptors_lens_glows_only_on_the_barrel_about_to_fire_and_never_after_a_shot() -> void:
	if not await _start():
		return
	var interceptor: TurretMount = showcase.mount("interceptor")
	var shots: Array = _record(interceptor)
	var frame: Transform3D = station.frame_piece.global_transform
	var over: Vector3 = frame * (interceptor.position + Vector3(0.0, 900.0, 300.0))
	var down: Vector3 = (frame * interceptor.position - over).normalized() * 350.0
	var own: int = showcase.get_instance_id()
	interceptor.take_only(own)
	showcase.stand_down(true)  # as with a console target: the station's own batteries leave the missiles to it
	showcase.deploy(true, "interceptor")
	assert_true(await _until(func() -> bool: return _ready_to_fire(interceptor), 200))
	# Every tick through four waves of missiles and the quiet after each: the lenses the model shows lit, posed from the
	# core as the frame pass poses it, keyed by the tick whose step they follow.
	var lit_at: Dictionary[int, Array] = {}
	var charge_s: float = float((showcase.data["charge_s"] as Dictionary)["interceptor"])
	for wave: int in 4:
		for i: int in 6:
			_missile(over + frame.basis * Vector3(-30.0 + 12.0 * i, 0.0, 0.0), down, own)
		for t: int in 270:
			await _ticks(1)
			var poses: PackedFloat32Array = scene.sim.core.turret_poses(scene.sim.turrets.now_s)
			var at: int = interceptor.slot() * TurretRig.POSE_STRIDE
			interceptor.rig.pose(poses[at + 2], poses[at + 3], roundi(poses[at + 4]))
			var lit: Array = []
			var glows: Array = interceptor.find_children("LensGlow*", "MeshInstance3D", true, false)
			for k: int in glows.size():
				if (glows[k] as MeshInstance3D).visible:
					lit.append(k)
			lit_at[_tick - 1] = lit
	var volleys: Array = _volleys(shots)
	assert_gt(volleys.size(), 8, "more than two rounds of the four barrels to look at")
	var fired_at: Dictionary[int, Array] = {}
	for i: int in volleys.size():
		fired_at[int(volleys[i][0])] = volleys[i][1]
		assert_eq(volleys[i][1], [i % 4], "pulse %d leaves barrel %d alone" % [i + 1, i % 4])
		assert_eq(lit_at.get(int(volleys[i][0]) - 1, []), volleys[i][1], "pulse %d: its own barrel's lens glows just before it" % (i + 1))
		if i > 0:
			assert_gte(int(volleys[i][0]) - int(volleys[i - 1][0]), 15, "never two pulses closer than a quarter of a second")
	# A glow is always the charge of the next shot: on that shot's barrel alone, and for no longer than the charge.
	var window: int = ceili(charge_s / TICK_S) + 1
	var lit_ticks: int = 0
	var stray: Array = []
	for tick: int in lit_at:
		var lit: Array = lit_at[tick]
		if lit.is_empty():
			continue
		lit_ticks += 1
		var due: Array = []
		for ahead: int in range(1, window + 1):
			if fired_at.has(tick + ahead):
				due = fired_at[tick + ahead]
				break
		if lit != due:
			stray.append("tick %d: lenses %s lit, the shot due is %s" % [tick, lit, due])
	assert_gt(lit_ticks, 0)
	assert_eq(stray, [], "no glow after a shot, on another barrel, or with no shot to come")


func test_the_model_follows_the_cores_deployment_and_charge() -> void:
	if not await _start():
		return
	var rapid: TurretMount = showcase.mount("rapid")
	var sled: Node3D = rapid.rig.node(rapid, "sled")
	var hatch: Node3D = rapid.rig.node(rapid, "hatch_left")
	assert_not_null(sled)
	assert_not_null(hatch)
	rapid.rig.pose(0.0, 0.0)
	var stowed: Vector3 = sled.position
	var shut: Vector3 = hatch.position
	rapid.rig.pose(1.0, 0.0)
	assert_gt(stowed.distance_to(sled.position), 10.0, "the sled runs the gun and its rails out")
	assert_gt(shut.distance_to(hatch.position), 10.0, "the hatch's leaves slide apart into the walls")
	rapid.rig.pose(0.0, 0.0)
	assert_true(stowed.is_equal_approx(sled.position), "and back")
	# Every barrel has a holder to flash from and a muzzle ahead of its trunnion.
	for m: TurretMount in showcase.mounts:
		for b: int in m.rig.head_count() * m.rig.muzzles.size():
			assert_not_null(m.rig.barrel_holder(b), "%s barrel %d" % [m.mount_name, b])
			assert_lt(m.rig.barrel_muzzle(b).z, 0.0)
	var heavy: TurretMount = showcase.mount("heavy")
	heavy.rig.pose(1.0, 1.0)
	assert_eq(heavy.rig.charge, 1.0, "the charge reaches the lens")
	assert_true(heavy.rig.glows_now(0), "the heavy gun's one lens glows for every shot")
	# The interceptor's charge shows on the pair about to fire alone.
	var interceptor: TurretMount = showcase.mount("interceptor")
	var lit: Callable = func() -> Array:
		var glows: Array = interceptor.find_children("LensGlow*", "MeshInstance3D", true, false)
		return glows.map(func(g: MeshInstance3D) -> bool: return g.visible)
	interceptor.rig.pose(1.0, 0.8, 0)
	assert_eq(lit.call(), [true, false, false, false], "the first barrel's lens alone before it fires")
	interceptor.rig.pose(1.0, 0.8, 2)
	assert_eq(lit.call(), [false, false, true, false], "the third's alone before the third fires")
	interceptor.rig.pose(1.0, 0.0, 2)
	assert_eq(lit.call(), [false, false, false, false], "none with no charge")
	var poses: PackedFloat32Array = scene.sim.core.turret_poses(scene.sim.turrets.now_s)
	assert_eq(poses.size() % TurretRig.POSE_STRIDE, 0)
	assert_eq(poses[interceptor.slot() * TurretRig.POSE_STRIDE + 4], 0.0, "the core says which barrel fires next")


# A hostile missile from `at` at `velocity`, fired by `shooter`.
func _missile(at: Vector3, velocity: Vector3, shooter: int) -> void:
	var missile := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	scene.bolts.add_child(missile)
	var weapon := WeaponSpec.new()
	weapon.damage = 0.0
	weapon.lifetime_s = 8.0
	missile.configure(weapon)
	missile.set_kind(Projectile.KIND_MISSILE)
	missile.shooter_id = shooter
	missile.faction = Factions.RAIDERS
	missile.launch(at, velocity, SimClock.now())


# Recorded shots grouped by the tick they left in: [[tick, [barrels in order]], ...].
func _volleys(shots: Array) -> Array:
	var out: Array = []
	for shot: Array in shots:
		if out.is_empty() or int(out[-1][0]) != int(shot[0]):
			out.append([int(shot[0]), []])
		(out[-1][1] as Array).append(int(shot[1]))
	for volley: Array in out:
		(volley[1] as Array).sort()
	return out


# Gun `gun`'s volleys of a split twin's `shots` ([tick, barrel, ...]) as [tick, its barrels 0 to 3, sorted].
func _gun_volleys(shots: Array, gun: int) -> Array:
	var out: Array = []
	for shot: Array in shots:
		var barrel: int = int(shot[1])
		if barrel / 4 != gun:
			continue
		if out.is_empty() or int(out[-1][0]) != int(shot[0]):
			out.append([int(shot[0]), []])
		(out[-1][1] as Array).append(barrel - gun * 4)
	for volley: Array in out:
		(volley[1] as Array).sort()
	return out
