extends GutTest
## Lances in flight (M10-T58, Q122): a cannon with a lance weapon fires beam pulses that hit at once, the first hull within
## 1.5 km, with the bolt's damage at the bolt's rate; on the player's own gate (`Projectile.fire_beam`) and on the core's
## cannon kernel (a lance row) alike, through the hit resolver's usual landing. And a Nial flown by its AI pilot opens fire
## only inside that reach.
##
## The first tests step the world by hand in one game tick's order: the cannons fire, the resolver runs.

const DRONE_SCENE: String = "res://tests/fixtures/target_drone.tscn"
const NIAL: String = "res://assets/weapons/nial_fusion.tres"
const DT: float = 1.0 / 60.0
const SPEED_UP: float = 6.0

var world: WorldFrame
var projectiles: Node3D
var resolver: HitResolver
var hits: Array[HitInfo] = []
var _friendly_fire_backup: bool
var _scale_backup: float = 1.0


func before_each() -> void:
	_scale_backup = Engine.time_scale
	_friendly_fire_backup = bool(Settings.get_value(&"friendly_fire"))
	Settings.set_value(&"friendly_fire", false)
	Factions.reset()
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	resolver = HitResolver.new()
	add_child_autofree(resolver)
	resolver.set_physics_process(false)  # the hand-stepped tests call resolve() themselves
	hits.clear()
	resolver.hit_resolved.connect(func(info: HitInfo) -> void: hits.append(info))


func after_each() -> void:
	Engine.time_scale = _scale_backup
	Settings.set_value(&"friendly_fire", _friendly_fire_backup)
	Factions.reset()


func _drone(at: Vector3, faction: StringName = Factions.RAIDERS) -> TargetDrone:
	var drone := (load(DRONE_SCENE) as PackedScene).instantiate() as TargetDrone
	drone.faction = faction
	drone.set_physics_process(false)
	world.spawn(drone, world.to_universe(at))
	return drone


# A cannon with `weapon` on an Earth Alliance drone at the origin, nose down -Z, two muzzles 2 m apart; `own_gate` fires from
# its own gate as the player's does, else it joins the core's cannon kernel as every AI ship's does.
func _cannon(weapon: WeaponSpec, own_gate: bool) -> PulseCannon:
	var body: TargetDrone = _drone(Vector3.ZERO, Factions.EARTH_ALLIANCE)
	var muzzles: Array[Node3D] = []
	for x: float in [-1.0, 1.0]:
		var muzzle := Node3D.new()
		muzzle.position = Vector3(x, 0.0, -4.0)
		body.add_child(muzzle)
		muzzles.append(muzzle)
	var cannon := PulseCannon.new()
	body.add_child(cannon)
	cannon.set_physics_process(false)
	cannon.setup(body, muzzles, projectiles, weapon, own_gate, Factions.EARTH_ALLIANCE)
	cannon.set_physics_process(false)
	assert_eq(cannon.on_kernel(), not own_gate)
	return cannon


# The trigger held, a pilot's pressed anew each tick: one beam a press.
func _hold_trigger(cannon: PulseCannon) -> void:
	var cmd := CombatCommand.new()
	cmd.fire = true
	cmd.fire_pressed = true
	cannon.set_combat_command(cmd)


# One tick, the sim clock moved on by it: the cannon fires (its own gate, or the kernel's step), then the resolver lands the hits.
func _tick(cannon: PulseCannon) -> void:
	SimClock.advance(DT)
	_hold_trigger(cannon)
	if cannon.on_kernel():
		SimCore.for_tree(get_tree()).step_now(DT)
	else:
		cannon.step(SimClock.now())
	resolver.resolve(DT)


func _weapon(interval_s: float = -1.0) -> WeaponSpec:
	var weapon := (load(NIAL) as WeaponSpec).duplicate() as WeaponSpec
	weapon.convergence_range_m = 0.0  # parallel lines, so each muzzle's lance is easy to place
	if interval_s > 0.0:
		weapon.shot_interval_s = interval_s
	return weapon


