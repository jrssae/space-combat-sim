extends TestSteps
## A mine keeps the velocity its ship had and drifts on. Its picture, its warning on the HUD, its place on the radar and its blast are
## where it is, a minute later too: laid by a ship at rest or under way, on the anchor or with the local frame moving, and
## round a planet, where the frame falls with another place than the one the world was laid out on.

const SPEED_UP: float = 8.0
const CRUISER: StringName = &"capital_test_cruiser"
const LAYER_SIDE: StringName = &"drakh"
const MINUTE_S: float = 60.0
## What a mine at the test's speeds covers in two ticks, m: the picture is drawn between two of them.
const NEAR_M: float = 8.0
const KINDS: Array[StringName] = [&"mine_prox", &"mine_energy", &"mine_guided"]

var main: Main = null
var world: WorldFrame = null
var frame_end: FrameEnd = null


# Says when a frame's nodes have all been processed, the mines' pictures filled with them.
class FrameEnd:
	extends Node

	signal reached

	func _process(_delta: float) -> void:
		reached.emit()


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = true
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	add_child_autofree(main)
	world = main.world
	frame_end = FrameEnd.new()
	frame_end.process_priority = 1000
	add_child_autoqfree(frame_end)
	await _ticks(5)
	main.ship.assist_on = false


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	Factions.reset()


func _fly(seconds: float, done: Callable = Callable()) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds - 1e-6 and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


# Where the core has mine `i`, World frame.
func _true(field: MineField, i: int) -> Vector3:
	return field.global_position + (field.rows.info(i)[4] as Vector3)


# Where mine `i` is drawn, World frame: its instance in the buffer its kind's draw was last given.
func _drawn(field: MineField, i: int) -> Vector3:
	var buffer: PackedFloat32Array = RenderingServer.multimesh_get_buffer(field._instances[field.kind_of(i)].multimesh.get_rid())
	var k: int = i * 12
	if buffer.size() < k + 12 or buffer[k] < 0.5:
		return Vector3.INF
	return field.global_position + Vector3(buffer[k + 3], buffer[k + 7], buffer[k + 11])


# Where the radar of a ship of the mines' side has them, by slot.
func _on_radar(field: MineField, faction: StringName) -> Dictionary:
	var found: Array = MineField.radar_contacts(main.ship.global_position, faction, 1.0e6)
	var out: Dictionary = {}
	for k: int in (found[0] as PackedInt64Array).size():
		out[MineField.RADAR_ID_BASE - field.number * MineField.ID_STRIDE - found[0][k]] = found[1][k]
	return out


# One mine of each kind laid 5 km over the player by a ship under way at `speed` against the anchor, all in the battle's field.
func _lay_three(speed: Vector3) -> MineField:
	var field: MineField = MineField.battle(world)
	for k: int in 3:
		assert_eq(field.lay(KINDS[k], main.combatant.faction, main.ship.global_position + Vector3(500.0 * k, 5000.0, 0.0), speed), k)
	return field


# After a minute every mine is `speed` times the time from where it was laid (`from`), and drawn, listed and on the radar there.
func _check_places(field: MineField, from: Array[UniversePos], laid_s: float, speed: Vector3) -> void:
	await frame_end.reached
	var radar: Dictionary = _on_radar(field, main.combatant.faction)
	for i: int in from.size():
		var gone: Vector3 = from[i].offset_to(world.to_universe(_true(field, i)))
		assert_lt(gone.distance_to(speed * (SimClock.now() - laid_s)), NEAR_M, "%s drifts on" % KINDS[i])
		assert_lt(field.position_of(i).distance_to(_true(field, i)), 0.01, "%s: the field's own word for it" % KINDS[i])
		assert_lt(_drawn(field, i).distance_to(_true(field, i)), NEAR_M, "%s: its picture" % KINDS[i])
		assert_lt((radar.get(i, Vector3.INF) as Vector3).distance_to(_true(field, i)), NEAR_M, "%s: its dot" % KINDS[i])


func test_a_mine_of_a_moving_ship_is_drawn_where_it_is_after_a_minute() -> void:
	var speed := Vector3(200.0, 0.0, -30.0)
	var field: MineField = _lay_three(speed)
	var laid_s: float = SimClock.now()
	var from: Array[UniversePos] = []
	for i: int in 3:
		from.append(world.to_universe(_true(field, i)))
	await _fly(MINUTE_S)
	await _check_places(field, from, laid_s, speed)


