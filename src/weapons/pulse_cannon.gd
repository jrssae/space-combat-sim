class_name PulseCannon
extends Node3D
## The ship's pulse cannons (architecture §6.3): a thin node around the pure `PulseCannonGate`. Each physics tick it
## reads the latest `CombatCommand` (`weapon_next` cycles the fire mode, `fire` is the held trigger), asks the gate
## which muzzles fire, and spawns a `Projectile` at each of them.
##
## Wiring (`ShipAssembly`, M2-T02, does this; the cannon does not know the Ship class):
##
##     cannon.setup(ship_body, muzzles, world_projectiles_node, weapon_spec, register_console)
##     cannon.set_combat_command(cmd)     # once per physics tick, with that tick's command
##
## Any number of muzzles (at least one) works: the gate cycles or fires them all. Bolt speed, rate of fire, lifetime,
## look and the capacitor come from the `WeaponSpec` (the Starfury's M1 numbers when none is given).
##
## A projectile leaves the muzzle's global position with `body.linear_velocity + forward * muzzle_speed_mps`, where
## forward is the body's -Z, so the shooter's own velocity is inherited. With a `convergence_range_m` in the weapon spec
## each muzzle instead aims at the point that far ahead of the body along its nose. Projectiles go under `projectiles_parent`
## (`World/Projectiles`), never under the ship, so they stop following the ship the moment they leave it.
##
## A lance weapon (M10-T58, Q122: `WeaponSpec.is_lance`, the Minbari Nial and Flyer) fires beam pulses instead of bolts, with
## the same gate, capacitor, damage and muzzle lines: each shot is an instant line `beam_range_m` long that the hit resolver
## lands on the first hull along it in the tick it fires (the player's a `Projectile.fire_beam`, the kernel's a lance row),
## and `BeamDraw` shows it for `beam_on_s`.
##
## The player's lances are switched (Q323): a press of the trigger turns them on, on any charge that pays a shot, and the next turns
## them off, as do a change of the fire mode, `CombatCommand.hands_off` and an empty capacitor. An AI's fire while it holds the trigger.
## A gathering lance (`WeaponSpec.gathers`, a Vorlon fighter's) is switched with a tap instead, as the button comes up. A button held down
## holds the beams from its emitters up in place of the shot (`gather_held`, the ship's shield with them) and spends no charge. On the
## pilot's trigger it swings to the selected target within `WeaponSpec.pilot_swing_deg` of the nose, and fires ahead beyond that.
## A gathering lance also shows the beams from the hull's emitters to the muzzle (`gather_from`), which stand from
## one shot to the next; its own line is a pulse in any hands.
##
## `weapon_next` is a one-tick edge: it is remembered when `set_combat_command` receives it and used once, so a tick
## that runs without a fresh command never cycles the mode twice.
##
## The gate is paid from a `WeaponCapacitor` (M2-T14), sized by the `WeaponSpec`: an empty capacitor stops the fire
## until it has recharged enough for the next shot.
##
## On the kernel (M4-T35, architecture §17.13): with the core on, every cannon but the player's
## registers with `ScsCannons` (its muzzles as data in the ship's frame, its gate and capacitor, what its bolts carry) and
## stops ticking itself; the core steps every cannon's gate in one call a tick, spawns each shot as an owned bolt row and
## names the shots, so this node only flashes the muzzle and emits `shot_fired`. The trigger comes from the ship's row
## command when it flies one, else from `set_combat_command`. The GDScript gate stays the reference (`step`, which the
## tests drive by hand) and carries its state over when the cannon joins or leaves the kernel.
##
## Console (architecture §6.4, §15.1 D27): only the player's cannon registers, when `setup` is given
## `register_console`. Provider `weapons` with `mode` (writable: `alternating` / `linked`), `cooldown_s` and
## `charge` (writable, 0..1: the capacitor), so `set weapons.mode linked` switches modes and `set weapons.charge 0`
## empties the capacitor. Unregistering is in `_exit_tree`.