func test_the_players_lance_hits_at_once_inside_its_reach_with_the_bolts_damage() -> void:
	var cannon: PulseCannon = _cannon(_weapon(), true)
	var target: TargetDrone = _drone(Vector3(-1.0, 0.0, -1400.0))
	var shots: Array[int] = []
	cannon.shot_fired.connect(func(muzzle: int, _at: Vector3) -> void: shots.append(muzzle))
	_tick(cannon)
	assert_eq(shots, [0], "one muzzle fired")
	assert_eq(hits.size(), 1, "and its lance landed in the same tick, 1.4 km away")
	if hits.is_empty():
		return
	assert_eq(hits[0].target_id, target.get_instance_id())
	assert_eq(hits[0].shooter_id, cannon.get_parent().get_instance_id())
	assert_eq(hits[0].damage, 14.0, "the Nial's damage a shot")
	assert_almost_eq(hits[0].applied, 14.0, 1e-6, "landed through the hull's own damage rules")
	assert_almost_eq(target.damageable.hull.hp, target.hull_max - 14.0, 1e-3)
	assert_lt(hits[0].point.z, -1390.0, "on the near side of the target")
	for node: Node in projectiles.get_children():
		assert_true((node as Projectile).is_spent(), "the resolver retired the lance: nothing flies on")
	var draw: BeamDraw = BeamDraw.of(world)
	assert_not_null(draw, "the pulse is drawn")
	if draw != null:
		assert_eq(draw.lance_count(), 1)


func test_the_kernels_lance_hits_at_once_and_is_drawn_to_where_it_struck() -> void:
	var cannon: PulseCannon = _cannon(_weapon(), false)
	var target: TargetDrone = _drone(Vector3(-1.0, 0.0, -1400.0))
	var sim: SimCore = SimCore.for_tree(get_tree())
	_tick(cannon)
	assert_eq(sim.shots_last_tick, 1)
	assert_eq(hits.size(), 1, "an AI ship's lance lands in the tick it fires")
	if hits.is_empty():
		return
	assert_eq(hits[0].target_id, target.get_instance_id())
	assert_eq(hits[0].shooter_id, cannon.get_parent().get_instance_id())
	assert_eq(hits[0].damage, 14.0)
	assert_almost_eq(hits[0].applied, 14.0, 1e-6)
	assert_eq(hits[0].faction, Factions.EARTH_ALLIANCE)
	var draw: BeamDraw = BeamDraw.of(world)
	assert_not_null(draw)
	if draw == null:
		return
	assert_eq(draw.lance_count(), 1, "one pulse drawn")
	var columns: Array = sim.core.bolt_columns()
	var line: PackedVector3Array = draw.lance_line((columns[0] as PackedInt64Array)[0])
	assert_eq(line.size(), 2, "keyed by the lance's row")
	if line.size() == 2:
		assert_almost_eq(line[0], Vector3(-1.0, 0.0, -4.0), Vector3.ONE * 1e-3, "from the muzzle")
		assert_almost_eq(line[1].z, hits[0].point.z, 1e-2, "to where it struck, not its full reach")
	assert_eq(Array(columns[10] as PackedByteArray), [1], "the row is spent")
	sim.sync_now()
	sim.sync_bolts_now()
	assert_eq(sim.owned_bolts(), 0, "and gone at the next sync: no bolt flies")


func test_nothing_past_one_and_a_half_kilometres_is_hit() -> void:
	for own_gate: bool in [true, false]:
		hits.clear()
		var cannon: PulseCannon = _cannon(_weapon(), own_gate)
		var target: TargetDrone = _drone(Vector3(0.0, 0.0, -1520.0))  # its hull ends 3 m nearer, still out of reach
		for i: int in 30:
			_tick(cannon)
		assert_eq(hits.size(), 0, "own gate %s: 1 520 m is out of reach, however long it fires" % own_gate)
		assert_eq(target.damageable.hull.hp, target.hull_max)
		target.global_position = Vector3(0.0, 0.0, -1490.0)
		target.reset_physics_interpolation()
		for i: int in 30:
			_tick(cannon)
		assert_gt(hits.size(), 0, "own gate %s: at 1 490 m it is hit" % own_gate)
		cannon.get_parent().free()
		target.free()


