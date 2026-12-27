extends Node
## Flies balance fights (`BalanceFights`) headless in the real main scene: each side a fleet of the game's own (`FleetSpawner`), flown
## by its captains and pilots, in open space far from Babylon 5 or beside it; the player is a neutral bystander. One JSON line a
## fight and seed goes to `out`. Started by `scripts/balance_fights.sh`; arguments after `--`:
##   only=<id>[,<id>...]  seeds=<n>|<from>-<to> (places in the row's own list)  out=<file>  limit=<s>  debug=1 (what the first fighters do)
##   table=<file>[,<file>...]  flies nothing: judges the results in those files against the bars and writes `out` as CSV
##
## A side is out when none of its warships fights on (destroyed, disabled, away, or giving up); a side of fighters alone when all are
## lost, or half of them and it was not told to press. A side whose warship has no guns can be judged by its fighters too (`wings_decide`). The fight then goes on until those giving up are lost or away, `CHASE_S` at most.

const EMPTY_PATH: String = "res://tests/fixtures/scenarios/capital_duel.json"
## Open space: this far from Babylon 5, m. A fight beside it starts the player `ASIDE_M` off.
const FAR_AT: Array[float] = [60000.0, -20000.0, 60000.0]
const AHEAD_M: float = 14000.0
const ASIDE_M: float = 12000.0
const ABREAST_M: float = 2600.0
const CHASE_S: float = 300.0
const TRACK_S: float = 30.0
## Where a moored station's enemies come from, by seed: how far above its level, degrees, and this much farther round it each time.
const POST_SLOPES_DEG: Array[float] = [0.0, 35.0, -35.0, 60.0, -60.0]
const POST_BEARING_RAD: float = 1.3
## Where the enemies of a group of platforms come from, by seed: how far above its level, degrees, and this much farther round it each time.
const PLATFORM_SLOPES_DEG: Array[float] = [0.0, 35.0, -35.0, 60.0, -60.0]
const PLATFORM_BEARING_RAD: float = 1.3
const VITAL: Array[StringName] = [&"bridge", &"reactor", &"fuel", &"magazine"]
const SIDES: Array[String] = ["a", "b"]

var opts: Dictionary = {"only": "", "seeds": "", "out": "", "limit": "0", "table": "", "debug": "0"}
var main: Main
var station: Station
var row: Dictionary = {}
var t0: float = 0.0
var factions: Array[StringName] = []
var caps: Array[Dictionary] = []  # each warship: {ship, side, type, title, ...what became of it}
var small: Dictionary = {}  # "a" / "b" -> {at_start, lost, civilians_lost}
var marks: Dictionary = {}
var track: Array = []
var reach: Array = []  # a fight with platforms, one entry a second: [its foe from their middle, m, how many reach it]
# The captains' numbers as the game reads them, and the share of its guns' reach a captain keeps in them.
var _brain: Dictionary = CapitalData.table("capital_brain")
var _share: float = _brain["engage_share"]


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.contains("="):
			opts[arg.get_slice("=", 0)] = arg.get_slice("=", 1)
	_run.call_deferred()


func _run() -> void:
	var rows: Variant = BalanceFights.read()
	if rows is String:
		push_error(rows as String)
		get_tree().quit(1)
		return
	if not String(opts["table"]).is_empty():
		_table(rows as Array[Dictionary])
		get_tree().quit()
		return
	Settings.set_value(&"tier_radius_m", 60000.0)  # every ship a real body
	DebugConsole.flags.invulnerable = true
	var only: PackedStringArray = String(opts["only"]).split(",", false)
	for fight: Dictionary in rows as Array[Dictionary]:
		if fight.has("waits") or not only.is_empty() and not only.has(fight["id"]):
			continue
		for seed_value: int in _seeds(fight):
			row = fight
			await _fly(seed_value)
	get_tree().quit()


func _seeds(fight: Dictionary) -> Array[int]:
	var all: Array[int] = BalanceFights.seeds_of(fight)
	var asked: String = opts["seeds"]
	if asked.is_empty():
		return all
	var from: int = int(asked.get_slice("-", 0))
	var to: int = int(asked.get_slice("-", asked.get_slice_count("-") - 1))
	return all.slice(from - 1, to)


# --- one fight -----------------------------------------------------------------------------------------------------------