## A shot left a muzzle as a bolt node: the muzzle index and the new projectile (the node path only).
signal projectile_fired(muzzle_index: int, projectile: Projectile)
## A shot left a muzzle, on either path: the muzzle index and the World position it left from (the sound, the kill credit).
signal shot_fired(muzzle_index: int, at: Vector3)
## The pilot holds the gathering beams up without a shot: every tick for as long as they stand.
signal gather_held

const PROJECTILE_SCENE: PackedScene = preload("res://src/weapons/projectile.tscn")
const MODE_CHOICES: Array[StringName] = [&"alternating", &"linked"]
## s, how long a lance's node may stay when no hit resolver retires it (the resolver retires it in the tick it fires).
const LANCE_NODE_S: float = 0.05
## A pilot's lance is shown until its muzzle's next shot replaces it; it outlives that by this factor at most.
const STEADY_SPARE: float = 1.5

## Muzzle speed relative to the shooter, m/s.
@export var muzzle_speed_mps: float = 1000.0

var gate: PulseCannonGate = PulseCannonGate.new()

var weapon: WeaponSpec = WeaponSpec.new()
## Where a lance that swings is laid (World), or null for nowhere: the pilot's selected target. Asked at each shot and for the sight.
var swing_to: Callable = Callable()
## Faction of the bolts (the ship's); a bolt hits only ships hostile to it.
var faction: StringName = Factions.NEUTRAL:
	set(value):
		faction = value
		if _slot >= 0:
			_kernel.set_faction(_slot, value)

# Every cannon in a tree, so the core can rebind them all when the kernel comes or goes (M4-T35).
static var _live: Array[PulseCannon] = []

var _body: RigidBody3D = null
var _muzzles: Array[Node3D] = []
var _muzzle_locals := PackedVector3Array()
# The muzzles' transforms in the body's frame (M4-T35, a lean ship: no marker nodes), and the pool its flashes go to.
var _muzzle_transforms: Array[Transform3D] = []
var _pool: MuzzleFlashPool = null
var _flashes: Array[MuzzleFlash] = []
var _projectiles_parent: Node3D = null
var _command: CombatCommand = null
var _weapon_next_pending: bool = false
var _console_owner: bool = false
# The pilot's lances are switched on, and each muzzle's shot shown now (muzzle -> the shot's id).
var _beams_on: bool = false
var _shown_lances: Dictionary[int, int] = {}
# The pilot holds the gathering beams up.
var _holds_gather: bool = false
# Where a gathering lance's beams start, in the ship's frame.
var _emitters := PackedVector3Array()
# The kernel this cannon fires through and its slot there (-1: this node's own gate).
var _kernel: Object = null
var _sim: SimCore = null
var _slot: int = -1


func _init() -> void:
	gate.capacitor = weapon.make_capacitor()


func _enter_tree() -> void:
	_live.append(self)
	if _body != null:
		_bind()


func _exit_tree() -> void:
	_live.erase(self)
	_unbind()
	DebugConsole.registry.unregister_owner(self)


func _notification(what: int) -> void:
	# A parked ship's cannon neither fires nor recharges, on the kernel as on this node; its pooled flashes end at once, as a
	# flash node's light did.
	if _slot >= 0 and (what == NOTIFICATION_DISABLED or what == NOTIFICATION_ENABLED):
		_kernel.set_live(_slot, what == NOTIFICATION_ENABLED)
	if what == NOTIFICATION_DISABLED:
		_switch_beams(false)
		_hold_gather(false)
	if what == NOTIFICATION_DISABLED and _pool != null and is_instance_valid(_pool) and _body != null:
		_pool.clear_for(_body)


func _register_console() -> void:
	DebugConsole.registry.register_provider(&"weapons", ConsoleVars.new({
		&"mode": {"get": func() -> StringName: return PulseCannonGate.mode_name(mode()),
				"set": func(value: Variant) -> void: set_mode(PulseCannonGate.mode_from_name(StringName(str(value)))),
				"type": TYPE_STRING_NAME, "choices": MODE_CHOICES,
				"doc": "Pulse cannon fire mode: alternating (one muzzle at a time) or linked (every muzzle together, slower)"},
		&"cooldown_s": {"get": func() -> float: return cooldown_remaining(SimClock.now()), "unit": "s",
				"doc": "Time until the cannon can fire again"},
		&"charge": {"get": charge_fraction, "set": set_charge_fraction, "type": TYPE_FLOAT, "min": 0.0, "max": 1.0,
				"doc": "Capacitor charge, 0..1: each projectile costs some, it recharges with time, empty = no fire"},
	}), self)


