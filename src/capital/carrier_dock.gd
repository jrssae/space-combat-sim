class_name CarrierDock
extends Node3D
## A carrier's docking (M10-T19, Q27, Q29): the fighters on its cradles, the ones it is launching and the ones it has called
## back. A child of the carrier, built from the hull's cradles (`CarrierCradles`).
##
## A docked fighter is a pooled ship kept out of play (hidden, out of Jolt, its pilot held) and drawn on its cradle as one
## instance of the dock's multimesh, so it rides with the carrier for nothing and dies with it. A launch brings the ship back at
## its cradle and pushes it straight out before its pilot is let go. A fighter called back is flown to its cradle's approach
## point and then drawn in onto the pad. The paths are the native kernel's (`ScsDockRows`, `native/src/dock_kernels.rs`); this
## node only moves the ships it is told to.
##
## The pads (which ship sits where, and the multimesh) and how a craft is steered home to one are `CarrierPads`. This
## node keeps the holds, the kernel's rows and the events.
## Who goes out and who comes in is its traffic control's (`traffic`, its rules `HangarTraffic`, Q142): every launch order and
## every craft coming home holds a ticket there.
##
## While a ship is launched or drawn in it does not collide with the carrier (it passes within centimetres of its pad); in a swing: `CarrierSpare`.
## A carrier with no power (a hulk, M10-T65, Q78) takes nobody in and launches nobody: a recall is refused, a fighter on its
## way back is let go (one already in a bay's hall finishes docking), and its docked fighters stay clamped on their cradles. A
## cradle is lost with the damage section it stands on (`on_section_changed`): a fighter docked there dies with it.
##
## M10-T17: a capital carrier's bays are flown the same way (`CapitalHangar` extends this node; its cradles are `BayBerths`):
## a launch runs out of the mouth (from a lift first, in the Nova), a recall is drawn in through it once `capture_gate` lets it
## (its door open, its wings folded), and a craft drawn into a bay with a lift waits on the floor until `begin_lower`. Bay craft
## are not drawn by the dock: once docked they go back to their pool (`take_from`). With `native_bodies` the rows read and place
## the craft's bodies themselves (`ScsDockRows.step_bodies`): this node only hears their events and steers the craft flying home.

## A fighter left its cradle and flies on its own again.
signal launched(ship: Ship)
## A fighter called back sits on its cradle.
signal docked(ship: Ship)
## A fighter called back will not make it: destroyed, gone from play, or let go (`abandon`).
signal gave_up(ship: Ship)
## A bay's lift brought `ship` up to the floor: its run out begins (M10-T17).
signal lifted(ship: Ship, cradle: int)
## `ship` was drawn into a bay with a lift and waits on its floor for `begin_lower` (M10-T17).
signal in_bay(ship: Ship, cradle: int)

const FIGHTER_ASSET: String = "raider_fighter"
## The node's name on a hull whose fighters ride cradles (`CapitalBody.pads`).
const PADS_NAME: StringName = &"Pads"
const DOCKED_META: StringName = &"_scs_docked"
## The gap kept between a docked fighter's belly and its pad, m.
const DOCK_GAP_M: float = 0.05
## Launches of `launch_all` leave this far apart, s.
const LAUNCH_GAP_S: float = 0.35

const PHASE_LAUNCH: int = 0
const PHASE_RETURN: int = 1
const PHASE_CAPTURE: int = 2
const PHASE_LIFT: int = 3
const PHASE_LOWER: int = 4
const PHASE_HOLD: int = 5
const EVENT_RELEASED: int = 1
const EVENT_AT_APPROACH: int = 2
const EVENT_DOCKED: int = 3
const EVENT_LIFTED: int = 4
const EVENT_IN_BAY: int = 5
const EVENT_OUT: int = 6