func _fly(seed_value: int) -> void:
	var wall: int = Time.get_ticks_msec()
	var limit: float = float(opts["limit"]) if float(opts["limit"]) > 0.0 else float(row.get("limit_s", BalanceFights.LIMIT_S))
	SimClock.reset()
	ContactScan.invalidate()
	caps = []
	track = []
	reach = []
	marks = {}
	small = {"a": {"at_start": 0, "lost": 0, "civilians_lost": 0}, "b": {"at_start": 0, "lost": 0, "civilians_lost": 0}}
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = String(row["scenario"]) if row.has("scenario") else _scenario()
	main.scenario_seed = seed_value
	get_tree().root.add_child(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	main.combatant.damageable.invulnerable = true
	var found: Array[Node] = main.find_children("*", "Station", true, false)
	station = found[0] as Station if not found.is_empty() else null
	if not row.has("scenario"):
		for c: Combatant in main.ships.alive():
			if c != main.combatant:
				main.ships.release(c)
		_place(seed_value)
	main.services.director.ship_destroyed.connect(_on_small_lost)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_press()
	if _post_type() != &"":
		_send_at_post()
	_pace(int(row.get("speed", BalanceFights.SPEED)))
	t0 = SimClock.now()
	if station != null:
		station.damage.disabled.connect(func() -> void: _mark("station_disabled_s"))
		station.damage.destroyed.connect(func(section: String) -> void: marks.get_or_add("station_blew", section))
	for i: int in 2:
		small[SIDES[i]]["at_start"] = _fighters(i).size()
	var next_track: float = 0.0
	var next_reach: float = 0.0
	while _now() < limit and not _is_over():
		if _now() >= next_track:
			next_track += TRACK_S
			track.append(_sample())
			if opts["debug"] == "1":
				_debug()
		if _now() >= next_reach and not _platforms().is_empty():
			next_reach += 1.0
			_sample_reach()
		await get_tree().physics_frame
	_store(seed_value, _result(seed_value, limit), wall)
	await _close()


# debug=1: what each side's first fighter does and what hull its others have left, where each warship stands (in the station's axes
# beside one), its guns' targets and shots, and what the station has left, to the log.
func _debug() -> void:
	for cap: Dictionary in caps:
		var ship: CapitalShip = cap["ship"] if is_instance_valid(cap["ship"]) else null
		if ship != null:
			var at: Vector3 = station.global_transform.affine_inverse() * ship.global_position if station != null else ship.global_position
			print("%.0f s %s at %s, bow %s, hull %.2f, %s" % [_now(), cap["type"], at.round(), (-ship.global_basis.z).snappedf(0.01),
					ship.damageable.hull.fraction(), ship.linear_velocity - main.world.rest_velocity()])
			print("  its captain: %s; its helm: %s" % [CapitalBrains.of(main.world).brain_state(ship), ship.helm_state()])
			_debug_guns(ship)
	if station != null:
		print("%.0f s station: %s; %s; grid %s" % [_now(), station.hull.hp, station.sections.describe(), station.grid.readouts()])
	for i: int in 2:
		for c: Combatant in _fighters(i).slice(0, 1):
			print("%.0f s %s at %s, %s m/s, nose %s: %s" % [_now(), c.display_name, _from_foe(c), c.ship.linear_velocity - main.world.rest_velocity(), -c.ship.global_basis.z, " | ".join(DebugConsole.registry.execute_tokens(["ai", c.display_name]).lines)])


func _debug_guns(ship: CapitalShip) -> void:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	for index: int in guns.mounts_of(ship):
		var s: Dictionary = guns.state(index)
		var target: Object = instance_from_id(int(s["target"])) if int(s["target"]) != 0 else null
		var hull: Damageable = Damageable.of(target as Node3D) if target is Node3D else null
		print("  gun %s: shots %s, works %s, target hull %s" % [s["mount"].get("name", index), s["shots"], s["works"], "none" if hull == null else str(hull.hull.fraction())])
	print("  free sides %s, all guns' rounds %s, foes' hulls %s" % [ship.mooring.free_sides() if ship.mooring != null else [], guns.readouts(),
			_fighters(1).map(func(c: Combatant) -> float: return snappedf(c.damageable.hull.fraction(), 0.01))])


func _from_foe(c: Combatant) -> Vector3:
	return c.ship.global_position - (caps[0]["ship"] as CapitalShip).global_position if not caps.is_empty() and is_instance_valid(caps[0]["ship"]) else Vector3.ZERO


# An empty scene with the two sides at war: the scenario is written to `user://`, its own in each process.
func _scenario() -> String:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EMPTY_PATH))
	if not _is_at_station():
		data["anchor"]["at"] = FAR_AT
	data["player"]["faction"] = String(Factions.NEUTRAL)
	factions = _factions()
	data["relations"] = [{"a": String(factions[0]), "b": String(factions[1]), "relation": "hostile", "open": true}]
	var path: String = "user://balance_%d.json" % OS.get_process_id()
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	return path


