extends GutTest
## The station's defense grid (M7-T07, Q164, AC6) through the native core: the reference station's 17 mounts bind to the turret
## rows with their kinds and stand out of their bays while the grid is on; a mount on the drum turns with the drum (a layout of
## the test's own: Q164 puts none there); the guns never fire first and open on the side that fired on the station or on a
## friend near it; the station's own hull hides a target from a gun; the interceptors fire pulses from their barrels in turn
## (M7-T41) that meet hostile bolts and missiles aimed at the hull, at a capped rate, never a beam, and that can miss and never
## harm a hull or a ship; a bolt of the station's own side stops on its hull without harm. Places come from the grid's layout.

const RAIDER: StringName = &"raider_fighter"
const ALLY: StringName = &"starfury_ally"
## A layout with one twin turret on the drum, at the top arm's head (where D75's first light gun stood), for the drum's test.
const DRUM_LAYOUT_PATH: String = "user://test_grid_drum_layout.json"
const DRUM_MOUNT: Dictionary = {"name": "D1", "kind": "light_pulse", "body": "drum", "position": [-120.5, 800.2342, -4412.6082],
		"up": [-0.1994, 0.9763, -0.0845], "forward": [0.0, 0.0, -1.0]}

var scene: TurretScene
var station: Station
var _friendly_fire_backup: Variant = null


func after_each() -> void:
	if _friendly_fire_backup != null:
		Settings.set_value(&"friendly_fire", _friendly_fire_backup)
		_friendly_fire_backup = null
	if scene != null:
		await scene.free_scene(get_tree())
	scene = null
	station = null
	if FileAccess.file_exists(DRUM_LAYOUT_PATH):
		DirAccess.remove_absolute(DRUM_LAYOUT_PATH)


# A scene with the station at the origin, built (its grid from `layout`, the station's own when empty) and in the world; false
# (pending) without the asset.
func _start(spin: bool = false, layout: String = "") -> bool:
	await get_tree().process_frame
	await get_tree().physics_frame
	scene = TurretScene.build(self, &"threaded", 1)
	station = Station.new()
	station.name = "Station"
	if not layout.is_empty():
		station.grid_layout_path = layout
	if not station.build():
		station.free()
		station = null
		pending("the babylon5_station_ref asset is not generated")
		return false
	scene.world.spawn(station, scene.world.to_universe(Vector3.ZERO))
	if not spin:
		station.set_spinning(false)
	return true


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _at_mount(mount_name: String, out_m: float) -> Vector3:
	var entry: Dictionary = station.hardpoints.mount(mount_name)
	var body: String = entry["body"]
	var tip: Vector3 = (entry["position"] as Vector3) + (entry["up"] as Vector3).normalized() * out_m
	return station.to_world(tip, body)


func _raider(at: Vector3, label: String = "RAIDER") -> Combatant:
	return scene.ship(RAIDER, Factions.RAIDERS, label, at)


func _shots() -> PackedInt64Array:
	return station.grid.readouts()


# The guns' shots: the twin turrets', the heavy cannon's and the rapid guns'.
func _gun_shots() -> int:
	var r: PackedInt64Array = _shots()
	return r[0] + r[1] + r[6]


func _bolt(at: Vector3, velocity: Vector3, faction: StringName, kind: StringName = Projectile.KIND_BOLT) -> Projectile:
	var bolt := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	scene.bolts.add_child(bolt)
	var weapon := WeaponSpec.new()
	weapon.damage = 6.0
	weapon.lifetime_s = 8.0
	bolt.configure(weapon)
	if kind != Projectile.KIND_BOLT:
		bolt.set_kind(kind)
	bolt.shooter_id = 1
	bolt.faction = faction
	bolt.launch(at, velocity, SimClock.now())
	return bolt


func _health_total() -> float:
	var sum: float = 0.0
	for h: float in station.sections.health:
		sum += h
	return sum