var cradles: CarrierCradles = CarrierCradles.new()
## Counts so far, for tests and the console.
var launches: int = 0
var dockings: int = 0
var lost_docked: int = 0
## Launches of `launch_all` leave this far apart, s.
var launch_gap_s: float = LAUNCH_GAP_S
## `func(ship: Ship, cradle: int) -> bool`: whether a returning craft at its approach point may be drawn in now (none: always).
var capture_gate: Callable = Callable()
## The rows place the craft's bodies in native code (M10-T17, a capital's hangar); off for a raider carrier's pads.
var native_bodies: bool = false
## Bays only: how many held craft each bay has (launching, coming back or drawn in), by bay name.
var held_in_bay: Dictionary = {}
## The launches waiting and the craft coming home, in their turn (`HangarTraffic`); a child of the dock.
var traffic: TrafficControl = null
var rules: HangarTraffic = null
var _shell_m: float = -1.0  # the radius a craft flying home keeps from the carrier, m (native rows; found once)

var _rows: ScsDockRows = ScsDockRows.new()
var _pads: CarrierPads = CarrierPads.new()  # the docked ships and their drawing
var _held: Dictionary = {}  # the ship's instance id -> {ship, cradle, driver, capability, tier_exempt}
var _motion: HangarMotion = HangarMotion.new()  # how the carrier's own flying reaches its craft
var _since_launch_s: float = INF


func _init() -> void:
	rules = HangarTraffic.new(self)
	traffic = TrafficControl.new(rules)
	add_child(traffic)


## Takes the hull's cradles. Call before the node enters the tree.
func setup(p_cradles: CarrierCradles) -> void:
	cradles = p_cradles
	_pads.setup(cradles)
	_motion.setup(cradles)


func _ready() -> void:
	var hull: Damageable = Damageable.of(get_parent())
	if hull != null:
		hull.destroyed.connect(_on_carrier_destroyed)
	set_physics_process(false)
	var marker: Targetable = Targetable.of(get_parent())
	traffic.label = "%s %s" % [marker.display_name if marker != null else String(get_parent().name),
			"hangar" if cradles.is_bays() else "pads"]
	if cradles.is_bays():
		return  # bay craft are pooled ships, not drawn on a pad
	var shown: MultiMeshInstance3D = _pads.build()
	if shown != null:
		add_child(shown)


func carrier() -> RigidBody3D:
	return get_parent() as RigidBody3D


## Fighters sitting on cradles, cradles free, and fighters being launched or on their way back.
func docked_count() -> int:
	return cradles.count_in(CarrierCradles.State.DOCKED)


func free_count() -> int:
	return cradles.count_in(CarrierCradles.State.FREE)


func busy_count() -> int:
	return _held.size()


## Fighters called back and not yet docked.
func returning_count() -> int:
	var n: int = 0
	for entry: Dictionary in _held.values():
		n += 1 if bool(entry["returning"]) else 0
	return n


## Whether `ship` sits on a cradle, or is under the dock's control (launching or coming back).
func is_docked(ship: Ship) -> bool:
	return _pads.is_docked(ship)


func is_handling(ship: Ship) -> bool:
	return ship != null and _held.has(ship.get_instance_id())


## Whether the carrier can take fighters in: not a hulk (Q78).
func has_power() -> bool:
	var body := get_parent() as CapitalBody
	return body == null or not body.is_hulk()


## Puts `ship` (a pooled fighter in play) on a free cradle at once: how a raid's fighters come in docked (Q29). False when
## no cradle is free.
func dock_now(ship: Ship) -> bool:
	var index: int = cradles.first_in(CarrierCradles.State.FREE)
	if ship == null or index < 0 or is_docked(ship) or is_handling(ship):
		return false
	_hold(ship, index, false)
	_settle(ship, index)
	return true