func _physics_process(_delta: float) -> void:
	step(SimClock.now())


## Called by `ShipAssembly` with the ship body (position, velocity and nose come from it), the muzzle markers in
## muzzle-index order (the hardpoints' `muzzles`; at least one), the node projectiles are added to, the weapon type
## (null = the Starfury's M1 numbers), whether this cannon is the player's, so it registers the `weapons` console
## provider, and the faction its bolts carry (M2-T03: bolts know their shooter and faction for hit detection). Adds a `MuzzleFlash` under each muzzle. Calling it again replaces the previous wiring, and refills the
## capacitor to the new spec.
func setup(body: RigidBody3D, muzzles: Array[Node3D], projectiles_parent: Node3D, weapon_spec: WeaponSpec = null,
		register_console: bool = false, p_faction: StringName = Factions.NEUTRAL) -> void:
	assert(body != null and projectiles_parent != null, "PulseCannon.setup: body and projectiles_parent are required")
	assert(not muzzles.is_empty(), "PulseCannon.setup: at least one muzzle is required")
	_unbind()
	_switch_beams(false)
	_hold_gather(false)
	faction = p_faction
	weapon = weapon_spec if weapon_spec != null else WeaponSpec.new()
	muzzle_speed_mps = weapon.muzzle_speed_mps
	gate.configure(muzzles.size(), weapon.shot_interval_s)
	if weapon.fire_linked:
		gate.mode = PulseCannonGate.Mode.LINKED
	gate.capacitor = weapon.make_capacitor()
	for flash: MuzzleFlash in _flashes:
		if is_instance_valid(flash):
			if flash.get_parent() != null:
				flash.get_parent().remove_child(flash)
			flash.free()  # out of the tree already, so freeing at once is safe and leaves no orphan
	_flashes.clear()
	_body = body
	_muzzles = muzzles.duplicate()
	_muzzle_locals = muzzle_locals_of(body, _muzzles)
	_muzzle_transforms.clear()
	_pool = null
	_projectiles_parent = projectiles_parent
	_console_owner = register_console
	for muzzle: Node3D in _muzzles:
		var flash: MuzzleFlash = MuzzleFlash.create()
		muzzle.add_child(flash)
		_flashes.append(flash)
	DebugConsole.registry.unregister_owner(self)
	if register_console:
		_register_console()
	_bind()


## `setup` for a lean ship (M4-T35, finding 12): the muzzles as transforms in the body's frame (the hardpoints' data, no
## marker node each) and the World's `MuzzleFlashPool` for the flashes (null: no flashes). Shots leave from
## `body.global_transform * muzzle.origin`, as the markers' positions were.
func setup_transforms(body: RigidBody3D, muzzle_transforms: Array[Transform3D], projectiles_parent: Node3D,
		weapon_spec: WeaponSpec = null, p_faction: StringName = Factions.NEUTRAL, pool: MuzzleFlashPool = null) -> void:
	assert(body != null and projectiles_parent != null, "PulseCannon.setup_transforms: body and projectiles_parent are required")
	assert(not muzzle_transforms.is_empty(), "PulseCannon.setup_transforms: at least one muzzle is required")
	_unbind()
	faction = p_faction
	weapon = weapon_spec if weapon_spec != null else WeaponSpec.new()
	muzzle_speed_mps = weapon.muzzle_speed_mps
	gate.configure(muzzle_transforms.size(), weapon.shot_interval_s)
	if weapon.fire_linked:
		gate.mode = PulseCannonGate.Mode.LINKED
	gate.capacitor = weapon.make_capacitor()
	for flash: MuzzleFlash in _flashes:
		if is_instance_valid(flash):
			if flash.get_parent() != null:
				flash.get_parent().remove_child(flash)
			flash.free()
	_flashes.clear()
	_body = body
	_muzzles.clear()
	_muzzle_transforms = muzzle_transforms.duplicate()
	_muzzle_locals.clear()
	for xf: Transform3D in _muzzle_transforms:
		_muzzle_locals.append(xf.origin)
	_pool = pool
	_projectiles_parent = projectiles_parent
	_console_owner = false
	DebugConsole.registry.unregister_owner(self)
	_bind()


