class_name CapitalGuns
extends CapitalWeapons
## Every capital's gun turrets and missile launchers (M10-T14, D12.9) on the native rows (`ScsCapitalGuns`,
## `capital_gun_kernels.rs`), with no node per mount or shot. A ship's mounts join with it (`CapitalGunMounts` reads its
## hardpoints and weapon specs) and leave with it; when a mount is lost, a section falls, the ship is disabled or made whole,
## its mounts' state is pushed to the rows. Each tick `SimCore.step_now` steps them after the station turrets and before the
## bolts move: missiles in flight are steered, then every mount picks (by what its ship perceives: the disguise), aims and
## fires, its shots added as the core's own bolt rows. The hit sweep lands them like any bolt, by section on a capital (T08);
## a missile's or torpedo's warhead then blasts there (`warhead_blast`). A disguised shooter that fires on its transponder's
## friend gives itself away (`Transponder.note_shot_at`). A child of `World`.
##
## Interceptor batteries (M10-T13, Q81) are mounts of the same rows: each fires pulses at hostile missiles, torpedoes and bolts
## headed for its ship or a friendly capital or station (`capital_intercepts.rs`); this node shows each pulse's muzzle flash and
## the grid's battery sound pitched up, a spark where a pulse meets a shot, and spends a shot down that a node draws.
##
## Far capitals (M10-T85): a ship beyond the tier's radius fires the same mounts as seeded rolls on its tier row, its hits
## landed on the damage store by `far` (`FarCapitalFire`).
##
## Console: provider `capital_guns` and command `gun` (`GunConsole`); provider `interceptors` and command `intercept`
## (`InterceptConsole`).

const NODE_NAME: StringName = &"CapitalGuns"
const NATIVE_CLASS: StringName = &"ScsCapitalGuns"
## `ScsCapitalGuns.state` fields, in order.
const STATE_FIELDS: Array[String] = ["target", "azimuth", "elevation", "ready_at", "shots", "works", "rate"]
## Each warhead's blast row in `BlastTable` (M10-T09), by `WeaponSpec.WARHEAD_*`.
const WARHEAD_BLASTS: Array[StringName] = [&"", &"missile", &"torpedo"]
## What a shot down was (`capital_intercepts::SHOT_*`), for the counters.
const SHOT_KINDS: Array[String] = ["bolt", "heavy", "missile", "torpedo"]
## A battery's muzzle glow and a meeting's flash, as the station grid's batteries show them (M7-T41).
const PULSE_GLOW: Color = Color(0.53, 1.0, 2.0)
const MEET_FLASH_SCALE: float = 0.6
## How large a missile's or torpedo's warhead goes up when a pulse shoots it down, against its strike.
const DOWNED_BLAST: float = 0.7

## A battery fired a pulse from `at` (World), or a pulse met a shot at `at` (`color` the shot's): for the sound, with the
## battery's weapon id and its ship (`""` and 0 when the battery is gone).
signal pulse_fired(at: Vector3, weapon: String, ship_id: int)
signal pulse_met(at: Vector3, color: Color, weapon: String, ship_id: int)
## A gun fired a bolt from `at` (World): its weapon id and its ship, for the shot's sound (M10-T87). Not a missile's launch.
signal shot_fired(at: Vector3, weapon: String, ship_id: int)
## A launcher let a missile or torpedo go from `at` (World), with its weapon id and its ship.
signal missile_launched(at: Vector3, weapon: String, ship_id: int)
## A shot the pilot of ship `ship_id` fired with the trigger left, with the bolt id its hit will name (`HitInfo.shot`).
signal trigger_shot(ship_id: int, bolt_id: int)

## Readouts (wall clock, never gameplay): the last step's cost (and its kernel's alone), the shots since `reset_stats`.
var step_us: float = 0.0
var kernel_us: float = 0.0
var shots: int = 0
var missiles_launched: int = 0
var shots_last: int = 0
## Pulses the batteries fired and shots they brought down (by `SHOT_KINDS`) since `reset_stats`.
var pulses: int = 0
var downed: PackedInt64Array = PackedInt64Array([0, 0, 0, 0])
## The far ships' fire and its readouts (M10-T85).
var far := FarCapitalFire.new()
## The fighters' missile racks, on the same rows.
var racks := MissileRacks.new(self)
## The launchers' tubes and the rounds the ships carry for them.
var tubes := CapitalTubes.new(self)

