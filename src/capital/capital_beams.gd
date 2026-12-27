class_name CapitalBeams
extends Node
## Every capital's beam emitters (M10-T12, D12.9) on the native rows (`ScsBeamRows`, `beam_kernels.rs`): pulsed and sustained
## beams with no node per shot. A ship's emitters join with it (`BeamMounts` reads its hardpoints and weapon specs) and leave
## with it; when a mount is lost, a section falls, the ship is disabled or made whole, its emitters' state is pushed to the rows.
## Each tick, after the core's sync, the rows step every emitter (charge, fire, cool; targets by what the ship perceives) and
## land their hits in one native batch on the damage store (M10-T75, Q70, Q94: cause `beam`, a capital's on the section its
## surface volume names, the station by section and grid mount, friend or foe stopping the line, damage only where a bolt of
## its side could hurt; a hit on its own side's friend reveals a disguised shooter). This takes the batch's writes onto the
## damage copies, raises its events (sections, parts, hulks, blasts, kills) once each and hands each damaged ship one summary
## a tick (`Damageable.hits_landed`); a hit that raises an event ends a batch, so it is answered before the next lands. The
## lines go to `BeamDraw`. A child of `World`, after the flight and before the hit resolver.
##
## Console: provider `beams` and command `beam` (`BeamConsole`).

const NODE_NAME: StringName = &"CapitalBeams"
const NATIVE_CLASS: StringName = &"ScsBeamRows"
const PRIORITY: int = HitResolver.LATE_PRIORITY - 5
## The rows' phases: charging, and the two a line is drawn in (a sustained beam on, a pulse just fired).
const PHASE_CHARGING: int = 1
const PHASE_FIRING: int = 2
const PHASE_COOLING: int = 3
## The barrel of a folding turret cannot point nearer to straight off the hull than this, deg.
const OVERHEAD_DEG: float = 20.0

## Readouts (wall clock, never gameplay): the native step's cost (and its kernel's alone), the landing's (the batches' own
## `land_native_us` within it), the batches a tick, the hits GDScript had to land itself, and the hits since `reset_stats`.
var step_us: float = 0.0
var kernel_us: float = 0.0
var land_us: int = 0
var land_native_us: float = 0.0
var batches_last: int = 0
var deferred: int = 0
var hits: int = 0
var damage_landed: float = 0.0
## Beams drawn on the last tick (sustained ones on, pulses fired).
var lines_last: int = 0
## When each ship's beams come on and go off.
var events := BeamEvents.new()

var _rows: Object = null
var _ships: Array[CapitalShip] = []
# Per emitter, in the rows' order: its ship and its mount (`BeamMounts` entry).
var _owners: Array[CapitalShip] = []
var _mounts: Array[Dictionary] = []
var _on_s := PackedFloat64Array()  # how long it has been on, s, for the pulses along it (looks alone)
var _console: BeamConsole = null
var _landing: bool = false  # the step's hits are landing: they name emitters by index
var _held: Dictionary = {}  # ship -> true: told to hold its beams' fire
var _stunned: Dictionary = {}  # ship -> true: in shock (`stun`)
var _links: Dictionary = {}  # ship -> [[signal, callable], ...]: what tells it a ship's emitters changed
var _hostility := NativeHostility.new()
var _riding: Array[CapitalShip] = []  # with beams on turrets that fold
var _main_guns: Dictionary[CapitalShip, MainGun] = {}


func _init() -> void:
	name = NODE_NAME
	process_physics_priority = PRIORITY


static func attach(world: Node) -> CapitalBeams:
	var found: CapitalBeams = of(world)
	if found != null:
		return found
	var made := CapitalBeams.new()
	world.add_child(made)
	return made


static func of(world: Node) -> CapitalBeams:
	if world == null or not is_instance_valid(world):
		return null
	return world.get_node_or_null(NodePath(NODE_NAME)) as CapitalBeams


func _ready() -> void:
	_console = BeamConsole.new(self)
	_console.register()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## `ship` changed its side: its beams fire for it from now on.