func _is_at_station() -> bool:
	return (row.get("start", {}) as Dictionary).has("station")


func _factions() -> Array[StringName]:
	if not row.has("fleets"):
		return [StringName(row["a"]["faction"]), StringName(row["b"]["faction"])]
	var own: Dictionary = FleetData.load_fleet(StringName(row["fleets"][0]))
	var enemy: Dictionary = FleetData.load_fleet(StringName(row["fleets"][1]))
	return [own["faction"], FleetSandbox.enemy_faction(own["faction"], enemy["faction"])]


func _pace(speed: int) -> void:
	Engine.physics_ticks_per_second = 60 * speed
	Engine.time_scale = float(speed)
	Engine.max_physics_steps_per_frame = maxi(8, speed)


func _place(seed_value: int) -> void:
	var start: Dictionary = row.get("start", {})
	var varied: Vector3 = BalanceFights.STARTS[(seed_value - 1) % BalanceFights.STARTS.size()]
	var gap: float = float(start.get("gap_m", varied.x))
	_brain["engage_share"] = start.get("engage_share", _share)
	var yaw: Vector2 = Vector2.ZERO if start.get("facing", false) else Vector2(varied.y, varied.z)
	var spawner: FleetSpawner = FleetSpawner.attach(main.services)
	var platforms: Dictionary = _platforms()
	if not platforms.is_empty():
		_place_at_platforms(spawner, platforms, gap, seed_value, varied)
		return
	if _is_at_station():
		_place_at_station(spawner, String(start["station"]), float(start["range_m"]), seed_value)
		return
	if _post_type() != &"":
		_place_at_post(spawner, seed_value, varied)
		return
	var mid: Vector3 = main.ship.global_position + Vector3(0.0, 0.0, -AHEAD_M)
	# Fixed starts still differ by seed: the far side stands a few degrees off the line.
	var line: Vector3 = Vector3.RIGHT.rotated(Vector3.UP, deg_to_rad(3.0 * (seed_value - 3)) if start.has("gap_m") else 0.0)
	for i: int in 2:
		var toward: Vector3 = line if i == 0 else -line
		_add(spawner, i, mid - toward * gap * 0.5, toward.rotated(Vector3.UP, -deg_to_rad(yaw[i])), bool(start.get("facing", false)) and row.has("fleets"), yaw[i])


# The station built as a capital hull that is side a, or "".
func _post_type() -> StringName:
	for line: Dictionary in (row.get("a", {}) as Dictionary).get("capitals", []):
		if ShipCatalog.is_station(StringName(line["type"])):
			return StringName(line["type"])
	return &""


# Side a's moored station, and side b coming at it: as far off its hull and with its bows turned as the seed says, and from a bearing and a
# height of the seed's own, since a station's guns must answer all round.
func _place_at_post(spawner: FleetSpawner, seed_value: int, varied: Vector3) -> void:
	var at: Vector3 = main.ship.global_position + Vector3(0.0, 0.0, -AHEAD_M)
	var post: CapitalShip = CapitalShip.create(_post_type(), factions[0], "POST", main.world.rest_velocity())
	main.world.spawn(post, main.world.to_universe(at))
	_watch(post, 0)
	var slope: float = deg_to_rad(POST_SLOPES_DEG[(seed_value - 1) % POST_SLOPES_DEG.size()])
	var toward: Vector3 = Vector3.RIGHT.rotated(Vector3.BACK, slope).rotated(Vector3.UP, POST_BEARING_RAD * seed_value)
	var reach: float = maxf(post.half_extents().x, post.half_extents().z)
	_add(spawner, 1, at + toward * (reach + varied.x), (-toward).rotated(Vector3.UP, -deg_to_rad(varied.z)), false, varied.z)


# Side a's line of platforms, {} for a side of ships.
func _platforms() -> Dictionary:
	for line: Dictionary in (row.get("a", {}) as Dictionary).get("capitals", []):
		if ShipCatalog.is_platform(StringName(line["type"])):
			return line
	return {}