var _console: GunConsole = null
var _intercept_console: InterceptConsole = null
var _turning: Dictionary[CapitalShip, PackedStringArray] = {}  # the mounts of a ship that turn through an arc, in order
var _folding: Dictionary[CapitalShip, PackedStringArray] = {}  # a ship's turrets that fold away, in order
var _housed: Dictionary[CapitalShip, PackedInt32Array] = {}  # the ships with a housing, and the rounds shown in it
var _shown_tubes: Array[CapitalShip] = []  # the ships whose launchers' rounds are seen in their tubes
var _intercepts_held: Dictionary = {}  # ship -> true: its interceptors told to hold
var _pool: MuzzleFlashPool = null
var _fx: FxPool = null


func _init() -> void:
	name = NODE_NAME


static func attach(world: Node) -> CapitalGuns:
	var found: CapitalGuns = of(world)
	if found != null:
		return found
	var made := CapitalGuns.new()
	world.add_child(made)
	return made


static func of(world: Node) -> CapitalGuns:
	if world == null or not is_instance_valid(world):
		return null
	return world.get_node_or_null(NodePath(NODE_NAME)) as CapitalGuns


## The blast row a missile or torpedo bolt `bolt_id` of the current core sets off where it strikes, `&""` for none.
static func warhead_blast(bolt_id: int) -> StringName:
	var sim: SimCore = SimCore.current()
	var guns: CapitalGuns = sim.capital_guns if sim != null else null
	if guns == null or not is_instance_valid(guns) or guns._rows == null:
		return &""
	return WARHEAD_BLASTS[clampi(int(guns._rows.warhead_of(bolt_id)), 0, WARHEAD_BLASTS.size() - 1)]


func _ready() -> void:
	_console = GunConsole.new(self)
	_console.register()
	_intercept_console = InterceptConsole.new(self)
	_intercept_console.register()
	var world := get_parent() as WorldFrame
	if world != null:
		world.rebased.connect(_on_rebased)


# The far rounds on their way came from places that move with the World.
func _on_rebased(offset: Vector3) -> void:
	if native() != null:
		native().shift(-offset)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	var sim: SimCore = SimCore.current()
	if sim != null and sim.capital_guns == self:
		sim.capital_guns = null


## Takes `ship`'s gun, launcher and interceptor mounts into the rows (again, after its rotors changed or it comes back from a retreat, with
## the rounds it had left).
func join(ship: CapitalShip) -> void:
	if ship == null or native() == null:
		return
	var left: PackedInt32Array = tubes.rounds(ship)
	if _ships.has(ship):
		leave(ship)
	var mounts: Array[Dictionary] = CapitalGunMounts.of_hardpoints(ship.hardpoints(), ship.type_id)
	mounts.append_array(CapitalGunMounts.interceptors_of(ship.hardpoints(), ship.type_id))
	mounts.append_array(CapitalGunHouse.mounts_of(ship.hardpoints()))
	if mounts.is_empty():
		return
	_add_owner(ship)
	var indices: Dictionary[String, int] = {}
	for m: Dictionary in mounts:
		var spec: WeaponSpec = m["spec"]
		var index: int = int(_rows.add_mount(ship.get_instance_id(), m["position"], m["axis"], m["zero"], m["half_deg"],
				m["pick_half_deg"], m["on_axis"], m["barrel_m"], m["packed"], spec.bolt_color))
		if index < 0:
			continue
		_rows.set_mount_picks(index, bool(m.get("spread", false)), bool(m.get("capitals_only", false)), spec.barrels_in_turn)
		if bool(m.get("in_sequence", false)):
			_rows.set_mount_turns(index)
		if spec.uneven > 0.0:
			_rows.set_mount_uneven(index, spec.uneven, spec.uneven_clumps)
		if spec.launch_apart_s > 0.0:
			_rows.set_mount_apart(index, float(m.get("captain_apart_s", spec.launch_apart_s)) if ship.pilot == null else spec.press_apart_s)
		tubes.add(_rows, index, ship, m)
		indices[str(m["name"])] = index
		if m.has("crossing_m"):
			_rows.set_mount_crossing(index, m["crossing_m"], m["apart_m"])
			if m["at_point"]:
				_rows.set_mount_crossing_at_point(index)
		if ship.pilot != null:
			_rows.set_mount_trigger(index, FlownWeapons.mode_of_gun(m))
		_owners.append(ship)
		_mounts.append(m)
	var turning: PackedStringArray = CapitalGunArcs.join(_rows, mounts, indices, ship.gun_pairs)
	if not turning.is_empty():
		_turning[ship] = turning
	var folding: PackedStringArray = CapitalGunMounts.folding(ship.hardpoints())
	if not folding.is_empty():
		_folding[ship] = folding
	if CapitalGunHouse.join(_rows, mounts, indices):
		_housed[ship] = PackedInt32Array()
	_watch(ship)
	BatteryFlare.add_to(ship, mounts)
	tubes.put(ship, left)
	CapitalTubeRounds.add_to(ship, mounts)
	if CapitalTubeRounds.of(ship) != null:
		_shown_tubes.append(ship)
	refresh(ship)