func test_the_first_hull_on_the_line_takes_it_and_a_friend_is_passed() -> void:
	for own_gate: bool in [true, false]:
		hits.clear()
		var cannon: PulseCannon = _cannon(_weapon(), own_gate)
		var friend: TargetDrone = _drone(Vector3(-1.0, 0.0, -300.0), Factions.EARTH_ALLIANCE)
		var near: TargetDrone = _drone(Vector3(-1.0, 0.0, -600.0))
		var far: TargetDrone = _drone(Vector3(-1.0, 0.0, -900.0))
		_tick(cannon)
		assert_eq(hits.size(), 1, "own gate %s: one lance, one hit" % own_gate)
		if not hits.is_empty():
			assert_eq(hits[0].target_id, near.get_instance_id(), "the nearer hostile; the friend in front is not harmed")
		assert_eq(far.damageable.hull.hp, far.hull_max, "it stops there")
		assert_eq(friend.damageable.hull.hp, friend.hull_max)
		for node: Node in [cannon.get_parent(), friend, near, far]:
			node.free()


# Q122: the rate and the damage a shot are the bolts'. The same cannon with the same numbers as a bolt gun fires as often.
func test_it_fires_at_the_bolts_rate_and_drains_the_capacitor_alike() -> void:
	for own_gate: bool in [true, false]:
		var counts: Array[int] = []
		var charges: Array[float] = []
		for lance: bool in [true, false]:
			hits.clear()
			var weapon: WeaponSpec = _weapon()
			if not lance:
				weapon.beam_kind = WeaponSpec.BEAM_NONE
			var cannon: PulseCannon = _cannon(weapon, own_gate)
			var target: TargetDrone = _drone(Vector3(-1.0, 0.0, -1000.0))
			var shots: Array[int] = []
			cannon.shot_fired.connect(func(muzzle: int, _at: Vector3) -> void: shots.append(muzzle))
			for i: int in 120:
				_tick(cannon)
			counts.append(shots.size())
			charges.append(cannon.charge_fraction())
			if lance:
				assert_eq(hits.size(), shots.size(), "own gate %s: every pulse on the line lands, each in its own tick" % own_gate)
				var total: float = 0.0
				for info: HitInfo in hits:
					total += info.applied
				assert_almost_eq(total, 14.0 * float(shots.size()), 1e-3, "14 a pulse")
			cannon.get_parent().free()
			target.free()
			for node: Node in projectiles.get_children():
				node.free()
		assert_eq(counts[0], counts[1], "own gate %s: as many pulses as bolts in two seconds" % own_gate)
		assert_almost_eq(charges[0], charges[1], 1e-6, "and the same charge spent")
		assert_between(counts[0], 14, 21, "ten a second while the capacitor lasts, its recharge after")


# `ticks` of the player's cannon, the first of them with `cmd`, the rest with nothing pressed; the shots fired.
func _step(cannon: PulseCannon, cmd: CombatCommand, ticks: int, again: bool = false) -> int:
	var shots: Array[int] = [0]
	var count := func(_muzzle: int, _at: Vector3) -> void: shots[0] += 1
	cannon.shot_fired.connect(count)
	for i: int in ticks:
		SimClock.advance(DT)
		cannon.set_combat_command(cmd if i == 0 or again else CombatCommand.new())
		cannon.step(SimClock.now())
		resolver.resolve(DT)
	cannon.shot_fired.disconnect(count)
	return shots[0]


func _press() -> CombatCommand:
	var cmd := CombatCommand.new()
	cmd.fire = true
	cmd.fire_pressed = true
	return cmd


func test_a_press_fires_one_beam_however_long_the_button_is_held() -> void:
	var cannon: PulseCannon = _cannon(_weapon(), true)
	assert_true(cannon.fires_by_press())
	assert_eq(_step(cannon, _press(), 60), 1, "one, with the button let go")
	assert_false(cannon.is_beam_lit(), "and it is over by itself")
	var held := CombatCommand.new()
	held.fire = true
	held.fire_held = true
	assert_eq(_step(cannon, _press(), 1), 1)
	assert_true(cannon.is_beam_lit())
	assert_eq(_step(cannon, held, 60, true), 0, "held down it fires no more")
	assert_eq(_step(cannon, _press(), 60), 1, "the next press, the next beam")
	cannon.set_mode(PulseCannonGate.Mode.LINKED)
	assert_eq(_step(cannon, _press(), 60), 2, "linked: one from each muzzle")