## The muzzles' origins in `body`'s frame, composed from the markers' own transforms up to the body (the data the kernel
## fires from, M4-T35; the markers never move on the hull).
static func muzzle_locals_of(body: Node3D, muzzles: Array[Node3D]) -> PackedVector3Array:
	var out := PackedVector3Array()
	for muzzle: Node3D in muzzles:
		var xf: Transform3D = muzzle.transform
		var parent: Node = muzzle.get_parent()
		while parent != null and parent != body:
			var above := parent as Node3D
			if above != null:
				xf = above.transform * xf
			parent = parent.get_parent()
		out.append(xf.origin)
	return out


## Where a gathering lance's beams start (`WeaponSpec.gathers`), in the ship's frame.
func gather_from(emitters: PackedVector3Array) -> void:
	_emitters = emitters


## Ends every muzzle flash at once (a ship back in play).
func reset_flashes() -> void:
	for flash: MuzzleFlash in _flashes:
		if is_instance_valid(flash):
			flash.reset()
	if _pool != null and is_instance_valid(_pool) and _body != null:
		_pool.clear_for(_body)


## Whether this cannon's flashes come from the World's pool (a lean ship) rather than a node per muzzle.
func flashes_pooled() -> bool:
	return _pool != null


# Flashes muzzle `index`: the pool's flash on a lean ship, else the node under the marker.
func _flash(index: int) -> void:
	if _pool != null:
		if is_instance_valid(_pool) and index < _muzzle_transforms.size():
			_pool.trigger(_body, _muzzle_transforms[index])
	elif index < _flashes.size():
		_flashes[index].trigger()


# Muzzle `index`'s World position now: the marker's, or the transform's origin composed with the body's transform.
func _muzzle_position(index: int) -> Vector3:
	if index < _muzzles.size():
		return _muzzles[index].global_position
	return _body.global_transform * _muzzle_transforms[index].origin


## Forgets the cooldown and the muzzle turn and refills the capacitor (a respawn), on this node's gate and the kernel's.
func reset_gate() -> void:
	_switch_beams(false)
	_hold_gather(false)
	gate.reset()
	if _slot >= 0:
		_kernel.reset(_slot)


## Capacitor charge now, 0..1 (1 when the gate has no capacitor). The HUD's weapon gauge reads this.
func charge_fraction() -> float:
	if _slot >= 0:
		return float(_kernel.charge_fraction(_slot, SimClock.now()))
	if gate.capacitor == null:
		return 1.0
	return gate.capacitor.fraction_at(SimClock.now())


## Sets the capacitor charge, 0..1 (console and tests); ignored without a capacitor.
func set_charge_fraction(fraction: float) -> void:
	if _slot >= 0:
		_kernel.set_charge_fraction(_slot, fraction, SimClock.now())
	if gate.capacitor != null:
		gate.capacitor.set_fraction(fraction, SimClock.now())


## Seconds until the next shot is allowed, 0 when ready, on whichever gate fires.
func cooldown_remaining(now_s: float) -> float:
	if _slot >= 0:
		return float(_kernel.cooldown_remaining(_slot, now_s))
	return gate.cooldown_remaining(now_s)


## The fire mode of whichever gate fires, and setting it.
func mode() -> PulseCannonGate.Mode:
	if _slot >= 0:
		return PulseCannonGate.Mode.LINKED if bool(_kernel.linked(_slot)) else PulseCannonGate.Mode.ALTERNATING
	return gate.mode


func set_mode(value: PulseCannonGate.Mode) -> void:
	gate.mode = value
	if _slot >= 0:
		_kernel.set_linked(_slot, value == PulseCannonGate.Mode.LINKED)