func leave(ship: CapitalShip) -> void:
	if not _ships.has(ship):
		return
	super(ship)
	_turning.erase(ship)
	_folding.erase(ship)
	_housed.erase(ship)
	_shown_tubes.erase(ship)
	_intercepts_held.erase(ship)
	tubes.leave(ship)


# The interceptors go by an order of their own (`hold_interceptors`).
func _holds(ship: CapitalShip, index: int) -> bool:
	if is_house(index):
		return false  # the beams on it are free to fire
	return _intercepts_held.has(ship) if is_interceptor(index) else super(ship, index)


# A housing is no weapon that a hit takes out: it turns while its section stands.
func _stands(ship: CapitalShip, index: int) -> bool:
	return ship.damage.section_stands(str(_mounts[index]["section"])) if is_house(index) else super(ship, index)


## Whether mount `index` is a housing without a weapon of its own (`CapitalGunHouse`).
func is_house(index: int) -> bool:
	return index >= 0 and index < _mounts.size() and str(_mounts[index]["kind"]) == CapitalGunHouse.KIND


## Whether mount `index` is an interceptor battery.
func is_interceptor(index: int) -> bool:
	return index >= 0 and index < _mounts.size() and str(_mounts[index]["kind"]) == "interceptor"


## `ship`'s interceptors hold their pulses (`held`), or are free again (the `intercept` console; missions).
func hold_interceptors(ship: CapitalShip, held: bool) -> void:
	if held:
		_intercepts_held[ship] = true
	else:
		_intercepts_held.erase(ship)
	refresh(ship)


func interceptors_held(ship: CapitalShip) -> bool:
	return _intercepts_held.has(ship)


## `[pulses fired, pulses that met a shot, bolts down, heavy bolts down, missiles down, torpedoes down, pulses in flight]` since
## the rows were made.
func intercept_readouts() -> PackedInt64Array:
	return _rows.intercept_readouts() if _rows != null else PackedInt64Array([0, 0, 0, 0, 0, 0, 0])


## `ship`'s share: `[hostile shots its batteries saw headed for its hull, of those shot down]` since it joined.
func intercept_share(ship: CapitalShip) -> PackedInt64Array:
	return _rows.intercept_share(ship.get_instance_id()) if _rows != null and ship != null else PackedInt64Array([0, 0])


## `set_order` by the target's body id (0: none), its heavy weapons aimed at `aim` in its frame when `has_aim` (the `capital`
## brain's order, M10-T16). `ordered`: the ship was ordered onto it, so the heavy guns that spread their fire take it too.
func set_order_id(ship: CapitalShip, target_id: int, aim: Vector3, has_aim: bool, ordered: bool = false) -> void:
	if _rows != null and ship != null:
		_rows.set_order_at(ship.get_instance_id(), target_id, aim, has_aim, ordered)


## The pilot of `ship` holds the trigger in weapon mode `mode` (`FlownWeapons.Mode`, 0: lets go) with `target` selected (null: none)
## and the part picked there at `part` in its frame (zero: its middle).
func pull_trigger(ship: CapitalShip, mode: int, target: Node3D, part: Vector3 = Vector3.ZERO) -> void:
	if _rows != null:
		_rows.pull_trigger(ship.get_instance_id(), mode, target.get_instance_id() if target != null else 0, part)


## Whether `ship`'s guns that aim by themselves on the trigger in weapon mode `mode` have the selected target inside their cone: 1 yes,
## 0 no, -1 no such gun or nothing selected.
func trigger_bears(ship: CapitalShip, mode: int) -> int:
	return int(_rows.trigger_bears(ship.get_instance_id(), mode)) if _rows != null else -1


