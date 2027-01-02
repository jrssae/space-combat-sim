extends TestSteps
## What GDScript does with a landed batch of hits, for the three who land them: the capitals' beams, the far capitals' bolts, and the
## blasts. Each hands back the same things: writes and events for the damage copies, one summary for each damaged ship, a kill, and a hit it
## left to GDScript. They differ on purpose in one: a disguised ship is found out by a beam or a bolt that hits its own side's friend,
## never by a blast. The native rows are played by a stand-in that hands out one answer.

const HULL: float = 500.0


# Stands in for the native rows: `answer` once, for whoever asks to land.
class Rows:
	extends RefCounted
	var answer: Array = []
	var left: Array = []
	var asked: int = 0

	func land(_at: int, _now_s: float, _friendly_fire: bool, _god_mode: bool) -> Array:
		asked += 1
		return answer

	func land_far(at: int, now_s: float, friendly_fire: bool, god_mode: bool) -> Array:
		return land(at, now_s, friendly_fire, god_mode)

	func far_hit(_index: int) -> Array:
		return left

	func run(_core: Object, _god_mode: bool) -> Array:
		asked += 1
		return answer

	func stats() -> PackedFloat64Array:
		return PackedFloat64Array([1.0, 1.0, 0.0, 0.0, 0.0])

	func last() -> Array:
		return [&"test", Vector3.ZERO, 1, 1]

	func take_kicks() -> Array:
		return [PackedInt64Array(), PackedVector3Array()]

	func land_us() -> float:
		return 1.0


var main: Main
var omega: CapitalShip
var struck: Node3D
var hull: Damageable
var summaries: Array[HitSummary] = []
var taken: Array[HitInfo] = []
var kills: Array[HitInfo] = []
var order: Array[String] = []
var _beam_rows: Object = null
var _batch: Object = null
var _friendly_fire: Variant = null


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_friendly_fire = Settings.get_value(&"friendly_fire")
	Settings.set_value(&"friendly_fire", false)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	add_child_autofree(main)
	await _ticks(2)
	omega = CapitalShip.create(&"ea_omega", &"renegades", "Renegade", main.world.rest_velocity())
	main.world.spawn(omega, main.world.to_universe(main.ship.global_position + Vector3(0.0, 0.0, -9000.0)), Basis.IDENTITY)
	await _ticks(1)
	omega.targetable.disguise_as(Factions.EARTH_ALLIANCE)
	struck = Node3D.new()
	main.world.add_child(struck)
	hull = Damageable.new()
	struck.add_child(hull)
	hull.setup([] as Array[Dictionary], HULL, Factions.EARTH_ALLIANCE)
	summaries.clear()
	taken.clear()
	kills.clear()
	order.clear()
	hull.hits_landed.connect(func(s: HitSummary) -> void:
		summaries.append(s)
		order.append("summary at %d" % roundi(hull.hull.hp)))
	hull.hit_taken.connect(func(info: HitInfo) -> void:
		taken.append(info)
		order.append("left"))
	hull.destroyed.connect(func(info: HitInfo) -> void:
		kills.append(info)
		order.append("kill"))
	_beam_rows = CapitalBeams.of(main.world)._rows
	_batch = BlastResolver.batch()


func after_each() -> void:
	CapitalBeams.of(main.world)._rows = _beam_rows
	BlastResolver._batch = _batch
	Settings.set_value(&"friendly_fire", _friendly_fire)


# The writes that leave the hull with `hp`, and one ship's summary: 40 points carried, 30 removed, by the Omega.
func _writes(hp: float) -> PackedFloat64Array:
	return PackedFloat64Array([0.0, hull.hull.id, 0.0, hp, 0.0, 0.0])


func _columns() -> Array:
	var none := PackedInt32Array([0, 0])
	var faction: int = (SimCore.current().core.factions() as Array).find(&"renegades")
	return [PackedInt64Array([hull.get_instance_id()]), PackedInt64Array([struck.get_instance_id()]),
			PackedInt64Array([omega.get_instance_id()]), PackedInt32Array([2]), PackedFloat64Array([40.0]), PackedFloat64Array([30.0]),
			PackedVector3Array([Vector3.ONE]), PackedInt32Array([0, 1]), PackedInt64Array([omega.get_instance_id()]),
			PackedInt32Array([faction]), none, PackedInt32Array(), none, PackedInt32Array(), PackedFloat64Array()]