func faction_changed(ship: CapitalShip) -> void:
	if _ships.has(ship):
		_rows.set_owner_faction(ship.get_instance_id(), ship.faction)


## Takes `ship`'s beam emitters into the rows (again, after its rotors changed).
func join(ship: CapitalShip) -> void:
	if ship == null or _native() == null:
		return
	if _ships.has(ship):
		var orders: Array[bool] = [_held.has(ship), _stunned.has(ship)]
		leave(ship)
		if orders[0]:
			_held[ship] = true
		if orders[1]:
			_stunned[ship] = true
	var mounts: Array[Dictionary] = BeamMounts.of_hardpoints(ship.hardpoints(), ship.type_id)
	if mounts.is_empty():
		return
	_ships.append(ship)
	BeamDraw.attach(get_parent())  # drawn from the first ship with beams on
	var bodies := PackedInt64Array([ship.get_instance_id()])
	for rotor: CapitalRotor in ship.rotors:
		bodies.append(rotor.get_instance_id())
	_rows.add_owner(ship.get_instance_id(), bodies)
	_rows.set_owner_faction(ship.get_instance_id(), ship.faction)
	var options: Dictionary = HangarRules.options(ship.type_id)
	var lane: PackedVector3Array = BayBeamLane.line_of(ship, options)
	if not lane.is_empty():
		_rows.set_bay_lane(ship.get_instance_id(), lane[0], lane[1], float(options["beam_lane_wide_m"]))
	var groups: Array[String] = []
	for m: Dictionary in mounts:
		var index: int = int(_rows.add_beam(ship.get_instance_id(), m["position"], m["forward"], m["pick_half_deg"], m["packed"]))
		if index < 0:
			continue
		if m.has("crossing_m"):
			_rows.set_beam_crossing(index, m["crossing_m"])
		if (m["spec"] as WeaponSpec).is_against_fighters():
			_rows.set_beam_small_craft(index)
		if BeamMounts.swings_past_own_hull(m):
			_rows.set_beam_past_own_hull(index)
		if bool(m["holds"]):
			_rows.set_beam_holds(index)
		if bool(m["swings"]):
			_rows.set_beam_swings(index)
		if m.has("turns"):
			if not groups.has(m["turns"]):
				groups.append(m["turns"])
			_rows.set_beam_turn(index, groups.find(m["turns"]), m["gap_s"])
		if m.has("turret"):
			_rows.set_beam_ride(index, m["turret"], OVERHEAD_DEG)
			if not _riding.has(ship):
				_riding.append(ship)
		if (m["spec"] as WeaponSpec).takes_all_power():
			_rows.set_beam_whole(index, (m["spec"] as WeaponSpec).hold_s)
			_main_guns[ship] = MainGun.add_to(ship, m)
		if ship.pilot != null:
			_rows.set_beam_trigger(index, FlownWeapons.mode_of_beam(m))
		_owners.append(ship)
		_mounts.append(m)
		_on_s.append(0.0)
	var changed: Callable = refresh.bind(ship)
	var links: Array = [[ship.mount_lost, changed.unbind(1)], [ship.section_changed, changed.unbind(2)],
			[ship.ship_disabled, changed], [ship.damageable.restored, changed], [ship.damageable.destroyed, changed.unbind(1)]]
	for link: Array in links:
		(link[0] as Signal).connect(link[1])
	_links[ship] = links
	refresh(ship)


## The pilot of `ship` has `target` selected (null: none).
func aim_trigger(ship: CapitalShip, target: Node3D) -> void:
	if _rows != null:
		_rows.aim_trigger(ship.get_instance_id(), target.get_instance_id() if target != null else 0)


## The pilot of `ship` switches its beams of weapon mode `mode` (`FlownWeapons.Mode`) on, each that has any charge, or all off (0).
func switch_trigger(ship: CapitalShip, mode: int) -> void:
	if _rows != null:
		_rows.switch_trigger(ship.get_instance_id(), mode)