## What the HUD calls the fire mode: the gate's, or for a craft with one gun, which has none, "beams" where the trigger switches
## them and nothing otherwise.
func mode_name() -> String:
	if gate.has_modes():
		return String(PulseCannonGate.mode_name(gate.mode))
	return "beams" if switches_beams() else ""


## Whether the trigger switches this cannon's beams on and off: the player's lances.
func switches_beams() -> bool:
	return _console_owner and weapon.is_lance()


## Whether the beams the trigger switches are on.
func beams_on() -> bool:
	return _beams_on


## Whether the pilot holds the gathering beams up now, without a shot.
func holds_gather() -> bool:
	return _holds_gather


# A shot that is on ends first; its charge comes back meanwhile, as whenever nothing fires.
func _hold_gather(up: bool) -> void:
	if up == _holds_gather:
		return
	if up:
		_switch_beams(false)
	_holds_gather = up
	if not _is_wired():
		return
	var draw: BeamDraw = BeamDraw.attach(_projectiles_parent.get_parent()) if up else BeamDraw.of(_projectiles_parent.get_parent())
	if draw != null and up:
		draw.add_gather(_body, _emitters, _muzzle_locals[0], weapon, CapitalGather.DRAWN_S)
	elif draw != null:
		draw.end_gather(_body)


## Whether the lance points anywhere but ahead now: a selected target stands within its swing.
func swings() -> bool:
	return _swing_way() != Vector3.FORWARD


## Where the sight stands (World) for a lance that swings: on its line, as far off as the target; at 1 km ahead otherwise.
func sight_point() -> Vector3:
	if _body == null or not _body.is_inside_tree():
		return Vector3.ZERO
	return swing_to.call() if swings() else _body.global_transform * (Vector3.FORWARD * HudLayout.BORESIGHT_RANGE_M)


# The way (the ship's frame, unit) a lance on the pilot's trigger points: onto the selected target within its swing, else ahead.
func _swing_way() -> Vector3:
	if weapon.pilot_swing_deg <= 0.0 or not switches_beams() or not swing_to.is_valid() or not _is_wired():
		return Vector3.FORWARD
	var at: Variant = swing_to.call()
	if not at is Vector3:
		return Vector3.FORWARD
	var way: Vector3 = (_body.global_transform.affine_inverse() * (at as Vector3) - _muzzle_locals[0]).normalized()
	return way if way.angle_to(Vector3.FORWARD) <= deg_to_rad(weapon.pilot_swing_deg) else Vector3.FORWARD


func _switch_beams(on: bool) -> void:
	_beams_on = on
	if on or _holds_gather or (_shown_lances.is_empty() and _emitters.is_empty()):
		return
	var draw: BeamDraw = BeamDraw.of(_projectiles_parent.get_parent()) if _is_wired() else null
	if draw != null:
		draw.end_gather(_body)
		for key: int in _shown_lances.values():
			draw.end_lance(key)
	_shown_lances.clear()


## This tick's combat command; call it once per physics tick, before the cannon's own physics step. The cannon keeps
## the command for its `fire` flag and takes `weapon_next` once.
func set_combat_command(cmd: CombatCommand) -> void:
	_command = cmd
	_weapon_next_pending = cmd != null and cmd.weapon_next
	if switches_beams():
		if cmd == null or cmd.hands_off or (cmd.weapon_next and gate.has_modes()):
			_switch_beams(false)
		elif cmd.fire_tapped if weapon.gathers() else cmd.fire_pressed:
			_switch_beams(not _beams_on)
		_hold_gather(weapon.gathers() and cmd != null and cmd.fire_held and not cmd.hands_off)
	if _slot >= 0:
		_kernel.set_trigger(_slot, cmd != null and cmd.fire, _weapon_next_pending)
		_weapon_next_pending = false  # the kernel takes the cycle at its step