## Launches every docked fighter (the first `limit` of them when it is 0 or more), one after another: one ticket with its
## traffic control. Returns how many this call sent on their way.
func launch_all(limit: int = -1) -> int:
	var entries: Array[Dictionary] = []
	if not has_power() or VortexCover.hides(get_parent()) or VortexTransits.carries(WorldFrame.of(self), get_parent()):
		return 0  # in a funnel its walls would kill them
	for i: int in cradles.count():
		if cradles.states[i] == CarrierCradles.State.DOCKED and not rules.pad_queued(i) and entries.size() != limit:
			var ship: Ship = _pads.on_cradle[i]
			entries.append({"cradle": i, "label": String(ship.name) if is_instance_valid(ship) else "pad %d" % i})
	if not entries.is_empty():
		rules.ask_launches(entries, "launch all")
	set_physics_process(rules.queued_count() > 0 or not _held.is_empty())
	return entries.size()


## Launches every docked fighter in the same tick, none waiting its turn (M8-T08: a carrier under attack that cannot jump
## away): one group sent at once, launches still waiting with it. Returns how many left their cradles.
func scramble() -> int:
	var sent: int = 0
	rules.clear()
	if not has_power():
		return 0
	for i: int in cradles.count():
		if cradles.states[i] != CarrierCradles.State.DOCKED:
			continue
		_launch(i)
		sent += 1 if cradles.states[i] == CarrierCradles.State.BUSY else 0
	set_physics_process(not _held.is_empty())
	return sent


## Calls `ship` back to a free cradle (the one nearest to it): its pilot is held and the dock flies it in. False when it
## cannot (no free cradle, no power, or the ship is already here). Bays: only a cradle that takes its craft `type` and that
## `usable` allows (a bay that works).
func recall(ship: Ship, type: StringName = &"", usable: Callable = Callable()) -> bool:
	if ship == null or not is_instance_valid(ship) or is_docked(ship) or is_handling(ship) or not ship.is_visible_in_tree() \
			or not has_power():
		return false
	var local: Vector3 = carrier().global_transform.affine_inverse() * ship.global_position
	var index: int = cradles.nearest_taking(local, type, usable) if cradles.is_bays() else cradles.nearest_free(local, type, usable)
	return recall_to(ship, index)


## Calls `ship` back to cradle `index`. A pad must be free; a bay's lane need not be, since the craft wait their turn
## outside and the lane is only kept while one is drawn in.
func recall_to(ship: Ship, index: int) -> bool:
	if ship == null or not is_instance_valid(ship) or is_docked(ship) or is_handling(ship) or not ship.is_visible_in_tree() \
			or not has_power() or index < 0 or index >= cradles.count():
		return false
	if not cradles.is_bays() and cradles.states[index] != CarrierCradles.State.FREE:
		return false
	_hold(ship, index, true)
	_add_row(ship, PHASE_RETURN, index)
	set_physics_process(true)
	return true


## Sends `ship`, a craft just brought into play, out of cradle `index` at once (M10-T17: a bay's launch; from its lift first
## when it has one). False when the cradle is not free.
func launch_ship(ship: Ship, index: int) -> bool:
	if ship == null or index < 0 or index >= cradles.count() or cradles.states[index] != CarrierCradles.State.FREE \
			or is_handling(ship):
		return false
	_since_launch_s = 0.0
	var body: RigidBody3D = carrier()
	var start: Transform3D = cradles.docked_transform(index, rest_of(ship, index))
	if cradles.is_bays() and cradles.lift_m[index] > 0.0:
		start.origin -= cradles.bases[index].y * cradles.lift_m[index]
	ship.reset_to(body.global_transform * start)
	ship.linear_velocity = body.linear_velocity
	ship.add_collision_exception_with(body)
	_hold(ship, index, false)
	_add_row(ship, PHASE_LAUNCH, index)
	set_physics_process(true)
	return true


## The lift takes `ship`, waiting on a bay's floor, down to the hangar deck; it docks at the bottom.
func begin_lower(ship: Ship) -> void:
	if ship != null and is_handling(ship):
		_rows.begin_lower(ship.get_instance_id())


## Takes the craft docked on cradle `index` off it, still out of play, and frees the cradle: its pool takes it back. Null when
## none sits there.
func take_from(index: int) -> Ship:
	return _pads.take_from(index)