## Whether any beam the pilot of `ship` switches is on; one whose charge is used up went off by itself.
func trigger_on(ship: CapitalShip) -> bool:
	return bool(_rows.trigger_on(ship.get_instance_id())) if _rows != null else false


## Where the shots of `ship`'s beams on the trigger in weapon mode `mode` cross: how far ahead their lines close on, m, and how far they
## have closed from parallel, 0 to 1 (both 0: parallel, or none crosses).
func crossing(ship: CapitalShip, mode: int) -> Vector2:
	return _rows.trigger_crossing(ship.get_instance_id(), mode) if _rows != null else Vector2.ZERO


## Where the beam that swings on `ship`'s trigger in weapon mode `mode` points now: its lens and its way, in the ship's frame; empty when
## none does.
func swing(ship: CapitalShip, mode: int) -> PackedVector3Array:
	return _rows.trigger_swing(ship.get_instance_id(), mode) if _rows != null else PackedVector3Array()


## The charge of each working emitter of `ship` in weapon mode `mode`, 0 to 1; a `MainGun`'s is what it is at (`MainGun.shown_share`).
func readiness(ship: CapitalShip, mode: int) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for k: int in beams_of(ship):
		if FlownWeapons.mode_of_beam(_mounts[k]) == mode and ship.mount_works(str(_mounts[k]["name"])):
			var one_shot: bool = (_mounts[k]["spec"] as WeaponSpec).takes_all_power()
			out.append(_main_guns[ship].shown_share() if one_shot else state(k)["charge"])
	return out


## The lines `ship`'s locked beams take now for `target` (null: none, so parallel; a pilot's trigger: its own): each lens and its way, World.
func crossing_lines(ship: CapitalShip, target: Node3D) -> PackedVector3Array:
	return _rows.crossing_lines(ship.get_instance_id(), target.get_instance_id() if target != null else 0) if _rows != null else PackedVector3Array()


## Takes `ship`'s beams out of the rows, its orders with them. Never while a step's hits land: a ship put away by a kill's signal
## waits for the end of the tick.
func leave(ship: CapitalShip) -> void:
	assert(not _landing, "CapitalBeams: a ship left while hits land, which name their emitters by index")
	_held.erase(ship)
	_stunned.erase(ship)
	if not _ships.has(ship):
		return
	_ships.erase(ship)
	events.drop(ship.get_instance_id())
	_rows.remove_owner(ship.get_instance_id())
	for k: int in range(_owners.size() - 1, -1, -1):
		if _owners[k] == ship:
			_owners.remove_at(k)
			_mounts.remove_at(k)
			_on_s.remove_at(k)
	for link: Array in _links.get(ship, []):
		if (link[0] as Signal).is_connected(link[1]):
			(link[0] as Signal).disconnect(link[1])
	_links.erase(ship)
	_riding.erase(ship)
	if _main_guns.has(ship):
		_main_guns[ship].queue_free()
		_main_guns.erase(ship)
	if ship.gather != null:
		ship.gather.drop()


## Pushes whether each of `ship`'s emitters works, and its rate of fire, to the rows.
func refresh(ship: CapitalShip) -> void:
	if not is_instance_valid(ship) or not _ships.has(ship):
		return
	var rate: float = ship.damage.fire_rate()
	var alive: bool = not ship.damageable.hull.destroyed and not _held.has(ship) and not _stunned.has(ship) \
			and not VortexCover.hides(ship)
	for k: int in _owners.size():
		if _owners[k] == ship:
			_rows.set_works(k, alive and ship.mount_works(str(_mounts[k]["name"])), rate)


## `ship`'s beams hold their fire (`held`), or are free to fire again: an order for the AI and the missions.
func hold(ship: CapitalShip, held: bool) -> void:
	if held:
		_held[ship] = true
	else:
		_held.erase(ship)
	refresh(ship)


## `ship` is stunned (`on`) and fires nothing, a beam that is on stopped, or comes round again (`CapitalRecovery`'s shock): apart from `hold`,
## so the end of a shock frees no ship that was told to hold.
func stun(ship: CapitalShip, on: bool) -> void:
	if on:
		_stunned[ship] = true
	else:
		_stunned.erase(ship)
	refresh(ship)