func test_the_17_mounts_bind_to_the_turret_rows_with_their_kinds_and_stow_while_the_grid_is_off() -> void:
	if not await _start():
		return
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	await _ticks(2)
	var grid: StationGrid = station.grid
	assert_eq(grid.mounts.size(), 17, "Q164's mounts")
	assert_eq(grid.of_kind(StationGrid.Kind.LIGHT).size(), 10, "twin turrets")
	assert_eq(grid.of_kind(StationGrid.Kind.RAPID).size(), 4, "rapid guns")
	assert_eq(grid.of_kind(StationGrid.Kind.HEAVY).size(), 1, "the heavy cannon")
	assert_eq(grid.of_kind(StationGrid.Kind.INTERCEPTOR).size(), 2, "interceptors")
	assert_eq(grid.bound_count(), 17, "every mount holds a core slot")
	assert_eq(grid.points.size(), 17, "with its hardpoint")
	for m: TurretMount in grid.mounts:
		assert_eq(int(scene.sim.core.turret_kind(m.slot())), m.grid_kind, "%s's kind in the core" % m.mount_name)
		assert_eq(m.host, station, "%s binds to the frame" % m.mount_name)
		assert_eq(m.get_node_or_null(m.visibility_parent), station.frame_piece.far_node, "%s hides once the far level is drawn" % m.mount_name)
		assert_not_null(m.rig, "%s wears its turret's rig" % m.mount_name)
		if m.rig != null:
			assert_eq(m.rig.asset_id, StationGrid.TURRETS[m.grid_kind as StationGrid.Kind], "%s's model is its kind's" % m.mount_name)
	assert_eq(grid.free_sides().size(), 0, "holding fire at the start")
	assert_eq(grid.deployed_count(), 17, "the grid is on: every turret stands out of its bay")
	grid.set_on(false)
	await _ticks(300)
	assert_eq(grid.deployed_count(), 0, "off, they stow behind their doors")
	for m: TurretMount in grid.mounts:
		assert_almost_eq(float(m.rig_state().get("deploy", 1.0)), 0.0, 1e-6, "%s is stowed" % m.mount_name)
	grid.set_on(true)
	await _ticks(300)
	assert_eq(grid.deployed_count(), 17, "on again, they come back out")


func test_a_drum_mount_turns_with_the_drum_and_fires_from_where_it_put_it() -> void:
	var file := FileAccess.open(DRUM_LAYOUT_PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify({"station": Station.ASSET_ID, "mounts": [DRUM_MOUNT]}))
	file.close()
	if not await _start(true, DRUM_LAYOUT_PATH):
		return
	var d1: TurretMount = station.grid.mount("D1")
	assert_not_null(d1, "the drum's mount is built")
	if d1 == null:
		return
	assert_eq(d1.host, station.drum_body, "it binds to the drum")
	assert_eq(d1.get_node_or_null(d1.visibility_parent), station.drum_piece.far_node, "it hides with the drum's far level")
	_raider(_at_mount("D1", 900.0))
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	await _ticks(2)
	# Each of its shots, with where the drum put its pivot in the same tick.
	var starts: Array = []
	d1.shot_fired.connect(func(at: Vector3) -> void: starts.append([at, _at_mount("D1", 0.0)]))
	var before: Vector3 = d1.global_position
	var angle_before: float = station.drum_angle
	station.grid.set_free(Factions.RAIDERS, true)
	await _ticks(300)
	assert_gt(absf(station.drum_angle - angle_before), 0.2, "the drum turned")
	assert_gt(d1.global_position.distance_to(before), 50.0, "the mount went round with it")
	assert_almost_eq(d1.global_position.distance_to(_at_mount("D1", 0.0)), 0.0, 1.0, "the mount sits on its pivot")
	assert_gt(starts.size(), 0, "the drum's gun fired at the raider over it")
	# A shot leaves a muzzle: within the turret's own reach of its pivot (trunnion, head and barrel).
	var reach: float = d1.trunnion_m.length() + absf(d1.rig.heads[0].x) + d1.barrel_m + 5.0
	for s: Array in starts:
		assert_lt((s[0] as Vector3).distance_to(s[1] as Vector3), reach, "a shot leaves the barrel where the drum put the gun")


func test_the_guns_never_fire_first_and_open_on_the_side_that_fired() -> void:
	if not await _start():
		return
	var raider: Combatant = _raider(_at_mount("S3-H", 1200.0))
	var far_friend: Combatant = scene.ship(ALLY, Factions.EARTH_ALLIANCE, "FAR", Vector3(0.0, 40000.0, 0.0))
	var near_friend: Combatant = scene.ship(ALLY, Factions.EARTH_ALLIANCE, "NEAR", _at_mount("W1-Ts", 600.0))
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	await _ticks(180)
	assert_eq(_gun_shots(), 0, "a hostile in range is not fired on before it fires")
	assert_eq(station.grid.free_sides().size(), 0)
	var raider_id: int = raider.ship.get_instance_id()
	scene.sim.note_hit(far_friend.ship.get_instance_id(), raider_id)
	await _ticks(2)
	assert_eq(station.grid.free_sides().size(), 0, "a friend hit far from the grid does not free it")
	scene.sim.note_hit(near_friend.ship.get_instance_id(), raider_id)
	await _ticks(2)
	assert_eq(station.grid.free_sides(), PackedStringArray([String(Factions.RAIDERS)]), "a friend hit near it does")
	await _ticks(240)
	assert_gt(_gun_shots(), 0, "the grid engages the raider once weapons free")
	station.grid.set_free(&"", false)
	await _ticks(2)
	var held: int = _gun_shots()
	await _ticks(180)
	assert_eq(_gun_shots(), held, "grid hold stops the guns")
	scene.sim.note_hit(station.get_instance_id(), raider_id)
	await _ticks(2)
	assert_eq(station.grid.free_sides().size(), 1, "a hit on the station itself frees it")