## How ready each working mount of `ship` in weapon mode `mode` is, 0 to 1; launchers that fire one after the other are as ready as
## the next tube, and not at all with no round left.
func readiness(ship: CapitalShip, mode: int) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var next_at: float = INF
	var wait_s: float = 0.0
	var loaded: Vector3i = tubes.of(ship)
	for k: int in mounts_of(ship):
		if FlownWeapons.mode_of_gun(_mounts[k]) != mode or not ship.mount_works(str(_mounts[k]["name"])):
			continue
		var spec: WeaponSpec = _mounts[k]["spec"]
		if spec.launch_apart_s > 0.0:
			next_at = minf(next_at, state(k)["ready_at"])
			wait_s = spec.shot_spacing_s() if loaded.x == 0 else spec.press_apart_s
		else:
			out.append(FlownWeapons.share_ready(state(k)["ready_at"], spec.shot_spacing_s()))
	if wait_s > 0.0:
		out.append(FlownWeapons.share_ready(next_at, wait_s) if loaded.z > 0 or not tubes.has(ship) else 0.0)
	return out


## Whether `ship`'s guns on the trigger in weapon mode `mode` have a shot to fire: those of bursts a round in store, the rest all loaded.
func has_a_shot(ship: CapitalShip, mode: int) -> bool:
	var loaded: bool = false
	for k: int in mounts_of(ship):
		if FlownWeapons.mode_of_gun(_mounts[k]) != mode or not ship.mount_works(str(_mounts[k]["name"])):
			continue
		var spec: WeaponSpec = _mounts[k]["spec"]
		var share: float = FlownWeapons.share_ready(state(k)["ready_at"], spec.shot_spacing_s())
		if spec.burst_shots > 1 and not bool(_mounts[k].get("in_sequence", false)):
			if share * float(spec.burst_shots) >= 0.999:
				return true
		elif share < 1.0:
			return false
		else:
			loaded = true
	return loaded


## Where `ship`'s turrets that fold and its housings hold their beams now, for `ScsBeamRows.ride`; empty for a ship without.
func fold_lines(ship: CapitalShip) -> PackedFloat64Array:
	return _rows.fold_lines(ship.get_instance_id()) if _rows != null and (_folding.has(ship) or _housed.has(ship)) else PackedFloat64Array()


## The bodies the beams on `ship`'s folding turrets and housings want, one a line (0: none): those lay them there, a turret between shots to stop.
func lead_folds(ship: CapitalShip, targets: PackedInt64Array) -> void:
	if _rows != null:
		_rows.lead_folds(ship.get_instance_id(), targets)


## Mounts on the rows, every ship's (guns, launchers and interceptors).
func mount_count() -> int:
	return _mounts.size()


## Interceptor batteries on the rows, every ship's.
func battery_count() -> int:
	var n: int = 0
	for m: Dictionary in _mounts:
		n += 1 if str(m["kind"]) == "interceptor" else 0
	return n


## Missiles and torpedoes in flight now.
func missiles_in_flight() -> int:
	return int(_rows.missile_count()) if _rows != null else 0


## The indices of `ship`'s gun and launcher mounts, in its mounts' order (its interceptors: `interceptors_of`).
func mounts_of(ship: CapitalShip) -> PackedInt32Array:
	var out := PackedInt32Array()
	for k: int in _owners.size():
		if _owners[k] == ship and not is_interceptor(k) and not is_house(k):
			out.append(k)
	return out


## The indices of `ship`'s interceptor batteries, in its mounts' order.
func interceptors_of(ship: CapitalShip) -> PackedInt32Array:
	var out := PackedInt32Array()
	for k: int in _owners.size():
		if _owners[k] == ship and is_interceptor(k):
			out.append(k)
	return out


## Mount `index`'s entry (`CapitalGunMounts`).
func mount_entry(index: int) -> Dictionary:
	return _mounts[index]


## Mount `index`'s entry (`CapitalGunMounts`) and its state from the rows: `{mount, target, azimuth, elevation, ready_at, shots,
## works, rate}`.
func state(index: int) -> Dictionary:
	if _rows == null or index < 0 or index >= _mounts.size():
		return {}
	var s: Array = _rows.state(index)
	var out: Dictionary = {"mount": _mounts[index]}
	for k: int in STATE_FIELDS.size():
		out[STATE_FIELDS[k]] = s[k]
	return out


## `ship`'s guns that take turns fire together (`linked`), or one after the other again. Neither way loads any sooner.
func set_linked(ship: CapitalShip, linked: bool) -> void:
	if _rows != null and ship != null:
		_rows.set_turns_linked(ship.get_instance_id(), linked)