## The cradle `ship` is launching from or coming back to, -1 when the dock does not hold it.
func cradle_of(ship: Ship) -> int:
	var entry: Dictionary = _held.get(ship.get_instance_id(), {}) if ship != null else {}
	return int(entry.get("cradle", -1))


## The holds of the ships under the dock's control, each `{ship, cradle, returning, flying}` (its traffic rules read them).
func held_entries() -> Array:
	return _held.values()


## The ships the dock holds now, launching or coming back.
func held_ships() -> Array[Ship]:
	var out: Array[Ship] = []
	for entry: Dictionary in _held.values():
		if is_instance_valid(entry["ship"]):
			out.append(entry["ship"] as Ship)
	return out


## The point of `ship` that comes to cradle `index`'s place: a pad's fighter is the carrier's one kind; a bay's craft its own hull's.
func rest_of(ship: Ship, index: int) -> Vector3:
	if not cradles.is_bays() or ship == null:
		return _pads.rest
	var mesh: Mesh = ship.hull_mesh()
	return cradles.meets(index, mesh.get_aabb(), DOCK_GAP_M) if mesh != null else Vector3.ZERO


## Lets go of every fighter still on its way back (the carrier will not wait): each flies on its own again. Returns them. In a carrier gone
## `dark` those already in a bay's hall finish: let go there, they would lie between its walls for good.
func abandon(dark: bool = false) -> Array[Ship]:
	var out: Array[Ship] = []
	for key: int in _held.keys():
		var entry: Dictionary = _held[key]
		if bool(entry["returning"]) and not (dark and CarrierPads.is_in_hall(entry, cradles, carrier())):
			out.append(entry["ship"] as Ship)
			_let_go(key, true)
	return out


## Takes every docked fighter off its cradle and returns them, still out of play: the carrier has left, and their pool takes
## them back.
func take_docked() -> Array[Ship]:
	rules.clear()
	return _pads.take_docked()


## Empties the dock: every hold let go, every cradle free (a lost one too). Docked ships are returned as `take_docked` does.
func reset() -> Array[Ship]:
	for key: int in _held.keys():
		_let_go(key, false)
	_rows.clear()
	cradles.mend()
	return take_docked()


## A damage section of the carrier changed state (`CapitalShip.section_changed`): once it is lost its cradles are too. A fighter
## docked on one dies where it sits, one launching from or coming home to one is let go.
func on_section_changed(section: String, state: int) -> void:
	if state != CapitalSection.State.DISABLED and state != CapitalSection.State.DESTROYED:
		return
	for index: int in cradles.on_section(section):
		for key: int in _held.keys():
			if int(_held[key]["cradle"]) == index:
				_let_go(key, true)
		_pads.lose(index, carrier(), _lose_docked)
		cradles.lose(index)


func _physics_process(delta: float) -> void:
	_since_launch_s += delta
	var queue: Array[Dictionary] = []
	if not cradles.is_bays():
		queue = rules.queue_of("")  # a pad's launches; a hangar's bays pump their own
	if not queue.is_empty() and not has_power():
		rules.clear()  # dark: its docked fighters stay clamped
	elif not queue.is_empty() and _since_launch_s >= launch_gap_s and rules.pad_may_launch():
		rules.launched(queue[0])
		_launch(int(queue[0]["cradle"]))
	_motion.step(carrier(), delta, _rows)
	if _motion.steadied:
		_after_swing()
	if _motion.spare_now:
		CarrierSpare.apart(_held, carrier())
	if not _held.is_empty():  # every row is a held ship's
		if native_bodies:
			_step_bodies(delta)
		else:
			_step_rows(delta)
	set_physics_process((not cradles.is_bays() and rules.queued_count() > 0) or not _held.is_empty())


# The carrier has steadied after a swing, its craft coming home where they were: each flies to the pad now nearest, not across the hull to its old one.
func _after_swing() -> void:
	var dealt: Dictionary = rules.nearest_pads()
	for key: int in dealt:
		if int(_held[key]["cradle"]) != int(dealt[key]):
			_held[key]["cradle"] = dealt[key]
			_add_row(_held[key]["ship"], PHASE_RETURN, dealt[key])