## `ship`'s beams keep out of the lane before its docking bay (`shut`), or may fire through it again (`BayBeamLane`).
func shut_bay_lane(ship: CapitalShip, shut: bool) -> void:
	if _rows != null:
		_rows.shut_bay_lane(ship.get_instance_id(), shut)


## How long none of `ship`'s beams has burned through that lane, s; infinite when none ever did.
func bay_lane_quiet_s(ship: CapitalShip) -> float:
	return float(_rows.bay_lane_quiet_s(ship.get_instance_id())) if _rows != null else INF


## The target `ship`'s brain gives its beams (null: they pick their own).
func set_order(ship: CapitalShip, target: Node3D) -> void:
	if _rows != null and ship != null:
		_rows.set_order(ship.get_instance_id(), target.get_instance_id() if target != null else 0)


## `set_order` by the target's body id (0: none), swept at `aim` in its frame when `has_aim` (the `capital` brain's order).
func set_order_id(ship: CapitalShip, target_id: int, aim: Vector3, has_aim: bool) -> void:
	if _rows != null and ship != null:
		_rows.set_order_at(ship.get_instance_id(), target_id, aim, has_aim)


## What `ship`'s pilot orders its beams that fire by themselves, as `CapitalGuns.set_fire_order`; under a cease fire a beam that
## is on stops at once.
func set_fire_order(ship: CapitalShip, cease: bool, on_target: bool, on_part: bool) -> void:
	if _rows != null:
		_rows.set_fire_order(ship.get_instance_id(), cease, on_target, on_part)


## `ship`'s beams that fire by themselves, as `CapitalGuns.standing` counts the guns, without the interceptors.
func standing(ship: CapitalShip) -> PackedInt64Array:
	return _rows.standing(ship.get_instance_id()) if _rows != null else PackedInt64Array()


## How long `ship`'s beams held for a friend in the line, as `CapitalGuns.friend_waits`.
func friend_waits(ship: CapitalShip) -> PackedInt64Array:
	return _rows.friend_waits(ship.get_instance_id()) if _rows != null and ship != null else PackedInt64Array([0, 0, 0])


## The gun of `ship` that takes all of its power, null for a ship without.
func main_gun(ship: CapitalShip) -> MainGun:
	return _main_guns.get(ship)


## The capital ships with beams, in join order.
func ships() -> Array[CapitalShip]:
	return _ships


## Emitters on the rows, every ship's.
func emitter_count() -> int:
	return _mounts.size()


## The emitter indices of `ship`, in its mounts' order.
func beams_of(ship: CapitalShip) -> PackedInt32Array:
	var out := PackedInt32Array()
	for k: int in _owners.size():
		if _owners[k] == ship:
			out.append(k)
	return out


## Emitter `index`'s mount (`BeamMounts` entry) and its state from the rows: `{mount, phase, timer, target, aim, works, rate, charge, hold}`,
## the charge that of a beam its pilot switches or one that holds, `hold` how much of the press that sets off a `MainGun` is done.
func state(index: int) -> Dictionary:
	if _rows == null or index < 0 or index >= _mounts.size():
		return {}
	var s: Array = _rows.state(index)
	return {"mount": _mounts[index], "phase": int(s[0]), "timer": float(s[1]), "target": int(s[2]), "aim": s[3] as Vector3,
			"works": bool(s[4]), "rate": float(s[5]), "charge": float(s[6]), "hold": float(s[7])}


## `ship`'s cooling emitters ready at once and looking for a target now (the console's test shot); how many it has.
func ready_now(ship: CapitalShip) -> int:
	return int(_rows.ready_now(ship.get_instance_id())) if _rows != null and ship != null else 0


## Keeps every landed beam hit from now on (true), or stops and forgets them: the tests' native hit log (M10-T75).
func set_hit_log(on: bool) -> void:
	if _native() != null:
		_rows.set_hit_log(on)