## When each of `ship`'s mounts may fire again (sim seconds), by name, for the mounts that leave it or come back with a piece of it.
func reload_times(ship: CapitalShip) -> Dictionary[String, float]:
	var out: Dictionary[String, float] = {}
	for k: int in _owners.size():
		if _owners[k] == ship:
			out[str(_mounts[k]["name"])] = float(state(k)["ready_at"])
	return out


## `ship`'s mounts named in `times` are still loading what they fired where they were: none is ready sooner than that.
func keep_reloads(ship: CapitalShip, times: Dictionary[String, float]) -> void:
	for k: int in _owners.size():
		var mount: String = str(_mounts[k]["name"])
		if _owners[k] == ship and times.has(mount):
			_rows.keep_reload(k, times[mount])


## A hash of every mount's aim, target, gate and shots and of the missiles in flight (for comparing runs).
func digest() -> int:
	return int(_rows.digest()) if _rows != null else 0


## `[bolts fired, missiles launched, shots the own hull blocked, picks that found a target, candidates the own hull hid]` since
## the rows were made.
func readouts() -> PackedInt64Array:
	return _rows.readouts() if _rows != null else PackedInt64Array([0, 0, 0, 0, 0])


## The far fire's counts since the rows were made (M10-T85): `[ships' rolls, bolts rolled, rounds launched, hits, rounds taken
## by batteries, bolts taken, rounds lost, rounds in flight]`.
func far_readouts() -> PackedInt64Array:
	return _rows.far_readouts() if _rows != null else PackedInt64Array([0, 0, 0, 0, 0, 0, 0, 0])


## `body` went back to its pool: the far rounds on their way to it are lost, so none lands on whoever flies it next.
func lose_far_rounds_at(body: Node3D) -> void:
	if _rows != null and body != null:
		_rows.lose_far_rounds_at(body.get_instance_id())


## The last tick's far rolls' cost, us (wall clock; a readout).
func far_us() -> float:
	return float(_rows.far_us()) if _rows != null else 0.0


func reset_stats() -> void:
	shots = 0
	missiles_launched = 0
	pulses = 0
	downed = PackedInt64Array([0, 0, 0, 0])
	far.landing.reset_stats()
	racks.launched = 0


## One tick (from `SimCore.step_now`, after the station turrets and before the bolts move): the rows' step, then each
## disguised shooter's shot checked against the body it aimed at, and the interceptors' pulses and meetings shown.
func step_now(sim: SimCore, now_s: float, delta: float) -> void:
	shots_last = 0
	if _rows == null or (_owners.is_empty() and racks.is_empty()):
		return
	sim.refresh_relations()
	_rows.set_friendly_fire(bool(Settings.get_value(&"friendly_fire")))
	var out: Array = _rows.step(now_s, delta)
	step_us = float(_rows.last_us())
	kernel_us = float(_rows.kernel_us())
	tubes.take(_rows)
	for ship: CapitalShip in _turning:
		CapitalGunPair.aim_all(ship, _turning[ship], _rows.arc_poses(ship.get_instance_id()))
		if _folding.has(ship):
			CapitalGunPair.raise_all(ship, _folding[ship], fold_lines(ship))
	for ship: CapitalShip in _housed:
		_show_rounds(ship)
	for ship: CapitalShip in _shown_tubes:
		tubes.draw(ship)
	if out.size() < 5:
		return
	var fired: PackedInt32Array = out[0]
	var starts: PackedVector3Array = out[1]
	var bolts: PackedInt64Array = out[2]
	var missile: PackedByteArray = out[3]
	var targets: PackedInt64Array = out[4]
	shots_last = fired.size()
	for k: int in fired.size():
		shots += 1
		missiles_launched += missile[k]
		var shooter: CapitalShip = _owners[fired[k]]
		if SimCore.is_disguised(shooter.get_instance_id()):
			Transponder.note_shot_at(shooter.get_instance_id(), targets[k])
		if shooter.pilot != null and FlownWeapons.mode_of_gun(_mounts[fired[k]]) != FlownWeapons.Mode.OWN:
			trigger_shot.emit(shooter.get_instance_id(), bolts[k])
		if missile[k] == 0:
			shot_fired.emit(starts[k], str(_mounts[fired[k]]["weapon"]), shooter.get_instance_id())
			var spec: WeaponSpec = _mounts[fired[k]]["spec"]
			var flare: BatteryFlare = BatteryFlare.of(shooter) if spec.flare_m > 0.0 else null
			if flare != null:
				flare.shot()
			if spec.bolt_light_m > 0.0:
				_light_shot(shooter, starts[k], targets[k], spec)
		else:
			missile_launched.emit(starts[k], str(_mounts[fired[k]]["weapon"]), shooter.get_instance_id())
	if out.size() >= 14:
		_show_pulses(out[5], out[6], out[7])
		_show_meetings(sim, out[8], out[9], out[10], out[11], out[12], out[13])
	if out.size() >= 17:
		far.take(_rows, out, _owners)
	if out.size() >= 22:
		racks.take(out)