# Side a's platforms as the game lays them out, and side b `gap` m off their middle, from a bearing and a height of the seed's own and with
# its bows turned as the seed says.
func _place_at_platforms(spawner: FleetSpawner, line: Dictionary, gap: float, seed_value: int, varied: Vector3) -> void:
	var at: Vector3 = main.ship.global_position + Vector3(0.0, 0.0, -AHEAD_M)
	var entry: Dictionary = {"type": line["type"], "faction": String(factions[0]), "name": "PLATFORM", "count": line["count"]}
	entry.merge(line.get("mesh", {}))
	for ship: CapitalShip in PlatformMesh.spawn(main.world, entry, main.world.to_universe(at)):
		_watch(ship, 0)
	var slope: float = deg_to_rad(PLATFORM_SLOPES_DEG[(seed_value - 1) % PLATFORM_SLOPES_DEG.size()])
	var toward: Vector3 = Vector3.RIGHT.rotated(Vector3.BACK, slope).rotated(Vector3.UP, PLATFORM_BEARING_RAD * seed_value)
	_add(spawner, 1, at + toward * gap, (-toward).rotated(Vector3.UP, -deg_to_rad(varied.z)), false, varied.z)


# Side b alone, `range_m` off the hull of Babylon 5 on the side asked for, its bow at it; the seed moves it aside.
func _place_at_station(spawner: FleetSpawner, side: String, range_m: float, seed_value: int) -> void:
	var half: Vector3 = station.half_extent
	var aside: float = 400.0 * (seed_value - 3)
	var spot: Vector3 = {"ahead": Vector3(aside, 0.0, -half.z - range_m), "abeam": Vector3(half.x + range_m, 0.0, aside * 4.0),
			"astern": Vector3(aside, 0.0, half.z + range_m)}.get(side, Vector3.ZERO)
	if side == "over":
		spot = (station.hardpoints.mount("S3-H")["position"] as Vector3) + Vector3(aside, range_m, 0.0)
	var at: Vector3 = station.to_world(spot, StationHardpoints.FRAME)
	var middle: Vector3 = station.to_world(Vector3(aside, 0.0, spot.z) if side == "over" else Vector3.ZERO, StationHardpoints.FRAME)
	main.ship.reset_to(Transform3D(Basis.IDENTITY, station.to_world(Vector3(-half.x - ASIDE_M, 0.0, 0.0), StationHardpoints.FRAME)))
	var forward: Vector3 = station.global_basis.z if side == "over" else middle - at
	_add(spawner, 1, at, forward, false)


func _add(spawner: FleetSpawner, side: int, at: Vector3, forward: Vector3, closing: bool, yaw_deg: float = 0.0) -> void:
	var fleet: Variant = FleetData.load_fleet(StringName(row["fleets"][side])) if row.has("fleets") else _fleet(row[SIDES[side]], SIDES[side], yaw_deg)
	if fleet is String:
		push_error("%s: %s" % [row["id"], fleet])
		return
	var group: FleetGroup = spawner.add({"fleet": fleet, "faction": factions[side], "at": main.world.to_universe(at), "forward": forward,
			"arrive": FleetData.PLACED, "at_s": 0.0, "closing": closing, "mines": true})
	if closing:
		spawner.set_off()
	for k: int in group.capitals.size():
		_watch(group.capitals[k], side)


# A side of the row as `FleetData` reads one: its warships abreast of the line to the enemy, whatever way their bows point (`yaw_deg`), its
# fighters ahead of them.
func _fleet(side: Dictionary, title: String, yaw_deg: float) -> Variant:
	var lines: Array = []
	for line: Dictionary in side.get("capitals", []):
		for k: int in int(line["count"]):
			lines.append({"type": line["type"], "fighters": int(line.get("fighters", 0))})
	for k: int in lines.size():
		var at: Vector3 = Vector3(ABREAST_M * (k - 0.5 * (lines.size() - 1)), 0.0, 0.0).rotated(Vector3.UP, deg_to_rad(yaw_deg))
		lines[k]["offset"] = [at.x, at.y, at.z]
	var wings: Array = []
	for line: Dictionary in side.get("wings", []):
		var civilian: bool = ShipCatalog.is_civilian(StringName(line["type"]))
		wings.append({"type": line["type"], "count": int(line["count"]), "offset": [0.0, 500.0 if not lines.is_empty() and not civilian else 0.0,
				0.0 if lines.is_empty() else (1800.0 if civilian else -1500.0)]})
	for line: Dictionary in lines:
		if int(line["fighters"]) < 0:
			line.erase("fighters")
	return FleetData.from_data({"id": title, "name": "Side %s" % title, "text": "A balance fight.", "faction": side["faction"], "capitals": lines,
			"wings": wings}, "%s.%s" % [row["id"], title])