# One tick of the ships under the dock's control: the kernel says where each goes, this applies it.
func _step_rows(delta: float) -> void:
	if not has_power():
		abandon(true)  # the carrier went dark: a docking under way aborts at once (Q78)
	drop_gone_rows()
	var keys: PackedInt64Array = _rows.keys()
	var body: RigidBody3D = carrier()
	var positions := PackedVector3Array()
	var velocities := PackedVector3Array()
	var brakes := PackedFloat32Array()
	for key: int in keys:
		var ship: Ship = _held[key]["ship"]
		positions.append(ship.global_position)
		velocities.append(ship.linear_velocity)
		brakes.append(CarrierPads.brake_mps2(_held[key]["capability"] as ShipCapability))
	var out: Array = _rows.step(delta, body.global_position, body.global_basis.orthonormalized(), body.linear_velocity,
			body.angular_velocity, CarrierPads.shell_m(body), positions, velocities, brakes)
	if out.size() < 6:
		return
	var events: PackedInt32Array = out[0]
	var at: PackedVector3Array = out[1]
	var vel: PackedVector3Array = out[2]
	for i: int in keys.size():
		var key: int = keys[i]
		var entry: Dictionary = _held[key]
		var ship: Ship = entry["ship"]
		var basis := Basis(out[3][i], out[4][i], out[5][i])
		if bool(entry["flying"]):
			CarrierPads.steer(ship, entry["capability"], CarrierPads.frame_velocity(ship, body, vel[i], _motion), -basis.z, _motion.lead())
			if events[i] == EVENT_AT_APPROACH:
				_approach_event(key, entry, body)
			continue
		ship.global_transform = Transform3D(basis, at[i])
		ship.linear_velocity = vel[i]
		ship.angular_velocity = body.angular_velocity
		_placed_event(key, events[i])


# One tick of a hangar's rows in native code: the rows place the bodies they hold; this steers the craft flying home and
# handles the events.
func _step_bodies(delta: float) -> void:
	if not has_power():
		abandon(true)  # the carrier went dark: a docking under way aborts at once (Q78)
		if _held.is_empty():
			return
	var body: RigidBody3D = carrier()
	if _shell_m < 0.0:
		_shell_m = CarrierPads.shell_m(body)  # a search of the hull's children: once
	var out: Array = _rows.step_bodies(delta, body.get_rid(), _shell_m)
	if out.size() < 4:
		return
	var keys: PackedInt64Array = out[1]
	var vel: PackedVector3Array = out[2]
	var noses: PackedVector3Array = out[3]
	for i: int in keys.size():
		var entry: Dictionary = _held.get(keys[i], {})
		var ship: Ship = entry.get("ship") as Ship
		if is_instance_valid(ship):
			CarrierPads.steer(ship, entry["capability"], CarrierPads.frame_velocity(ship, body, vel[i], _motion), noses[i], _motion.lead())
	var pairs: PackedInt64Array = out[0]
	for k: int in range(0, pairs.size(), 2):
		var key: int = pairs[k]
		var entry: Dictionary = _held.get(key, {})
		if entry.is_empty() or not is_instance_valid(entry["ship"]):
			continue
		if int(pairs[k + 1]) == EVENT_AT_APPROACH:
			_approach_event(key, entry, body)
		else:
			_placed_event(key, int(pairs[k + 1]))


## Lets go of every held craft that died or left play on the way (a hangar calls this a couple of times a second; the
## native rows do not look at the ships).
func drop_gone_rows() -> void:
	for key: int in _held.keys():
		var gone: Ship = _held[key].get("ship") as Ship
		if not is_instance_valid(gone) or not gone.is_inside_tree() or not gone.is_visible_in_tree() or JumpCapability.is_destroyed(gone):
			_let_go(key, true)


