extends GutTest
## Mines that arm at a safe distance and take their ship's order, with threads (architecture §17.13): a G'Quan across the seeded
## battle drops its mines before a warship that chases it, which go live once it is clear of them, are made safe and live
## again: every mine alike each tick with one thread and six, and with the AI job threaded and delayed.

const TICKS: int = 780
const SAFE_AT: int = 420
const LIVE_AT: int = 600
## How long the mines take to arm here, s, and how far their ship must have been, m: past the one only the other holds them back.
const ARMS_S: float = 0.5
const CLEAR_M: float = 90.0

var _backup: Dictionary = {}


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	for key: StringName in [&"perf_threads", &"sim_step"]:
		_backup[key] = Settings.get_value(key)


func after_each() -> void:
	for key: StringName in _backup:
		Settings.set_value(key, _backup[key])


func test_the_mines_go_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var one: Dictionary = await _battle(1, &"threaded")
	assert_gt(int(one["laid"]), 0, "it laid")
	assert_gt(int(one["live_at"]), int(ARMS_S * 60.0) + int(one["laid_at"]) + 30, "the distance held them back after their time was over")
	assert_gt(int(one["made_safe"]), 0, "some were made safe")
	for other: Array in [[6, &"threaded"], [6, &"delayed"]]:
		var run: Dictionary = await _battle(other[0], other[1])
		var first: int = -1
		for t: int in TICKS:
			if one["digests"][t] != run["digests"][t]:
				first = t
				break
		assert_eq(first, -1, "%s: every mine alike each tick (first difference at %d)" % [other, first])
		assert_eq(one["events"], run["events"], "%s: the same went off" % [other])


func _battle(threads: int, step: StringName) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	Settings.set_value(&"sim_step", step)
	var fight: Dictionary = await SeededBattle.start(self)
	var world: WorldFrame = fight["world"]
	var centre: Vector3 = (fight["ships"] as Array[Combatant])[0].ship.global_position
	var layer: CapitalShip = _capital(world, &"narn_gquan", Factions.EARTH_ALLIANCE, centre + Vector3(0.0, 0.0, -600.0))
	var chaser: CapitalShip = _capital(world, &"ea_omega", Factions.RAIDERS, centre + Vector3(0.0, 0.0, 1100.0))
	chaser.linear_velocity = Vector3(0.0, 0.0, -30.0)
	chaser.set_course(Vector3.FORWARD, chaser.linear_velocity)
	var field: MineField = MineField.battle(world)
	var numbers: PackedFloat64Array = MineKinds.numbers(MineKinds.ENERGY)
	numbers[2] = ARMS_S
	numbers[7] = CLEAR_M
	field.rows.set_spec(MineKinds.ENERGY, numbers)
	var events: Array = []
	var out: Dictionary = {"digests": [], "events": events, "laid_at": -1, "live_at": -1, "made_safe": 0}
	field.detonated.connect(func(slot: int, _kind: int, _at: Vector3) -> void: events.append([out["digests"].size(), slot]))
	for t: int in TICKS:
		if t == SAFE_AT or t == LIVE_AT:
			MineLayers.make_safe(layer, t == SAFE_AT)
		await get_tree().physics_frame
		out["digests"].append(int(field.rows.digest()))
		var now: PackedInt64Array = MineLayers.standing(layer)
		if out["laid_at"] < 0 and field.mines_laid > 0:
			out["laid_at"] = t
		if out["live_at"] < 0 and now[MineLayers.Standing.LIVE] > 0:
			out["live_at"] = t
		out["made_safe"] = maxi(out["made_safe"], now[MineLayers.Standing.SAFE])
	out["laid"] = field.mines_laid
	await SeededBattle.finish(fight)
	return out


func _capital(world: WorldFrame, type: StringName, faction: StringName, at: Vector3) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, String(type), Vector3.ZERO)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	world.spawn(cap, world.to_universe(at), Basis.IDENTITY)
	cap.set_course(Vector3.FORWARD, Vector3.ZERO)
	cap.damageable.invulnerable = true
	CapitalGuns.of(world).hold(cap, true)
	return cap