func test_the_guns_leave_an_enemys_ship_without_a_gun_alone() -> void:
	if not await _start():
		return
	var at: Vector3 = _at_mount("W1-Ts", 800.0)
	var shuttle: Combatant = scene.ship(&"ea_shuttle", Factions.RAIDERS, "SHUTTLE", at, {}, 1, true)
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)
	station.grid.set_free(Factions.RAIDERS, true)
	await _ticks(300)
	assert_eq(_gun_shots(), 0, "weapons free, and nobody shoots at the shuttle")
	shuttle.ship.global_position = at + Vector3(0.0, 60000.0, 0.0)
	_raider(at)
	await _ticks(300)
	assert_gt(_gun_shots(), 0, "a fighter in the same place is shot at")


func test_a_twin_turrets_two_guns_take_two_drones_at_different_bearings_each_on_its_own_beat() -> void:
	if not await _start():
		return
	var entry: Dictionary = station.hardpoints.mount("W1-Ts")
	var out: Vector3 = (entry["forward"] as Vector3).normalized()
	var at: Vector3 = entry["position"]
	# Two drones 600 m out of the casemate, one either side of its rest, well inside the arc and nearer it than any other gun.
	var ahead: Combatant = _raider(station.to_world(at + out * 600.0 + Vector3(0.0, 120.0, -260.0), "frame"), "AHEAD")
	var astern: Combatant = _raider(station.to_world(at + out * 600.0 + Vector3(0.0, -120.0, 260.0), "frame"), "ASTERN")
	for drone: Combatant in [ahead, astern]:
		drone.damageable.invulnerable = true
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	var twin: TurretMount = station.grid.mount("W1-Ts")
	assert_gt(twin.twin_slot(), -1, "a twin holds a second gun in the core")
	assert_eq(int(twin.rig_state()["partner"]), twin.twin_slot(), "paired with it")
	# Every volley of each gun as [tick, its barrels 0 to 3]: the second gun's barrels count on from the first's four.
	var volleys: Array = [[], []]
	twin.shot_fired.connect(func(_p: Vector3) -> void:
		var gun: Array = volleys[twin.last_barrel / 4]
		var tick: int = Engine.get_physics_frames()
		if gun.is_empty() or int(gun[-1][0]) != tick:
			gun.append([tick, []])
		(gun[-1][1] as Array).append(twin.last_barrel % 4))
	station.grid.set_free(Factions.RAIDERS, true)
	var ids: Array = [ahead.ship.get_instance_id(), astern.ship.get_instance_id()]
	var state := func(s: int) -> Dictionary: return scene.sim.core.turret_state(s)
	var both := func() -> bool: return (volleys[0] as Array).size() >= 7 and (volleys[1] as Array).size() >= 7
	for i: int in 1200:
		if both.call():
			break
		await _ticks(1)
	assert_true(both.call(), "both guns keep firing")
	var first: int = int(state.call(twin.slot())["target"])
	var second: int = int(state.call(twin.twin_slot())["target"])
	assert_true(ids.has(first) and ids.has(second), "each gun holds one of the drones")
	assert_ne(first, second, "the two guns engage different drones")
	assert_ne(state.call(twin.slot())["azimuth"], state.call(twin.twin_slot())["azimuth"], "each aimed its own way")
	# Each gun on its own beat: a pair every half second, left then right, two bolts a volley.
	for gun: int in 2:
		var shots: Array = volleys[gun]
		for k: int in shots.size():
			(shots[k][1] as Array).sort()
			assert_eq(shots[k][1], [0, 1] if k % 2 == 0 else [2, 3], "gun %d volley %d: one pair, in turn" % [gun + 1, k + 1])
		for k: int in range(2, shots.size()):
			assert_eq(int(shots[k][0]) - int(shots[k - 1][0]), 30, "gun %d volley %d comes half a second after its last" % [gun + 1, k + 1])