# The bolt's light on its own ship's hull, on toward its target, or straight ahead when it has none.
func _light_shot(ship: CapitalShip, from: Vector3, target_id: int, spec: WeaponSpec) -> void:
	var lights: ShotLights = ShotLights.attach(get_parent())
	if lights == null:
		return
	var target := instance_from_id(target_id) as Node3D if target_id > 0 else null
	lights.shot(ship, from, target.global_position - from if target != null else -ship.global_basis.z, spec)


# The rounds `ship` fired are gone from its housing.
func _show_rounds(ship: CapitalShip) -> void:
	var left: PackedInt32Array = tubes.rounds(ship)
	if left == _housed[ship]:
		return
	_housed[ship] = left
	for slot: int in left.size():
		CapitalGunPair.show_rounds(ship, tubes.weapon_of(ship, slot), left[slot])


# Each pulse a battery fired: a blue-white flash at its muzzle and the battery's sound.
func _show_pulses(mounts: PackedInt32Array, starts: PackedVector3Array, _barrels: PackedInt32Array) -> void:
	pulses += mounts.size()
	for k: int in mounts.size():
		var ship: CapitalShip = _owners[mounts[k]] if mounts[k] >= 0 and mounts[k] < _owners.size() else null
		if ship == null or not is_instance_valid(ship):
			continue
		if _pool == null or not is_instance_valid(_pool):
			_pool = MuzzleFlashPool.attach(get_parent())
		if _pool != null:
			_pool.trigger(ship, Transform3D(Basis.IDENTITY, ship.to_local(starts[k])), PULSE_GLOW)
		pulse_fired.emit(starts[k], str(_mounts[mounts[k]]["weapon"]), ship.get_instance_id())


# Each pulse that met a shot: a small flash and a scatter of sparks in the shot's colour, a warhead's blast (looks alone), the sound, and a shot down that a
# node draws spent (the core's own rows are spent already).
func _show_meetings(sim: SimCore, mounts: PackedInt32Array, ids: PackedInt64Array, points: PackedVector3Array,
		colors: PackedColorArray, down: PackedByteArray, kinds: PackedByteArray) -> void:
	var world: Node3D = get_parent() as Node3D
	for k: int in ids.size():
		if down[k] != 0:
			downed[clampi(kinds[k], 0, 3)] += 1
			if ids[k] >= 0:
				var node := instance_from_id(ids[k]) as Projectile
				if node != null:
					node.spend()
			else:
				sim.spend_bolt(ids[k])
		if world == null:
			continue
		if down[k] != 0 and kinds[k] >= 2 and DestructionDirector.current() != null:
			DestructionDirector.current().draw_blast(BlastTable.spec(WARHEAD_BLASTS[mini(kinds[k] - 1, 2)]), points[k], DOWNED_BLAST)
		var flash := ImpactFlash.create(colors[k], 0, MEET_FLASH_SCALE)
		world.add_child(flash)
		flash.global_position = points[k]
		flash.reset_physics_interpolation()
		if _fx == null or not is_instance_valid(_fx):
			_fx = world.get_node_or_null(^"Fx") as FxPool
		if _fx != null:
			_fx.tint(_fx.burst(FxSpecs.INTERCEPT, points[k], Vector3.UP, Vector3.ZERO), colors[k])
		var mount: int = mounts[k] if k < mounts.size() else -1
		var known: bool = mount >= 0 and mount < _mounts.size() and is_instance_valid(_owners[mount])
		pulse_met.emit(points[k], colors[k], str(_mounts[mount]["weapon"]) if known else "",
				_owners[mount].get_instance_id() if known else 0)


func _make_rows(sim: SimCore) -> Object:
	var rows: Object = NativeLib.instantiate(NATIVE_CLASS)
	if rows != null:
		rows.set_warheads(PackedFloat64Array([0.0, BlastTable.spec(&"missile").d0, BlastTable.spec(&"torpedo").d0]))
		sim.capital_guns = self
	return rows