# The wings of a side told to press never give a warship up.
func _press() -> void:
	for i: int in 2:
		if row.has(SIDES[i]) and bool((row[SIDES[i]] as Dictionary).get("press", false)):
			for c: Combatant in _fighters(i):
				var wing: Wing = main.services.wings.wing_named(str(c.ship.get_meta(FleetWings.WING_META, c.get_meta(FleetWings.WING_META, ""))))
				if wing != null:
					wing.press = true


# Fighters that escort a carrier hold their post beside it. Against a moored station they are sent at it, as a raid is.
func _send_at_post() -> void:
	var post: CapitalShip = caps[0]["ship"]
	for c: Combatant in _fighters(1):
		var pilot: AiPilot = WingBriefing.pilot_of(c)
		if pilot != null:
			pilot.context.guard_name = ""
			pilot.context.objective_name = post.targetable.display_name


# --- what happens --------------------------------------------------------------------------------------------------------


func _watch(cap: CapitalShip, side: int) -> void:
	var d: Dictionary = {"ship": cap, "side": side, "type": cap.type_id, "how": "", "taken": {}, "lost": []}
	caps.append(d)
	cap.damage.section_changed.connect(func(section: String, state: int) -> void:
		if state >= CapitalSection.State.DISABLED:
			d["lost"].append([snappedf(_now(), 0.1), section, cap.damage.sections[section].kind]))
	cap.damage.blew.connect(func(section: String) -> void: _out(d, "blew: " + String(cap.damage.sections[section].kind)))
	cap.damage.disabled.connect(func() -> void:
		_out(d, "disabled: " + ("bridge" if not cap.damage.has_bridge() else "reactor" if cap.damage.reactor_shut_down() else "hull")))
	cap.damageable.destroyed.connect(func(info: HitInfo) -> void: _out(d, "destroyed: " + String(info.cause if info != null else &"?")))
	cap.damageable.damaged.connect(func(info: HitInfo, applied: float) -> void: _took(d, String(info.cause), applied))
	cap.damageable.hits_landed.connect(func(summary: HitSummary) -> void: _took(d, String(summary.cause), summary.applied))
	CapitalBrains.of(main.world).withdrew.connect(func(ship: CapitalShip, via: StringName) -> void:
		if ship == cap:
			_out(d, "away: " + String(via)))


static func _took(d: Dictionary, cause: String, applied: float) -> void:
	d["taken"][cause] = float(d["taken"].get(cause, 0.0)) + applied


# The first thing that puts a warship out of the fight; `off_s` is when it gave up, if it did before.
func _out(d: Dictionary, how: String) -> void:
	if String(d["how"]).is_empty():
		d["how"] = how
		d["out_s"] = snappedf(_now(), 0.1)
		d["hull"] = _hull(d["ship"])


func _on_small_lost(c: Combatant, _info: HitInfo) -> void:
	for i: int in 2:
		if c.faction == factions_now()[i]:
			small[SIDES[i]]["civilians_lost" if ShipCatalog.is_civilian(main.ships.type_of(c)) else "lost"] += 1


func factions_now() -> Array[StringName]:
	return _factions()


func _now() -> float:
	return SimClock.now() - t0


func _mark(key: String) -> void:
	if not marks.has(key):
		marks[key] = snappedf(_now(), 0.1)


static func _hull(cap: CapitalShip) -> float:
	return snappedf(cap.damage.hull_fraction(), 0.001) if is_instance_valid(cap) else 0.0


func _fighters(side: int) -> Array[Combatant]:
	return main.ships.alive().filter(func(c: Combatant) -> bool:
		return c != main.combatant and c.faction == factions_now()[side] and not ShipCatalog.is_civilian(main.ships.type_of(c)))


# Whether this warship still fights: notes when it first gives the fight up, and what was nearest to its end then.
func _fights(d: Dictionary) -> bool:
	if not String(d["how"]).is_empty():
		return false
	var cap: CapitalShip = d["ship"]
	if not is_instance_valid(cap) or not cap.is_inside_tree():
		_out(d, "left play")
		return false
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var off: bool = brains.retreat.has_broken_off(cap) or StringName(brains.brain_state(cap).get("state", &"")) == &"withdraw"
	if off and not d.has("off_s"):
		d["off_s"] = snappedf(_now(), 0.1)
		d["off_hull"] = _hull(cap)
		d["off_vital"] = _vital(cap)
	elif not off:
		d.erase("off_s")  # a ship that comes back fights on
	return not off