# A returning craft at its approach point: drawn in once the bay and its gate let it.
func _approach_event(key: int, entry: Dictionary, body: RigidBody3D) -> void:
	var ship: Ship = entry["ship"]
	if not bool(entry["flying"]) or not _may_capture(ship, entry):
		return
	entry["flying"] = false
	if not entry.has("spared"):
		ship.add_collision_exception_with(body)  # once: each call adds one more to take off
	var inverse: Transform3D = body.global_transform.affine_inverse()
	_rows.begin_capture(key, inverse * ship.global_position, (inverse.basis * ship.global_basis).orthonormalized())


# What a placed craft's row ended in this tick: let go, docked, lifted to the floor or waiting in its bay.
func _placed_event(key: int, event: int) -> void:
	var entry: Dictionary = _held[key]
	var ship: Ship = entry["ship"]
	if event == EVENT_RELEASED:
		launches += 1
		_let_go(key, false)  # frees its cradle unless it gave up its claim already (a lift's lane)
		launched.emit(ship)
	elif event == EVENT_DOCKED:
		dockings += 1
		ship.remove_collision_exception_with(carrier())
		_settle(ship, int(entry["cradle"]))  # reads the hold's tier exemption before it lets the hold go
		docked.emit(ship)
	elif event == EVENT_LIFTED:
		lifted.emit(ship, int(entry["cradle"]))
	elif event == EVENT_IN_BAY:
		in_bay.emit(ship, int(entry["cradle"]))


# Whether a returning ship at its approach point is drawn in now: a bay's lane must be free and is kept from then on, and the
# gate (doors, folds, lifts) must agree.
func _may_capture(ship: Ship, entry: Dictionary) -> bool:
	var index: int = int(entry["cradle"])
	if cradles.is_bays() and cradles.states[index] != CarrierCradles.State.FREE:
		return false
	if not cradles.is_bays() and not rules.pad_clear(index):
		return false
	if capture_gate.is_valid() and not bool(capture_gate.call(ship, index)):
		return false
	cradles.set_state(index, CarrierCradles.State.BUSY)
	entry["owns"] = true
	return true


# Keeps the count of held craft per bay (bays only).
func _count_in_bay(index: int, change: int) -> void:
	if cradles.is_bays():
		var bay: String = cradles.bays[index]
		held_in_bay[bay] = int(held_in_bay.get(bay, 0)) + change


## Gives up cradle `index`'s claim for `ship` without letting the craft go (a lift's lane, free for the next trip once its
## craft is up on the floor).
func free_lane(ship: Ship) -> void:
	var entry: Dictionary = _held.get(ship.get_instance_id(), {}) if ship != null else {}
	if entry.is_empty() or not bool(entry.get("owns", true)):
		return
	entry["owns"] = false
	cradles.set_state(int(entry["cradle"]), CarrierCradles.State.FREE)


# Brings the fighter on cradle `index` back into play there and starts its launch.
func _launch(index: int) -> void:
	_since_launch_s = 0.0
	var ship: Ship = _pads.on_cradle[index]
	_pads.on_cradle[index] = null
	_pads.show_pad(index, false)
	if ship == null or not is_instance_valid(ship) or not ship.has_meta(DOCKED_META):
		cradles.set_state(index, CarrierCradles.State.FREE)  # its pool took it back meanwhile
		return
	var body: RigidBody3D = carrier()
	var tier_exempt: bool = bool(ship.get_meta(DOCKED_META))  # as it was before it docked (a mission's ship stays exempt)
	_pads.bring_out(ship, index, body)
	ship.add_collision_exception_with(body)
	cradles.set_state(index, CarrierCradles.State.BUSY)
	_held[ship.get_instance_id()] = {"ship": ship, "cradle": index, "returning": false, "flying": false,
			"capability": ShipCapability.from_spec(ship.spec, ship.get_layout()), "tier_exempt": tier_exempt}
	_add_row(ship, PHASE_LAUNCH, index)