func test_the_stations_hull_hides_a_target_from_a_gun() -> void:
	if not await _start():
		return
	# Straight below the aft tower, under the hull: C1-Ts on the tower's top cannot see it.
	var c1_at: Vector3 = _at_mount("C1-Ts", 0.0)
	var below: Combatant = _raider(Vector3(c1_at.x, -900.0, c1_at.z), "BELOW")
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	station.grid.set_free(Factions.RAIDERS, true)
	var c1: TurretMount = station.grid.mount("C1-Ts")
	await _ticks(180)
	assert_eq(int(scene.state(c1)["target"]), 0, "C1-Ts never picks a raider its hull hides")
	assert_eq(int(scene.state(c1)["shots"]), 0)
	var above: Combatant = _raider(_at_mount("C1-Ts", 1200.0), "ABOVE")
	await _ticks(60)
	assert_eq(int(scene.state(c1)["target"]), above.ship.get_instance_id(), "it picks the one in its view")
	assert_true(below.damageable.hull.fraction() >= 0.0)


func test_a_bolt_of_the_stations_side_stops_on_its_hull_without_harm_with_friendly_fire_off() -> void:
	_friendly_fire_backup = Settings.get_value(&"friendly_fire")
	Settings.set_value(&"friendly_fire", false)  # on by default since M7-T47; then the station's side harms it too
	if not await _start():
		return
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	await _ticks(2)
	var whole: float = _health_total()
	# Aft, out of every interceptor's reach, straight down onto the hull.
	var friendly: Projectile = _bolt(Vector3(0.0, 1200.0, 3600.0), Vector3(0.0, -1000.0, 0.0), Factions.EARTH_ALLIANCE)
	await _ticks(90)
	assert_eq(scene.resolver.friendly_stops, 1, "the friendly bolt stopped on the hull")
	assert_false(is_instance_valid(friendly) and not friendly.is_spent(), "and is gone")
	assert_eq(_health_total(), whole, "without harm")
	assert_eq(scene.hits.size(), 0, "no hit was resolved")
	_bolt(Vector3(0.0, 1200.0, 3600.0), Vector3(0.0, -1000.0, 0.0), Factions.RAIDERS)
	await _ticks(90)
	assert_lt(_health_total(), whole, "a raider's bolt there harms a section")


func test_interceptor_pulses_meet_bolts_and_missiles_at_the_hull_at_a_capped_rate_and_never_a_beam() -> void:
	if not await _start():
		return
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	await _ticks(2)
	var over: Vector3 = _at_mount("S2-I", 1100.0)
	var down := Vector3(0.0, -350.0, 0.0)
	_bolt(over, down, Factions.RAIDERS)
	_bolt(over + Vector3(15.0, 0.0, 0.0), down, Factions.RAIDERS, Projectile.KIND_MISSILE)
	await _ticks(3)
	assert_eq(station.grid.free_sides(), PackedStringArray([String(Factions.RAIDERS)]),
			"a shot at the station frees the grid against its side before it lands")
	await _ticks(9)
	assert_gt(_shots()[5], 0, "the interceptors fired pulses once charged (a tenth of a second)")
	assert_eq(_shots()[2], 0, "a pulse takes time to fly out")
	await _ticks(150)
	assert_eq(_shots()[2], 2, "the pulses met the bolt and the missile before they reached the hull")
	assert_eq(_shots()[3], 1, "one of them the missile")
	# A volley once every barrel has recharged: no interceptor fires faster than a pulse each quarter second.
	await _ticks(60)
	for i: int in 30:
		_bolt(over + Vector3(-60.0 + 4.0 * i, 0.0, 0.0), down, Factions.RAIDERS)
	var batteries: Array[TurretMount] = station.grid.of_kind(StationGrid.Kind.INTERCEPTOR)
	var shots_before: Array[int] = []
	for m: TurretMount in batteries:
		shots_before.append(int(scene.state(m)["shots"]))
	var before: int = _shots()[2]
	await _ticks(20)
	for k: int in batteries.size():
		assert_lte(int(scene.state(batteries[k])["shots"]) - shots_before[k], 2,
				"%s fires at most two pulses in a third of a second" % batteries[k].mount_name)
	await _ticks(100)
	assert_gt(_shots()[2] - before, 0, "the volley is engaged")
	# A beam gets through: the interceptors never take one.
	await _ticks(240)
	var whole: float = _health_total()
	var taken: int = _shots()[2]
	var beam := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	scene.bolts.add_child(beam)
	var weapon := WeaponSpec.new()
	weapon.lifetime_s = 0.1
	weapon.damage = 25.0
	weapon.hit_radius_m = Projectile.hit_radius_for(Projectile.KIND_BEAM)
	beam.configure(weapon)
	beam.shooter_id = 1
	beam.faction = Factions.RAIDERS
	# Well clear of the interceptor below, so the beam meets the hull and not a mount.
	beam.fire_beam(over + Vector3(0.0, 0.0, 700.0), over + Vector3(0.0, -2500.0, 700.0), SimClock.now())
	await _ticks(3)
	assert_eq(_shots()[2], taken, "no beam shot down")
	assert_lt(_health_total(), whole, "the beam reached the hull")