# A kill's or a left hit's own numbers, as the native half names them.
func _hit() -> Dictionary:
	return {"hit": 0, "target": hull.get_instance_id(), "body": struck.get_instance_id(), "shooter": omega.get_instance_id(),
			"damage": 25.0, "applied": 20.0, "point": Vector3.ZERO, "volume": 3, "centre": Vector3(0.0, 0.0, 5.0),
			"place": Vector3.ZERO, "faction": &"renegades"}


# The step's hits as the beams' rows report them: one, by the Omega's first emitter.
func _beam_step() -> Array:
	return [PackedInt32Array([0]), PackedInt64Array([hull.get_instance_id()]), PackedInt64Array([struck.get_instance_id()]),
			PackedVector3Array([Vector3.ZERO]), PackedInt32Array([3]), PackedFloat64Array([25.0])]


func _land_beams(kill: bool, left: bool) -> CapitalBeams:
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	var rows := Rows.new()
	rows.answer = [1, _writes(HULL - 30.0), PackedFloat64Array(), _columns(), _hit() if kill else {},
			_hit() if left else {}, PackedInt64Array([omega.get_instance_id()]), 2, 40.0]
	beams._rows = rows
	beams.reset_stats()
	beams.landing.land(1, rows.land, beams._info.bind(_beam_step()))
	assert_eq(rows.asked, 1, "one batch")
	assert_eq(beams.landing.batches_last, 1)
	return beams


func _land_far(kill: bool, left: bool) -> FarCapitalFire:
	var far := FarCapitalFire.new()
	var rows := Rows.new()
	rows.answer = [1, _writes(HULL - 30.0), PackedFloat64Array(), _columns(), _hit() if kill else {},
			_hit() if left else {}, PackedInt64Array([omega.get_instance_id()]), 2, 40.0]
	rows.left = [0, hull.get_instance_id(), struck.get_instance_id(), Vector3.ZERO, 3, 25.0, omega.get_instance_id()]
	far.landing.land(1, rows.land_far, far._info.bind(rows))
	assert_eq(rows.asked, 1, "one batch")
	assert_eq(far.landing.batches_last, 1)
	return far


func _land_blast(kill: bool, left: bool) -> void:
	var rows := Rows.new()
	rows.answer = [true, _writes(HULL - 30.0), PackedFloat64Array(), _columns(), _hit() if kill else {}, _hit() if left else {},
			PackedInt64Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedVector3Array()]
	BlastResolver._batch = rows
	BlastResolver._drive()
	assert_eq(rows.asked, 1, "one batch")


func _check_summary(cause: StringName) -> void:
	assert_eq(summaries.size(), 1, "the damaged ship hears of it once")
	assert_eq(summaries[0].cause, cause)
	assert_eq(summaries[0].hits, 2)
	assert_eq(summaries[0].factions, [&"renegades"] as Array[StringName], "the attackers' factions have their names")
	assert_eq(order[0], "summary at 470", "the writes come first")


func _check_kill(cause: StringName, facing: Vector3) -> void:
	assert_eq(kills.size(), 1, "the kill is announced once")
	var info: HitInfo = kills[0]
	assert_eq([info.cause, info.target_id, info.shooter_id, info.faction, info.volume],
			[cause, struck.get_instance_id(), omega.get_instance_id(), &"renegades", 3])
	assert_eq([info.damage, info.applied, info.point], [25.0, 20.0, Vector3.ZERO])
	assert_almost_eq(info.normal, facing, Vector3.ONE * 1e-5)
	assert_eq(order, ["summary at 470", "kill"] as Array[String])