static func _vital(cap: CapitalShip) -> Dictionary:
	var out: Dictionary = {}
	for section: CapitalSection in cap.damage.sections.values():
		if section.kind in VITAL:
			out[section.name] = snappedf(section.fraction(), 0.01)
	return out


func _stands(side: int) -> bool:
	if side == 0 and _is_at_station():
		return not station.damage.is_disabled and not station.damage.is_destroyed
	var own: Array[Dictionary] = caps.filter(func(d: Dictionary) -> bool: return d["side"] == side)
	if not own.is_empty() and not bool((row.get(SIDES[side], {}) as Dictionary).get("wings_decide", false)):
		return own.filter(_fights).size() > 0
	var left: int = _fighters(side).size()
	var all: int = small[SIDES[side]]["at_start"]
	if 2 * left <= all:
		_mark("half_%s_s" % SIDES[side])
	var presses: bool = row.has("scenario") or bool((row.get(SIDES[side], {}) as Dictionary).get("press", false)) or not _has_capitals(1 - side)
	return left > 0 and (presses or 2 * left > all)


func _has_capitals(side: int) -> bool:
	return caps.any(func(d: Dictionary) -> bool: return d["side"] == side)


# Both sides are looked at every tick, so each one's marks are kept; a beaten side's ships on their way out get `CHASE_S`.
func _is_over() -> bool:
	var a: bool = _stands(0)
	var b: bool = _stands(1)
	for i: int in 2:
		if not (a if i == 0 else b):
			_mark("off_%s_s" % SIDES[i])
		else:
			marks.erase("off_%s_s" % SIDES[i])
	if station != null and _is_at_station():
		for share: float in [0.75, 0.5, 0.25]:
			if station.damage.hull_fraction() < share:
				_mark("station_%d_s" % roundi(100.0 * share))
	if a and b:
		return false
	var running: bool = caps.any(func(d: Dictionary) -> bool: return String(d["how"]).is_empty() and d.has("off_s"))
	return not running or _now() - minf(float(marks.get("off_a_s", INF)), float(marks.get("off_b_s", INF))) > CHASE_S


# --- the result ------------------------------------------------------------------------------------------------------------


# Where each warship is from the first enemy one, how fast, what it has left, what its captain does, and its rounds, every `TRACK_S`.
func _sample() -> Array:
	var out: Array = [roundi(_now())]
	for d: Dictionary in caps:
		var cap: CapitalShip = d["ship"]
		if not is_instance_valid(cap) or not cap.is_inside_tree():
			out.append("gone")
			continue
		var foe: Vector3 = station.global_position if _is_at_station() else cap.global_position
		for other: Dictionary in caps:
			if other["side"] != d["side"] and is_instance_valid(other["ship"]) and (other["ship"] as CapitalShip).is_inside_tree():
				foe = (other["ship"] as CapitalShip).global_position
				break
		out.append([roundi(cap.global_position.distance_to(foe)), roundi((cap.linear_velocity - main.world.rest_velocity()).length()), _hull(cap),
				String(CapitalBrains.of(main.world).brain_state(cap).get("state", "")), Array(CapitalGuns.of(main.world).tubes.rounds(cap))])
	out.append([_fighters(0).size(), _fighters(1).size()])
	if _is_at_station():
		out.append(roundi(station.damage.hull_hp))
	return out


# Where the enemy of a group of platforms is, and how many of them have its near side within their guns' reach.
func _sample_reach() -> void:
	var own: Array[Dictionary] = caps.filter(func(d: Dictionary) -> bool: return d["side"] == 0 and String(d["how"]).is_empty() and is_instance_valid(d["ship"]))
	var foes: Array[Dictionary] = caps.filter(func(d: Dictionary) -> bool: return d["side"] == 1 and String(d["how"]).is_empty() and is_instance_valid(d["ship"]))
	if own.is_empty() or foes.is_empty():
		return
	var foe: CapitalShip = foes[0]["ship"]
	var gun: String = CapitalData.hull_entry(String(own[0]["type"]))["weapons"].keys()[0]
	var limit: float = (load("res://assets/weapons/%s.tres" % gun) as WeaponSpec).turret_range_m + foe.half_extents().length()
	var middle: Vector3 = Vector3.ZERO
	var within: int = 0
	for d: Dictionary in own:
		var at: Vector3 = (d["ship"] as CapitalShip).global_position
		middle += at / own.size()
		within += 1 if at.distance_to(foe.global_position) <= limit else 0
	reach.append([roundi(middle.distance_to(foe.global_position)), within])