func test_an_interceptor_fires_its_barrels_in_turn_and_its_pulses_can_miss() -> void:
	if not await _start():
		return
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	await _ticks(2)
	var s1: TurretMount = station.grid.mount("S1-I")
	var barrels: Array = scene.sim.core.battery_state(s1.slot())
	var muzzles: Array[Vector3] = s1.rig.muzzles
	assert_gte(muzzles.size(), 2, "the interceptor model's barrels")
	assert_eq((barrels[0] as PackedVector3Array).size(), 1 + muzzles.size(), "the trunnion and the muzzles reach the core")
	assert_almost_eq((barrels[0] as PackedVector3Array)[0], s1.trunnion_m, Vector3.ONE * 1e-4, "the trunnion is the model's")
	for k: int in muzzles.size():
		assert_almost_eq((barrels[0] as PackedVector3Array)[k + 1], muzzles[k], Vector3.ONE * 1e-4)
	assert_eq(float((barrels[1] as PackedFloat64Array)[0]), StationGrid.BARREL_RECHARGE_S)
	# A long column of bolts falling on S1-I: its barrels take turns, a pulse every quarter second (Q163).
	var over: Vector3 = _at_mount("S1-I", 900.0)
	for i: int in 40:
		_bolt(over + Vector3(0.0, 40.0 * i, 0.0), Vector3(0.0, -350.0, 0.0), Factions.RAIDERS)
	var order: Array[int] = []
	var fired_at: Array[float] = []
	var starts: Array[Vector3] = []
	var tips: Array[Vector3] = []
	var note := func(at: Vector3) -> void:
		order.append(s1.last_barrel)
		fired_at.append(SimClock.now())
		starts.append(at)
		var s: Dictionary = scene.state(s1)
		s1.turn_to(float(s["azimuth"]), float(s["elevation"]))  # the model as the next frame shows it
		tips.append(s1.rig.barrel_holder(s1.last_barrel).global_transform * s1.rig.barrel_muzzle(s1.last_barrel))
	s1.shot_fired.connect(note)
	await _ticks(130)
	s1.shot_fired.disconnect(note)
	assert_gte(order.size(), 6, "S1-I kept firing")
	var n: int = muzzles.size()
	for k: int in order.size():
		assert_eq(order[k], (k + order[0]) % n if k > 0 else order[0], "the barrels fire in turn")
		# M8-T10: the column falls within metres of the axis, where the mount turns far between barrels, so each start is
		# checked against its own barrel, not against the start before.
		assert_lt(starts[k].distance_to(tips[k]), 0.03, "from the drawn tip of the barrel that fired")
		if k > 0:
			assert_gte(fired_at[k] - fired_at[k - 1], 0.25 - 1e-4, "a quarter second between pulses")
		if k >= n:
			assert_gte(fired_at[k] - fired_at[k - n], StationGrid.BARREL_RECHARGE_S - 1e-4, "a barrel waits for its recharge")
	var r: PackedInt64Array = _shots()
	assert_gt(r[5], r[2], "%d pulses for %d met: some missed and flew on" % [r[5], r[2]])