## One tick of the cannon at sim time `now_s`. `_physics_process` calls it with `SimClock.now()`; public so tests
## can step it with a chosen clock.
func step(now_s: float) -> void:
	if _weapon_next_pending:
		_weapon_next_pending = false
		gate.cycle_mode()
	if not _is_wired():
		return  # nothing to shoot from: leave the gate alone so the first shot is not wasted
	if _holds_gather:
		gather_held.emit()
	var trigger_held: bool = _beams_on if switches_beams() else _command != null and _command.fire
	var muzzle_indices: Array[int] = gate.update(now_s, trigger_held)
	if muzzle_indices.is_empty():
		if _beams_on and gate.cooldown_remaining(now_s) <= PulseCannonGate.TIME_EPSILON_S:
			_switch_beams(false)  # ready but for the charge: empty, so it takes a new press
		return
	var swung: Vector3 = _swing_way()
	var forward: Vector3 = _body.global_basis * swung
	var converge_at: Vector3 = _body.global_position + forward * weapon.convergence_range_m
	for index: int in muzzle_indices:
		var direction: Vector3 = forward
		if weapon.convergence_range_m > 0.0:
			direction = (converge_at - _muzzle_position(index)).normalized()
		if weapon.is_lance():
			_spawn_lance(index, direction, now_s, swung)
		else:
			_spawn(index, _body.linear_velocity + direction * muzzle_speed_mps, now_s)


# --- the kernel (M4-T35) --------------------------------------------------------------------------------------------


## Whether this cannon fires through the core's cannon kernel now.
func on_kernel() -> bool:
	return _slot >= 0


## The kernel stepped a cannon whose ship had no row this tick: fire from the node's pose, as `step` would. Returns the
## kernel's shots, `[triples, positions]`, or empty arrays when the body cannot shoot.
func step_without_row(now_s: float) -> Array:
	if _slot < 0 or not _is_wired() or not _body.can_process():
		return [PackedInt64Array(), PackedVector3Array()]
	return _kernel.step_one(_sim.core, _slot, _body.global_basis, _body.global_position, _body.linear_velocity, now_s)


## The kernel fired muzzle `muzzle_index` of this cannon: the flash and the signal, and a lance's line (`shot_id` is the
## shot's row in the core).
func on_kernel_fired(muzzle_index: int, at: Vector3, shot_id: int = 0) -> void:
	_flash(muzzle_index)
	if shot_id != 0 and weapon.is_lance():
		_draw_lance(muzzle_index, shot_id)
	shot_fired.emit(muzzle_index, at)


## Binds every cannon to the kernel or back to its own gate, as the core and the setting stand now.
static func rebind_all() -> void:
	for cannon: PulseCannon in _live:
		if is_instance_valid(cannon) and cannon._body != null:
			cannon._bind()


# Joins the kernel when the core owns the bolts and this is not the player's cannon; else fires from this node's gate.
func _bind() -> void:
	var sim: SimCore = SimCore.for_tree(get_tree()) if is_inside_tree() else null
	var wanted: bool = sim != null and not _console_owner and _body != null \
			and not _muzzle_locals.is_empty()
	if not wanted:
		_unbind()
		return
	if _slot >= 0 and _sim == sim:
		return
	_unbind()
	var slot: int = sim.register_cannon(self, _body.get_instance_id(), _muzzle_locals, weapon, faction)
	if slot >= 0 and _body is Ship and (_body as Ship).spec != null:
		sim.cannons.set_tier_scale(slot, (_body as Ship).spec.tier_hit_scale)  # the hull's term in the tier (M4-T22)
	if slot < 0:
		return
	_sim = sim
	_kernel = sim.cannons
	_slot = slot
	var now_s: float = SimClock.now()
	_kernel.set_gate_state(_slot, gate._ready_at_s, gate._next_alternating, gate.mode == PulseCannonGate.Mode.LINKED)
	if gate.capacitor != null:
		_kernel.set_charge_fraction(_slot, gate.capacitor.fraction_at(now_s), now_s)
	if _command != null:
		_kernel.set_trigger(_slot, _command.fire, _weapon_next_pending)
		_weapon_next_pending = false
	if not can_process():
		_kernel.set_live(_slot, false)
	set_physics_process(false)