func test_while_the_world_frame_moves_too() -> void:
	main.ship.linear_velocity = world.rest_velocity() + Vector3(0.0, 0.0, -3000.0)
	await _ticks(4)
	assert_false(world.riding(), "the frame moves with the player")
	var speed := Vector3(200.0, 0.0, -30.0)
	var field: MineField = _lay_three(speed)
	var laid_s: float = SimClock.now()
	var from: Array[UniversePos] = []
	for i: int in 3:
		from.append(world.to_universe(_true(field, i)))
	await _fly(MINUTE_S)
	assert_gt(main.ship.global_position.distance_to(_true(field, 0)), 100000.0, "left far behind")
	await _check_places(field, from, laid_s, speed)


func test_a_mine_at_rest_stays_and_is_drawn_there() -> void:
	var field: MineField = _lay_three(Vector3.ZERO)
	var laid_s: float = SimClock.now()
	var from: Array[UniversePos] = []
	for i: int in 3:
		from.append(world.to_universe(_true(field, i)))
	await _fly(MINUTE_S)
	await _check_places(field, from, laid_s, Vector3.ZERO)


## Round a planet the frame falls with the player, and the station's rail is kilometers a second away from it: a mine laid there
## stays with the ships that fight there.
func test_round_a_planet_a_mine_stays_beside_the_ship_that_laid_it() -> void:
	assert_true(_exec("frame orbit 400").ok)
	await _ticks(5)
	var near: Vector3 = main.ship.global_position + Vector3(0.0, 1000.0, 0.0)
	var field: MineField = MineField.battle(world)
	var i: int = field.lay(&"mine_energy", main.combatant.faction, near, Vector3(20.0, 0.0, 0.0))
	await _fly(MINUTE_S)
	await frame_end.reached
	var away: Vector3 = _true(field, i) - main.ship.global_position
	gut.p("a minute on, round the planet: %s from the ship" % away)
	assert_lt(away.distance_to(Vector3(20.0 * MINUTE_S, 1000.0, 0.0)), 150.0, "it drifts from the ship as it was laid")
	assert_lt(_drawn(field, i).distance_to(_true(field, i)), NEAR_M, "and is drawn there")


## Laid by a ship's own mount, under way: the picture, the blast and its fireball are at the mine.
func test_a_ships_own_mine_goes_off_where_it_is_drawn() -> void:
	var rest: Vector3 = world.rest_velocity()
	var under_way := Vector3(0.0, 0.0, -200.0)
	Factions.table().set_relation(LAYER_SIDE, Factions.RAIDERS, Factions.Relation.HOSTILE)
	var cruiser: CapitalShip = CapitalShip.create(CRUISER, LAYER_SIDE, "DROPPER", rest)
	world.spawn(cruiser, world.to_universe(main.ship.global_position + Vector3(0.0, 4000.0, 0.0)), Basis.IDENTITY)
	cruiser.linear_velocity = rest + under_way
	cruiser.set_course(Vector3.FORWARD, rest + under_way)
	await _ticks(2)
	var field: MineField = MineField.battle(world)
	field.add_layer(cruiser.get_instance_id(), Vector3(0.0, 0.0, 120.0), Vector3(0.0, 0.0, 1.0), MineKinds.ENERGY, MineKinds.laying(MineKinds.ENERGY))
	field.rows.set_layer_trigger(0, 1)
	field.rows.pull_trigger(cruiser.get_instance_id(), 1)
	await _fly(3.0, func() -> bool: return field.mines_laid > 0)
	field.rows.pull_trigger(cruiser.get_instance_id(), 0)
	if field.mines_laid != 1:
		fail_test("its mount dropped %d, not one" % field.mines_laid)
		return
	assert_gt((field.rows.velocity(0) as Vector3).length(), 150.0, "at its ship's speed")
	await _fly(MINUTE_S)
	await frame_end.reached
	assert_lt(_drawn(field, 0).distance_to(_true(field, 0)), NEAR_M, "drawn where it is")
	var went: Array[Vector3] = []
	field.detonated.connect(func(_slot: int, _kind: int, at: Vector3) -> void: went.append(at))
	var last: Vector3 = _true(field, 0)
	field.strike_any(0)
	await _ticks(3)
	assert_eq(went.size(), 1)
	assert_lt(went[0].distance_to(last), NEAR_M, "its blast is at the mine")
	assert_lt((field.velocity_of(0) - rest - (field.rows.velocity(0) as Vector3)).length(), 0.01)
	var fireballs: Array[ExplosionView] = ExplosionView.live(main.effects)
	var flashes: FarFlashes = FarFlashes.of(world)
	var drift: Vector3 = fireballs[0].velocity() if not fireballs.is_empty() else flashes._velocities[0]
	assert_lt((drift - field.velocity_of(0)).length(), 0.5, "and its fireball flies on as the mine did")