# The seconds flown with the enemy of a group of platforms in play: with any platform reaching it, how many did then, and where it kept.
func _reach_line() -> Dictionary:
	var within: Array = reach.filter(func(r: Array) -> bool: return r[1] > 0)
	var far: Array = reach.map(func(r: Array) -> int: return r[0])
	far.sort()
	return {"s": reach.size(), "within_s": within.size(), "platforms": snappedf(within.reduce(func(sum: float, r: Array) -> float: return sum + r[1], 0.0) / maxi(within.size(), 1), 0.1),
			"median_m": far[far.size() / 2] if not far.is_empty() else -1}


# Whether one of the side's warships got away, or still runs.
func _saved(side: int) -> bool:
	return caps.any(func(d: Dictionary) -> bool: return d["side"] == side and (String(d["how"]).is_empty() or String(d["how"]).begins_with("away")))


func _side_hull(side: int) -> float:
	if side == 0 and _is_at_station():
		return station.damage.hull_fraction()
	var own: Array[Dictionary] = caps.filter(func(d: Dictionary) -> bool: return d["side"] == side)
	if own.is_empty():
		var all: float = maxf(float(small[SIDES[side]]["at_start"]), 1.0)
		return _fighters(side).reduce(func(sum: float, c: Combatant) -> float: return sum + c.damageable.hull.fraction(), 0.0) / all
	return own.reduce(func(sum: float, d: Dictionary) -> float: return sum + float(d.get("hull", _hull(d["ship"]))), 0.0) / own.size()


func _result(seed_value: int, limit: float) -> Dictionary:
	var up: Array[bool] = [_stands(0), _stands(1)]
	var winner: String = "none"
	if up[0] != up[1]:
		winner = "a" if up[0] else "b"
	elif caps.is_empty() and not _is_at_station():  # fighters alone, level at the end: more ships, else more hull left
		var left := Vector2i(_fighters(0).size(), _fighters(1).size())
		winner = "a" if left.x > left.y or left.x == left.y and _side_hull(0) > _side_hull(1) else "b"
	elif not up[0]:  # neither fights on: the side that saved a ship, else the one that held out longer
		var saved: Array[bool] = [_saved(0), _saved(1)]
		if saved[0] != saved[1]:
			winner = "a" if saved[0] else "b"
		elif marks.get("off_a_s") != marks.get("off_b_s"):
			winner = "a" if float(marks.get("off_a_s", INF)) > float(marks.get("off_b_s", INF)) else "b"
	var end_s: float = _now()
	var out: Dictionary = {"id": row["id"], "seed": seed_value, "winner": winner, "time_s": snappedf(end_s, 0.1), "limit": end_s >= limit,
			"hull_a": snappedf(_side_hull(0), 0.001), "hull_b": snappedf(_side_hull(1), 0.001)}
	out["winner_hull"] = 1.0 if winner == "none" else out["hull_" + winner]
	for i: int in 2:
		var own: Array[Dictionary] = caps.filter(func(d: Dictionary) -> bool: return d["side"] == i)
		out["off_%s_s" % SIDES[i]] = marks.get("off_%s_s" % SIDES[i], -1.0)
		out["half_%s_s" % SIDES[i]] = marks.get("half_%s_s" % SIDES[i], -1.0)
		out["small_lost_" + SIDES[i]] = small[SIDES[i]]["lost"]
		out["civilians_lost_" + SIDES[i]] = small[SIDES[i]]["civilians_lost"]
		out["away_" + SIDES[i]] = own.filter(func(d: Dictionary) -> bool: return String(d["how"]).begins_with("away")).size()
	out["ships"] = caps.map(_ship_line)
	if _is_at_station():
		out["station"] = {"hull": roundi(station.damage.hull_hp), "of": roundi(station.damage.hull_max), "guns_out": station.grid.knocked_out().size(),
				"shots": Array(station.grid.readouts()), "worst": _worst_section(), "blew": marks.get("station_blew", ""),
				"health": Array(station.sections.health).map(func(h: float) -> int: return roundi(h))}
	if not reach.is_empty():
		out["reach"] = _reach_line()
	out["marks"] = marks
	out["track"] = track
	return out


func _worst_section() -> Array:
	var worst: Array = ["", 1.0]
	for i: int in station.sections.count():
		var left: float = station.sections.health[i] / station.sections.max_health[i]
		if left < float(worst[1]):
			worst = [station.sections.sections[i]["name"], snappedf(left, 0.01)]
	return worst