## How many hits the log holds.
func hit_log_size() -> int:
	return int(_rows.hit_log_size()) if _rows != null else 0


## The logged hits, each `[the Damageable hit, the body hit, the shooter, damage, points removed, point]`, in landing order.
func hit_log() -> Array:
	var out: Array = []
	if _rows == null:
		return out
	var raw: Array = _rows.hit_log()
	for k: int in (raw[0] as PackedInt64Array).size():
		out.append([raw[0][k], raw[1][k], raw[2][k], raw[3][k], raw[4][k], raw[5][k]])
	return out


func reset_stats() -> void:
	hits = 0
	damage_landed = 0.0
	land_us = 0
	deferred = 0


func _physics_process(delta: float) -> void:
	if _rows == null or _owners.is_empty():
		if lines_last > 0 and BeamDraw.of(get_parent()) != null:
			BeamDraw.of(get_parent()).set_lines([])
		lines_last = 0
		return
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim == null or not sim.ensure_synced():
		return
	_hostility.refresh(_rows, sim)
	_rows.set_friendly_fire(bool(Settings.get_value(&"friendly_fire")))
	var guns: CapitalGuns = CapitalGuns.of(get_parent()) if not _riding.is_empty() else null
	if guns != null:
		for ship: CapitalShip in _riding:
			guns.lead_folds(ship, _rows.ride(ship.get_instance_id(), guns.fold_lines(ship)))
	for ship: CapitalShip in _main_guns:
		_aim_main_gun(ship, delta)
	var out: Array = _rows.step(delta)
	step_us = float(_rows.last_us())
	kernel_us = float(_rows.kernel_us())
	var started: int = Time.get_ticks_usec()  # readout only
	_landing = true
	_land(out)
	_landing = false
	_draw(out, delta)
	land_us = Time.get_ticks_usec() - started


# The gun that takes all power: what it does now, and whether an AI captain spends it on the target it holds.
func _aim_main_gun(ship: CapitalShip, delta: float) -> void:
	for k: int in beams_of(ship):
		if not (_mounts[k]["spec"] as WeaponSpec).takes_all_power():
			continue
		var now: Dictionary = state(k)
		_main_guns[ship].follow(int(now["phase"]), now["timer"], now["hold"], delta)
		if ship.pilot == null:
			_rows.keep_beam(k, not _main_guns[ship].worth_it(int(now["target"])))


# The step's hits, in its order, in native batches on the damage store: each batch's writes onto the copies, its events with
# their signals, its summaries, a kill's `destroyed`, the disguises it gave away, and a hit it left to land here.
func _land(out: Array) -> void:
	var count: int = (out[0] as PackedInt32Array).size()
	batches_last = 0
	land_native_us = 0.0
	if count == 0:
		return
	var friendly_fire: bool = bool(Settings.get_value(&"friendly_fire"))
	var god_mode: bool = DebugConsole.flags.invulnerable
	var now: float = SimClock.now()
	var sim: SimCore = SimCore.for_tree(get_tree())
	var names: Array = []  # the core's factions, read once a tick when a summary needs them
	var at: int = 0
	while at < count:
		var got: Array = _rows.land(at, now, friendly_fire, god_mode)
		if got.is_empty():
			return
		batches_last += 1
		for shooter_id: int in got[5] as PackedInt64Array:
			var marker: Targetable = Targetable.of(instance_from_id(shooter_id) as Node) if is_instance_id_valid(shooter_id) else null
			if marker != null:
				marker.reveal()  # a disguised shooter that hit its own side's friend is found out
		DamageStore.take_writes(got[1])
		DamageStore.apply(got[2])
		var cols: Array = got[3]
		var targets: PackedInt64Array = cols[0]
		if not targets.is_empty() and names.is_empty() and sim != null:
			names = sim.core.factions()
		for k: int in targets.size():
			var hull: Damageable = instance_from_id(targets[k]) as Damageable if is_instance_id_valid(targets[k]) else null
			if hull != null:
				hull.land_summary(HitSummary.from_columns(cols, k, names))
		var kill: Dictionary = got[4]
		if not kill.is_empty():
			_announce_kill(kill)
		hits += int(got[7])
		damage_landed += float(got[8])
		var left: int = int(got[6])
		if left >= 0:
			deferred += 1
			_land_one(out, left)
		at = int(got[0])
	land_native_us = float(_rows.land_us())