func test_a_pulse_harms_no_ship_and_no_hull() -> void:
	if not await _start():
		return
	var raider: Combatant = _raider(_at_mount("S1-I", 600.0))
	scene.attach()
	await _ticks(2)
	var whole: float = _health_total()
	var hull_hp: float = raider.damageable.hull.hp
	var from: Vector3 = raider.ship.global_position + Vector3(0.0, 300.0, 0.0)
	# A pulse of the station's side straight down through the raider and on into the station's hull.
	var weapon: WeaponSpec = StationGrid.weapon_of(StationGrid.Kind.INTERCEPTOR)
	scene.sim.core.add_bolt(from, Vector3(0.0, -2000.0, 0.0), Factions.EARTH_ALLIANCE, station.get_instance_id(),
			SimCore.KIND_INTERCEPT, 2.5, 50.0, weapon.bolt_color, BoltMesh.look_for(weapon), 1.0, SimClock.now())
	await _ticks(40)
	assert_eq(raider.damageable.hull.hp, hull_hp, "the raider it flew through is unharmed")
	assert_eq(_health_total(), whole, "the station's hull is unharmed")
	assert_eq(scene.resolver.friendly_stops, 0, "nor is the pulse stopped on the hull as a friendly bolt")


func test_a_mount_worn_down_by_hits_near_it_is_knocked_out_until_repaired() -> void:
	if not await _start():
		return
	var w1: TurretMount = station.grid.mount("W1-Ts")
	var raider: Combatant = _raider(_at_mount("W1-Ts", 1500.0))
	raider.damageable.invulnerable = true  # the heavy cannon beside it would bring it down before the repair is seen
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	station.grid.set_free(Factions.RAIDERS, true)
	await _ticks(300)
	assert_gt(int(scene.state(w1)["shots"]), 0, "W1-Ts fires while whole")
	var entry: Dictionary = station.hardpoints.mount("W1-Ts")
	var whole: float = _health_total()
	var hull_whole: float = station.hull.hp
	var knocked: Array[String] = []
	station.grid.mount_knocked_out.connect(func(n: String) -> void: knocked.append(n))
	# Hits on the hull beside W1-Ts, as the hit resolver lands them: the mount wears down, the hull half as much (M10-T65, Q72).
	for i: int in 3:
		var info := HitInfo.new(station.get_instance_id(), raider.ship.get_instance_id(), Factions.RAIDERS, 120.0,
				station.to_world((entry["position"] as Vector3) + Vector3(5.0, -3.0, 0.0), StationHardpoints.FRAME),
				Vector3.UP, 300.0)
		station.frame_hull.apply_hit(info)
	assert_eq(knocked, ["W1-Ts"] as Array[String], "W1-Ts knocked out once")
	assert_eq(_health_total(), whole, "only the part hit takes it: its section none")
	assert_almost_eq(station.hull.hp, hull_whole - 180.0, 1e-3, "the hull half of each hit")
	assert_true(w1.knocked_out)
	assert_true(bool(scene.sim.core.turret_out(w1.slot())), "the core holds it out")
	assert_true(String(DebugConsole.registry.read("grid.knocked_out")["value"]).contains("W1-Ts KNOCKED OUT"), "the provider says so")
	for part: Node in w1.find_children("Mesh", "MeshInstance3D", true, false):
		assert_not_null((part as MeshInstance3D).material_override, "its model is dark: %s" % part.get_parent().name)
	var shots: int = int(scene.state(w1)["shots"])
	await _ticks(400)
	assert_eq(int(scene.state(w1)["shots"]), shots, "a knocked-out mount does not fire")
	var points: Array = scene.sim.core.grid_points()
	var alive: PackedByteArray = points[3]
	var slots: PackedInt32Array = points[0]
	assert_eq(slots.size(), 17, "every grid mount is a point an attacker can aim at")
	var places: PackedVector3Array = points[2]
	for p: Dictionary in station.grid.sub_points():
		var m: TurretMount = station.grid.mount(p["name"])
		var e: Dictionary = station.hardpoints.mount(p["name"])
		assert_almost_eq((p["position"] as Vector3).distance_to(station.to_world(e["position"], String(e["body"]))), 0.0, 0.5,
				"%s's point is at its hardpoint" % p["name"])
		assert_almost_eq(places[Array(slots).find(m.slot())].distance_to(p["position"]), 0.0, 0.5, "the core agrees on %s" % p["name"])
	assert_eq(alive[Array(slots).find(w1.slot())], 0, "W1-Ts's point is dead")
	assert_false(station.grid.sub_points().filter(func(p: Dictionary) -> bool: return p["name"] == "W1-Ts")[0]["alive"])
	assert_true(station.grid.repair("W1-Ts"))
	assert_false(w1.knocked_out)
	assert_false(bool(scene.sim.core.turret_out(w1.slot())))
	await _ticks(400)
	assert_gt(int(scene.state(w1)["shots"]), shots, "repaired, it fires again")