func test_a_press_a_moment_early_counts_and_one_without_charge_is_lost() -> void:
	var cannon: PulseCannon = _cannon(_weapon(1.0), true)
	assert_eq(_step(cannon, _press(), 55), 1)
	assert_eq(_step(cannon, _press(), 20), 1, "pressed 0.08 s early, it leaves when the gun is ready")
	assert_eq(_step(cannon, _press(), 80), 0, "pressed long before that, it does not")
	cannon.set_charge_fraction(0.0)
	assert_eq(_step(cannon, _press(), 300), 0, "nothing to fire, and none follows once it has filled up")


func test_a_change_of_mode_and_a_lock_on_the_controls_forget_the_press() -> void:
	var cannon: PulseCannon = _cannon(_weapon(1.0), true)
	var cycle := CombatCommand.new()
	cycle.weapon_next = true
	for cmd: CombatCommand in [cycle, CombatCommand.let_go()]:
		cannon.set_mode(PulseCannonGate.Mode.ALTERNATING)
		cannon.reset_gate()
		assert_eq(_step(cannon, _press(), 55), 1)
		assert_eq(_step(cannon, _press(), 1), 0, "waiting for the gun")
		assert_eq(_step(cannon, cmd, 60), 0)


# The whole chain with the real ship, pilot and tactics: the Nial closes from 3 km, never fires from beyond its reach, and
# its pulses land without the lead a bolt would need.
func test_a_nial_flown_by_its_pilot_fires_only_inside_its_reach_and_hits() -> void:
	var spec: ShipSpec = ShipCatalog.spec_for(&"minbari_nial")
	if spec == null or not FileAccess.file_exists(ShipSpec.ASSET_ROOT.path_join("minbari_nial/hardpoints.json")):
		pending("the minbari_nial asset is not generated")
		return
	resolver.set_physics_process(true)
	Engine.time_scale = SPEED_UP
	await get_tree().process_frame
	var drone := (load(DRONE_SCENE) as PackedScene).instantiate() as TargetDrone
	drone.faction = Factions.RAIDERS
	world.spawn(drone, world.to_universe(Vector3.ZERO))
	var targetable := Targetable.new()
	targetable.display_name = "DRONE"
	targetable.faction = Factions.RAIDERS
	drone.add_child(targetable)
	var nial: Combatant = ShipAssembly.build(spec, world, projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: "NIAL 1",
		ShipAssembly.OPT_FORCE_ASSIST: true,
		ShipAssembly.OPT_AI: true,
	})
	world.spawn(nial.ship, world.to_universe(Vector3(0.0, 0.0, -3000.0)), Basis.looking_at(Vector3.BACK, Vector3.UP))
	nial.driver.brain = BrainFactory.from_behaviour({"type": "ai", "profile": "minbari_fighter"}, UniversePos.new(), 58)["brain"]
	assert_true(nial.cannon.weapon.is_lance())
	var ranges: Array[float] = []
	nial.cannon.shot_fired.connect(func(_muzzle: int, at: Vector3) -> void: ranges.append(at.distance_to(drone.global_position)))
	var most_bolts: int = 0
	var sim: SimCore = SimCore.for_tree(get_tree())
	var ticks: int = 0
	while ticks < 40 * Engine.physics_ticks_per_second and hits.size() < 20:
		await get_tree().physics_frame
		ticks += 1
		most_bolts = maxi(most_bolts, sim.owned_bolts())
	Engine.time_scale = 1.0
	gut.p("nial: %d pulses, %d hits, fired from %.0f to %.0f m" % [ranges.size(), hits.size(),
			ranges.min() if not ranges.is_empty() else -1.0, ranges.max() if not ranges.is_empty() else -1.0])
	assert_true(nial.cannon.on_kernel(), "it fires through the core's cannons")
	assert_gt(ranges.size(), 0, "it fired")
	assert_gte(hits.size(), 20, "and hit the drone")
	if not ranges.is_empty():
		assert_lt(float(ranges.max()), 1500.0 + 10.0, "never from beyond the lance's reach (its tactics alone say 1 800 m)")
	assert_gt(float(hits.size()) / maxf(float(ranges.size()), 1.0), 0.5, "aimed straight at a still target, most pulses land")
	for info: HitInfo in hits:
		assert_eq(info.damage, 14.0)
	assert_lte(most_bolts, 3, "no bolts in flight: each lance is gone the tick it fired")