# The hit that destroyed its hull: its `destroyed`, with the hit as a bolt's would carry it.
func _announce_kill(kill: Dictionary) -> void:
	var hull: Damageable = instance_from_id(int(kill["target"])) as Damageable if is_instance_id_valid(int(kill["target"])) else null
	if hull == null:
		return
	var info: HitInfo = _info(int(kill["beam"]), int(kill["body"]), float(kill["damage"]), kill["point"] as Vector3)
	info.volume = int(kill["volume"])
	info.applied = float(kill["applied"])
	hull.destroyed.emit(info)


# A hit the batch left to GDScript (a hull it holds no landing for, a capital volume it cannot name): through its
# `Damageable` when a bolt of the shooter's side could hurt it, as every hit landed before the batch (M10-T12).
func _land_one(out: Array, k: int) -> void:
	var emitter: int = (out[0] as PackedInt32Array)[k]
	var shooter: CapitalShip = _owners[emitter]
	var damageable: Damageable = BlastResolver.hurtable((out[1] as PackedInt64Array)[k])
	if damageable == null or not is_instance_valid(shooter):
		return
	damageable.push_landing()  # the batch lands on it from now on
	if not damageable.can_be_hit_by(shooter.faction, bool(Settings.get_value(&"friendly_fire"))):
		return  # the line stops on a hull its side may not hurt
	var info: HitInfo = _info(emitter, (out[2] as PackedInt64Array)[k], (out[5] as PackedFloat64Array)[k],
			(out[3] as PackedVector3Array)[k])
	info.volume = (out[4] as PackedInt32Array)[k]
	var sim: SimCore = SimCore.for_tree(get_tree())
	if sim != null:
		sim.note_hit(info.target_id, info.shooter_id)  # the turrets' attacker memory (M5-T21)
	Transponder.note_hit(info.shooter_id, damageable)
	damageable.apply_hit(info)
	hits += 1
	damage_landed += info.damage


# Emitter `emitter`'s hit on body `body_id` at `point` as a `HitInfo` (cause `beam`, facing back along the beam).
func _info(emitter: int, body_id: int, damage: float, point: Vector3) -> HitInfo:
	var shooter: CapitalShip = _owners[emitter]
	var from: Vector3 = shooter.global_transform * (_mounts[emitter]["position"] as Vector3) if is_instance_valid(shooter) \
			else point
	var facing: Vector3 = from - point
	return HitInfo.new(body_id, shooter.get_instance_id() if is_instance_valid(shooter) else 0,
			shooter.faction if is_instance_valid(shooter) else &"", damage, point,
			facing.normalized() if facing.length_squared() > 1e-12 else Vector3.ZERO, 0.0, HitInfo.CAUSE_BEAM)