func _ship_line(d: Dictionary) -> Dictionary:
	var cap: CapitalShip = d["ship"]
	var here: bool = is_instance_valid(cap)
	var out: Dictionary = {"side": SIDES[d["side"]], "type": d["type"], "how": d["how"] if not String(d["how"]).is_empty() else ("running" if d.has("off_s") else "fights"),
			"hull": d.get("hull", _hull(cap)), "out_s": d.get("out_s", -1.0), "off_s": d.get("off_s", -1.0), "off_hull": d.get("off_hull", -1.0),
			"off_vital": d.get("off_vital", {}), "lost": d["lost"], "taken": {}}
	for cause: String in d["taken"]:
		out["taken"][cause] = roundi(d["taken"][cause])
	if here and cap.is_inside_tree():
		out["vital"] = _vital(cap)
		out["mounts"] = "%d/%d" % [cap.damage.live_mounts().size(), cap.damage.mounts.size()]
		out["stopped"] = Array(CapitalGuns.of(main.world).intercept_share(cap))
	return out


func _store(_seed_value: int, result: Dictionary, wall: int) -> void:
	result["wall_s"] = snappedf((Time.get_ticks_msec() - wall) / 1000.0, 0.1)
	var text: String = JSON.stringify(result)
	print("FIGHT %s seed %d: %s wins in %.0f s, hull %.0f %% and %.0f %%, small craft lost %d and %d, %s, wall %.0f s" % [result["id"], result["seed"],
			result["winner"], result["time_s"], 100.0 * float(result["hull_a"]), 100.0 * float(result["hull_b"]), result["small_lost_a"],
			result["small_lost_b"], str((result["ships"] as Array).map(func(s: Dictionary) -> String: return "%s %s" % [s["type"], s["how"]])), result["wall_s"]])
	if String(opts["out"]).is_empty():
		return
	var file: FileAccess = FileAccess.open(opts["out"], FileAccess.READ_WRITE if FileAccess.file_exists(opts["out"]) else FileAccess.WRITE)
	file.seek_end()
	file.store_line(text)
	file.close()


func _close() -> void:
	_pace(1)
	get_tree().root.remove_child(main)
	main.free()
	ContactScan.invalidate()
	await get_tree().physics_frame


# --- the table -------------------------------------------------------------------------------------------------------------


# The stored results: one CSV line a fight and seed, and one printed line a fight with its verdict.
func _table(rows: Array[Dictionary]) -> void:
	var by_id: Dictionary = {}
	for path: String in String(opts["table"]).split(",", false):
		for text: String in FileAccess.get_file_as_string(path).split("\n", false):
			var one: Dictionary = JSON.parse_string(text)
			(by_id.get_or_add(one["id"], {}) as Dictionary)[int(one["seed"])] = one  # a later file's run of a seed stands
	var columns: PackedStringArray = ["id", "title", "seed", "winner"]
	for key: StringName in BalanceFights.MEASURES:
		columns.append(key)
	columns.append("ships")
	var csv: FileAccess = FileAccess.open(opts["out"], FileAccess.WRITE) if not String(opts["out"]).is_empty() else null
	if csv != null:
		csv.store_csv_line(columns)
	for row_of: Dictionary in rows:
		if row_of.has("waits"):
			print("%s | %s | waits for %s" % [row_of["id"], row_of["title"], row_of["waits"]])
			continue
		var seeds: Dictionary = by_id.get(row_of["id"], {})
		var keys: Array = seeds.keys()
		keys.sort()
		var results: Array[Dictionary] = []
		for key: int in keys:
			var one: Dictionary = seeds[key]
			results.append(one)
			if csv != null:
				csv.store_csv_line(columns_of(one, row_of, columns))
		var verdict: Dictionary = BalanceFights.judge(row_of.get("bar", {}), results)
		print("%s | %s | %s | %s" % [row_of["id"], row_of["title"], "not flown" if results.is_empty() else "no bar" if (row_of.get("bar", {}) as Dictionary).is_empty()
				else "pass" if verdict["met"] else "MISS", "" if results.is_empty() else "; ".join(verdict["checks"])])


static func columns_of(one: Dictionary, row_of: Dictionary, columns: PackedStringArray) -> PackedStringArray:
	var out: PackedStringArray = []
	for column: String in columns:
		match column:
			"title":
				out.append(row_of["title"])
			"ships":
				out.append("; ".join((one["ships"] as Array).map(func(s: Dictionary) -> String:
					return "%s %s %s, %d %% hull, at %s s" % [s["side"], s["type"], s["how"], roundi(100.0 * float(s["hull"])), s["out_s"]])))
			_:
				out.append(str(one[column]))
	return out
