class_name BenchCounts
extends RefCounted
## What a battle bench holds, per entity type, and what its weapons did and cost (`BenchRunner` holds one; the `PerfProbe`
## reads `values` every tick). A tick reads only totals the systems already keep; whatever needs a walk over the ships, the
## mounts or the mines is counted once a second.

enum Count { FIGHTERS_NEAR, FIGHTERS_FAR, CAPITALS, TURRETS, INTERCEPTORS, BEAMS, MISSILES, MINES, ASTEROIDS, LAUNCHES, SIDES,
		TIER_CAPITALS }
const NAMES: Array[StringName] = [&"fighters_near", &"fighters_far", &"capitals", &"turrets", &"interceptors", &"beams",
		&"missiles", &"mines", &"asteroids", &"launches", &"sides", &"tier_capitals"]
## The weapons' own costs, in `parts_us`: the guns' and launchers' step (the far capitals' rolls inside it), those rolls alone,
## the beams' step and landing, and the carriers' launch cycle.
const PARTS: Array[String] = ["guns", "far_fire", "beams", "launches"]

## The latest tick's counts, by `Count`; all 0 outside a battle or typical run.
var values: PackedInt64Array = PackedInt64Array()

var _services: GameServices = null
var _ships: BenchShips = null
var _field: BenchField = null
var _sides: int = 0
var _walk_in: int = 0  # ticks until the next walk
var _ticks: int = 0
var _part_us: PackedFloat64Array = PackedFloat64Array()
var _launches_seen: int = 0
var _far_at_reset: PackedInt64Array = PackedInt64Array()
var _mines_at_reset: int = 0


func _init() -> void:
	values.resize(NAMES.size())
	_part_us.resize(PARTS.size())


func begin(services: GameServices, ships: BenchShips, field: BenchField, sides: int) -> void:
	_services = services
	_ships = ships
	_field = field
	_sides = sides
	_walk_in = 0
	_launches_seen = 0
	reset_window()


## The run is over: nothing is counted.
func end() -> void:
	_services = null
	_ships = null
	_field = null
	values.fill(0)


func is_counting() -> bool:
	return _services != null


## The measured window starts: the weapons' totals and costs start over.
func reset_window() -> void:
	_ticks = 0
	_part_us.fill(0.0)
	var guns: CapitalGuns = CapitalGuns.of(_services.world)
	if guns != null:
		guns.reset_stats()
		_far_at_reset = guns.far_readouts()
	var beams: CapitalBeams = CapitalBeams.of(_services.world)
	if beams != null:
		beams.reset_stats()
	_mines_at_reset = _field.mines().total_set_off() if _field.mines() != null else 0
	if TierDirector.current() != null:
		TierDirector.current().reset_costs()


## One tick, before the ships move: the costs are the last tick's.
func tick() -> void:
	if not is_counting():
		return
	_ticks += 1
	var guns: CapitalGuns = CapitalGuns.of(_services.world)
	var beams: CapitalBeams = CapitalBeams.of(_services.world)
	var tier: TierDirector = TierDirector.current()
	var far: int = tier.tier_fighters() if tier != null else 0
	values[Count.FIGHTERS_NEAR] = _services.ships.in_use_count() - far
	values[Count.FIGHTERS_FAR] = far
	values[Count.TIER_CAPITALS] = tier.tier_capitals() if tier != null else 0
	values[Count.LAUNCHES] = _ships.launches - _launches_seen
	_launches_seen = _ships.launches
	values[Count.SIDES] = _sides
	values[Count.ASTEROIDS] = _field.asteroid_count()
	_part_us[3] += float(_ships.launch_us)
	if guns != null:
		values[Count.MISSILES] = guns.missiles_in_flight() + guns.far_readouts()[7]
		_part_us[0] += guns.step_us
		_part_us[1] += guns.far_us()
	if beams != null:
		values[Count.BEAMS] = beams.emitter_count()
		_part_us[2] += beams.step_us + float(beams.land_us)
	_walk_in -= 1
	if _walk_in <= 0:
		_walk_in = SimClock.ticks_per_second()
		_walk(guns)


func _walk(guns: CapitalGuns) -> void:
	values[Count.CAPITALS] = _ships.capitals_in_play()
	values[Count.MINES] = _field.mines().alive_count() if _field.mines() != null else 0
	if guns != null:
		var batteries: int = guns.battery_count()
		var turrets: int = guns.mount_count() - batteries
		for cap: CapitalShip in guns.ships():
			if cap.damageable.hull.destroyed:  # a wreck's mounts stay on the rows, doing nothing
				batteries -= guns.interceptors_of(cap).size()
				turrets -= guns.mounts_of(cap).size()
		values[Count.INTERCEPTORS] = batteries
		values[Count.TURRETS] = turrets


## What the weapons did over the window, the near and the far capitals' together, and what each part cost a tick, us.
func weapons() -> Dictionary:
	if not is_counting():
		return {}
	var out: Dictionary = {"ticks": _ticks, "gun_shots": 0, "missile_launches": 0, "shots_downed": 0, "beam_hits": 0,
			"beam_damage": 0.0, "far_rolls": 0, "far_hits": 0,
			"detonations": (_field.mines().total_set_off() - _mines_at_reset) if _field.mines() != null else 0,
			"tier": TierDirector.current().window_summary() if TierDirector.current() != null else {}}
	var guns: CapitalGuns = CapitalGuns.of(_services.world)
	if guns != null:
		var far: PackedInt64Array = guns.far_readouts()
		for k: int in far.size():
			far[k] -= _far_at_reset[k] if k < _far_at_reset.size() else 0
		out["missile_launches"] = guns.missiles_launched + far[2]
		out["gun_shots"] = guns.shots - guns.missiles_launched + far[1]
		out["shots_downed"] = far[4] + far[5]
		for downed: int in guns.downed:
			out["shots_downed"] = int(out["shots_downed"]) + downed
		out["far_rolls"] = far[0]
		out["far_hits"] = far[3]
	var beams: CapitalBeams = CapitalBeams.of(_services.world)
	if beams != null:
		out["beam_hits"] = beams.landing.hits
		out["beam_damage"] = beams.landing.damage_landed
	var parts: Dictionary = {}
	for k: int in PARTS.size():
		parts[PARTS[k]] = _part_us[k] / float(maxi(_ticks, 1))
	out["parts_us"] = parts
	return out