# The step's lines to `BeamDraw`: the sustained beams on now, and each pulse just fired, riding on the ship and on what it struck.
func _draw(out: Array, delta: float) -> void:
	var draw: BeamDraw = BeamDraw.of(get_parent())
	var emitters: PackedInt32Array = out[6]
	var phases: PackedByteArray = out[7]
	var starts: PackedVector3Array = out[8]
	var ends: PackedVector3Array = out[9]
	var lines: Array[BeamDraw.Line] = []
	var was_on_s: PackedFloat64Array = _on_s.duplicate()
	_on_s.fill(0.0)
	lines_last = 0
	for k: int in emitters.size():
		if phases[k] == PHASE_FIRING:
			_on_s[emitters[k]] = was_on_s[emitters[k]] + delta
		if phases[k] != PHASE_FIRING and phases[k] != PHASE_COOLING:
			continue
		lines_last += 1
		if is_instance_valid(_owners[emitters[k]]):
			events.line(_owners[emitters[k]].get_instance_id(), _mounts[emitters[k]]["weapon"], starts[k], phases[k] == PHASE_FIRING,
					was_on_s[emitters[k]] == 0.0)
		if draw == null:
			continue
		var hit: int = (out[0] as PackedInt32Array).find(emitters[k])
		var struck: Node3D = BeamDraw.Line.body_of((out[2] as PackedInt64Array)[hit]) if hit >= 0 else null
		var spec: WeaponSpec = _mounts[emitters[k]]["spec"]
		if spec.takes_all_power():
			_main_guns[_owners[emitters[k]]].fired(starts[k], ends[k])
			continue
		if spec.beam_flare > 0.0 and phases[k] == PHASE_COOLING:
			_flare(_owners[emitters[k]], starts[k], spec)
		for line: BeamDraw.Line in _tubes(emitters[k], starts[k], ends[k]):
			if is_instance_valid(_owners[emitters[k]]):
				line.ride(_owners[emitters[k]], struck, draw)
			line.strike_m = line.strike_m if struck != null else 0.0
			if phases[k] == PHASE_FIRING:
				line.on_s = was_on_s[emitters[k]]
				lines.append(line)
			else:
				draw.add_line(line)
	if draw != null:
		draw.set_lines(lines)
	events.finish(delta)


# A flash at `ship`'s muzzle at `at` as a pulse leaves it, which lights the gun and the hull round it.
func _flare(ship: CapitalShip, at: Vector3, spec: WeaponSpec) -> void:
	var pool: MuzzleFlashPool = MuzzleFlashPool.attach(get_parent()) if is_instance_valid(ship) else null
	if pool != null:
		pool.trigger(ship, Transform3D(Basis.IDENTITY, ship.to_local(at)), spec.bolt_color, spec.beam_flare)


# Emitter `index`'s one beam as `BeamDraw` takes it: a line, or for barrels that fire as one a line from the tip of each to the same end,
# which share its width.
func _tubes(index: int, from: Vector3, to: Vector3) -> Array[BeamDraw.Line]:
	var spec: WeaponSpec = _mounts[index]["spec"]
	var starts: Array[Vector3] = [from]
	if _mounts[index].has("twin") and is_instance_valid(_owners[index]):
		starts.append(from + _owners[index].global_basis * (_mounts[index]["twin"] as Vector3))
	if _mounts[index].has("more_tips") and is_instance_valid(_owners[index]):
		for way: Vector3 in _mounts[index]["more_tips"] as PackedVector3Array:
			starts.append(from + _owners[index].global_basis * way)
	var out: Array[BeamDraw.Line] = []
	for start: Vector3 in starts:
		var line := BeamDraw.Line.new(start, to, spec.bolt_color, spec.beam_width_m / starts.size(), spec.beam_core_color)
		line.flash_m = spec.beam_flash_m
		line.flash_color = spec.beam_flash_color if spec.beam_flash_color.a > 0.0 else BeamDraw.FLASH_COLOR
		if spec.has_beam_pulses():
			line.pulse_m = spec.beam_pulse_m
			line.pulse_spacing_m = spec.beam_pulse_spacing_m
			line.pulse_mps = spec.beam_pulse_mps
		if spec.has_beam_pulses() or spec.beam_kind == WeaponSpec.BEAM_PULSED:
			line.strike_m = spec.beam_strike_m
		if spec.beam_least_px > 0.0:
			line.least_px = spec.beam_least_px
		if out.is_empty():  # barrels that fire as one light the hull as one
			line.light_m = spec.beam_light_m
			line.light_energy = spec.beam_light_energy
		out.append(line)
	return out


func _native() -> Object:
	if _rows == null:
		var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
		if sim == null or sim.core == null:
			return null
		_rows = NativeLib.instantiate(NATIVE_CLASS)
		if _rows != null:
			_rows.attach_core(sim.core)
			_rows.attach_store(DamageStore.store)
	return _rows