# Leaves the kernel, taking its gate's state back into this node's gate.
func _unbind() -> void:
	if _slot >= 0:
		if is_instance_valid(_kernel):
			var state: PackedFloat64Array = _kernel.gate_state(_slot)
			if state.size() == 3:
				gate._ready_at_s = state[0]
				gate._next_alternating = int(state[1]) % gate.muzzle_count
				gate.mode = PulseCannonGate.Mode.LINKED if state[2] != 0.0 else PulseCannonGate.Mode.ALTERNATING
			if gate.capacitor != null:
				var now_s: float = SimClock.now()
				gate.capacitor.set_fraction(float(_kernel.charge_fraction(_slot, now_s)), now_s)
		if is_instance_valid(_sim):
			_sim.unregister_cannon(_slot)
	_slot = -1
	_kernel = null
	_sim = null
	set_physics_process(true)


func _is_wired() -> bool:
	return _body != null and is_instance_valid(_body) and _body.is_inside_tree() \
			and _projectiles_parent != null and is_instance_valid(_projectiles_parent) \
			and _projectiles_parent.is_inside_tree()


func _spawn(muzzle_index: int, launch_velocity: Vector3, now_s: float) -> void:
	var projectile: Projectile = PROJECTILE_SCENE.instantiate() as Projectile
	_projectiles_parent.add_child(projectile)
	projectile.configure(weapon)
	projectile.shooter_id = _body.get_instance_id()
	projectile.faction = faction
	var at: Vector3 = _muzzle_position(muzzle_index)
	projectile.launch(at, launch_velocity, now_s)
	_flash(muzzle_index)
	projectile_fired.emit(muzzle_index, projectile)
	shot_fired.emit(muzzle_index, at)


# A beam pulse from muzzle `muzzle_index` along `direction` (M10-T58, Q122): an instant lance the hit resolver lands on the
# first hull within the weapon's reach this tick, with the bolt's damage.
func _spawn_lance(muzzle_index: int, direction: Vector3, now_s: float, swung: Vector3) -> void:
	var projectile: Projectile = PROJECTILE_SCENE.instantiate() as Projectile
	_projectiles_parent.add_child(projectile)
	projectile.configure(weapon)
	projectile.lifetime_s = LANCE_NODE_S
	projectile.shooter_id = _body.get_instance_id()
	projectile.faction = faction
	var at: Vector3 = _muzzle_position(muzzle_index)
	projectile.fire_beam(at, at + direction * weapon.beam_range_m, now_s)
	projectile.hit_radius_m = weapon.hit_radius_m  # the weapon's own, as the core's lance rows carry
	_flash(muzzle_index)
	_draw_lance(muzzle_index, projectile.get_instance_id(), swung)
	projectile_fired.emit(muzzle_index, projectile)
	shot_fired.emit(muzzle_index, at)


# Shows the lance of muzzle `muzzle_index` for the weapon's `beam_on_s`, riding with the ship; `key` names the shot to the
# hit resolver, which cuts the line where it struck, and `aim` is its way in the ship's frame.
func _draw_lance(muzzle_index: int, key: int, aim: Vector3 = Vector3.FORWARD) -> void:
	if not _is_wired() or muzzle_index >= _muzzle_locals.size():
		return
	var draw: BeamDraw = BeamDraw.attach(_projectiles_parent.get_parent())
	if draw == null:
		return
	var from: Vector3 = _muzzle_locals[muzzle_index]
	if weapon.convergence_range_m > 0.0:
		aim = (Vector3.FORWARD * weapon.convergence_range_m - from).normalized()
	var life_s: float = weapon.beam_on_s
	if weapon.gathers():
		draw.add_gather(_body, _emitters, from, weapon, weapon.shot_interval_s)
	elif switches_beams():
		life_s = weapon.shot_interval_s * float(gate.muzzle_count) * STEADY_SPARE
		draw.end_lance(_shown_lances.get(muzzle_index, 0))
		_shown_lances[muzzle_index] = key
	draw.add_lance(key, _body, from, from + aim * weapon.beam_range_m, weapon.bolt_color, weapon.beam_width_m, life_s,
			switches_beams() and not weapon.gathers())