func _check_left(cause: StringName, facing: Vector3) -> void:
	assert_eq(taken.size(), 1, "the hit the batch left lands on the hull itself")
	var info: HitInfo = taken[0]
	assert_eq([info.cause, info.target_id, info.shooter_id, info.faction, info.volume, info.applied],
			[cause, struck.get_instance_id(), omega.get_instance_id(), &"renegades", 3, 25.0])
	assert_almost_eq(info.normal, facing, Vector3.ONE * 1e-5)
	assert_almost_eq(hull.hull.hp, HULL - 25.0, 1e-9, "the store's own hull was whole: the answer was made up")
	assert_eq(order[0], "summary at 470", "after the batch before it")


# From the struck point back along the beam to its lens.
func _beam_facing() -> Vector3:
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	return (omega.global_transform * (beams._mounts[0]["position"] as Vector3)).normalized()


func test_a_batch_of_beam_hits() -> void:
	assert_true(omega.targetable.is_disguised())
	var beams: CapitalBeams = _land_beams(true, false)
	_check_summary(HitInfo.CAUSE_BEAM)
	_check_kill(HitInfo.CAUSE_BEAM, _beam_facing())
	assert_false(omega.targetable.is_disguised(), "a beam on its own side's friend finds the ship out")
	assert_eq([beams.landing.hits, beams.landing.damage_landed, beams.landing.deferred], [2, 40.0, 0])


func test_a_beam_hit_the_batch_left() -> void:
	var beams: CapitalBeams = _land_beams(false, true)
	_check_left(HitInfo.CAUSE_BEAM, _beam_facing())
	assert_eq([beams.landing.hits, beams.landing.damage_landed, beams.landing.deferred], [3, 65.0, 1])


func test_a_batch_of_far_bolts() -> void:
	var far: FarCapitalFire = _land_far(true, false)
	_check_summary(HitInfo.CAUSE_BOLT)
	_check_kill(HitInfo.CAUSE_BOLT, Vector3.ZERO)
	assert_false(omega.targetable.is_disguised(), "a bolt on its own side's friend finds the ship out")
	assert_eq([far.landing.hits, far.landing.damage_landed, far.landing.deferred], [2, 40.0, 0])


func test_a_far_bolt_the_batch_left() -> void:
	var far: FarCapitalFire = _land_far(false, true)
	_check_left(HitInfo.CAUSE_BOLT, Vector3.ZERO)
	assert_eq([far.landing.hits, far.landing.damage_landed, far.landing.deferred], [3, 65.0, 1])


func test_a_hit_left_on_a_friend_stops_there_but_a_blast_hurts_anyone() -> void:
	hull.faction = &"renegades"
	var beams: CapitalBeams = _land_beams(false, true)
	assert_eq([taken.size(), beams.landing.hits], [0, 2], "the line stops on a hull its side may not hurt")
	var far: FarCapitalFire = _land_far(false, true)
	assert_eq([taken.size(), far.landing.hits], [0, 2])
	_land_blast(false, true)
	assert_eq(taken.size(), 1)


func test_a_batch_of_blast_hits_keeps_its_shooter_s_disguise() -> void:
	_land_blast(true, false)
	_check_summary(HitInfo.CAUSE_BLAST)
	_check_kill(HitInfo.CAUSE_BLAST, Vector3(0.0, 0.0, 1.0))
	assert_true(omega.targetable.is_disguised(), "a blast gives nobody away")


func test_a_blast_hit_the_batch_left() -> void:
	_land_blast(false, true)
	_check_left(HitInfo.CAUSE_BLAST, Vector3(0.0, 0.0, 1.0))
	assert_true(omega.targetable.is_disguised(), "a blast gives nobody away")


func test_a_real_blast_of_a_disguised_ship_on_its_friend_keeps_the_disguise() -> void:
	var player: Damageable = Damageable.of(main.ship)
	var log: Array[HitInfo] = BlastHits.of(player)
	player.respects_god_mode = false
	SimCore.for_tree(get_tree()).sync_now()
	var spec: BlastSpec = BlastTable.spec(&"missile")
	BlastResolver.set_off(spec, main.ship.global_position + Vector3(0.0, 0.0, 12.0), &"renegades", omega.get_instance_id())
	assert_eq(log.size(), 1, "the blast reaches the player")
	assert_eq(log[0].shooter_id if not log.is_empty() else 0, omega.get_instance_id())
	assert_true(omega.targetable.is_disguised())