# Puts `ship` on the rows in `phase` for cradle `index`: a pad's row, or a bay's with its way out, run and lift.
func _add_row(ship: Ship, phase: int, index: int) -> void:
	var key: int = ship.get_instance_id()
	if not cradles.is_bays():
		_rows.add(key, phase, cradles.positions[index], cradles.bases[index], cradles.approach_m[index], _pads.rest)
		if phase == PHASE_RETURN:
			_rows.set_further(key, BayHolds.further_round(returning_count() - 1))
	else:
		_rows.add_bay(key, phase, cradles.positions[index], cradles.bases[index], cradles.out_axes[index], cradles.approach_m[index],
				cradles.launch_m[index], cradles.lift_m[index], rest_of(ship, index))
		_rows.set_prow(key, cradles.prow_m)
		LaneBend.give(_rows, key, cradles.bend_of(index))
	if native_bodies:
		var able := _held[key]["capability"] as ShipCapability
		_rows.set_body(key, ship.get_rid(), CarrierPads.brake_mps2(able), minf(able.a_rcs.x, able.a_rcs.y))


# Takes `ship`'s pilot out of the loop and keeps cradle `index` for it (a bay's lane only once it is drawn in).
func _hold(ship: Ship, index: int, returning: bool) -> void:
	var owns: bool = not (returning and cradles.is_bays())
	if owns:
		cradles.set_state(index, CarrierCradles.State.BUSY)
	var driver: AiPilotDriver = CarrierPads.driver_of(ship)
	if driver != null:
		driver.in_passage = true
		if driver.combatant != null:
			driver.combatant.apply_commands(FlightCommand.new(), CombatCommand.new())
	_held[ship.get_instance_id()] = {"ship": ship, "cradle": index, "returning": returning, "flying": returning, "owns": owns,
			"capability": ShipCapability.from_spec(ship.spec, ship.get_layout()), "tier_exempt": ship.tier_exempt}
	_count_in_bay(index, 1)
	ship.tier_exempt = true


# `ship` sits on cradle `index` from now on: out of play, drawn by the dock.
func _settle(ship: Ship, index: int) -> void:
	var entry: Dictionary = _held.get(ship.get_instance_id(), {})
	_held.erase(ship.get_instance_id())
	if not entry.is_empty():
		_count_in_bay(int(entry["cradle"]), -1)
		CarrierSpare.together(ship, entry, _held)
	_rows.remove(ship.get_instance_id())
	_pads.on_cradle[index] = ship
	cradles.set_state(index, CarrierCradles.State.DOCKED)
	CarrierPads.put_away(ship, bool(entry.get("tier_exempt", false)), carrier().global_position)
	_pads.show_pad(index, true)


# Ends the dock's control of the ship `key`: its pilot flies it again, its cradle is free. With `failed` it never docked.
func _let_go(key: int, failed: bool) -> void:
	var entry: Dictionary = _held.get(key, {})
	_held.erase(key)
	_rows.remove(key)
	if entry.is_empty():
		return
	_count_in_bay(int(entry["cradle"]), -1)
	if bool(entry.get("owns", true)):
		cradles.set_state(int(entry["cradle"]), CarrierCradles.State.FREE)
	var ship: Ship = entry["ship"] as Ship
	if not is_instance_valid(ship):
		return
	var body: RigidBody3D = carrier()
	if body != null:
		ship.remove_collision_exception_with(body)
	CarrierSpare.together(ship, entry, _held)
	ship.tier_exempt = bool(entry["tier_exempt"])
	CarrierPads.release_pilot(ship)
	if failed:
		gave_up.emit(ship)


# The carrier died: its docked fighters die with it, each where it sat (Q28); the others are let go.
func _on_carrier_destroyed(_info: HitInfo) -> void:
	rules.clear()
	for key: int in _held.keys():
		_let_go(key, true)
	_pads.lose_all(carrier(), _lose_docked)


func _lose_docked(ship: Ship) -> void:
	lost_docked += 1
	var hull: Damageable = Damageable.of(ship)
	if hull != null:
		hull.kill(HitInfo.CAUSE_CARRIER_LOST)