## A minefield's guided mine that homed, lost what it chased and stopped: shots meet it there, not at the place it left.
func test_a_guided_mine_that_stopped_elsewhere_is_struck_there() -> void:
	var field: MineField = MineField.spawn_in(world, world.to_universe(main.ship.global_position + Vector3(0.0, 6000.0, 0.0)), true)
	assert_eq(field.build([{"offset": Vector3.ZERO, "faction": LAYER_SIDE, "kind": "mine_guided"}] as Array[Dictionary]), 1)
	Factions.table().set_relation(LAYER_SIDE, main.combatant.faction, Factions.Relation.HOSTILE)
	var home: Vector3 = field.global_position
	assert_eq(StaticRows.position_of(field.row_id(0)), home, "its side steers round it")
	main.ship.reset_to(Transform3D(Basis.IDENTITY, home + Vector3(500.0, 0.0, 0.0)))
	main.ship.linear_velocity = world.rest_velocity()
	await _fly(10.0, func() -> bool: return field.position_of(0).distance_to(field.global_position) > 100.0)
	assert_false(StaticRows.has(field.row_id(0)), "under way, it is no obstacle")
	assert_false(field.can_strike(0), "nor struck at the place it left")
	main.ship.reset_to(Transform3D(Basis.IDENTITY, field.global_position + Vector3(0.0, -20000.0, 0.0)))
	await _fly(5.0, func() -> bool: return bool(field.rows.is_still(0)))
	assert_true(field.can_strike(0), "it stopped")
	await frame_end.reached
	var at: Vector3 = field.position_of(0)
	assert_gt(at.distance_to(field.global_position), 100.0)
	assert_lt(_drawn(field, 0).distance_to(at), 0.01, "drawn where it stopped")
	assert_lt(StaticRows.position_of(field.row_id(0)).distance_to(at), 0.01, "its side steers round it there")
	await _shoot(field.global_position)
	assert_true(field.is_alive(0), "a shot through the place it left meets nothing")
	await _shoot(at)
	assert_false(field.is_alive(0), "one through the place it stopped at sets it off")


# A bolt of the player's side through `at`, and the ticks it takes.
func _shoot(at: Vector3) -> void:
	var bolt: Projectile = (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	main.projectiles.add_child(bolt)
	bolt.configure(WeaponSpec.new())
	bolt.faction = main.combatant.faction
	bolt.launch(at + Vector3(0.0, 0.0, 60.0), Vector3(0.0, 0.0, -600.0), SimClock.now())
	await _ticks(20)


## The mines left behind at another place go when the player is carried off, and a mine laid at the new one is there.
func test_carried_to_another_anchor_the_battles_field_starts_afresh() -> void:
	var field: MineField = _lay_three(Vector3(50.0, 0.0, 0.0))
	assert_true(_exec("frame rail babylon5").ok, "the same rail")
	assert_eq(field.alive_count(), 3, "they stay")
	assert_true(_exec("frame orbit 400").ok)
	assert_eq(field.alive_count(), 0)
	assert_eq(MineField.battle(world), field, "the ships' layers keep their field")
	var laid: MineField = MineField.spawn_in(world, world.to_universe(main.ship.global_position), true)
	laid.build([{"offset": Vector3(0.0, 900.0, 0.0), "faction": main.combatant.faction}] as Array[Dictionary])
	await _fly(5.0)
	assert_lt(laid.position_of(0).distance_to(main.ship.global_position), 1000.0, "a minefield laid round a planet stays there")
	assert_eq(world.return_home(), "")
	assert_eq(laid.alive_count(), 0)
	var slot: int = field.lay(&"mine_energy", main.combatant.faction, main.ship.global_position + Vector3(0.0, 1000.0, 0.0))
	await _ticks(2)
	assert_lt(field.position_of(slot).distance_to(main.ship.global_position), 1100.0)
